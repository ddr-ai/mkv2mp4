@testable import mkv2mp4
import XCTest

final class PhotoLibraryServiceTests: XCTestCase {
    func testMissingVideoFailsBeforePhotosAuthorization() async {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("missing-\(UUID().uuidString).mp4")

        do {
            try await PhotoLibraryService.saveVideo(at: url)
            XCTFail("Expected a missing file to fail")
        } catch let error as PhotoLibraryError {
            guard case .fileUnavailable = error else {
                XCTFail("Expected fileUnavailable, got \(error)")
                return
            }
        } catch {
            XCTFail("Expected PhotoLibraryError, got \(error)")
        }
    }

    func testEmptyVideoFailsBeforePhotosAuthorization() async throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("empty-\(UUID().uuidString).mp4")
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: Data()))
        defer { try? FileManager.default.removeItem(at: url) }

        do {
            try await PhotoLibraryService.saveVideo(at: url)
            XCTFail("Expected an empty file to fail")
        } catch let error as PhotoLibraryError {
            guard case .fileUnavailable = error else {
                XCTFail("Expected fileUnavailable, got \(error)")
                return
            }
        } catch {
            XCTFail("Expected PhotoLibraryError, got \(error)")
        }
    }

    func testPermissionDeniedIncludesRecoveryInstructions() {
        XCTAssertTrue(PhotoLibraryError.permissionDenied.localizedDescription.contains("Settings"))
    }
}
