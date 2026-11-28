import Foundation

enum StorageInfo {
    /// Bytes the app may still write. If the system will not say, report plenty so recording is never blocked by a guess.
    static func freeBytes() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = values.volumeAvailableCapacityForImportantUsage {
            return free
        }
        return 10_000_000_000
    }
}
