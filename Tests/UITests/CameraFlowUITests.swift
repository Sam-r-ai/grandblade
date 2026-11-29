import XCTest

@MainActor
final class CameraFlowUITests: UITestBase {
    func testRecordOneClipAndToggleLight() throws {
        launchFresh()

        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        snap("01-camera-idle")

        let record = app.buttons["camera.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 15))
        XCTAssertEqual(record.value as? String, "idle")

        record.tap()
        waitForValue("recording", of: record, timeout: 30)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(record.value as? String, "recording")
        snap("02-recording")

        record.tap()
        let count = element("camera.segmentCount")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        waitForValue("1", of: count, timeout: 10)
        XCTAssertEqual(record.value as? String, "idle")
        snap("03-clip-saved")

        let light = app.buttons["camera.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10))
        light.tap()
        XCTAssertTrue(element("camera.ring").waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.5)
        snap("04-light-on")

        light.tap()
        waitForGone(element("camera.ring"), timeout: 10)
        Thread.sleep(forTimeInterval: 0.5)
        snap("05-light-off")
    }

    func testSegmentsUndoAndResume() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        recordSegment(expectedCount: 1)
        recordSegment(expectedCount: 2)
        recordSegment(expectedCount: 3)
        XCTAssertTrue(element("camera.segmentBar").exists)
        snap("10-three-segments")

        let undo = app.buttons["camera.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        waitForEnabled(undo, true, timeout: 10)
        undo.tap()
        let confirm = app.buttons["undo.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["undo.cancel"].exists)
        snap("11-undo-card")

        // Cancel leaves everything as it was.
        app.buttons["undo.cancel"].tap()
        waitForGone(confirm, timeout: 10)
        XCTAssertEqual(element("camera.segmentCount").value as? String, "3")

        undo.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        waitForValue("2", of: element("camera.segmentCount"), timeout: 10)
        snap("12-after-undo")

        relaunchKeepingState()
        let count = element("camera.segmentCount")
        XCTAssertTrue(count.waitForExistence(timeout: 30))
        waitForValue("2", of: count, timeout: 20)
        let bar = element("camera.segmentBar")
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let barValue = bar.value as? String ?? ""
        XCTAssertTrue(barValue.hasPrefix("2 segments"), "segment bar said: \(barValue)")
        XCTAssertFalse(barValue.hasSuffix("0:00"), "resumed clips should have a real duration: \(barValue)")
        snap("13-resumed")
    }

    func testCountdownThenRecord() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let timer = app.buttons["camera.timer"]
        XCTAssertTrue(timer.waitForExistence(timeout: 15))
        var taps = 0
        while (timer.value as? String) != "3s" && taps < 3 {
            timer.tap()
            taps += 1
            Thread.sleep(forTimeInterval: 0.3)
        }
        waitForValue("3s", of: timer, timeout: 5)

        let record = app.buttons["camera.record"]
        record.tap()
        XCTAssertTrue(element("camera.countdown").waitForExistence(timeout: 5))
        XCTAssertEqual(record.value as? String, "idle", "nothing records during the countdown")
        snap("20-countdown")

        waitForValue("recording", of: record, timeout: 8)
        Thread.sleep(forTimeInterval: 1.2)
        record.tap()
        waitForValue("1", of: element("camera.segmentCount"), timeout: 30)
        snap("21-after-countdown-clip")
    }

    func testFlipCamera() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let record = app.buttons["camera.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 15))
        let flip = app.buttons["camera.flip"]
        XCTAssertTrue(flip.waitForExistence(timeout: 10))
        XCTAssertEqual(flip.value as? String, "front")

        record.tap()
        waitForValue("recording", of: record, timeout: 30)
        XCTAssertFalse(flip.isEnabled)
        Thread.sleep(forTimeInterval: 1.0)
        record.tap()
        waitForValue("1", of: element("camera.segmentCount"), timeout: 30)
        waitForEnabled(flip, true, timeout: 10)

        flip.tap()
        waitForValue("back", of: flip, timeout: 10)
        Thread.sleep(forTimeInterval: 0.5)
        snap("30-flipped-back")

        waitForEnabled(flip, true, timeout: 10)
        flip.tap()
        waitForValue("front", of: flip, timeout: 10)
    }

    func testZoomButtonCycles() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let zoom = app.buttons["camera.zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 15))
        XCTAssertEqual(zoom.value as? String, "1x")
        zoom.tap()
        waitForValue("2x", of: zoom, timeout: 5)
        zoom.tap()
        waitForValue("1x", of: zoom, timeout: 5)
    }

    func testLightPanelAndRememberedSettings() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let light = element("camera.light")
        XCTAssertTrue(light.waitForExistence(timeout: 15))
        light.press(forDuration: 1.0)
        XCTAssertTrue(element("light.panel").waitForExistence(timeout: 10))

        let power = app.switches["light.power"]
        XCTAssertTrue(power.waitForExistence(timeout: 5))
        if (power.value as? String) == "0" {
            power.tap()
        }
        XCTAssertTrue(element("camera.ring").waitForExistence(timeout: 10))

        let ringSize = app.sliders["light.ringSize"]
        XCTAssertTrue(ringSize.waitForExistence(timeout: 5))
        ringSize.adjust(toNormalizedSliderPosition: 0.9)

        let rose = app.buttons["light.swatch.rose"]
        XCTAssertTrue(rose.waitForExistence(timeout: 5))
        rose.tap()
        XCTAssertTrue(element("camera.ring").exists)
        Thread.sleep(forTimeInterval: 0.6)
        snap("40-light-panel")

        app.buttons["light.close"].tap()
        waitForGone(element("light.panel"), timeout: 10)
        Thread.sleep(forTimeInterval: 0.6)
        snap("41-light-on-controls")

        relaunchKeepingState()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        XCTAssertTrue(element("camera.ring").waitForExistence(timeout: 20))

        // The ring size is remembered too: open the panel and read the slider.
        let lightAgain = element("camera.light")
        XCTAssertTrue(lightAgain.waitForExistence(timeout: 10))
        lightAgain.press(forDuration: 1.0)
        XCTAssertTrue(element("light.panel").waitForExistence(timeout: 10))
        let ringSizeAgain = app.sliders["light.ringSize"]
        XCTAssertTrue(ringSizeAgain.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(ringSizeAgain.normalizedSliderPosition, 0.75,
                             "the high ring size should be remembered")

        // Tapping above the panel closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        waitForGone(element("light.panel"), timeout: 10)
    }

    func testCloseOpensTheLibraryAndKeepsTheDraft() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let close = app.buttons["camera.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        XCTAssertTrue(close.isEnabled, "close is always available")

        recordSegment(expectedCount: 1)
        close.tap()
        XCTAssertTrue(element("library.screen").waitForExistence(timeout: 10))
        waitForGone(element("camera.screen"), timeout: 10)
        snap("50-library-from-close")

        app.buttons["library.close"].tap()
        waitForGone(element("library.screen"), timeout: 10)
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 10))
        waitForValue("1", of: element("camera.segmentCount"), timeout: 10)
        waitForValue("idle", of: app.buttons["camera.record"], timeout: 15)
        snap("51-back-on-camera-draft-kept")
    }

    func testDoneOpensReviewAndBackReturns() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        recordSegment(expectedCount: 1)
        openReview()
        XCTAssertTrue(element("review.clip.0").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["review.export"].exists)
        Thread.sleep(forTimeInterval: 0.5)
        snap("60-review")

        app.buttons["review.back"].tap()
        waitForGone(element("review.screen"), timeout: 10)
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 10))
        waitForValue("idle", of: app.buttons["camera.record"], timeout: 15)
        snap("61-back-on-camera")
    }
}
