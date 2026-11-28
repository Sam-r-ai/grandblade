import Foundation

/// Camera zoom helpers.
public enum ZoomMath {
    public static func clamp(_ factor: Double, min lo: Double, max hi: Double) -> Double {
        Swift.min(hi, Swift.max(lo, factor))
    }

    public static func pinched(base: Double, scale: Double, min lo: Double, max hi: Double) -> Double {
        clamp(base * scale, min: lo, max: hi)
    }

    /// 1 -> "1x", 1.5 -> "1.5x", 2.04 -> "2x"
    public static func label(_ factor: Double) -> String {
        let tenths = Int((Swift.max(0, factor) * 10).rounded())
        if tenths % 10 == 0 { return "\(tenths / 10)x" }
        return "\(tenths / 10).\(tenths % 10)x"
    }

    public static let presets: [Double] = [1, 2]

    /// The first preset above `current` (with a small tolerance), wrapping to the first.
    public static func nextPreset(after current: Double) -> Double {
        presets.first { $0 > current + 0.01 } ?? presets[0]
    }
}

/// Exposure bias helpers.
public enum ExposureMath {
    public static let uiRange: ClosedRange<Double> = -2...2

    public static func clampBias(_ bias: Double, min lo: Double, max hi: Double) -> Double {
        Swift.min(hi, Swift.max(lo, bias))
    }
}

/// Microphone level helpers.
public enum AudioMeter {
    /// dBFS to 0...1 with a -60 dB floor.
    public static func level(fromDecibels db: Double) -> Double {
        Swift.min(1, Swift.max(0, (db + 60) / 60))
    }

    /// Instant attack, slow release.
    public static func smoothed(previous: Double, next: Double, releasePerTick: Double = 0.08) -> Double {
        next >= previous ? next : Swift.max(next, previous - releasePerTick)
    }
}

/// Preview mirroring rules; the recorded file is never mirrored.
public enum MirrorPolicy {
    /// Only the front camera preview mirrors, and only when the user wants it.
    public static func previewMirrored(camera: CameraPosition, userWantsMirror: Bool) -> Bool {
        camera == .front && userWantsMirror
    }

    public static let recordedFileMirrored = false
}
