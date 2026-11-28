import UIKit
import GrandBladeCore

/// Something with a screen brightness. The live one wraps UIScreen; tests use a fake.
@MainActor
protocol ScreenBrightnessControlling: AnyObject {
    var brightness: CGFloat { get set }
}

@MainActor
final class LiveScreenBrightness: ScreenBrightnessControlling {
    init() {}

    private var screen: UIScreen {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive }
        if let scene = active ?? scenes.first {
            return scene.screen
        }
        return UIScreen.main
    }

    var brightness: CGFloat {
        get { screen.brightness }
        set { screen.brightness = newValue }
    }
}

/// Pushes the screen to full brightness for the ring light and puts it back afterwards.
/// The original value is remembered once, so boosting twice never loses it.
@MainActor
final class BrightnessController {
    private let screen: any ScreenBrightnessControlling
    private var original: CGFloat?

    init(screen: any ScreenBrightnessControlling) {
        self.screen = screen
    }

    var isBoosted: Bool { original != nil }

    func boost() {
        if original == nil {
            original = screen.brightness
        }
        screen.brightness = CGFloat(LightGeometry.screenBrightnessWhileOn)
    }

    func restore() {
        guard let value = original else { return }
        screen.brightness = value
        original = nil
    }
}
