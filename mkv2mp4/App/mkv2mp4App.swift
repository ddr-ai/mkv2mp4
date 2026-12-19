import SwiftUI
import SwiftData

@main
struct mkv2mp4App: App {
    @StateObject private var settings: SettingsStore
    @StateObject private var queue: QueueManager

    init() {
        let settings = SettingsStore()
        _settings = StateObject(wrappedValue: settings)
        _queue = StateObject(wrappedValue: QueueManager(
            settings: settings,
            executor: FFmpegLocator.makeExecutor()
        ))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .environmentObject(queue)
                .modelContainer(for: ConversionRecord.self)
        }
    }
}
