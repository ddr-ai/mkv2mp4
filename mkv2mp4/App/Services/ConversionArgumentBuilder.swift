import Foundation

enum ConversionBuilderError: LocalizedError {
    case unresolvedSubtitleDecision(streamId: Int)
    case noOutputStreams

    var errorDescription: String? {
        switch self {
        case .unresolvedSubtitleDecision(let streamId):
            return "Subtitle decision missing for stream \(streamId)"
        case .noOutputStreams:
            return "Nothing to write: every stream would be skipped"
        }
    }
}

enum ConversionArgumentBuilder {
    /// Builds an ffmpeg argument array for the given plan.
    ///
    /// Guarantees:
    /// - Never uses `-ss`, `-itsoffset` or any timestamp offset, so audio,
    ///   video and subtitle timing stay aligned with the source.
    /// - Streams that can be copied are copied bit-for-bit (`-c copy`).
    /// - Only incompatible streams are re-encoded, with per-stream specifiers
    ///   so mixed files (e.g. one AAC track + one DTS track) are handled.
    static func arguments(
        input: URL,
        output: URL,
        plan: ConversionPlan,
        burnInEncoder: String = "h264_videotoolbox",
        burnInCRF: Int = 18
    ) throws -> [String] {
        let burnInSubtitle = plan.streamPlans.first { $0.subtitleAction == .burnIn }

        var maps: [String] = []
        var filters: [String] = []
        var codecs: [String] = []
        var metadata: [String] = []
        var videoIndex = 0
        var audioIndex = 0
        var subtitleIndex = 0
        var mappedCount = 0

        for stream in plan.streamPlans.sorted(by: { $0.streamId < $1.streamId }) {
            switch stream.type {
            case .video:
                let relative = videoIndex
                videoIndex += 1
                if relative == 0, let burn = burnInSubtitle {
                    // Image subtitles cannot be soft tracks in MP4, so overlay
                    // them on the first video stream. This forces a re-encode
                    // of that stream only; audio still copies untouched.
                    filters.append(contentsOf: [
                        "-filter_complex",
                        "[0:v:0][0:\(burn.streamId)]overlay[mkv2mp4v]",
                        "-map", "[mkv2mp4v]"
                    ])
                    codecs.append(contentsOf: videoCodecArguments(
                        encoder: burnInEncoder,
                        crf: burnInCRF,
                        relative: 0
                    ))
                } else {
                    maps.append(contentsOf: ["-map", "0:\(stream.streamId)"])
                    if let action = stream.videoAction {
                        switch action {
                        case .copy:
                            codecs.append(contentsOf: ["-c:v:\(relative)", "copy"])
                        case .reencode(let encoder, let crf):
                            codecs.append(contentsOf: videoCodecArguments(
                                encoder: encoder,
                                crf: crf,
                                relative: relative
                            ))
                        }
                    }
                }
                mappedCount += 1
                appendMetadata(&metadata, type: "v", relative: relative, stream: stream)

            case .audio:
                let relative = audioIndex
                audioIndex += 1
                maps.append(contentsOf: ["-map", "0:\(stream.streamId)"])
                mappedCount += 1
                if let action = stream.audioAction {
                    switch action {
                    case .copy:
                        codecs.append(contentsOf: ["-c:a:\(relative)", "copy"])
                    case .reencodeAAC(let bitrate):
                        codecs.append(contentsOf: [
                            "-c:a:\(relative)", "aac",
                            "-b:a:\(relative)", "\(bitrate)k"
                        ])
                    case .reencodeALAC:
                        codecs.append(contentsOf: ["-c:a:\(relative)", "alac"])
                    }
                }
                appendMetadata(&metadata, type: "a", relative: relative, stream: stream)

            case .subtitle:
                guard let action = stream.subtitleAction else { continue }
                switch action {
                case .movText:
                    let relative = subtitleIndex
                    subtitleIndex += 1
                    maps.append(contentsOf: ["-map", "0:\(stream.streamId)"])
                    mappedCount += 1
                    codecs.append(contentsOf: ["-c:s:\(relative)", "mov_text"])
                    appendMetadata(&metadata, type: "s", relative: relative, stream: stream)
                case .burnIn, .skip:
                    continue
                case .requiresDecision:
                    throw ConversionBuilderError.unresolvedSubtitleDecision(streamId: stream.streamId)
                }

            case .other:
                continue
            }
        }

        guard mappedCount > 0 else { throw ConversionBuilderError.noOutputStreams }

        var result = ["-y", "-i", input.path]
        result.append(contentsOf: filters)
        result.append(contentsOf: maps)
        result.append(contentsOf: codecs)
        result.append(contentsOf: metadata)
        result.append(contentsOf: [
            "-map_chapters", "0",
            "-map_metadata", "0",
            "-movflags", "+faststart",
            "-max_muxing_queue_size", "1024"
        ])
        result.append(output.path)
        return result
    }

    private static func videoCodecArguments(
        encoder: String,
        crf: Int,
        relative: Int
    ) -> [String] {
        var arguments = ["-c:v:\(relative)", encoder]

        if encoder.hasSuffix("_videotoolbox") {
            let bitrate = VideoEncoder.bitrateKbps(encoder: encoder, crf: crf)
            arguments.append(contentsOf: [
                "-b:v:\(relative)", "\(bitrate)k",
                "-pix_fmt:v:\(relative)", "yuv420p"
            ])
            if encoder == "hevc_videotoolbox" {
                // hvc1 improves playback compatibility across Apple platforms.
                arguments.append(contentsOf: ["-tag:v:\(relative)", "hvc1"])
            }
            return arguments
        }

        // Retain support for software encoders in custom plans.
        arguments.append(contentsOf: [
            "-crf:v:\(relative)", String(crf),
            "-preset:v:\(relative)", "medium",
            "-pix_fmt:v:\(relative)", "yuv420p"
        ])
        return arguments
    }

    private static func appendMetadata(
        _ metadata: inout [String],
        type: String,
        relative: Int,
        stream: StreamPlan
    ) {
        if let language = stream.language, !language.isEmpty {
            metadata.append(contentsOf: [
                "-metadata:s:\(type):\(relative)", "language=\(language)"
            ])
        }
        if let title = stream.title, !title.isEmpty {
            metadata.append(contentsOf: [
                "-metadata:s:\(type):\(relative)", "title=\(title)"
            ])
        }
    }
}
