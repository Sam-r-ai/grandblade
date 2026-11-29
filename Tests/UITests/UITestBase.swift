import XCTest

@MainActor
class UITestBase: XCTestCase {
    var app: XCUIApplication!

    /// First launch of a test: wipes the UI-test store, project folders and light settings.
    func launchFresh(extraArguments: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest", "-uitest-reset"] + extraArguments
        app.launch()
    }

    /// Relaunch keeping everything (draft resume, remembered light settings).
    func relaunchKeepingState() {
        app.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
    }

    func element(_ identifier: String) -> XCUIElement {
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func waitForValue(_ expected: String, of element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "value == %@", expected)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected value \(expected) for \(element.identifier)")
    }

    /// Uses XCTest's own non-existence wait, so a starved host never snapshots a vanished element.
    func waitForGone(_ element: XCUIElement, timeout: TimeInterval) {
        XCTAssertTrue(element.waitForNonExistence(timeout: timeout), "Expected \(element.identifier) to disappear")
    }

    /// Waits until the element's accessibility value begins with the prefix; returns the last value.
    @discardableResult
    func waitForValue(beginningWith prefix: String, of element: XCUIElement, timeout: TimeInterval) -> String {
        let predicate = NSPredicate(format: "value BEGINSWITH %@", prefix)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        let value = element.value as? String ?? ""
        XCTAssertEqual(result, .completed, "Expected value of \(element.identifier) to begin with \(prefix), got \(value)")
        return value
    }

    /// "ready-frame t=1.2" -> 1.2
    func playerSeconds(_ value: String) -> Double? {
        guard let range = value.range(of: "t=") else { return nil }
        return Double(value[range.upperBound...])
    }

    /// "1:05" or "1:02:03" -> seconds (the Review total and Library lengths).
    func clockSeconds(_ text: String) -> Int {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    func waitForEnabled(_ element: XCUIElement, _ enabled: Bool, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: enabled))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected enabled=\(enabled) for \(element.identifier)")
    }

    /// Records one segment of about 1.2 s and waits until the count reaches `expectedCount`.
    func recordSegment(expectedCount: Int, seconds: Double = 1.2) {
        let record = app.buttons["camera.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 30))
        waitForValue("idle", of: record, timeout: 15)
        record.tap()
        waitForValue("recording", of: record, timeout: 30)
        Thread.sleep(forTimeInterval: seconds)
        record.tap()
        // The count only advances once the machine is back at rest, which implies "idle".
        waitForValue(String(expectedCount), of: element("camera.segmentCount"), timeout: 60)
    }

    /// Waits until the element exists.
    func waitForExists(_ element: XCUIElement, timeout: TimeInterval) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Expected \(element.identifier) to exist")
    }

    /// Waits until the element's label contains the text.
    func waitForLabel(containing text: String, of element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "Expected label of \(element.identifier) to contain \(text), got \(element.label)")
    }

    /// Records `count` segments from a fresh launch's Camera.
    func recordSegments(_ count: Int) {
        for index in 1...count {
            recordSegment(expectedCount: index)
        }
    }

    /// Camera -> Done -> Review.
    func openReview() {
        let done = app.buttons["camera.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        waitForEnabled(done, true, timeout: 10)
        done.tap()
        XCTAssertTrue(element("review.screen").waitForExistence(timeout: 15))
    }

    /// Records `clips` segments, opens Review, exports and waits for the finished screen.
    func exportFromCamera(clips: Int) {
        XCTAssertTrue(element("camera.screen").waitForExistence(timeout: 30))
        recordSegments(clips)
        openReview()
        let export = app.buttons["review.export"]
        waitForExists(export, timeout: 10)
        export.tap()
        waitForExists(element("export.done"), timeout: 180)
    }

    /// Opens the Library on the Finished tab from the finished screen.
    func openFinishedLibrary() {
        let library = app.buttons["export.library"]
        waitForExists(library, timeout: 10)
        library.tap()
        waitForExists(element("library.screen"), timeout: 15)
        waitForExists(element("library.item.0"), timeout: 15)
    }
}
