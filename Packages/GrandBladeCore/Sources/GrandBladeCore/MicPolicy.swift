import Foundation

/// What kind of audio input a port is, as far as the choice policy cares.
public enum MicKind: String, Codable, Sendable, CaseIterable {
    case usb, wired, bluetooth, builtIn, other
}

/// One selectable audio input (an `AVAudioSessionPortDescription`, without the framework).
public struct MicInput: Equatable, Sendable, Identifiable {
    public var uid: String
    public var name: String
    public var kind: MicKind
    public var id: String { uid }

    public init(uid: String, name: String, kind: MicKind) {
        self.uid = uid
        self.name = name
        self.kind = kind
    }
}

/// D28: which microphone a recording uses. Pure policy; the app maps ports in and applies the pick.
public enum MicPolicy {
    /// The saved choice if it is plugged in; otherwise usb, then wired, then built-in.
    /// Bluetooth (and anything unknown) is never picked automatically: AirPods in the ear must not
    /// silently take over the recording mic. Returns nil when nothing qualifies.
    public static func pick(inputs: [MicInput], savedUID: String?) -> MicInput? {
        if let saved = savedUID, let chosen = inputs.first(where: { $0.uid == saved }) {
            return chosen
        }
        for kind in [MicKind.usb, .wired, .builtIn] {
            if let found = inputs.first(where: { $0.kind == kind }) { return found }
        }
        return nil
    }

    /// Maps an `AVAudioSession.Port` raw value to a kind.
    /// `USBAudio` -> usb, `MicrophoneWired` (headsetMic) -> wired, `BluetoothHFP` / `BluetoothLE`
    /// -> bluetooth, `MicrophoneBuiltIn` -> builtIn, anything else -> other.
    public static func kind(forPortType portType: String) -> MicKind {
        switch portType {
        case "USBAudio": return .usb
        case "MicrophoneWired": return .wired
        case "BluetoothHFP", "BluetoothLE": return .bluetooth
        case "MicrophoneBuiltIn": return .builtIn
        default: return .other
        }
    }

    /// The pill text: a trailing " Microphone" is dropped ("iPhone Microphone" -> "iPhone"), then
    /// anything longer than `maxLength` is cut and ends in an ellipsis.
    public static func shortName(_ name: String, maxLength: Int = 12) -> String {
        var text = name.trimmingCharacters(in: .whitespaces)
        let suffix = " Microphone"
        if text.count > suffix.count, text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
        }
        if text.isEmpty { return "Mic" }
        if maxLength > 1, text.count > maxLength {
            return String(text.prefix(maxLength - 1)) + "\u{2026}"
        }
        return text
    }
}
