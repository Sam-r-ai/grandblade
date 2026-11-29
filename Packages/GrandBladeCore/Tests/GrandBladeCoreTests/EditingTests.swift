import XCTest
@testable import GrandBladeCore

final class EditingTests: XCTestCase {
    let plenty: Int64 = 50_000_000_000

    private func reviewMachine(_ durations: [Int]) -> RecorderMachine {
        var m = RecorderMachine()
        var t: Int64 = 1000
        for d in durations {
            let fx = m.tapRecord(nowMs: t, freeBytes: plenty)
            guard case .startCapture(let name)? = fx.last else { XCTFail("no start"); return m }
            _ = m.tapStop()
            _ = m.captureFinished(fileName: name, durationMs: d)
            t += 10_000
        }
        _ = m.finish()
        return m
    }

    // MARK: TrimMath

    func testClampKeepsValidRange() {
        let r = TrimMath.clamp(startMs: 500, endMs: 3000, durationMs: 5000)
        XCTAssertEqual(r.startMs, 500); XCTAssertEqual(r.endMs, 3000)
    }

    func testClampNegativeAndBeyondDuration() {
        let r = TrimMath.clamp(startMs: -100, endMs: 9000, durationMs: 5000)
        XCTAssertEqual(r.startMs, 0); XCTAssertEqual(r.endMs, 5000)
    }

    func testClampStartPastEndKeepsMinimum() {
        let r = TrimMath.clamp(startMs: 4000, endMs: 1000, durationMs: 5000)
        XCTAssertEqual(r.startMs, 4000); XCTAssertEqual(r.endMs, 4300)
    }

    func testClampStartNearEndPushedBack() {
        let r = TrimMath.clamp(startMs: 5000, endMs: 5000, durationMs: 5000)
        XCTAssertEqual(r.startMs, 4700); XCTAssertEqual(r.endMs, 5000)
    }

    func testClampShortDuration() {
        let r = TrimMath.clamp(startMs: 100, endMs: 200, durationMs: 250)
        XCTAssertEqual(r.startMs, 0); XCTAssertEqual(r.endMs, 250)
        let z = TrimMath.clamp(startMs: 5, endMs: 9, durationMs: -5)
        XCTAssertEqual(z.startMs, 0); XCTAssertEqual(z.endMs, 0)
    }

    func testClampExactMinimumDuration() {
        let r = TrimMath.clamp(startMs: 50, endMs: 100, durationMs: 300)
        XCTAssertEqual(r.startMs, 0); XCTAssertEqual(r.endMs, 300)
    }

    // MARK: moveSegment

    func testMoveOutOfRangeOrEqualIsNoOp() {
        var m = reviewMachine([1000, 2000, 3000])
        let before = m
        XCTAssertEqual(m.moveSegment(fromIndex: -1, toIndex: 1), [])
        XCTAssertEqual(m.moveSegment(fromIndex: 0, toIndex: 3), [])
        XCTAssertEqual(m.moveSegment(fromIndex: 3, toIndex: 0), [])
        XCTAssertEqual(m.moveSegment(fromIndex: 1, toIndex: 1), [])
        XCTAssertEqual(m, before)
    }

    func testMoveEmitsOnlyChangedOrdersInNewOrder() {
        var m = reviewMachine([1000, 2000, 3000])
        let names = m.segments.map(\.fileName)
        let fx = m.moveSegment(fromIndex: 2, toIndex: 0)
        XCTAssertEqual(m.segments.map(\.fileName), [names[2], names[0], names[1]])
        XCTAssertEqual(m.segments.map(\.order), [0, 1, 2])
        XCTAssertEqual(fx, m.segments.map { RecorderEffect.updateSegment($0) })
    }

    func testMoveAdjacentSwapEmitsTwo() {
        var m = reviewMachine([1000, 2000, 3000])
        let fx = m.moveSegment(fromIndex: 0, toIndex: 1)
        XCTAssertEqual(fx, [.updateSegment(m.segments[0]), .updateSegment(m.segments[1])])
    }

    func testMoveLastTwoLeavesFirstUnchanged() {
        var m = reviewMachine([1000, 2000, 3000])
        let fx = m.moveSegment(fromIndex: 1, toIndex: 2)
        XCTAssertEqual(fx, [.updateSegment(m.segments[1]), .updateSegment(m.segments[2])])
    }

    // MARK: trimSegment

    func testTrimUnknownIdIsNoOp() {
        var m = reviewMachine([2000])
        let before = m
        XCTAssertEqual(m.trimSegment(id: UUID(), startMs: 100, endMs: 1000), [])
        XCTAssertEqual(m, before)
    }

    func testTrimAppliesAndEmitsUpdate() {
        var m = reviewMachine([2000])
        let id = m.segments[0].id
        let fx = m.trimSegment(id: id, startMs: 200, endMs: 1500)
        XCTAssertEqual(m.segments[0].trimStartMs, 200)
        XCTAssertEqual(m.segments[0].trimEndMs, 1500)
        XCTAssertEqual(fx, [.updateSegment(m.segments[0])])
    }

    func testTrimClampsToMinimum() {
        var m = reviewMachine([2000])
        let id = m.segments[0].id
        _ = m.trimSegment(id: id, startMs: 1000, endMs: 1100)
        XCTAssertEqual(m.segments[0].trimStartMs, 1000)
        XCTAssertEqual(m.segments[0].trimEndMs, 1300)
    }

