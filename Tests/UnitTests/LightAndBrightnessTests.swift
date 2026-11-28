import XCTest
@testable import GrandBlade
import GrandBladeCore

@MainActor
final class LightAndBrightnessTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let suite = "grandblade.tests.\(UUID().uuidString)"
        return UserDefaults(suiteName: suite) ?? UserDefaults.standard
    }

    func testLightSettingsStoreRoundTrip() {
        let store = LightSettingsStore(defaults: freshDefaults())
        XCTAssertEqual(store.load(), LightSettings.default)

        let settings = LightSettings(isOn: true, brightness: 0.5, warmth: 0.25, ringInset: 0.2, swatchId: "rose")
        store.save(settings)
        XCTAssertEqual(store.load(), settings)

        store.reset()
        XCTAssertEqual(store.load(), LightSettings.default)
    }

    func testLightSettingsStoreIgnoresGarbage() {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: LightSettingsStore.key)
        let store = LightSettingsStore(defaults: defaults)
        XCTAssertEqual(store.load(), LightSettings.default)
    }

    func testBrightnessBoostAndRestore() {
        let screen = FakeScreen(brightness: 0.35)
        let controller = BrightnessController(screen: screen)

        controller.boost()
        XCTAssertEqual(screen.brightness, 1.0, accuracy: 0.001)
        XCTAssertTrue(controller.isBoosted)

        controller.restore()
        XCTAssertEqual(screen.brightness, 0.35, accuracy: 0.001)
        XCTAssertFalse(controller.isBoosted)
    }

    func testDoubleBoostKeepsFirstOriginal() {
        let screen = FakeScreen(brightness: 0.6)
        let controller = BrightnessController(screen: screen)

        controller.boost()
        controller.boost()
        controller.restore()
        XCTAssertEqual(screen.brightness, 0.6, accuracy: 0.001)

        // Restoring again does nothing.
        screen.brightness = 0.9
        controller.restore()
        XCTAssertEqual(screen.brightness, 0.9, accuracy: 0.001)
    }
}
