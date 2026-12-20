@testable import mkv2mp4
import XCTest

final class FFmpegIntegrationTests: XCTestCase {
    /// Proves the dynamic frameworks load and FFprobe actually executes.
    /// A missing input must produce .probeFailed, not .unavailable.
    func testFFprobeIsLinkedAndExecutable() async {
        let executor = FFmpegLocator.makeExecutor()
        guard !(executor is StubFFmpegExecutor) else {
            XCTFail("FFmpegKitNext is not linked")
            return
        }

        let missingFile = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mkv2mp4-missing-\(UUID().uuidString).mkv")

        do {
            _ = try await executor.probe(file: missingFile)
            XCTFail("Probing a missing file should fail")
        } catch let error as FFmpegError {
            if case .probeFailed = error {
                return
            }
            XCTFail("Expected FFprobe to execute, got \(error)")
        } catch {
            XCTFail("Expected FFmpegError.probeFailed, got \(error)")
        }
    }
}
