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

/// Free-space rule for exporting (D18): the export is re-encoded next to the raw clips, so it
/// needs room for the output plus slack.
public enum ExportSpacePolicy {
    public static let minimumFreeBytes: Int64 = 500_000_000
    /// Estimated output size per second of video (1.5 MB), doubled for slack.
    public static let bytesPerSecond: Int64 = 1_500_000

    public static func requiredBytes(totalMs: Int) -> Int64 {
        let ms = Int64(max(0, totalMs))
        let estimate = ms * bytesPerSecond * 2 / 1000
        return max(minimumFreeBytes, estimate)
    }

    /// False when free space is below `requiredBytes`.
    public static func hasRoom(freeBytes: Int64, totalMs: Int) -> Bool {
        return freeBytes >= requiredBytes(totalMs: totalMs)
    }
}

/// Project title rules shared by the store and the rename card.
public enum ProjectTitle {
    public static let maxLength = 100

    /// Trimmed and capped at `maxLength` characters; nil when nothing is left.
    public static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let capped = String(trimmed.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        return capped.isEmpty ? nil : capped
    }
}
