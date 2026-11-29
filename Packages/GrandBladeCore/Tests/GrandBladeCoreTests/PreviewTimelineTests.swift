import XCTest
@testable import GrandBladeCore

final class PreviewTimelineTests: XCTestCase {
    private let durations = [1200, 800, 2000]

    func testStartOffsetsAreCumulative() {
        XCTAssertEqual(PreviewTimeline.startOffsetsMs(durationsMs: durations), [0, 1200, 2000])
        XCTAssertEqual(PreviewTimeline.startOffsetsMs(durationsMs: []), [])
    }

    func testStartOfClip() {
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: 0, durationsMs: durations), 0)
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: 2, durationsMs: durations), 2000)
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: 9, durationsMs: durations), 2000)
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: -1, durationsMs: durations), 0)
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: 1, durationsMs: []), 0)
    }

    func testStartUsesTrimmedSpans() {
        let a = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 3000, trimStartMs: 500, trimEndMs: 2000, camera: .front)
        let b = SegmentInfo(order: 1, fileName: "seg_2.mov", durationMs: 1000, camera: .front)
        let lengths = ExportPlan.spans(for: [a, b]).map { $0.durationMs }
        XCTAssertEqual(PreviewTimeline.startMs(ofClip: 1, durationsMs: lengths), 1500)
    }

    func testPositionInsideClips() {
        XCTAssertEqual(PreviewTimeline.position(atMs: 0, durationsMs: durations), PreviewPosition(index: 0, fraction: 0))
        XCTAssertEqual(PreviewTimeline.position(atMs: 600, durationsMs: durations), PreviewPosition(index: 0, fraction: 0.5))
        XCTAssertEqual(PreviewTimeline.position(atMs: 1200, durationsMs: durations), PreviewPosition(index: 1, fraction: 0))
        XCTAssertEqual(PreviewTimeline.position(atMs: 3000, durationsMs: durations), PreviewPosition(index: 2, fraction: 0.5))
    }

    func testPositionAtAndPastTheEnd() {
        XCTAssertEqual(PreviewTimeline.position(atMs: 4000, durationsMs: durations), PreviewPosition(index: 2, fraction: 1))
        XCTAssertEqual(PreviewTimeline.position(atMs: 99_000, durationsMs: durations), PreviewPosition(index: 2, fraction: 1))
        XCTAssertEqual(PreviewTimeline.position(atMs: -5, durationsMs: durations), PreviewPosition(index: 0, fraction: 0))
    }

    func testNothingToPlay() {
        XCTAssertNil(PreviewTimeline.position(atMs: 0, durationsMs: []))
        XCTAssertNil(PreviewTimeline.position(atMs: 0, durationsMs: [0, 0]))
    }
}
