import XCTest
import SwiftData
@testable import GrandBlade
import GrandBladeCore

@MainActor
final class RecordControllerTests: XCTestCase {
    private struct Parts {
        let controller: RecordController
        let saver: FakePhotoSaver
        let screen: FakeScreen
        let root: URL
        let container: ModelContainer
        let store: ProjectStore
    }

    private func makeController(container: ModelContainer? = nil, root: URL? = nil, screen: FakeScreen? = nil) throws -> Parts {
        let folder = root ?? TestSupport.tempDirectory()
        let box = try container ?? Persistence.makeInMemoryContainer()
        let saver = FakePhotoSaver()
        let fakeScreen = screen ?? FakeScreen(brightness: 0.4)
        let suite = "grandblade.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? UserDefaults.standard
        let store = ProjectStore(context: ModelContext(box), documentsURL: folder)
        let controller = RecordController(engine: FakeCaptureEngine(),
                                          photoSaver: saver,
                                          lightStore: LightSettingsStore(defaults: defaults),
                                          brightness: BrightnessController(screen: fakeScreen),
                                          projects: store,
                                          skipPermissions: true)
        return Parts(controller: controller, saver: saver, screen: fakeScreen, root: folder, container: box, store: store)
    }

    /// Records one segment of about `seconds` and waits until the machine has `expected` segments.
    private func recordSegment(_ controller: RecordController, seconds: Double, expected: Int) async throws {
        controller.toggleRecord()
        XCTAssertTrue(controller.isRecording)
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        controller.toggleRecord()
        let done = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.segments.count == expected && !controller.isRecording
        }
        XCTAssertTrue(done)
    }

    func testRecordOneClipKeepsItInTheDraftAndDoesNotSaveToPhotos() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        XCTAssertEqual(controller.permission, .granted)

        try await recordSegment(controller, seconds: 1.0, expected: 1)

        XCTAssertEqual(controller.segmentCount, 1)
        XCTAssertEqual(parts.store.segments().count, 1)
        XCTAssertEqual(parts.store.segments().first?.fileName, "seg_1.mov")
        XCTAssertTrue(parts.saver.savedURLs.isEmpty)
        let file = controller.projectURL.appendingPathComponent("seg_1.mov")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(controller.isRecording)
        controller.onDisappear()
    }

    func testTapShorterThanThreeHundredMsIsDiscarded() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()

        controller.toggleRecord()
        controller.toggleRecord()

        let idle = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.phase == .idle
        }
        XCTAssertTrue(idle)
        XCTAssertEqual(controller.machine.segments.count, 0)
        XCTAssertEqual(parts.store.segments().count, 0)
        let file = controller.projectURL.appendingPathComponent("seg_1.mov")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        controller.onDisappear()
    }

    func testLightBoostsAndRestoresBrightness() async throws {
        let parts = try makeController()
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

    func testTwoSegmentsSurviveANewControllerOnTheSameStore() async throws {
        let first = try makeController()
        await first.controller.start()
        try await recordSegment(first.controller, seconds: 0.7, expected: 1)
        try await recordSegment(first.controller, seconds: 0.7, expected: 2)
        first.controller.onDisappear()
        let projectId = first.controller.projectId

        let second = try makeController(container: first.container, root: first.root)
        await second.controller.start()
        XCTAssertEqual(second.controller.projectId, projectId)
        XCTAssertEqual(second.controller.machine.segments.count, 2)
        XCTAssertEqual(second.controller.machine.segments.map { $0.fileName }, ["seg_1.mov", "seg_2.mov"])
        XCTAssertEqual(second.controller.machine.phase, .paused)
        second.controller.onDisappear()
    }

    func testUndoRemovesRowAndFile() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        try await recordSegment(controller, seconds: 0.7, expected: 1)
        try await recordSegment(controller, seconds: 0.7, expected: 2)

        controller.requestUndo()
        XCTAssertTrue(controller.showUndoCard)
        controller.confirmUndo()

        XCTAssertFalse(controller.showUndoCard)
        XCTAssertEqual(controller.machine.segments.count, 1)
        XCTAssertEqual(parts.store.segments().count, 1)
        let removed = controller.projectURL.appendingPathComponent("seg_2.mov")
        XCTAssertFalse(FileManager.default.fileExists(atPath: removed.path))
        let kept = controller.projectURL.appendingPathComponent("seg_1.mov")
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
        controller.onDisappear()
    }

    func testDiscardClearsRowsAndFolderAndStartsANewDraft() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        try await recordSegment(controller, seconds: 0.7, expected: 1)
        let oldId = controller.projectId
        let oldFolder = controller.projectURL

        controller.requestDiscard()
        XCTAssertTrue(controller.showDiscardCard)
        controller.confirmDiscard()

        XCTAssertFalse(controller.showDiscardCard)
        XCTAssertEqual(controller.machine.segments.count, 0)
        XCTAssertEqual(controller.machine.phase, .idle)
        XCTAssertEqual(parts.store.segments().count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFolder.path))
        XCTAssertNotEqual(controller.projectId, oldId)
        XCTAssertTrue(FileManager.default.fileExists(atPath: controller.projectURL.path))
        controller.onDisappear()
    }

    func testFlipTogglesCameraAndLightIsOnlyARingOnFront() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        XCTAssertEqual(controller.cameraPosition, .front)

        controller.flipCamera()
        let flipped = await TestSupport.waitUntil(timeout: 10) {
            controller.cameraPosition == .back && !controller.isFlipping
        }
        XCTAssertTrue(flipped)
        XCTAssertEqual(controller.zoomFactor, 1, accuracy: 0.001)
        XCTAssertFalse(controller.ringVisible)
        controller.onDisappear()
    }

    func testCountdownStartsRecordingAfterTheTicks() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        controller.cycleTimer()
        XCTAssertEqual(controller.machine.countdown, .three)

        controller.toggleRecord()
        XCTAssertEqual(controller.countdownSecondsLeft, 3)
        let recording = await TestSupport.waitUntil(timeout: 10) { controller.isRecordingPhase }
        XCTAssertTrue(recording)
        controller.toggleRecord()
        let stopped = await TestSupport.waitUntil(timeout: 20) { !controller.isRecording }
        XCTAssertTrue(stopped)
        controller.onDisappear()
    }
}
