import XCTest

/// M2: Review (edit), export, Library.
@MainActor
final class EditFlowUITests: UITestBase {

    // (a) review edit + export, then the Library on Finished
    func testReviewEditExportAndFinishedLibrary() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        recordSegments(3)
        openReview()
        for index in 0..<3 {
            waitForExists(element("review.clip.\(index)"), timeout: 15)
        }
        Thread.sleep(forTimeInterval: 1.0)
        snap("70-review-three-clips")

        // The player reports its own state (loading / ready / ready-frame / failed <domain> <code>).
        let player = element("review.player")
        waitForExists(player, timeout: 10)
        let readyValue = waitForValue(beginningWith: "ready", of: player, timeout: 30)
        snap("70b-review-player-ready")
        XCTAssertFalse(readyValue.hasPrefix("failed"), "review.player said: \(readyValue)")
        let frameValue = waitForValue(beginningWith: "ready-frame", of: player, timeout: 15)
        XCTAssertTrue(frameValue.hasPrefix("ready-frame"), "review.player said: \(frameValue)")

        // Play all toggles, and playback really advances.
        let play = app.buttons["review.playAll"]
        waitForExists(play, timeout: 10)
        waitForEnabled(play, true, timeout: 30)
        XCTAssertEqual(play.value as? String, "paused")
        let before = playerSeconds(player.value as? String ?? "") ?? 0
        play.tap()
        waitForValue("playing", of: play, timeout: 5)
        Thread.sleep(forTimeInterval: 2.0)
        snap("71-review-playing")
        let during = playerSeconds(player.value as? String ?? "") ?? 0
        XCTAssertGreaterThan(during, before + 0.5, "playback did not advance: \(before) -> \(during) (\(player.value as? String ?? ""))")
        play.tap()
        waitForValue("paused", of: play, timeout: 5)

        // Delete clip 2 (index 1).
        element("review.clip.1").tap()
        app.buttons["review.deleteClip"].tap()
        let deleteConfirm = app.buttons["review.deleteConfirm"]
        waitForExists(deleteConfirm, timeout: 10)
        XCTAssertTrue(app.buttons["review.deleteCancel"].exists)
        snap("72-delete-card")
        deleteConfirm.tap()
        waitForGone(element("review.clip.2"), timeout: 10)
        XCTAssertTrue(element("review.clip.1").exists)
        XCTAssertFalse(element("review.deleteConfirm").exists)

        // Trim clip 1 (index 0): about 0.2 s to 0.8 s.
        element("review.clip.0").tap()
        let clipBefore = element("review.clip.0").value as? String ?? ""
        let totalBefore = clockSeconds(element("review.total").value as? String ?? "")
        app.buttons["review.trim"].tap()
        waitForExists(element("trim.sheet"), timeout: 10)
        let start = app.sliders["trim.start"]
        let end = app.sliders["trim.end"]
        waitForExists(start, timeout: 10)
        waitForExists(end, timeout: 10)
        XCTAssertTrue(element("trim.value").exists)
        Thread.sleep(forTimeInterval: 1.0)
        snap("73-trim-before")
        start.adjust(toNormalizedSliderPosition: 0.15)
        end.adjust(toNormalizedSliderPosition: 0.6)
        Thread.sleep(forTimeInterval: 0.5)
        snap("74-trim-adjusted")
        app.buttons["trim.done"].tap()
        waitForGone(element("trim.sheet"), timeout: 10)

        let clipAfter = element("review.clip.0").value as? String ?? ""
        XCTAssertNotEqual(clipBefore, clipAfter, "the trimmed clip got shorter")
        let totalAfter = clockSeconds(element("review.total").value as? String ?? "")
        XCTAssertLessThanOrEqual(totalAfter, totalBefore, "the total never grows by trimming")
        snap("75-review-after-trim")

        // Move the trimmed clip later: it is now second.
        element("review.clip.0").tap()
        let earlier = app.buttons["review.moveEarlier"]
        waitForEnabled(earlier, false, timeout: 10)
        app.buttons["review.moveLater"].tap()
        waitForValue(clipAfter, of: element("review.clip.1"), timeout: 10)
        waitForEnabled(app.buttons["review.moveLater"], false, timeout: 10)
        snap("76-review-after-move")

        // Export.
        app.buttons["review.export"].tap()
        waitForExists(element("export.done"), timeout: 180)
        waitForExists(element("export.savedBadge"), timeout: 10)
        XCTAssertTrue(element("export.share").exists)
        XCTAssertTrue(element("export.library").exists)
        XCTAssertTrue(element("export.newVideo").exists)
        XCTAssertTrue(element("export.play").exists)
        snap("77-export-done")

