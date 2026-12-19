import Foundation

/// Pure decision engine: maps probed stream information plus user settings to
/// a per-stream conversion plan. No FFmpeg calls happen here, which makes the
/// whole lossless policy unit-testable.
enum CompatibilityEngine {
    /// Video codecs that can live in MP4 without re-encoding.
    static let videoCopyCodecs: Set<String> = ["h264", "hevc", "mpeg4"]

    /// Audio codecs that can live in MP4 without re-encoding.
    static let audioCopyCodecs: Set<String> = ["aac", "mp3", "alac"]

    /// Text subtitle codecs convertible to mov_text with original timing.
    static let textSubtitleCodecs: Set<String> = [
        "subrip", "srt", "ass", "ssa", "webvtt", "mov_text", "text",
        "microdvd", "mpl2", "sami", "realtext", "subviewer", "subviewer1",
        "vplayer", "pjs", "jacosub", "stl", "ttml"
    ]

    /// Image-based subtitle codecs. MP4 has no soft-track representation for
    /// these; they must be burned in or skipped.
    static let imageSubtitleCodecs: Set<String> = [
        "hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "xsub"
    ]

    static func plan(for info: MediaInfo, settings: ConversionSettings) -> ConversionPlan {
        var streamPlans: [StreamPlan] = []
        var warnings: [PlanWarning] = []
        var needsDecision = false

        if info.streams(of: .video).isEmpty {
            warnings.append(.noVideoStream)
        }

        for stream in info.streams.sorted(by: { $0.id < $1.id }) {
            switch stream.type {
            case .video:
                if videoCopyCodecs.contains(stream.codecName) {
                    streamPlans.append(StreamPlan(stream: stream, video: .copy))
                } else {
                    streamPlans.append(StreamPlan(
                        stream: stream,
                        video: .reencode(encoder: settings.videoEncoder.ffmpegEncoder, crf: settings.crf)
                    ))
                    warnings.append(.reencodeRequired(stream: describe(stream)))
                }

            case .audio:
                if audioCopyCodecs.contains(stream.codecName) {
                    streamPlans.append(StreamPlan(stream: stream, audio: .copy))
                } else {
                    let action: AudioAction = settings.audioMode == .alac
                        ? .reencodeALAC
                        : .reencodeAAC(bitrate: settings.audioBitrate)
                    streamPlans.append(StreamPlan(stream: stream, audio: action))
                    warnings.append(.reencodeRequired(stream: describe(stream)))
                }

            case .subtitle:
                if textSubtitleCodecs.contains(stream.codecName) {
                    streamPlans.append(StreamPlan(stream: stream, subtitle: .movText))
                    if stream.codecName == "ass" || stream.codecName == "ssa" {
                        warnings.append(.assStylingLost(stream: describe(stream)))
                    }
                } else if imageSubtitleCodecs.contains(stream.codecName) {
                    warnings.append(.imageSubtitles(stream: describe(stream)))
                    switch settings.imageSubtitlePolicy {
                    case .ask:
                        streamPlans.append(StreamPlan(stream: stream, subtitle: .requiresDecision))
                        needsDecision = true
                    case .burn:
                        streamPlans.append(StreamPlan(stream: stream, subtitle: .burnIn))
                    case .skip:
                        streamPlans.append(StreamPlan(stream: stream, subtitle: .skip))
                    }
                } else {
                    streamPlans.append(StreamPlan(stream: stream, subtitle: .skip))
                    warnings.append(.droppedStream(stream: describe(stream)))
                }

            case .other:
                // Attachments, fonts and data streams cannot live in MP4.
                warnings.append(.droppedStream(stream: describe(stream)))
            }
        }

        return ConversionPlan(
            streamPlans: streamPlans,
            warnings: warnings,
            needsUserDecision: needsDecision
        )
    }

    /// Returns a copy of the plan with every `.requiresDecision` subtitle
    /// replaced by the user's choice. Missing choices become `.skip`.
    static func resolving(plan: ConversionPlan, with actions: [Int: SubtitleAction]) -> ConversionPlan {
        let updated = plan.streamPlans.map { stream -> StreamPlan in
            guard stream.subtitleAction == .requiresDecision else { return stream }
            return StreamPlan(
                streamId: stream.streamId,
                type: stream.type,
                codecName: stream.codecName,
                language: stream.language,
                title: stream.title,
                videoAction: stream.videoAction,
                audioAction: stream.audioAction,
                subtitleAction: actions[stream.streamId] ?? .skip
            )
        }
        let needsDecision = updated.contains { $0.subtitleAction == .requiresDecision }
        return ConversionPlan(
            streamPlans: updated,
            warnings: plan.warnings,
            needsUserDecision: needsDecision
        )
    }

    static func describe(_ stream: StreamInfo) -> String {
        var parts = [stream.type.label, stream.codecName]
        if let language = stream.language, !language.isEmpty {
            parts.append(language)
        }
        return parts.joined(separator: " ")
    }
}
