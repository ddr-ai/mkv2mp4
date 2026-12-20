import Foundation
import Photos

enum PhotoLibraryError: LocalizedError {
    case fileUnavailable(String)
    case permissionDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .fileUnavailable(let fileName):
            return "The converted file is missing, empty, or unreadable: \(fileName). Export it to Files and try again."
        case .permissionDenied:
            return "Photos access is denied. Open Settings → mkv2mp4 → Photos, allow adding photos, then try again."
        case .saveFailed(let message):
            return "Photos could not save the video: \(message)"
        }
    }
}

enum PhotoLibraryService {
    /// Saves a converted video using add-only permission. The app never needs
    /// to read the user's existing photo library for this operation.
    static func saveVideo(at url: URL) async throws {
        try validateFile(at: url)

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.permissionDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { success, error in
                if let error = error {
                    continuation.resume(
                        throwing: PhotoLibraryError.saveFailed(error.localizedDescription)
                    )
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: PhotoLibraryError.saveFailed("the system rejected the file")
                    )
                }
            }
        }
    }

    private static func validateFile(at url: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue,
              FileManager.default.isReadableFile(atPath: url.path) else {
            throw PhotoLibraryError.fileUnavailable(url.lastPathComponent)
        }

        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? NSNumber,
           size.uint64Value == 0 {
            throw PhotoLibraryError.fileUnavailable(url.lastPathComponent)
        }
    }
}
