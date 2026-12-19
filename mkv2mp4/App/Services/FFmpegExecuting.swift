import Foundation

enum FFmpegError: LocalizedError, Equatable {
    case unavailable
    case probeFailed(String)
    case executionFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "FFmpeg is not linked into this build. Vendor an FFmpeg xcframework (see README) to enable conversion."
        case .probeFailed(let message):
            return "ffprobe failed: \(message)"
        case .executionFailed(let message):
            return "ffmpeg failed: \(message)"
        case .cancelled:
            return "Conversion cancelled"
        }
    }
}

/// Abstraction over the FFmpeg binary so the rest of the app (and all tests)
/// never depend on a specific FFmpeg distribution.
protocol FFmpegExecuting: AnyObject {
    func probe(file: URL) async throws -> MediaInfo
    func run(arguments: [String], duration: TimeInterval?, onProgress: @escaping (Double) -> Void) async throws
    func cancelAll()
}

/// Used when no FFmpeg framework is linked. The app still builds, launches and
/// passes all engine tests; attempting a conversion explains how to fix it.
final class StubFFmpegExecutor: FFmpegExecuting {
    func probe(file: URL) async throws -> MediaInfo {
        throw FFmpegError.unavailable
    }

    func run(arguments: [String], duration: TimeInterval?, onProgress: @escaping (Double) -> Void) async throws {
        throw FFmpegError.unavailable
    }

    func cancelAll() {}
}

enum FFmpegLocator {
    static func makeExecutor() -> FFmpegExecuting {
        #if canImport(FFmpegKit)
        return FFmpegKitExecutor()
        #else
        return StubFFmpegExecutor()
        #endif
    }
}

#if canImport(FFmpegKit)
import FFmpegKit

/// Executes FFmpeg through ffmpeg-kit / FFmpegKitNext (same Objective-C API).
/// Works with any vendored xcframework whose module is named `FFmpegKit`.
/// To use raw self-built FFmpeg libraries instead, write your own
/// `FFmpegExecuting` conformer and return it from `FFmpegLocator`.
final class FFmpegKitExecutor: FFmpegExecuting {
    func probe(file: URL) async throws -> MediaInfo {
        let command = "-v error -show_streams -show_format -of json " + Self.quote(file.path)
        let session = FFprobeKit.execute(command)
        guard
            let output = session.getOutput(),
            ReturnCode.isSuccess(session.getReturnCode())
        else {
            throw FFmpegError.probeFailed(session.getOutput() ?? "unknown error")
        }
        do {
            let decoded = try JSONDecoder().decode(FFProbeResult.self, from: Data(output.utf8))
            return MediaInfo(probe: decoded)
        } catch {
            throw FFmpegError.probeFailed(error.localizedDescription)
        }
    }

    func run(
        arguments: [String],
        duration: TimeInterval?,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        let command = arguments.map(Self.quote).joined(separator: " ")
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            FFmpegKit.executeAsync(command, { session in
                let returnCode = session.getReturnCode()
                if ReturnCode.isSuccess(returnCode) {
                    continuation.resume()
                } else if ReturnCode.isCancel(returnCode) {
                    continuation.resume(throwing: FFmpegError.cancelled)
                } else {
                    continuation.resume(
                        throwing: FFmpegError.executionFailed(session.getOutput() ?? "unknown error")
                    )
                }
            }, nil, { statistics in
                guard
                    let duration = duration,
                    duration > 0,
                    let time = statistics.getTime()
                else { return }
                let fraction = min(1.0, max(0.0, Double(time) / (duration * 1000.0)))
                onProgress(fraction)
            })
        }
    }

    func cancelAll() {
        FFmpegKit.cancel()
    }

    /// ffmpeg-kit parses a single command string, so quote every argument.
    private static func quote(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
#endif
