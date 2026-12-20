import SwiftUI
import UniformTypeIdentifiers

enum DocumentPickerMode {
    case importFiles
    case export(URL)
}

/// Thin SwiftUI wrapper over UIDocumentPickerViewController for both importing
/// source videos and exporting converted MP4s to the Files app.
struct DocumentPicker: UIViewControllerRepresentable {
    let mode: DocumentPickerMode
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        switch mode {
        case .importFiles:
            let mkv = UTType(filenameExtension: "mkv") ?? .movie
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [mkv, .movie, .audiovisualContent],
                asCopy: true
            )
            picker.allowsMultipleSelection = true
            picker.delegate = context.coordinator
            return picker
        case .export(let url):
            let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            picker.delegate = context.coordinator
            return picker
        }
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}
