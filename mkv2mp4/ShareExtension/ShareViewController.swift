import UIKit
import UniformTypeIdentifiers

/// Receives video files from the share sheet and drops them into the app-group
/// inbox. The main app picks them up the next time it appears.
final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        statusLabel.text = "Saving to mkv2mp4…"
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])
        receiveFiles()
    }

    private func receiveFiles() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            finish()
            return
        }
        let providers = items.flatMap { $0.attachments ?? [] }
        let group = DispatchGroup()

        for provider in providers {
            let type: String
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                type = UTType.fileURL.identifier
            } else if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                type = UTType.movie.identifier
            } else {
                continue
            }
            group.enter()
            provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, _ in
                defer { group.leave() }
                guard let url = item as? URL else { return }
                self?.copyToInbox(url)
            }
        }

        group.notify(queue: .main) { [weak self] in
            self?.statusLabel.text = "Done. Open mkv2mp4 to convert."
            self?.finish()
        }
    }

    private func copyToInbox(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard
            let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: "group.io.github.ddr_ai.mkv2mp4"
            )
        else {
            return
        }
        let inbox = container.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let destination = inbox.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.copyItem(at: url, to: destination)
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
}
