import Foundation

enum FFmpegError: LocalizedError, Equatable {
    case unavailable
    case probeFailed(String)
    case executionFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "FFmpegKitNext is not linked. Resolve the FFmpegKitNext Swift package and regenerate the project."
        case .probeFailed(let message):
            return "ffprobe failed: \(message)"
        case .executionFailed(let message):
            return "ffmpeg failed: \(message)"
        case .cancelled:
            return "Conversion cancelled"
        }
    }
}

/// Abstraction over FFmpeg so the queue and decision engine remain independent
/// of the specific FFmpegKitNext distribution.
protocol FFmpegExecuting: AnyObject {
    func probe(file: URL) async throws -> MediaInfo
    func run(arguments: [String], duration: TimeInterval?, onProgress: @escaping (Double) -> Void) async throws
    func cancelAll()
}

/// Fallback for source configurations that deliberately omit the package.
/// Normal app and CI builds link FFmpegKitNext through project.yml.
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
        #if canImport(ffmpegkit) || canImport(FFmpegKit)
        return FFmpegKitExecutor()
        #else
        return StubFFmpegExecutor()
        #endif
    }
}

#if canImport(ffmpegkit)
import ffmpegkit
#elseif canImport(FFmpegKit)
import FFmpegKit
#endif

#if canImport(ffmpegkit) || canImport(FFmpegKit)
/// Executes FFmpeg and FFprobe through FFmpegKitNext's Objective-C API.
/// Async callbacks keep probing and conversion off the caller's thread.
final class FFmpegKitExecutor: FFmpegExecuting {
    func probe(file: URL) async throws -> MediaInfo {
        let arguments = ["-v", "error", "-show_streams", "-show_format", "-of", "json", file.path]
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MediaInfo, Error>) in
            FFprobeKit.execute(
                withArgumentsAsync: arguments,
                withCompleteCallback: { session in
                    guard let session = session else {
                        continuation.resume(
                            throwing: FFmpegError.probeFailed("FFprobe returned no session")
                        )
                        return
                    }
                    guard
                        let output = session.getOutput(),
                        ReturnCode.isSuccess(session.getReturnCode())
                    else {
                        continuation.resume(
                            throwing: FFmpegError.probeFailed(session.getOutput() ?? "unknown error")
                        )
                        return
                    }
                    do {
                        let decoded = try JSONDecoder().decode(FFProbeResult.self, from: Data(output.utf8))
                        continuation.resume(returning: MediaInfo(probe: decoded))
                    } catch {
                        continuation.resume(
                            throwing: FFmpegError.probeFailed(error.localizedDescription)
                        )
                    }
                },
                withLogCallback: nil
            )
        }
    }

    func run(
        arguments: [String],
        duration: TimeInterval?,
        onProgress: @escaping (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            FFmpegKit.execute(
                withArgumentsAsync: arguments,
                withCompleteCallback: { session in
                    guard let session = session else {
                        continuation.resume(
                            throwing: FFmpegError.executionFailed("FFmpeg returned no session")
                        )
                        return
                    }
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
                },
                withLogCallback: nil,
                withStatisticsCallback: { statistics in
                    guard let statistics = statistics, let duration = duration, duration > 0 else { return }
                    let time = statistics.getTime()
                    let fraction = min(1.0, max(0.0, time / (duration * 1000.0)))
                    onProgress(fraction)
                }
            )
        }
    }

    func cancelAll() {
        FFmpegKit.cancel()
    }

}
#endif
