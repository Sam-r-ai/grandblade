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

    // D28: the mic pill shows the active input; the card lists inputs (fake list under -uitest).
    func testMicCardPicksAnInputAndAutomaticClearsIt() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        let name = element("camera.micName")
        waitForExists(name, timeout: 15)
        XCTAssertEqual(name.label, "iPhone")
        XCTAssertTrue(element("camera.micLevel").exists, "the meter keeps its identifier")
        snap("120-mic-pill-iphone")

        name.tap()
        waitForExists(element("mic.card"), timeout: 10)
        let iPhone = app.buttons["mic.option.0"]
        let usb = app.buttons["mic.option.1"]
        waitForExists(iPhone, timeout: 5)
        waitForExists(usb, timeout: 5)
        XCTAssertEqual(iPhone.label, "iPhone")
        XCTAssertEqual(usb.label, "USB Mic")
        XCTAssertEqual(iPhone.value as? String, "selected")
        XCTAssertEqual(usb.value as? String, "")
        XCTAssertEqual(app.buttons["mic.auto"].value as? String, "selected")
        XCTAssertTrue(app.buttons["mic.close"].exists)
        Thread.sleep(forTimeInterval: 0.4)
        snap("121-mic-card")

        usb.tap()
        waitForGone(element("mic.card"), timeout: 10)
        waitForLabel(containing: "USB Mic", of: element("camera.micName"), timeout: 10)
        Thread.sleep(forTimeInterval: 0.4)
        snap("122-mic-pill-usb")

        element("camera.micName").tap()
        waitForExists(element("mic.card"), timeout: 10)
        XCTAssertEqual(app.buttons["mic.option.1"].value as? String, "selected")
        XCTAssertEqual(app.buttons["mic.auto"].value as? String, "")
        app.buttons["mic.auto"].tap()
        waitForGone(element("mic.card"), timeout: 10)
        waitForLabel(containing: "iPhone", of: element("camera.micName"), timeout: 10)

        // Close without a pick.
        element("camera.micName").tap()
        waitForExists(element("mic.card"), timeout: 10)
        app.buttons["mic.close"].tap()
        waitForGone(element("mic.card"), timeout: 10)
    }

    // Light presets: Default puts the sliders back, Warm / Soft move them, Mine is the user's slot.
    func testLightPresetsResetAndMine() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        let light = element("camera.light")
        XCTAssertTrue(light.waitForExistence(timeout: 15))
        light.press(forDuration: 1.0)
        XCTAssertTrue(element("light.panel").waitForExistence(timeout: 10))

        let brightness = app.sliders["light.brightness"]
        let warmth = app.sliders["light.warmth"]
        let ringSize = app.sliders["light.ringSize"]
        waitForExists(brightness, timeout: 5)
        waitForExists(warmth, timeout: 5)
        waitForExists(ringSize, timeout: 5)
        waitForExists(app.buttons["light.preset.default"], timeout: 5)
        waitForExists(app.buttons["light.preset.warm"], timeout: 5)
        waitForExists(app.buttons["light.preset.soft"], timeout: 5)
        XCTAssertEqual(app.buttons["light.preset.mine"].label, "Save mine")
        XCTAssertFalse(app.buttons["light.preset.saveMine"].exists)

        // Defaults of a fresh install: brightness 1.0, warmth 0, ring size 0.12 of 0.04...0.30.
        let defaultBrightness = 1.0
        let defaultWarmth = 0.5
        let defaultRing = (0.12 - 0.04) / 0.26
        XCTAssertEqual(brightness.normalizedSliderPosition, defaultBrightness, accuracy: 0.03)
        XCTAssertEqual(warmth.normalizedSliderPosition, defaultWarmth, accuracy: 0.03)
        XCTAssertEqual(ringSize.normalizedSliderPosition, defaultRing, accuracy: 0.03)
        XCTAssertEqual(app.buttons["light.preset.default"].value as? String, "selected")

        brightness.adjust(toNormalizedSliderPosition: 0.3)
        warmth.adjust(toNormalizedSliderPosition: 0.9)
        ringSize.adjust(toNormalizedSliderPosition: 0.85)
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertLessThan(brightness.normalizedSliderPosition, 0.6)
        XCTAssertGreaterThan(warmth.normalizedSliderPosition, 0.75)
        XCTAssertGreaterThan(ringSize.normalizedSliderPosition, 0.6)
        XCTAssertEqual(app.buttons["light.preset.default"].value as? String, "")
        snap("130-light-sliders-changed")

        app.buttons["light.preset.default"].tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(brightness.normalizedSliderPosition, defaultBrightness, accuracy: 0.03)
        XCTAssertEqual(warmth.normalizedSliderPosition, defaultWarmth, accuracy: 0.03)
        XCTAssertEqual(ringSize.normalizedSliderPosition, defaultRing, accuracy: 0.03)
        XCTAssertEqual(app.buttons["light.preset.default"].value as? String, "selected")
        snap("131-light-back-to-default")

        app.buttons["light.preset.warm"].tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertLessThan(warmth.normalizedSliderPosition, 0.35)
        XCTAssertEqual(app.buttons["light.preset.warm"].value as? String, "selected")

        app.buttons["light.preset.soft"].tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertLessThan(brightness.normalizedSliderPosition, 0.7)
        XCTAssertLessThan(ringSize.normalizedSliderPosition, defaultRing)
        XCTAssertEqual(app.buttons["light.preset.soft"].value as? String, "selected")
        snap("132-light-soft")

        // Mine: empty slot saves the current look; later it applies it again.
        brightness.adjust(toNormalizedSliderPosition: 0.2)
        Thread.sleep(forTimeInterval: 0.3)
        app.buttons["light.preset.mine"].tap()
        let saveMine = app.buttons["light.preset.saveMine"]
        waitForExists(saveMine, timeout: 5)
        XCTAssertEqual(app.buttons["light.preset.mine"].label, "Mine")
        app.buttons["light.preset.default"].tap()
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertEqual(brightness.normalizedSliderPosition, defaultBrightness, accuracy: 0.03)
        app.buttons["light.preset.mine"].tap()
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertLessThan(brightness.normalizedSliderPosition, 0.45)
        snap("133-light-mine")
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
