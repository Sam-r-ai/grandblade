import XCTest

@MainActor
final class CameraFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    /// First launch of a test: wipes the UI-test store, project folders and light settings.
    private func launchFresh() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-reset"]
        app.launch()
    }

    /// Relaunch keeping everything (draft resume, remembered light settings).
    private func relaunchKeepingState() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForValue(_ expected: String, of element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "value == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected value \(expected) for \(element.identifier)")
    }

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected \(element.identifier) to disappear")
    }

    private func waitForEnabled(_ element: XCUIElement, _ enabled: Bool, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected enabled=\(enabled) for \(element.identifier)")
    }

    /// Records one segment of about 1.2 s and waits until the count reaches `expectedCount`.
    private func recordSegment(expectedCount: Int) {
        let record = app.buttons["camera.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 30))
        waitForValue("idle", of: record, timeout: 15)
        record.tap()
        waitForValue("recording", of: record, timeout: 10)
        Thread.sleep(forTimeInterval: 1.2)
        record.tap()
        waitForValue(String(expectedCount), of: element("camera.segmentCount"), timeout: 20)
        waitForValue("idle", of: record, timeout: 10)
    }

    func testRecordOneClipAndToggleLight() throws {
        launchFresh()

        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        snap("01-camera-idle")

        let record = app.buttons["camera.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 15))
        XCTAssertEqual(record.value as? String, "idle")

        record.tap()
        waitForValue("recording", of: record, timeout: 10)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(record.value as? String, "recording")
        snap("02-recording")

        record.tap()
        let count = element("camera.segmentCount")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        waitForValue("1", of: count, timeout: 10)
        waitForValue("idle", of: record, timeout: 10)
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
        confirm.tap()
        waitForValue("2", of: element("camera.segmentCount"), timeout: 10)
        snap("12-after-undo")

        relaunchKeepingState()
        let count = element("camera.segmentCount")
        XCTAssertTrue(count.waitForExistence(timeout: 30))
        waitForValue("2", of: count, timeout: 20)
        XCTAssertTrue(element("camera.segmentBar").waitForExistence(timeout: 10))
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
        snap("20-countdown")

        waitForValue("recording", of: record, timeout: 8)
        Thread.sleep(forTimeInterval: 1.2)
        record.tap()
        waitForValue("1", of: element("camera.segmentCount"), timeout: 20)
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
        waitForValue("recording", of: record, timeout: 10)
        XCTAssertFalse(flip.isEnabled)
        Thread.sleep(forTimeInterval: 1.0)
        record.tap()
        waitForValue("1", of: element("camera.segmentCount"), timeout: 20)
        waitForValue("idle", of: record, timeout: 10)
        waitForEnabled(flip, true, timeout: 10)

        flip.tap()
        waitForValue("back", of: flip, timeout: 10)
        Thread.sleep(forTimeInterval: 0.5)
        snap("30-flipped-back")

        waitForEnabled(flip, true, timeout: 10)
        flip.tap()
        waitForValue("front", of: flip, timeout: 10)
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
    }

    func testDiscardDraft() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        recordSegment(expectedCount: 1)

        let close = app.buttons["camera.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        let confirm = app.buttons["discard.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["discard.cancel"].exists)
        snap("50-discard-card")
        confirm.tap()
        waitForValue("0", of: element("camera.segmentCount"), timeout: 10)
        snap("51-discarded")
    }

    func testDoneOpensReviewAndBackReturns() throws {
        launchFresh()
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))

        recordSegment(expectedCount: 1)

        let done = app.buttons["camera.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        waitForEnabled(done, true, timeout: 10)
        done.tap()
        XCTAssertTrue(element("review.screen").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["review.saveAll"].exists)
        Thread.sleep(forTimeInterval: 0.5)
        snap("60-review")

        app.buttons["review.back"].tap()
        waitForGone(element("review.screen"), timeout: 10)
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 10))
        waitForValue("idle", of: app.buttons["camera.record"], timeout: 10)
        snap("61-back-on-camera")
    }
}
