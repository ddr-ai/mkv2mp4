import Foundation

enum StreamType: String, Equatable, CaseIterable {
    case video, audio, subtitle, other

    var label: String { rawValue }
}

// MARK: - ffprobe JSON (decoded straight from `ffprobe -show_streams -show_format -of json`)

struct FFProbeResult: Decodable {
    let streams: [FFProbeStream]
    let format: FFProbeFormat
}

struct FFProbeFormat: Decodable {
    let duration: String?
    let formatName: String?

    enum CodingKeys: String, CodingKey {
        case duration
        case formatName = "format_name"
    }
}

struct FFProbeStream: Decodable {
    let index: Int
    let codecName: String?
    let codecType: String?
    let duration: String?
    let startTime: String?
    let tags: [String: String]?

    enum CodingKeys: String, CodingKey {
        case index, duration, tags
        case codecName = "codec_name"
        case codecType = "codec_type"
        case startTime = "start_time"
    }
}

// MARK: - Domain model

struct StreamInfo: Identifiable, Equatable {
    let id: Int
    let type: StreamType
    let codecName: String
    let duration: TimeInterval?
    let startTime: TimeInterval?
    let language: String?
    let title: String?
}

struct MediaInfo: Equatable {
    let formatDuration: TimeInterval?
    let streams: [StreamInfo]

    init(formatDuration: TimeInterval?, streams: [StreamInfo]) {
        self.formatDuration = formatDuration
        self.streams = streams
    }

    init(probe: FFProbeResult) {
        self.formatDuration = Self.parseTime(probe.format.duration)
        self.streams = probe.streams.map { stream in
            let type: StreamType
            switch stream.codecType {
            case "video": type = .video
            case "audio": type = .audio
            case "subtitle": type = .subtitle
            default: type = .other
            }
            return StreamInfo(
                id: stream.index,
                type: type,
                codecName: stream.codecName ?? "unknown",
                duration: Self.parseTime(stream.duration),
                startTime: Self.parseTime(stream.startTime),
                language: stream.tags?["language"],
                title: stream.tags?["title"]
            )
        }
    }

    static func parseTime(_ value: String?) -> TimeInterval? {
        guard let value = value else { return nil }
        return TimeInterval(value)
    }

    func streams(of type: StreamType) -> [StreamInfo] {
        streams.filter { $0.type == type }
    }
}
