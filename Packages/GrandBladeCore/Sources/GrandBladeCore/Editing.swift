import Foundation

/// Trim bounds shared by the machine and the trim UI.
public enum TrimMath {
    /// start in 0...(duration - minimumMs), end in (start + minimumMs)...duration.
    /// If durationMs < minimumMs, returns (0, max(0, durationMs)).
    public static func clamp(startMs: Int, endMs: Int, durationMs: Int,
                             minimumMs: Int = RecorderMachine.minimumSegmentMs) -> (startMs: Int, endMs: Int) {
        if durationMs < minimumMs { return (0, max(0, durationMs)) }
        let start = min(max(0, startMs), durationMs - minimumMs)
        let end = min(max(endMs, start + minimumMs), durationMs)
        return (start, end)
    }
}

/// One trimmed piece of a raw clip, in export order.
public struct ClipSpan: Equatable, Sendable {
    public var fileName: String
    public var startMs: Int
    public var endMs: Int
    public init(fileName: String, startMs: Int, endMs: Int) {
        self.fileName = fileName
        self.startMs = startMs
        self.endMs = endMs
    }
    public var durationMs: Int { max(0, endMs - startMs) }
}

public enum ExportPlan {
    /// Segments sorted by order, each as its trimmed span; spans with durationMs <= 0 are skipped.
    public static func spans(for segments: [SegmentInfo]) -> [ClipSpan] {
        segments.enumerated()
            .sorted { a, b in
                a.element.order != b.element.order ? a.element.order < b.element.order : a.offset < b.offset
            }
            .map { ClipSpan(fileName: $0.element.fileName, startMs: $0.element.trimStartMs, endMs: $0.element.trimEndMs) }
            .filter { $0.durationMs > 0 }
    }

    public static func totalMs(for segments: [SegmentInfo]) -> Int {
        spans(for: segments).reduce(0) { $0 + $1.durationMs }
    }
}

public enum CleanupPolicy {
    /// Raw clips may be removed only from a finished project whose export file exists.
    public static func canRemoveRawClips(status: ProjectStatus, exportExists: Bool) -> Bool {
        status == .finished && exportExists
    }
}
