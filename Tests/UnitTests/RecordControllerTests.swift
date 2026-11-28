import XCTest
@testable import GrandBlade
import GrandBladeCore

@MainActor
final class RecordControllerTests: XCTestCase {
    private func makeController() -> (controller: RecordController, saver: FakePhotoSaver, screen: FakeScreen, root: URL) {
        let root = TestSupport.tempDirectory()
        let saver = FakePhotoSaver()
        let screen = FakeScreen(brightness: 0.4)
        let suite = "grandblade.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? UserDefaults.standard
        let controller = RecordController(engine: FakeCaptureEngine(),
                                          photoSaver: saver,
                                          store: LightSettingsStore(defaults: defaults),
                                          brightness: BrightnessController(screen: screen),
                                          documentsURL: root,
                                          skipPermissions: true)
        return (controller, saver, screen, root)
    }

    func testRecordOneClipSavesToPhotos() async throws {
        let parts = makeController()
        let controller = parts.controller
        await controller.start()
        XCTAssertEqual(controller.permission, .granted)

        controller.toggleRecord()
        XCTAssertTrue(controller.isRecording)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        controller.toggleRecord()

        let saved = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.segments.count == 1 && parts.saver.savedURLs.count == 1
        }
        XCTAssertTrue(saved)
        XCTAssertEqual(controller.machine.segments.count, 1)
        XCTAssertEqual(controller.savedCount, 1)
        XCTAssertEqual(parts.saver.savedURLs.first?.lastPathComponent, "seg_1.mov")
        if let url = parts.saver.savedURLs.first {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            XCTAssertEqual(url.deletingLastPathComponent().path, controller.projectURL.path)
        }
        XCTAssertFalse(controller.isRecording)
        controller.onDisappear()
    }

    func testTapShorterThanThreeHundredMsIsDiscarded() async throws {
        let parts = makeController()
        let controller = parts.controller
        await controller.start()

        controller.toggleRecord()
        controller.toggleRecord()

        let idle = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.phase == .idle
        }
        XCTAssertTrue(idle)
        XCTAssertEqual(controller.machine.segments.count, 0)
        XCTAssertEqual(controller.savedCount, 0)
        let file = controller.projectURL.appendingPathComponent("seg_1.mov")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(parts.saver.savedURLs.isEmpty)
        controller.onDisappear()
    }

    func testLightBoostsAndRestoresBrightness() async throws {
        let parts = makeController()
        let controller = parts.controller
        await controller.start()
        XCTAssertFalse(controller.ringVisible)

        controller.toggleLight()
        XCTAssertTrue(controller.ringVisible)
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)

        controller.toggleLight()
        XCTAssertFalse(controller.ringVisible)
        XCTAssertEqual(parts.screen.brightness, 0.4, accuracy: 0.001)

        controller.toggleLight()
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)
        controller.onDisappear()
        XCTAssertEqual(parts.screen.brightness, 0.4, accuracy: 0.001)
    }
}
