import Foundation

/// How much room is left for recording.
public enum StorageStatus: Equatable, Sendable { case ok, low, blocked }

/// Free-space thresholds for recording.
public enum StoragePolicy {
    public static let warnBelowBytes: Int64 = 2_000_000_000
    public static let blockBelowBytes: Int64 = 500_000_000

    /// < block -> .blocked, < warn -> .low, else .ok
    public static func status(freeBytes: Int64) -> StorageStatus {
        if freeBytes < blockBelowBytes { return .blocked }
        if freeBytes < warnBelowBytes { return .low }
        return .ok
    }
}
