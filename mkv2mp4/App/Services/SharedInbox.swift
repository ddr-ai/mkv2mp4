import Foundation

/// Files shared from other apps arrive in the app-group container via the
/// share extension. The main app drains this inbox whenever it appears.
enum SharedInbox {
    static let appGroupIdentifier = "group.io.github.ddr_ai.mkv2mp4"

    private static let videoExtensions: Set<String> = [
        "mkv", "mov", "mp4", "m4v", "avi", "ts", "m2ts", "webm", "mpg", "mpeg"
    ]

    static func inboxURL() -> URL? {
        guard
            let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroupIdentifier
            )
        else {
            return nil
        }
        let inbox = container.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    static func pendingFiles() -> [URL] {
        guard let inbox = inboxURL() else { return [] }
        guard
            let contents = try? FileManager.default.contentsOfDirectory(
                at: inbox,
                includingPropertiesForKeys: nil
            )
        else {
            return []
        }
        return contents.filter { url in
            videoExtensions.contains(url.pathExtension.lowercased())
        }
    }
}
