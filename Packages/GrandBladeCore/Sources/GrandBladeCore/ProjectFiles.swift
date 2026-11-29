import Foundation

/// Names and paths of the files inside a project folder.
public enum ProjectFiles {
    public static let projectsFolderName = "projects"
    public static let exportFileName = "export.mp4"
    /// The export is written here and moved to `exportFileName` only after it succeeded (D24).
    public static let exportTempFileName = "export.tmp.mp4"
    public static let thumbnailFileName = "thumb.jpg"
    public static let transcriptFileName = "transcript.json"
    public static let segmentExtension = "mov"

    /// "projects/<UUID().uuidString>"
    public static func folderPath(projectId: UUID) -> String {
        "\(projectsFolderName)/\(projectId.uuidString)"
    }

    /// "seg_<index>.mov"; indices start at 1.
    public static func segmentFileName(index: Int) -> String {
        "seg_\(index).\(segmentExtension)"
    }

    /// "seg_12.mov" or "seg_12.mp4" -> 12; anything else -> nil. Index must be >= 1.
    public static func segmentIndex(fromFileName name: String) -> Int? {
        let prefix = "seg_"
        guard name.hasPrefix(prefix) else { return nil }
        let rest = name.dropFirst(prefix.count)
        let digits: Substring
        if rest.hasSuffix(".mov") {
            digits = rest.dropLast(4)
        } else if rest.hasSuffix(".mp4") {
            digits = rest.dropLast(4)
        } else {
            return nil
        }
        guard !digits.isEmpty, digits.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
              let value = Int(digits), value >= 1 else { return nil }
        return value
    }

    /// Highest index among valid segment names + 1, or 1 if none.
    public static func nextSegmentIndex(existingFileNames: [String]) -> Int {
        let highest = existingFileNames.compactMap { segmentIndex(fromFileName: $0) }.max() ?? 0
        return highest + 1
    }
}
