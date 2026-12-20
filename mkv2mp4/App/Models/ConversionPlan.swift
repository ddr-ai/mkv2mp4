import Foundation

// MARK: - User settings

enum VideoEncoder: String, CaseIterable, Identifiable, Codable {
    case h264
    case hevc

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .h264: return "H.264 (best compatibility)"
        case .hevc: return "HEVC / H.265 (smaller files)"
        }
    }

    var ffmpegEncoder: String {
        switch self {
        case .h264: return "h264_videotoolbox"
        case .hevc: return "hevc_videotoolbox"
        }
    }

    /// VideoToolbox on iOS supports bitrate control, but not CRF or qscale.
    /// Preserve the existing CRF-style setting as an approximate quality control:
    /// CRF 18 maps to 8 Mbps for H.264 or 4 Mbps for HEVC, and every six-point
    /// decrease doubles the bitrate. Values are clamped to a practical range.
    static func bitrateKbps(encoder: String, crf: Int) -> Int {
        let clampedCRF = min(51, max(0, crf))
        let baseKbps = encoder == "hevc_videotoolbox" ? 4_000.0 : 8_000.0
        let scaled = baseKbps * pow(2.0, Double(18 - clampedCRF) / 6.0)
        return Int(min(50_000.0, max(500.0, scaled.rounded())))
    }
}

enum AudioMode: String, CaseIterable, Identifiable, Codable {
    case aac
    case alac

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .aac: return "AAC (small, lossy)"
        case .alac: return "ALAC (lossless, large)"
        }
    }
}

enum ImageSubtitlePolicy: String, CaseIterable, Identifiable, Codable {
    case ask
    case burn
    case skip

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ask: return "Ask every time"
        case .burn: return "Burn into video"
        case .skip: return "Skip image subtitles"
        }
    }
}

struct ConversionSettings: Equatable, Codable {
    var videoEncoder: VideoEncoder = .h264
    var audioMode: AudioMode = .aac
    var imageSubtitlePolicy: ImageSubtitlePolicy = .ask
    var audioBitrate: Int = 256
    var crf: Int = 18

    init() {}
}

// MARK: - Per-stream actions

enum VideoAction: Equatable {
    case copy
    case reencode(encoder: String, crf: Int)
}

enum AudioAction: Equatable {
    case copy
    case reencodeAAC(bitrate: Int)
    case reencodeALAC
}

enum SubtitleAction: Equatable {
    case movText
    case burnIn
    case skip
    case requiresDecision
}

struct StreamPlan: Identifiable, Equatable {
    let streamId: Int
    let type: StreamType
    let codecName: String
    let language: String?
    let title: String?
    let videoAction: VideoAction?
    let audioAction: AudioAction?
    let subtitleAction: SubtitleAction?

    var id: Int { streamId }

    init(stream: StreamInfo,
         video: VideoAction? = nil,
         audio: AudioAction? = nil,
         subtitle: SubtitleAction? = nil) {
        self.streamId = stream.id
        self.type = stream.type
        self.codecName = stream.codecName
        self.language = stream.language
        self.title = stream.title
        self.videoAction = video
        self.audioAction = audio
        self.subtitleAction = subtitle
    }

    init(streamId: Int,
         type: StreamType,
         codecName: String,
         language: String?,
         title: String?,
         videoAction: VideoAction?,
         audioAction: AudioAction?,
         subtitleAction: SubtitleAction?) {
        self.streamId = streamId
        self.type = type
        self.codecName = codecName
        self.language = language
        self.title = title
        self.videoAction = videoAction
        self.audioAction = audioAction
        self.subtitleAction = subtitleAction
    }
}

// MARK: - Warnings

enum PlanWarning: Equatable {
    case reencodeRequired(stream: String)
    case assStylingLost(stream: String)
    case imageSubtitles(stream: String)
    case noVideoStream
    case droppedStream(stream: String)

    var description: String {
        switch self {
        case .reencodeRequired(let stream):
            return "Re-encode required: \(stream) is not MP4-compatible"
        case .assStylingLost(let stream):
            return "Styling will be lost: \(stream) becomes plain mov_text (MP4 has no ASS styling)"
        case .imageSubtitles(let stream):
            return "Image-based subtitles: \(stream) cannot be a soft MP4 track"
        case .noVideoStream:
            return "No video stream found"
        case .droppedStream(let stream):
            return "Will be dropped: \(stream) cannot be stored in MP4"
        }
    }
}

// MARK: - Plan

struct ConversionPlan: Equatable {
    let streamPlans: [StreamPlan]
    let warnings: [PlanWarning]
    let needsUserDecision: Bool

    /// True only when every video and audio stream is copied bit-for-bit and
    /// no subtitle burn-in (which forces a video re-encode) is planned.
    var isLossless: Bool {
        streamPlans.allSatisfy { plan in
            if let video = plan.videoAction, video != .copy { return false }
            if let audio = plan.audioAction, audio != .copy { return false }
            if let subtitle = plan.subtitleAction, subtitle == .burnIn { return false }
            return true
        }
    }

    /// Number of streams the output MP4 should contain after conversion.
    var mappedStreamCount: Int {
        streamPlans.reduce(0) { count, plan in
            switch plan.type {
            case .video, .audio:
                return count + 1
            case .subtitle:
                return plan.subtitleAction == .movText ? count + 1 : count
            case .other:
                return count
            }
        }
    }
}
