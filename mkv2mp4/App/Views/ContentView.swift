import SwiftUI
import SwiftData
import Photos

struct ContentView: View {
    @EnvironmentObject private var queue: QueueManager
    @Environment(\.modelContext) private var modelContext

    @State private var showImporter = false
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var exportURL: URL?
    @State private var photosWarningURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if queue.jobs.isEmpty {
                    ContentUnavailableView(
                        "No conversions yet",
                        systemImage: "film",
                        description: Text(
                            "Import MKV files from the Files app or the share sheet. " +
                            "Video and audio are copied without re-encoding whenever possible."
                        )
                    )
                } else {
                    List {
                        ForEach(queue.jobs) { job in
                            JobRowView(
                                job: job,
                                onExport: { exportURL = $0 },
                                onSaveToPhotos: { photosWarningURL = $0 }
                            )
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                queue.remove(job: queue.jobs[index])
                            }
                        }
                    }
                }
            }
            .navigationTitle("mkv2mp4")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showHistory = true } label: {
                        Label("History", systemImage: "clock")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Label("Settings", systemImage: "gear")
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button { showImporter = true } label: {
                        Label("Import", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showImporter) {
                DocumentPicker(mode: .importFiles, onPick: { urls in
                    queue.enqueue(urls: urls)
                })
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showHistory) {
                HistoryView()
            }
            .sheet(isPresented: Binding(
                get: { exportURL != nil },
                set: { if !$0 { exportURL = nil } }
            )) {
                if let url = exportURL {
                    DocumentPicker(mode: .export(url), onPick: { _ in })
                }
            }
            .alert("Save to Photos?", isPresented: Binding(
                get: { photosWarningURL != nil },
                set: { if !$0 { photosWarningURL = nil } }
            )) {
                Button("Save") {
                    if let url = photosWarningURL {
                        saveToPhotos(url)
                    }
                    photosWarningURL = nil
                }
                Button("Cancel", role: .cancel) {
                    photosWarningURL = nil
                }
            } message: {
                Text("Photos may strip soft subtitle tracks. Use Files export if you need to keep subtitles toggleable.")
            }
            .onAppear {
                queue.modelContext = modelContext
                queue.importInboxFiles()
            }
        }
    }

    private func saveToPhotos(_ url: URL) {
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            } completionHandler: { _, _ in
                // The system shows the save result in Photos.
            }
        }
    }
}
