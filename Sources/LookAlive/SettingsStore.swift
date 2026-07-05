import Foundation
import Combine
import LookAliveCore

/// Observable wrapper around `Settings`, persisted to UserDefaults on every change.
final class SettingsStore: ObservableObject {
    private static let key = "settings.v1"

    @Published var settings: Settings {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           var decoded = try? JSONDecoder().decode(Settings.self, from: data) {
            decoded.sanitize()
            settings = decoded
        } else {
            settings = .default
        }
    }

    private func save() {
        var s = settings
        s.sanitize()
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
