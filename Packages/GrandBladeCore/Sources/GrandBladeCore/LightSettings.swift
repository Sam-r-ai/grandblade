import Foundation

/// An sRGB color with channels in 0...1.
public struct RGBColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Parses "#FFB46B" or "FFB46B"; anything else is nil.
    public init?(hex: String) {
        var text = Substring(hex)
        if text.hasPrefix("#") { text = text.dropFirst() }
        guard text.utf8.count == 6 else { return nil }
        var values: [Int] = []
        for byte in text.utf8 {
            switch byte {
            case 0x30...0x39: values.append(Int(byte) - 0x30)
            case 0x41...0x46: values.append(Int(byte) - 0x41 + 10)
            case 0x61...0x66: values.append(Int(byte) - 0x61 + 10)
            default: return nil
            }
        }
        self.red = Double(values[0] * 16 + values[1]) / 255
        self.green = Double(values[2] * 16 + values[3]) / 255
        self.blue = Double(values[4] * 16 + values[5]) / 255
    }

    /// "#FFB46B", uppercase, channels rounded.
    public var hex: String {
        let digits = Array("0123456789ABCDEF")
        func byte(_ value: Double) -> String {
            let clamped = min(1, max(0, value))
            let n = Int((clamped * 255).rounded())
            return String([digits[n / 16], digits[n % 16]])
        }
        return "#" + byte(red) + byte(green) + byte(blue)
    }

    /// Multiplies channels by `factor`, clamping to 0...1.
    public func scaled(by factor: Double) -> RGBColor {
        func c(_ v: Double) -> Double { min(1, max(0, v * factor)) }
        return RGBColor(red: c(red), green: c(green), blue: c(blue))
    }

    /// Linear blend; `t` is clamped to 0...1.
    public static func lerp(_ a: RGBColor, _ b: RGBColor, _ t: Double) -> RGBColor {
        let t = min(1, max(0, t))
        return RGBColor(red: a.red + (b.red - a.red) * t,
                        green: a.green + (b.green - a.green) * t,
                        blue: a.blue + (b.blue - a.blue) * t)
    }
}

/// A named preset ring-light color.
public struct LightSwatch: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var color: RGBColor

    public static let all: [LightSwatch] = [
        LightSwatch(id: "warm", name: "Warm", color: RGBColor(hex: "#FFB46B")!),
        LightSwatch(id: "daylight", name: "Daylight", color: RGBColor(hex: "#FFFFFF")!),
        LightSwatch(id: "cool", name: "Cool", color: RGBColor(hex: "#CFE4FF")!),
        LightSwatch(id: "rose", name: "Rose", color: RGBColor(hex: "#FFB3C7")!),
        LightSwatch(id: "lavender", name: "Lavender", color: RGBColor(hex: "#D9C2FF")!),
        LightSwatch(id: "mint", name: "Mint", color: RGBColor(hex: "#C2FFE0")!)
    ]

    /// The swatch with this id, if any.
    public static func swatch(id: String) -> LightSwatch? {
        all.first { $0.id == id }
    }
}

/// The user's screen ring-light configuration.
public struct LightSettings: Codable, Equatable, Sendable {
    public static let brightnessRange: ClosedRange<Double> = 0.10...1.0
    public static let warmthRange: ClosedRange<Double> = -1.0...1.0
    public static let ringInsetRange: ClosedRange<Double> = 0.04...0.30
    public static let warm = RGBColor(hex: "#FFB46B")!
    public static let neutral = RGBColor(hex: "#FFFFFF")!
    public static let cool = RGBColor(hex: "#CFE4FF")!

    public var isOn: Bool
    public var brightness: Double
    public var warmth: Double
    public var ringInset: Double
    public var swatchId: String?

    public init(isOn: Bool = false, brightness: Double = 1.0, warmth: Double = 0,
                ringInset: Double = 0.12, swatchId: String? = nil) {
        self.isOn = isOn
        self.brightness = brightness
        self.warmth = warmth
        self.ringInset = ringInset
        self.swatchId = swatchId
    }

    public static let `default` = LightSettings()

    /// A copy with every value forced into its allowed range.
    public func clamped() -> LightSettings {
        LightSettings(isOn: isOn,
                      brightness: Self.clamp(brightness, Self.brightnessRange),
                      warmth: Self.clamp(warmth, Self.warmthRange),
                      ringInset: Self.clamp(ringInset, Self.ringInsetRange),
                      swatchId: swatchId)
    }

    /// Swatch color if `swatchId` is valid; else the warmth blend.
    public var baseColor: RGBColor {
        if let id = swatchId, let swatch = LightSwatch.swatch(id: id) { return swatch.color }
        let w = Self.clamp(warmth, Self.warmthRange)
        return w < 0 ? RGBColor.lerp(Self.neutral, Self.warm, -w)
                     : RGBColor.lerp(Self.neutral, Self.cool, w)
    }

    /// `baseColor` scaled by the clamped brightness.
    public var ringColor: RGBColor {
        baseColor.scaled(by: Self.clamp(brightness, Self.brightnessRange))
    }

    static func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        if value.isNaN { return range.lowerBound }
        return min(range.upperBound, max(range.lowerBound, value))
    }
}

/// A plain rectangle (kept free of CoreGraphics).
public struct Rect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Ring-light layout math.
public enum LightGeometry {
    public static let screenBrightnessWhileOn: Double = 1.0

    /// clamp(inset, ringInsetRange) * screenWidth
    public static func ringThickness(screenWidth: Double, inset: Double) -> Double {
        LightSettings.clamp(inset, LightSettings.ringInsetRange) * screenWidth
    }

    /// The preview frame inside the ring, keeping the recording's 9:16 shape (D12).
    public static func previewFrame(screenWidth: Double, screenHeight: Double, inset: Double) -> Rect {
        let t = ringThickness(screenWidth: screenWidth, inset: inset)
        var width = screenWidth - 2 * t
        var height = width * 16 / 9
        let maxHeight = screenHeight - 2 * t
        if height > maxHeight {
            height = maxHeight
            width = height * 9 / 16
        }
        width = max(0, width)
        height = max(0, height)
        return Rect(x: (screenWidth - width) / 2, y: (screenHeight - height) / 2,
                    width: width, height: height)
    }

    /// max(12, min(40, ringThickness))
    public static func cornerRadius(screenWidth: Double, inset: Double) -> Double {
        max(12, min(40, ringThickness(screenWidth: screenWidth, inset: inset)))
    }
}
