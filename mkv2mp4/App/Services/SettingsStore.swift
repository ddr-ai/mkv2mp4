import Foundation
import Combine

final class SettingsStore: ObservableObject {
    @Published var settings: ConversionSettings {
        didSet { save() }
    }

    private let defaults = UserDefaults.standard
    private let key = "mkv2mp4.settings"

    init() {
        if
            let data = defaults.data(forKey: key),
            let decoded = try? JSONDecoder().decode(ConversionSettings.self, from: data)
        {
            self.settings = decoded
        } else {
            self.settings = ConversionSettings()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
