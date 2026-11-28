import Foundation
import GrandBladeCore

/// Persists LightSettings as JSON in UserDefaults under "light.settings.v1".
struct LightSettingsStore {
    static let key = "light.settings.v1"

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> LightSettings {
        guard let data = defaults.data(forKey: LightSettingsStore.key),
              let settings = try? JSONDecoder().decode(LightSettings.self, from: data) else {
            return LightSettings.default
        }
        return settings.clamped()
    }

    func save(_ settings: LightSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: LightSettingsStore.key)
        defaults.synchronize()
    }

    func reset() {
        defaults.removeObject(forKey: LightSettingsStore.key)
        defaults.synchronize()
    }
}
