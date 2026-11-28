import XCTest

@MainActor
final class CameraFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launchApp() {
        continueAfterFailure = false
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

    func testRecordOneClipAndToggleLight() throws {
        launchApp()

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
        let gone = NSPredicate(format: "exists == false")
        let goneExpectation = XCTNSPredicateExpectation(predicate: gone, object: element("camera.ring"))
        XCTAssertEqual(XCTWaiter().wait(for: [goneExpectation], timeout: 10), .completed)
        Thread.sleep(forTimeInterval: 0.5)
        snap("05-light-off")
    }
}
