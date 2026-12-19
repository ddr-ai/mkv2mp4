import Foundation

struct VerificationCheck: Identifiable, Equatable {
    let name: String
    let passed: Bool
    let detail: String

    var id: String { name }
}

struct VerificationResult: Equatable {
    let checks: [VerificationCheck]

    var passed: Bool { checks.allSatisfy { $0.passed } }
}

/// Post-conversion validation. Because compatible streams are copied without
/// re-encoding and no timestamp offsets are ever applied, source and output
/// durations must match almost exactly. Any drift means alignment (including
/// subtitle sync) was broken, and the user sees a warning instead of a silent
/// success.
enum VerificationService {
    static let durationTolerance: TimeInterval = 0.1

    static func verify(source: MediaInfo, output: MediaInfo, plan: ConversionPlan) -> VerificationResult {
        var checks: [VerificationCheck] = []

        let expectedCount = plan.mappedStreamCount
        checks.append(VerificationCheck(
            name: "Stream count",
            passed: output.streams.count == expectedCount,
            detail: "Expected \(expectedCount) streams, found \(output.streams.count)"
        ))

        if let sourceDuration = source.formatDuration, let outputDuration = output.formatDuration {
            let delta = abs(sourceDuration - outputDuration)
            checks.append(VerificationCheck(
                name: "Container duration",
                passed: delta <= durationTolerance,
                detail: String(
                    format: "Source %.3fs, output %.3fs (delta %.3fs)",
                    sourceDuration, outputDuration, delta
                )
            ))
        }

        for type in [StreamType.video, .audio, .subtitle] {
            let sourceStreams = source.streams(of: type)
            let outputStreams = output.streams(of: type)
            let expected = type == .subtitle
                ? plan.streamPlans.filter { $0.type == .subtitle && $0.subtitleAction == .movText }.count
                : sourceStreams.count

            checks.append(VerificationCheck(
                name: "\(type.label) stream count",
                passed: outputStreams.count == expected,
                detail: "Expected \(expected), found \(outputStreams.count)"
            ))

            // Compare durations stream by stream, in order.
            for (index, sourceStream) in sourceStreams.enumerated() where index < outputStreams.count {
                guard
                    let sourceDuration = sourceStream.duration,
                    let outputDuration = outputStreams[index].duration
                else { continue }
                let delta = abs(sourceDuration - outputDuration)
                checks.append(VerificationCheck(
                    name: "\(type.label) stream \(index) duration",
                    passed: delta <= durationTolerance,
                    detail: String(format: "delta %.3fs", delta)
                ))
            }
        }

        return VerificationResult(checks: checks)
    }
}