        // Play opens the finished video on the full-screen video screen.
        app.buttons["export.play"].tap()
        waitForExists(element("video.screen"), timeout: 10)
        Thread.sleep(forTimeInterval: 1.0)
        snap("77b-export-play-video")
        app.buttons["video.close"].tap()
        waitForGone(element("video.screen"), timeout: 10)
        waitForExists(element("export.done"), timeout: 10)

        // Library on Finished.
        openFinishedLibrary()
        XCTAssertTrue(element("library.tab.finished").isSelected)
        XCTAssertFalse(element("library.tab.drafts").isSelected)
        XCTAssertNotEqual(element("library.item.0").value as? String, nil)
        XCTAssertTrue(element("library.storage").exists)
        Thread.sleep(forTimeInterval: 0.8)
        snap("78-library-finished")
    }

    // (a2) tapping a clip selects it and jumps the stitched preview to where that clip starts
    func testTappingAClipSeeksThePreview() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        recordSegments(3)
        openReview()
        for index in 0..<3 {
            waitForExists(element("review.clip.\(index)"), timeout: 15)
        }
        let player = element("review.player")
        waitForExists(player, timeout: 10)
        waitForValue(beginningWith: "ready-frame", of: player, timeout: 45)
        let play = app.buttons["review.playAll"]
        waitForEnabled(play, true, timeout: 30)

        // Clip lengths are shown as whole seconds (floored), so this sum never overshoots.
        let firstTwo = clockSeconds(element("review.clip.0").value as? String ?? "")
            + clockSeconds(element("review.clip.1").value as? String ?? "")
        let target = Double(firstTwo) - 0.3

        XCTAssertLessThan(playerSeconds(player.value as? String ?? "") ?? 0, 0.5)
        element("review.clip.2").tap()
        var seconds = 0.0
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            seconds = playerSeconds(player.value as? String ?? "") ?? 0
            if seconds >= target { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertGreaterThanOrEqual(seconds, target, "preview did not jump: t=\(seconds), wanted >= \(target)")
        XCTAssertTrue(element("review.clip.2").isSelected)
        Thread.sleep(forTimeInterval: 0.6)
        snap("140-review-jumped-to-clip-3")

        // While it plays, tapping an earlier clip jumps back and keeps playing.
        play.tap()
        waitForValue("playing", of: play, timeout: 5)
        element("review.clip.0").tap()
        Thread.sleep(forTimeInterval: 0.3)
        let back = playerSeconds(player.value as? String ?? "") ?? 99
        XCTAssertLessThan(back, max(1.2, target), "tapping clip 1 jumps back to the start")
        XCTAssertEqual(play.value as? String, "playing")
        snap("141-review-playing-clip-1")
        play.tap()
        waitForValue("paused", of: play, timeout: 5)
    }

    // (b) library: empty drafts after export, rename, delete
    func testLibraryRenameAndDeleteTheFinishedVideo() throws {
        launchFresh()
        exportFromCamera(clips: 1)
        openFinishedLibrary()

        let drafts = app.buttons["library.tab.drafts"]
        drafts.tap()
        waitForExists(element("library.empty"), timeout: 10)
        XCTAssertTrue(drafts.isSelected)
        snap("80-drafts-empty")
        app.buttons["library.tab.finished"].tap()
        waitForExists(element("library.item.0"), timeout: 10)

        app.buttons["library.item.0.more"].tap()
        waitForExists(element("item.rename"), timeout: 10)
        XCTAssertTrue(element("item.open").exists)
        XCTAssertTrue(element("item.save").exists)
        XCTAssertTrue(element("item.share").exists)
        XCTAssertTrue(element("item.delete").exists)
        Thread.sleep(forTimeInterval: 0.4)
        snap("81-item-actions")

        element("item.rename").tap()
        let field = app.textFields["rename.field"]
        waitForExists(field, timeout: 10)
        snap("82a-rename-card-opened")
        let clear = app.buttons["rename.clear"]
        waitForExists(clear, timeout: 10)
        clear.tap()
        waitForGone(clear, timeout: 10)
        field.tap()
        field.typeText("Renamed clip")
        snap("82-rename-card")
        app.buttons["rename.save"].tap()
        waitForGone(field, timeout: 10)
        let renamedLabel = NSPredicate(format: "label == %@", "Renamed clip")
        let renamedWait = XCTNSPredicateExpectation(predicate: renamedLabel, object: element("library.item.0"))
        XCTAssertEqual(XCTWaiter().wait(for: [renamedWait], timeout: 10), .completed,
                       "item label was \(element("library.item.0").label)")
        snap("83-renamed")

        app.buttons["library.item.0.more"].tap()
        waitForExists(element("item.delete"), timeout: 10)
        element("item.delete").tap()
        let confirm = app.buttons["delete.confirm"]
        waitForExists(confirm, timeout: 10)
        XCTAssertTrue(app.buttons["delete.cancel"].exists)
        snap("84-delete-card")
        confirm.tap()
        waitForExists(element("library.empty"), timeout: 10)
        XCTAssertFalse(element("library.item.0").exists)
        snap("85-finished-empty")
    }

    // (c) resume a draft from the Library
    func testResumeADraftFromTheLibrary() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        recordSegment(expectedCount: 1)

        app.buttons["camera.close"].tap()
        waitForExists(element("library.screen"), timeout: 10)
        XCTAssertTrue(element("library.tab.drafts").isSelected)
        let item = element("library.item.0")
        waitForExists(item, timeout: 10)
        XCTAssertFalse(element("library.item.1").exists)
        Thread.sleep(forTimeInterval: 0.8)
        snap("90-library-one-draft")

        item.tap()
        waitForGone(element("library.screen"), timeout: 10)
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 10))
        waitForValue("1", of: element("camera.segmentCount"), timeout: 15)
        recordSegment(expectedCount: 2)
        snap("91-resumed-two-clips")
    }

    // (d) export cancel; the slow-export launch argument keeps the progress screen up
    func testExportCancelReturnsToReviewWithClipsIntact() throws {
        launchFresh(extraArguments: ["-uitest-slow-export"])
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        recordSegments(2)
        openReview()

        app.buttons["review.export"].tap()
        let cancel = app.buttons["export.cancel"]
        waitForExists(cancel, timeout: 15)
        waitForExists(element("export.progress"), timeout: 5)
        let progress = element("export.progress").value as? String ?? ""
        XCTAssertTrue(progress.hasSuffix("%"), "progress said: \(progress)")
        snap("100-export-progress")

        cancel.tap()
        waitForGone(element("export.progress"), timeout: 10)
        waitForExists(app.buttons["review.export"], timeout: 10)
        XCTAssertTrue(element("review.clip.0").exists)
        XCTAssertTrue(element("review.clip.1").exists)
        XCTAssertFalse(element("export.done").exists)
        snap("101-back-in-review")

        // Nothing was lost: exporting again still works.
        app.buttons["review.export"].tap()
        waitForExists(element("export.done"), timeout: 180)
        snap("102-export-after-cancel")
    }

    // (e) cleanup of raw clips
    func testCleanupKeepsTheFinishedVideoPlayable() throws {
        launchFresh()
        exportFromCamera(clips: 2)
        openFinishedLibrary()

        let cleanup = app.buttons["library.cleanup"]
        waitForExists(cleanup, timeout: 10)
        waitForEnabled(cleanup, true, timeout: 10)
        let before = cleanup.value as? String ?? ""
        XCTAssertFalse(before.hasPrefix("0 "), "raw clips should be reclaimable: \(before)")
        snap("110-library-before-cleanup")

        cleanup.tap()
        let confirm = app.buttons["cleanup.confirm"]
        waitForExists(confirm, timeout: 10)
        XCTAssertTrue(app.buttons["cleanup.cancel"].exists)
        snap("111-cleanup-card")
        confirm.tap()
        waitForGone(confirm, timeout: 10)
        waitForEnabled(cleanup, false, timeout: 10)
        XCTAssertTrue((cleanup.value as? String ?? "").hasPrefix("0 "))
        snap("112-library-after-cleanup")

        element("library.item.0").tap()
        waitForExists(element("video.screen"), timeout: 10)
        Thread.sleep(forTimeInterval: 1.0)
        snap("113-video-screen")
        app.buttons["video.close"].tap()
        waitForGone(element("video.screen"), timeout: 10)
        XCTAssertTrue(element("library.item.0").exists)
    }

    // Drag-reorder has no UI test: XCUITest's press-and-drag onto a SwiftUI dropDestination passed
    // 1 of 3 CI runs (2026-11-28). Move earlier/later is tested above; drag is owner check M2.4.
}
