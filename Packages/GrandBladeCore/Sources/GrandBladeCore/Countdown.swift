import Foundation

/// Self-timer choices before a recording starts.
public enum CountdownOption: Int, Codable, Sendable, CaseIterable {
    case off = 0, three = 3, ten = 10

    /// off -> three -> ten -> off
    public var next: CountdownOption {
        switch self {
        case .off: return .three
        case .three: return .ten
        case .ten: return .off
        }
    }

    /// "Off", "3s", "10s"
    public var label: String {
        switch self {
        case .off: return "Off"
        case .three: return "3s"
        case .ten: return "10s"
        }
    }
}
