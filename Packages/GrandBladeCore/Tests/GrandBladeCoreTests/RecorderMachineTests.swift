import XCTest
@testable import GrandBladeCore

final class RecorderMachineTests: XCTestCase {
    let plenty: Int64 = 50_000_000_000

    /// Records one segment of `ms` and returns the machine paused.
    private func machineWithSegments(_ durations: [Int], camera: CameraPosition = .front) -> RecorderMachine {
        var m = RecorderMachine(camera: camera)
        var t: Int64 = 1000
        for d in durations {
            let fx = m.tapRecord(nowMs: t, freeBytes: plenty)
            guard case .startCapture(let name)? = fx.last else { XCTFail("no start"); return m }
            _ = m.tapStop()
            _ = m.captureFinished(fileName: name, durationMs: d)
            t += 10_000
        }
        return m
    }

    // MARK: initial state

    func testInitialState() {
        let m = RecorderMachine()
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.camera, .front)
        XCTAssertEqual(m.countdown, .off)
        XCTAssertEqual(m.nextSegmentIndex, 1)
        XCTAssertNil(m.pendingFileName)
        XCTAssertFalse(m.hasSegments)
        XCTAssertFalse(m.isRecording)
        XCTAssertTrue(m.canFlip)
        XCTAssertFalse(m.canUndo)
        XCTAssertFalse(m.canFinish)
        XCTAssertEqual(m.totalRecordedMs, 0)
        XCTAssertEqual(RecorderMachine.minimumSegmentMs, 300)
    }

    // MARK: tapRecord

    func testTapRecordIdleStartsCapture() {
        var m = RecorderMachine()
        let fx = m.tapRecord(nowMs: 5000, freeBytes: plenty)
        XCTAssertEqual(fx, [.startCapture(fileName: "seg_1.mov")])
        XCTAssertEqual(m.phase, .recording(startedAtMs: 5000))
        XCTAssertEqual(m.pendingFileName, "seg_1.mov")
        XCTAssertEqual(m.nextSegmentIndex, 2)
        XCTAssertTrue(m.isRecording)
        XCTAssertFalse(m.canFlip)
    }

    func testTapRecordBlockedStorageRefusesAndChangesNothing() {
        var m = RecorderMachine()
        let before = m
        let fx = m.tapRecord(nowMs: 1, freeBytes: 499_999_999)
        XCTAssertEqual(fx, [.refuseLowStorage(freeBytes: 499_999_999)])
        XCTAssertEqual(m, before)
    }

    func testTapRecordBlockedWithCountdownStillRefuses() {
        var m = RecorderMachine(countdown: .three)
        let before = m
        XCTAssertEqual(m.tapRecord(nowMs: 1, freeBytes: 0), [.refuseLowStorage(freeBytes: 0)])
        XCTAssertEqual(m, before)
    }

    func testTapRecordLowStorageWarnsFirstThenStarts() {
        var m = RecorderMachine()
        let fx = m.tapRecord(nowMs: 10, freeBytes: 1_999_999_999)
        XCTAssertEqual(fx, [.warnLowStorage(freeBytes: 1_999_999_999), .startCapture(fileName: "seg_1.mov")])
        XCTAssertEqual(m.phase, .recording(startedAtMs: 10))
    }

    func testTapRecordLowStorageWithCountdownWarnsOnly() {
        var m = RecorderMachine(countdown: .three)
        let fx = m.tapRecord(nowMs: 10, freeBytes: 1_000_000_000)
        XCTAssertEqual(fx, [.warnLowStorage(freeBytes: 1_000_000_000)])
        XCTAssertEqual(m.phase, .countdown(secondsLeft: 3))
    }

    func testTapRecordStorageBoundaries() {
        var a = RecorderMachine()
        XCTAssertEqual(a.tapRecord(nowMs: 0, freeBytes: 500_000_000).first, .warnLowStorage(freeBytes: 500_000_000))
        var b = RecorderMachine()
        XCTAssertEqual(b.tapRecord(nowMs: 0, freeBytes: 2_000_000_000), [.startCapture(fileName: "seg_1.mov")])
    }

    func testTapRecordFromPausedStartsNextIndex() {
        var m = machineWithSegments([1000])
        XCTAssertEqual(m.phase, .paused)
        let fx = m.tapRecord(nowMs: 99, freeBytes: plenty)
        XCTAssertEqual(fx, [.startCapture(fileName: "seg_2.mov")])
    }

    // MARK: countdown

    func testCountdownThreePath() {
        var m = RecorderMachine(countdown: .three)
        XCTAssertEqual(m.tapRecord(nowMs: 0, freeBytes: plenty), [])
        XCTAssertEqual(m.phase, .countdown(secondsLeft: 3))
        XCTAssertNil(m.pendingFileName)
        XCTAssertEqual(m.nextSegmentIndex, 1)
        XCTAssertEqual(m.countdownTick(nowMs: 1000), [])
        XCTAssertEqual(m.phase, .countdown(secondsLeft: 2))
        XCTAssertEqual(m.countdownTick(nowMs: 2000), [])
        XCTAssertEqual(m.phase, .countdown(secondsLeft: 1))
        XCTAssertEqual(m.countdownTick(nowMs: 3000), [.startCapture(fileName: "seg_1.mov")])
        XCTAssertEqual(m.phase, .recording(startedAtMs: 3000))
        XCTAssertEqual(m.nextSegmentIndex, 2)
    }

    func testCountdownTenPath() {
        var m = RecorderMachine(countdown: .ten)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.phase, .countdown(secondsLeft: 10))
        for expected in (1...9).reversed() {
            XCTAssertEqual(m.countdownTick(nowMs: 0), [])
            XCTAssertEqual(m.phase, .countdown(secondsLeft: expected))
        }
        XCTAssertEqual(m.countdownTick(nowMs: 10_000), [.startCapture(fileName: "seg_1.mov")])
        XCTAssertEqual(m.phase, .recording(startedAtMs: 10_000))
    }

    func testCountdownTickDoesNotRecheckStorage() {
        var m = RecorderMachine(countdown: .three)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.countdownTick(nowMs: 0)
        _ = m.countdownTick(nowMs: 0)
        let fx = m.countdownTick(nowMs: 0)
        XCTAssertEqual(fx, [.startCapture(fileName: "seg_1.mov")])
    }

    func testTapRecordDuringCountdownCancelsToIdle() {
        var m = RecorderMachine(countdown: .three)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.tapRecord(nowMs: 1, freeBytes: plenty), [])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.nextSegmentIndex, 1)
    }

    func testTapRecordDuringCountdownCancelsToPausedWithSegments() {
        var m = machineWithSegments([1000])
        m.countdown = .ten
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.tapRecord(nowMs: 1, freeBytes: plenty), [])
        XCTAssertEqual(m.phase, .paused)
    }

    func testInterruptionDuringCountdownCancels() {
        var m = RecorderMachine(countdown: .three)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.interrupted(), [])
        XCTAssertEqual(m.phase, .idle)
        var p = machineWithSegments([1000])
        p.countdown = .three
        _ = p.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(p.interrupted(), [])
        XCTAssertEqual(p.phase, .paused)
    }

    func testCountdownTickOutsideCountdownIsNoOp() {
        var m = RecorderMachine()
        let before = m
        XCTAssertEqual(m.countdownTick(nowMs: 1), [])
        XCTAssertEqual(m, before)
    }

    // MARK: stop / finish capture

    func testTapRecordWhileRecordingActsAsStop() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.tapRecord(nowMs: 1000, freeBytes: plenty), [.stopCapture])
        XCTAssertEqual(m.phase, .stopping)
        XCTAssertTrue(m.isRecording)
    }

    func testTapStopOutsideRecordingIsNoOp() {
        var m = RecorderMachine()
        XCTAssertEqual(m.tapStop(), [])
        XCTAssertEqual(m.phase, .idle)
    }

    func testCaptureFinishedSavesSegment() {
        var m = RecorderMachine(camera: .back)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.tapStop()
        let fx = m.captureFinished(fileName: "seg_1.mov", durationMs: 2500)
        XCTAssertEqual(m.segments.count, 1)
        let seg = m.segments[0]
        XCTAssertEqual(seg.order, 0)
        XCTAssertEqual(seg.fileName, "seg_1.mov")
        XCTAssertEqual(seg.durationMs, 2500)
        XCTAssertEqual(seg.trimStartMs, 0)
        XCTAssertEqual(seg.trimEndMs, 2500)
        XCTAssertEqual(seg.camera, .back)
        XCTAssertEqual(fx, [.saveSegment(seg)])
        XCTAssertEqual(m.phase, .paused)
        XCTAssertNil(m.pendingFileName)
        XCTAssertTrue(m.canUndo)
        XCTAssertTrue(m.canFinish)
        XCTAssertEqual(m.totalRecordedMs, 2500)
    }

    func testCaptureFinishedWithoutTapIsAccepted() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        let fx = m.captureFinished(fileName: "seg_1.mov", durationMs: 1000)
        XCTAssertEqual(fx.count, 1)
        XCTAssertEqual(m.phase, .paused)
    }

    func testCaptureFinishedTooShortIsDiscarded() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.tapStop()
        let fx = m.captureFinished(fileName: "seg_1.mov", durationMs: 299)
        XCTAssertEqual(fx, [.deleteFile(fileName: "seg_1.mov"),
                            .discardedTooShort(fileName: "seg_1.mov", durationMs: 299)])
        XCTAssertTrue(m.segments.isEmpty)
        XCTAssertEqual(m.phase, .idle)
        XCTAssertNil(m.pendingFileName)
        XCTAssertEqual(m.nextSegmentIndex, 2)
    }

    func testCaptureFinishedTooShortReturnsToPausedWhenSegmentsExist() {
        var m = machineWithSegments([1000])
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.tapStop()
        _ = m.captureFinished(fileName: "seg_2.mov", durationMs: 100)
        XCTAssertEqual(m.phase, .paused)
        XCTAssertEqual(m.segments.count, 1)
    }

    func testCaptureFinishedExactly300IsKept() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.captureFinished(fileName: "seg_1.mov", durationMs: 300)
        XCTAssertEqual(m.segments.count, 1)
    }

    func testStaleCaptureFinishedInPausedIsIgnored() {
        var m = machineWithSegments([1000])
        let before = m
        XCTAssertEqual(m.captureFinished(fileName: "seg_9.mov", durationMs: 5000), [])
        XCTAssertEqual(m, before)
    }

    func testCaptureFailedDeletesAndSettles() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.captureFailed(fileName: "seg_1.mov"), [.deleteFile(fileName: "seg_1.mov")])
        XCTAssertEqual(m.phase, .idle)
        XCTAssertNil(m.pendingFileName)

        var p = machineWithSegments([1000])
        _ = p.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = p.tapStop()
        XCTAssertEqual(p.captureFailed(fileName: "seg_2.mov"), [.deleteFile(fileName: "seg_2.mov")])
        XCTAssertEqual(p.phase, .paused)
    }

    func testCaptureFailedOutsideRecordingIsNoOp() {
        var m = machineWithSegments([1000])
        let before = m
        XCTAssertEqual(m.captureFailed(fileName: "seg_1.mov"), [])
        XCTAssertEqual(m, before)
    }

    // MARK: interruption

    func testInterruptionDuringRecordingStopsCapture() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.interrupted(), [.stopCapture])
        XCTAssertEqual(m.phase, .stopping)
        // the resulting file still arrives and is saved
        let fx = m.captureFinished(fileName: "seg_1.mov", durationMs: 4000)
        XCTAssertEqual(fx.count, 1)
        XCTAssertEqual(m.phase, .paused)
    }

    func testInterruptionElsewhereIsNoOp() {
        for build in [{ RecorderMachine() }, { self.machineWithSegments([1000]) }] {
            var m = build()
            let before = m
            XCTAssertEqual(m.interrupted(), [])
            XCTAssertEqual(m, before)
        }
        var s = RecorderMachine()
        _ = s.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = s.tapStop()
        let before = s
        XCTAssertEqual(s.interrupted(), [])
        XCTAssertEqual(s, before)
    }

    // MARK: storage check (D13)

    func testStorageCheckedBlockedWhileRecordingStops() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        let fx = m.storageChecked(freeBytes: 100_000_000)
        XCTAssertEqual(fx, [.refuseLowStorage(freeBytes: 100_000_000), .stopCapture])
        XCTAssertEqual(m.phase, .stopping)
        // the file still arrives and is kept
        XCTAssertEqual(m.captureFinished(fileName: "seg_1.mov", durationMs: 5000).count, 1)
        XCTAssertEqual(m.phase, .paused)
    }

    func testStorageCheckedLowOrOkWhileRecordingDoesNothing() {
        for free in [Int64(500_000_000), 1_999_999_999, 2_000_000_000, plenty] {
            var m = RecorderMachine()
            _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
            let before = m
            XCTAssertEqual(m.storageChecked(freeBytes: free), [])
            XCTAssertEqual(m, before)
        }
    }

    func testStorageCheckedOutsideRecordingIsNoOp() {
        var builders: [RecorderMachine] = [RecorderMachine(), machineWithSegments([1000])]
        var counting = RecorderMachine(countdown: .three)
        _ = counting.tapRecord(nowMs: 0, freeBytes: plenty)
        builders.append(counting)
        var stopping = RecorderMachine()
        _ = stopping.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = stopping.tapStop()
        builders.append(stopping)
        var review = machineWithSegments([1000])
        _ = review.finish()
        builders.append(review)
        var exporting = review
        _ = exporting.startExport()
        builders.append(exporting)
        for var m in builders {
            let before = m
            XCTAssertEqual(m.storageChecked(freeBytes: 0), [])
            XCTAssertEqual(m, before)
        }
    }

    // MARK: undo / discard

    func testUndoLast() {
        var m = machineWithSegments([1000, 2000])
        let last = m.segments[1]
        let fx = m.undoLast()
        XCTAssertEqual(fx, [.removeSegment(id: last.id), .deleteFile(fileName: "seg_2.mov")])
        XCTAssertEqual(m.segments.count, 1)
        XCTAssertEqual(m.phase, .paused)
    }

    func testUndoLastSegmentGoesIdle() {
        var m = machineWithSegments([1000])
        _ = m.undoLast()
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(m.canUndo)
    }

    func testUndoNotAllowedOutsidePausedOrEmpty() {
        var idle = RecorderMachine()
        XCTAssertEqual(idle.undoLast(), [])
        var rec = machineWithSegments([1000])
        _ = rec.tapRecord(nowMs: 0, freeBytes: plenty)
        let before = rec
        XCTAssertEqual(rec.undoLast(), [])
        XCTAssertEqual(rec, before)
        var review = machineWithSegments([1000])
        _ = review.finish()
        XCTAssertEqual(review.undoLast(), [])
        XCTAssertEqual(review.segments.count, 1)
    }

    func testUndoThenRecordUsesNewIndex() {
        var m = machineWithSegments([1000, 1000, 1000])
        XCTAssertEqual(m.segments.last?.fileName, "seg_3.mov")
        _ = m.undoLast()
        XCTAssertEqual(m.nextSegmentIndex, 4)
        let fx = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(fx, [.startCapture(fileName: "seg_4.mov")])
    }

    func testDiscardAllEffectsOrderAndIndexNotReset() {
        var m = machineWithSegments([1000, 1000])
        _ = m.finish()
        let a = m.segments[0], b = m.segments[1]
        let fx = m.discardAll()
        XCTAssertEqual(fx, [.removeSegment(id: a.id), .deleteFile(fileName: "seg_1.mov"),
                            .removeSegment(id: b.id), .deleteFile(fileName: "seg_2.mov")])
        XCTAssertTrue(m.segments.isEmpty)
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.nextSegmentIndex, 3)
    }

    func testDiscardAllFromPausedAndIdle() {
        var m = machineWithSegments([1000])
        XCTAssertEqual(m.discardAll().count, 2)
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.discardAll(), [])
    }

    func testDiscardAllNotAllowedWhileRecording() {
        var m = machineWithSegments([1000])
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        let before = m
        XCTAssertEqual(m.discardAll(), [])
        XCTAssertEqual(m, before)
    }

    // MARK: flip

    func testFlip() {
        var m = RecorderMachine()
        XCTAssertEqual(m.flip(), [.switchCamera(to: .back)])
        XCTAssertEqual(m.camera, .back)
        var p = machineWithSegments([1000])
        XCTAssertEqual(p.flip(), [.switchCamera(to: .back)])
        XCTAssertEqual(p.flip(), [.switchCamera(to: .front)])
    }

    func testFlipBlockedWhileRecordingAndCountdown() {
        var m = RecorderMachine(countdown: .three)
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertFalse(m.canFlip)
        XCTAssertEqual(m.flip(), [])
        XCTAssertEqual(m.camera, .front)
        var r = RecorderMachine()
        _ = r.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(r.flip(), [])
    }

    func testSegmentUsesCameraAtRecordTime() {
        var m = RecorderMachine()
        _ = m.flip()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.captureFinished(fileName: "seg_1.mov", durationMs: 1000)
        _ = m.flip()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        _ = m.captureFinished(fileName: "seg_2.mov", durationMs: 1000)
        XCTAssertEqual(m.segments.map(\.camera), [.back, .front])
    }

    // MARK: review / export

    func testFinishAndReturnToCamera() {
        var m = machineWithSegments([1000])
        XCTAssertEqual(m.finish(), [])
        XCTAssertEqual(m.phase, .review)
        XCTAssertEqual(m.returnToCamera(), [])
        XCTAssertEqual(m.phase, .paused)
    }

    func testFinishRequiresSegmentsAndPaused() {
        var m = RecorderMachine()
        XCTAssertEqual(m.finish(), [])
        XCTAssertEqual(m.phase, .idle)
        var r = machineWithSegments([1000])
        _ = r.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(r.finish(), [])
        XCTAssertTrue(r.isRecording)
    }

    func testReturnToCameraOutsideReviewIsNoOp() {
        var m = machineWithSegments([1000])
        let before = m
        XCTAssertEqual(m.returnToCamera(), [])
        XCTAssertEqual(m, before)
    }

    func testExportHappyPath() {
        var m = machineWithSegments([1000])
        _ = m.finish()
        XCTAssertEqual(m.startExport(), [.beginExport])
        XCTAssertEqual(m.phase, .exporting(progress: 0))
        m.exportProgressed(0.5)
        XCTAssertEqual(m.phase, .exporting(progress: 0.5))
        m.exportProgressed(1.7)
        XCTAssertEqual(m.phase, .exporting(progress: 1))
        m.exportProgressed(-3)
        XCTAssertEqual(m.phase, .exporting(progress: 0))
        m.exportFinished()
        XCTAssertEqual(m.phase, .finished)
    }

    func testExportFailedReturnsToReview() {
        var m = machineWithSegments([1000])
        _ = m.finish()
        _ = m.startExport()
        m.exportFailed()
        XCTAssertEqual(m.phase, .review)
    }

    func testCancelExport() {
        var m = machineWithSegments([1000])
        _ = m.finish()
        _ = m.startExport()
        XCTAssertEqual(m.cancelExport(), [.cancelExport])
        XCTAssertEqual(m.phase, .review)
    }

    func testStartExportOnlyInReview() {
        var m = machineWithSegments([1000])
        XCTAssertEqual(m.startExport(), [])
        XCTAssertEqual(m.phase, .paused)
    }

    func testExportEventsOutsideExportingAreNoOps() {
        var m = machineWithSegments([1000])
        let before = m
        m.exportProgressed(0.5)
        m.exportFinished()
        m.exportFailed()
        XCTAssertEqual(m.cancelExport(), [])
        XCTAssertEqual(m, before)
    }

    // MARK: elapsed

    func testElapsedWhileRecording() {
        var m = machineWithSegments([2000, 3000])
        _ = m.tapRecord(nowMs: 100_000, freeBytes: plenty)
        XCTAssertEqual(m.elapsedMs(nowMs: 100_000), 5000)
        XCTAssertEqual(m.elapsedMs(nowMs: 101_250), 6250)
        XCTAssertEqual(m.elapsedMs(nowMs: 99_000), 5000)  // clock behind start never subtracts
        _ = m.tapStop()
        XCTAssertEqual(m.elapsedMs(nowMs: 200_000), 5000)
    }

    // MARK: restore

    func testRestoreSortsRenumbersAndSetsNextIndex() {
        let a = SegmentInfo(order: 5, fileName: "seg_7.mov", durationMs: 1000, camera: .front)
        let b = SegmentInfo(order: 2, fileName: "seg_2.mov", durationMs: 2000, camera: .back)
        let c = SegmentInfo(order: 9, fileName: "seg_4.mov", durationMs: 3000, camera: .front)
        var m = RecorderMachine()
        m.restore(segments: [a, b, c], camera: .back)
        XCTAssertEqual(m.segments.map(\.fileName), ["seg_2.mov", "seg_7.mov", "seg_4.mov"])
        XCTAssertEqual(m.segments.map(\.order), [0, 1, 2])
        XCTAssertEqual(m.nextSegmentIndex, 8)
        XCTAssertEqual(m.camera, .back)
        XCTAssertEqual(m.phase, .paused)
        XCTAssertEqual(m.totalRecordedMs, 6000)
    }

    func testRestoreEmptyIsIdle() {
        var m = machineWithSegments([1000])
        m.restore(segments: [], camera: .back)
        XCTAssertEqual(m.phase, .idle)
        XCTAssertEqual(m.nextSegmentIndex, 1)
        XCTAssertEqual(m.camera, .back)
        XCTAssertNil(m.pendingFileName)
    }

    func testRestoreThenRecordContinuesNumbering() {
        var m = RecorderMachine()
        m.restore(segments: [SegmentInfo(order: 0, fileName: "seg_3.mov", durationMs: 500, camera: .front)],
                  camera: .front)
        XCTAssertEqual(m.tapRecord(nowMs: 0, freeBytes: plenty), [.startCapture(fileName: "seg_4.mov")])
    }

    // MARK: "every event not listed returns [] and changes nothing"

    private func assertInert(_ label: String, _ m: RecorderMachine,
                             events: [(String, (inout RecorderMachine) -> [RecorderEffect])],
                             file: StaticString = #filePath, line: UInt = #line) {
        for (name, event) in events {
            var copy = m
            let fx = event(&copy)
            XCTAssertEqual(fx, [], "\(label): \(name) should return []", file: file, line: line)
            XCTAssertEqual(copy, m, "\(label): \(name) should change nothing", file: file, line: line)
        }
    }

    func testUnlistedEventsAreInertPerPhase() {
        let plentyBytes = plenty
        typealias E = (String, (inout RecorderMachine) -> [RecorderEffect])
        let tick: E = ("countdownTick", { $0.countdownTick(nowMs: 1) })
        let stop: E = ("tapStop", { $0.tapStop() })
        let fin: E = ("captureFinished", { $0.captureFinished(fileName: "seg_1.mov", durationMs: 1000) })
        let fail: E = ("captureFailed", { $0.captureFailed(fileName: "seg_1.mov") })
        let intr: E = ("interrupted", { $0.interrupted() })
        let undo: E = ("undoLast", { $0.undoLast() })
        let discard: E = ("discardAll", { $0.discardAll() })
        let flip: E = ("flip", { $0.flip() })
        let finish: E = ("finish", { $0.finish() })
        let back: E = ("returnToCamera", { $0.returnToCamera() })
        let start: E = ("startExport", { $0.startExport() })
        let cancel: E = ("cancelExport", { $0.cancelExport() })
        let tap: E = ("tapRecord", { $0.tapRecord(nowMs: 1, freeBytes: plentyBytes) })

        // idle: nothing but tapRecord/flip/discardAll(empty -> [] but listed) apply
        assertInert("idle", RecorderMachine(),
                    events: [tick, stop, fin, fail, intr, undo, finish, back, start, cancel])

        // countdown
        var cd = RecorderMachine(countdown: .ten)
        _ = cd.tapRecord(nowMs: 0, freeBytes: plenty)
        assertInert("countdown", cd,
                    events: [stop, fin, fail, undo, discard, flip, finish, back, start, cancel])

        // recording
        var rec = machineWithSegments([1000])
        _ = rec.tapRecord(nowMs: 0, freeBytes: plenty)
        assertInert("recording", rec,
                    events: [tick, undo, discard, flip, finish, back, start, cancel])

        // stopping
        var stopping = rec
        _ = stopping.tapStop()
        assertInert("stopping", stopping,
                    events: [tap, tick, stop, undo, discard, flip, finish, back, start, cancel, intr])

        // paused
        let paused = machineWithSegments([1000])
        assertInert("paused", paused,
                    events: [tick, stop, fin, fail, intr, back, start, cancel])

        // review
        var review = machineWithSegments([1000])
        _ = review.finish()
        assertInert("review", review,
                    events: [tap, tick, stop, fin, fail, intr, undo, flip, finish, cancel])

        // exporting
        var exporting = review
        _ = exporting.startExport()
        assertInert("exporting", exporting,
                    events: [tap, tick, stop, fin, fail, intr, undo, discard, flip, finish, back, start])

        // finished
        var finished = exporting
        finished.exportFinished()
        assertInert("finished", finished,
                    events: [tap, tick, stop, fin, fail, intr, undo, discard, flip, finish, back, start, cancel])
        var f2 = finished
        f2.exportProgressed(0.3); f2.exportFinished(); f2.exportFailed()
        XCTAssertEqual(f2, finished)
    }

    func testPendingFileNameClearedAfterCaptureEvents() {
        var m = RecorderMachine()
        _ = m.tapRecord(nowMs: 0, freeBytes: plenty)
        XCTAssertEqual(m.pendingFileName, "seg_1.mov")
        _ = m.captureFinished(fileName: "seg_1.mov", durationMs: 1000)
        XCTAssertNil(m.pendingFileName)
    }
}
