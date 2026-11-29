import Foundation

/// The built-in light looks. "Mine" is the user's own slot (see `LightPresets.tapMine`).
public enum LightPreset: String, CaseIterable, Codable, Sendable {
    case standard, warm, soft
}

/// What tapping the "Mine" chip did.
public enum MineResult: Equatable, Sendable {
    /// The slot was empty: these settings are now stored.
    case saved(LightSettings)
    /// The slot held a look: these settings were applied.
    case applied(LightSettings)
}

public enum LightPresets {
    /// The look of a preset. Never touches `isOn`: choosing a look does not switch the light.
    public static func look(_ preset: LightPreset) -> LightSettings {
        switch preset {
        case .standard:
            // Exactly what a fresh install gets.
            return LightSettings.default
        case .warm:
            return LightSettings(isOn: false, brightness: 1.0, warmth: -0.6, ringInset: 0.12, swatchId: nil)
        case .soft:
            return LightSettings(isOn: false, brightness: 0.55, warmth: 0, ringInset: 0.09, swatchId: nil)
        }
    }

    /// `current` with the preset's look applied (the on/off state is kept).
    public static func apply(_ preset: LightPreset, to current: LightSettings) -> LightSettings {
        applying(look(preset), to: current)
    }

    /// `current` with every value of `look` but its own on/off state, clamped.
    public static func applying(_ look: LightSettings, to current: LightSettings) -> LightSettings {
        var next = look
        next.isOn = current.isOn
        return next.clamped()
    }

    /// The "Mine" chip: an empty slot saves `current`; a filled slot is applied to it.
    public static func tapMine(saved: LightSettings?, current: LightSettings) -> MineResult {
        if let saved = saved {
            return .applied(applying(saved, to: current))
        }
        return .saved(storable(current))
    }

    /// The small "Save" button: overwrites the slot with `current`.
    public static func overwriteMine(current: LightSettings) -> LightSettings {
        storable(current)
    }

    /// The slot never stores the on/off state, so loading a look cannot flip the light.
    static func storable(_ settings: LightSettings) -> LightSettings {
        var copy = settings.clamped()
        copy.isOn = false
        return copy
    }

    /// True when `settings` shows this look (the on/off state is ignored).
    public static func matches(_ look: LightSettings, _ settings: LightSettings) -> Bool {
        func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.002 }
        return close(look.brightness, settings.brightness)
            && close(look.warmth, settings.warmth)
            && close(look.ringInset, settings.ringInset)
            && look.swatchId == settings.swatchId
    }
}
