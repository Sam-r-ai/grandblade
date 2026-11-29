import Foundation

/// Where the playhead is in the stitched preview.
public struct PreviewPosition: Equatable, Sendable {
    /// 0-based clip under the playhead.
    public var index: Int
    /// 0...1 through that clip.
    public var fraction: Double
    public init(index: Int, fraction: Double) {
        self.index = index
        self.fraction = fraction
    }
}

/// Arithmetic on the stitched preview, from the trimmed length of each clip in play order
/// (`ExportPlan.spans(for:)` durations).
public enum PreviewTimeline {
    /// Cumulative start of every clip: [a, b, c] -> [0, a, a + b].
    public static func startOffsetsMs(durationsMs: [Int]) -> [Int] {
        var offsets: [Int] = []
        var total = 0
        for duration in durationsMs {
            offsets.append(total)
            total += max(0, duration)
        }
        return offsets
    }

    /// Where clip `index` starts in the stitched timeline (clamped to the clip count).
    public static func startMs(ofClip index: Int, durationsMs: [Int]) -> Int {
        let offsets = startOffsetsMs(durationsMs: durationsMs)
        guard !offsets.isEmpty else { return 0 }
        return offsets[min(max(0, index), offsets.count - 1)]
    }

    /// The clip under `ms` and how far through it; the very end belongs to the last clip.
    /// Nil when there is nothing to play.
    public static func position(atMs ms: Int, durationsMs: [Int]) -> PreviewPosition? {
        guard !durationsMs.isEmpty else { return nil }
        let offsets = startOffsetsMs(durationsMs: durationsMs)
        let total = durationsMs.reduce(0) { $0 + max(0, $1) }
        guard total > 0 else { return nil }
        let at = min(max(0, ms), total)
        var index = durationsMs.count - 1
        for i in 0..<durationsMs.count where at < offsets[i] + max(0, durationsMs[i]) {
            index = i
            break
        }
        let length = max(1, durationsMs[index])
        let fraction = min(1, max(0, Double(at - offsets[index]) / Double(length)))
        return PreviewPosition(index: index, fraction: fraction)
    }
}
