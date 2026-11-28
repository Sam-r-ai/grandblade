import Foundation

/// The result of comparing saved rows with the files actually on disk.
public struct DraftReconciliation: Equatable, Sendable {
    public var keep: [SegmentInfo]
    public var missingFileRowIds: [UUID]
    public var orphanFileNames: [String]

    public init(keep: [SegmentInfo], missingFileRowIds: [UUID], orphanFileNames: [String]) {
        self.keep = keep
        self.missingFileRowIds = missingFileRowIds
        self.orphanFileNames = orphanFileNames
    }
}

/// Repairs a draft after a crash or kill mid-recording.
public enum DraftReconciler {
    /// Only names that `ProjectFiles.segmentIndex` accepts count as segment files.
    public static func reconcile(rows: [SegmentInfo], segmentFilesOnDisk: [String]) -> DraftReconciliation {
        let onDisk = Set(segmentFilesOnDisk.filter { ProjectFiles.segmentIndex(fromFileName: $0) != nil })
        let sorted = rows.enumerated()
            .sorted { a, b in
                a.element.order != b.element.order ? a.element.order < b.element.order : a.offset < b.offset
            }
            .map { $0.element }
        var keep: [SegmentInfo] = []
        var missing: [UUID] = []
        for row in sorted {
            if onDisk.contains(row.fileName) {
                var kept = row
                kept.order = keep.count
                keep.append(kept)
            } else {
                missing.append(row.id)
            }
        }
        let referenced = Set(sorted.map(\.fileName))
        let orphans = onDisk.subtracting(referenced).sorted { a, b in
            let ia = ProjectFiles.segmentIndex(fromFileName: a) ?? 0
            let ib = ProjectFiles.segmentIndex(fromFileName: b) ?? 0
            return ia != ib ? ia < ib : a < b
        }
        return DraftReconciliation(keep: keep, missingFileRowIds: missing, orphanFileNames: orphans)
    }
}