    func testTrimUnchangedIsEmpty() {
        var m = reviewMachine([2000])
        let id = m.segments[0].id
        XCTAssertEqual(m.trimSegment(id: id, startMs: 0, endMs: 2000), [])
        XCTAssertEqual(m.trimSegment(id: id, startMs: -50, endMs: 99_999), [])
        _ = m.trimSegment(id: id, startMs: 300, endMs: 900)
        XCTAssertEqual(m.trimSegment(id: id, startMs: 300, endMs: 900), [])
    }

    func testTrimShortClipStaysWhole() {
        var m = RecorderMachine()
        let s = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 250, camera: .front)
        m.restore(segments: [s], camera: .front)
        _ = m.finish()
        XCTAssertEqual(m.trimSegment(id: s.id, startMs: 100, endMs: 200), [])
        XCTAssertEqual(m.segments[0].trimStartMs, 0)
        XCTAssertEqual(m.segments[0].trimEndMs, 250)
    }

    // MARK: deleteSegment

    func testDeleteUnknownIdIsNoOp() {
        var m = reviewMachine([1000, 2000])
        let before = m
        XCTAssertEqual(m.deleteSegment(id: UUID()), [])
        XCTAssertEqual(m, before)
    }

    func testDeleteMiddleRenumbersFollowing() {
        var m = reviewMachine([1000, 2000, 3000])
        let removed = m.segments[1]
        let fx = m.deleteSegment(id: removed.id)
        XCTAssertEqual(m.segments.count, 2)
        XCTAssertEqual(m.segments.map(\.order), [0, 1])
        XCTAssertEqual(m.phase, .review)
        XCTAssertEqual(fx, [.removeSegment(id: removed.id), .deleteFile(fileName: removed.fileName),
                            .updateSegment(m.segments[1])])
    }

    func testDeleteLastInOrderEmitsNoRenumber() {
        var m = reviewMachine([1000, 2000])
        let removed = m.segments[1]
        let fx = m.deleteSegment(id: removed.id)
        XCTAssertEqual(fx, [.removeSegment(id: removed.id), .deleteFile(fileName: removed.fileName)])
        XCTAssertEqual(m.phase, .review)
    }

    func testDeleteOnlySegmentGoesIdle() {
        var m = reviewMachine([1000])
        let removed = m.segments[0]
        let fx = m.deleteSegment(id: removed.id)
        XCTAssertEqual(fx, [.removeSegment(id: removed.id), .deleteFile(fileName: removed.fileName)])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.hasSegments)
    }

    // MARK: outside review

    func testEditsOutsideReviewAreIgnored() {
        var m = reviewMachine([1000, 2000, 3000])
        _ = m.returnToCamera()
        XCTAssertEqual(m.phase, .paused)
        let before = m
        let id = m.segments[0].id
        XCTAssertEqual(m.moveSegment(fromIndex: 0, toIndex: 1), [])
        XCTAssertEqual(m.trimSegment(id: id, startMs: 100, endMs: 500), [])
        XCTAssertEqual(m.deleteSegment(id: id), [])
        XCTAssertEqual(m, before)
        var idle = RecorderMachine()
        XCTAssertEqual(idle.deleteSegment(id: UUID()), [])
    }

    func testEditsIgnoredWhileExporting() {
        var m = reviewMachine([1000, 2000])
        _ = m.startExport()
        let before = m
        XCTAssertEqual(m.moveSegment(fromIndex: 0, toIndex: 1), [])
        XCTAssertEqual(m.deleteSegment(id: m.segments[0].id), [])
        XCTAssertEqual(m, before)
    }

    // MARK: ExportPlan

    func testExportPlanOrdersByOrderAndAppliesTrims() {
        let a = SegmentInfo(order: 1, fileName: "seg_1.mov", durationMs: 2000, trimStartMs: 100, trimEndMs: 1500, camera: .front)
        let b = SegmentInfo(order: 0, fileName: "seg_2.mov", durationMs: 3000, camera: .front)
        XCTAssertEqual(ExportPlan.spans(for: [a, b]),
                       [ClipSpan(fileName: "seg_2.mov", startMs: 0, endMs: 3000),
                        ClipSpan(fileName: "seg_1.mov", startMs: 100, endMs: 1500)])
        XCTAssertEqual(ExportPlan.totalMs(for: [a, b]), 4400)
    }

    func testExportPlanSkipsEmptySpans() {
        let a = SegmentInfo(order: 0, fileName: "seg_1.mov", durationMs: 2000, trimStartMs: 1000, trimEndMs: 1000, camera: .front)
        let b = SegmentInfo(order: 1, fileName: "seg_2.mov", durationMs: 2000, trimStartMs: 1500, trimEndMs: 1000, camera: .front)
        let c = SegmentInfo(order: 2, fileName: "seg_3.mov", durationMs: 500, camera: .front)
        XCTAssertEqual(ExportPlan.spans(for: [a, b, c]).map(\.fileName), ["seg_3.mov"])
        XCTAssertEqual(ExportPlan.totalMs(for: []), 0)
        XCTAssertEqual(ClipSpan(fileName: "x", startMs: 5, endMs: 1).durationMs, 0)
    }

    // MARK: CleanupPolicy

    func testCleanupPolicy() {
        XCTAssertTrue(CleanupPolicy.canRemoveRawClips(status: .finished, exportExists: true))
        XCTAssertFalse(CleanupPolicy.canRemoveRawClips(status: .finished, exportExists: false))
        XCTAssertFalse(CleanupPolicy.canRemoveRawClips(status: .draft, exportExists: true))
        XCTAssertFalse(CleanupPolicy.canRemoveRawClips(status: .draft, exportExists: false))
    }
}
