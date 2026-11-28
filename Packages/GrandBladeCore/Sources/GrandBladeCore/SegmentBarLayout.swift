import Foundation

/// One block of the segmented progress bar, as fractions of its width.
public struct BarPiece: Equatable, Sendable {
    public var start: Double
    public var width: Double
    public var isLive: Bool

    public init(start: Double, width: Double, isLive: Bool) {
        self.start = start
        self.width = width
        self.isLive = isLive
    }
}

/// Layout of the progress bar for a recording with no length cap.
public enum SegmentBarLayout {
    /// Smallest of 60/180/300/600 s that fits, else the next multiple of 600 s.
    public static func scaleMs(totalMs: Int) -> Int {
        for step in [60_000, 180_000, 300_000, 600_000] where totalMs <= step { return step }
        let block = 600_000
        return ((totalMs + block - 1) / block) * block
    }

    /// One piece per segment plus a live piece when `liveMs` is non-nil.
    public static func pieces(segmentDurationsMs: [Int], liveMs: Int?) -> [BarPiece] {
        let durations = segmentDurationsMs.map { max(0, $0) }
        let live = liveMs.map { max(0, $0) }
        let total = durations.reduce(0, +) + (live ?? 0)
        let scale = Double(scaleMs(totalMs: total))
        var result: [BarPiece] = []
        var cursor = 0
        for d in durations {
            result.append(BarPiece(start: Double(cursor) / scale, width: Double(d) / scale, isLive: false))
            cursor += d
        }
        if let live {
            result.append(BarPiece(start: Double(cursor) / scale, width: Double(live) / scale, isLive: true))
        }
        return result
    }
}
