import XCTest
import SwiftUI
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

    /// A free-space value the tests can change while a take is running.
    private final class FreeSpace {
        var bytes: Int64
        init(_ bytes: Int64) { self.bytes = bytes }
    }

    private func makeController(container: ModelContainer? = nil, root: URL? = nil, screen: FakeScreen? = nil,
                                defaults: UserDefaults? = nil, free: FreeSpace? = nil,
                                checkInterval: TimeInterval = 5) throws -> Parts {
        let folder = root ?? TestSupport.tempDirectory()
        let box = try container ?? Persistence.makeInMemoryContainer()
        let saver = FakePhotoSaver()
        let fakeScreen = screen ?? FakeScreen(brightness: 0.4)
        let suite = "grandblade.tests.\(UUID().uuidString)"
        let defaults = defaults ?? UserDefaults(suiteName: suite) ?? UserDefaults.standard
        let store = ProjectStore(context: ModelContext(box), documentsURL: folder)
        let controller = RecordController(engine: FakeCaptureEngine(),
                                          photoSaver: saver,
                                          lightStore: LightSettingsStore(defaults: defaults),
                                          brightness: BrightnessController(screen: fakeScreen),
                                          projects: store,
                                          skipPermissions: true,
                                          freeBytes: { free?.bytes ?? 50_000_000_000 },
                                          storageCheckInterval: checkInterval)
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

    func testDeletingTheCurrentDraftClearsRowsAndFolderAndStartsANewDraft() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        try await recordSegment(controller, seconds: 0.7, expected: 1)
        let oldId = controller.projectId
        let oldFolder = controller.projectURL

        controller.deleteProject(oldId)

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

    // MARK: lifecycle (D14, D15)

    func testBackgroundMidTakeSavesTheClipAndRestoresBrightnessAndIdleTimer() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        controller.toggleLight()
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)

        controller.toggleRecord()
        XCTAssertTrue(controller.isRecordingPhase)
        try await Task.sleep(nanoseconds: 700_000_000)
        controller.scenePhaseChanged(.background)

        XCTAssertEqual(parts.screen.brightness, 0.4, accuracy: 0.001)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        let settled = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.phase == .paused && controller.machine.segments.count == 1
        }
        XCTAssertTrue(settled)
        XCTAssertEqual(parts.store.segments().count, 1)

        controller.scenePhaseChanged(.active)
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)
        controller.onDisappear()
    }

    func testInactiveMidTakeKeepsRecordingButRestoresBrightness() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        controller.toggleLight()
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)

        controller.toggleRecord()
        try await Task.sleep(nanoseconds: 500_000_000)
        controller.scenePhaseChanged(.inactive)

        XCTAssertTrue(controller.isRecordingPhase)
        XCTAssertEqual(parts.screen.brightness, 0.4, accuracy: 0.001)

        controller.scenePhaseChanged(.active)
        XCTAssertTrue(controller.isRecordingPhase)
        XCTAssertEqual(parts.screen.brightness, 1.0, accuracy: 0.001)
        controller.toggleRecord()
        let stopped = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.segments.count == 1 && !controller.isRecording
        }
        XCTAssertTrue(stopped)
        controller.onDisappear()
    }

    func testTorchTurnsOffInTheBackground() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        controller.flipCamera()
        let flipped = await TestSupport.waitUntil(timeout: 10) {
            controller.cameraPosition == .back && !controller.isFlipping
        }
        XCTAssertTrue(flipped)

        controller.toggleLight()
        XCTAssertTrue(controller.torchOn)
        controller.scenePhaseChanged(.background)
        XCTAssertFalse(controller.torchOn)
        controller.onDisappear()
    }

    // MARK: storage (D13)

    func testRecordingIsRefusedUnderFiveHundredMegabytes() async throws {
        let free = FreeSpace(100_000_000)
        let parts = try makeController(free: free)
        let controller = parts.controller
        await controller.start()

        controller.toggleRecord()

        XCTAssertEqual(controller.toast, "Not enough storage to record")
        XCTAssertFalse(controller.isRecording)
        XCTAssertFalse(controller.engine.isRecording)
        XCTAssertEqual(controller.machine.phase, .idle)
        controller.onDisappear()
    }

    func testLowStorageWarnsButStillRecords() async throws {
        let free = FreeSpace(1_000_000_000)
        let parts = try makeController(free: free)
        let controller = parts.controller
        await controller.start()

        controller.toggleRecord()

        XCTAssertEqual(controller.toast, "Storage is running low")
        XCTAssertTrue(controller.isRecordingPhase)
        try await Task.sleep(nanoseconds: 500_000_000)
        controller.toggleRecord()
        let stopped = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.segments.count == 1 && !controller.isRecording
        }
        XCTAssertTrue(stopped)
        controller.onDisappear()
    }

    func testRunningTakeStopsAndIsKeptWhenStorageRunsOut() async throws {
        let free = FreeSpace(50_000_000_000)
        let parts = try makeController(free: free, checkInterval: 0.2)
        let controller = parts.controller
        await controller.start()

        controller.toggleRecord()
        XCTAssertTrue(controller.isRecordingPhase)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertTrue(controller.isRecordingPhase, "plenty of space: the take keeps running")

        free.bytes = 100_000_000
        let toasted = await TestSupport.waitUntil(timeout: 10) {
            controller.toast == "Storage is full, recording stopped"
        }
        XCTAssertTrue(toasted)
        let kept = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.phase == .paused && controller.machine.segments.count == 1
        }
        XCTAssertTrue(kept)
        XCTAssertEqual(parts.store.segments().count, 1)
        controller.onDisappear()
    }

    // MARK: light persistence

    func testLightSettingsSurviveANewControllerOnTheSameDefaults() throws {
        let suite = "grandblade.tests.persist.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = try makeController(defaults: defaults)
        first.controller.updateLight { $0.brightness = 0.55 }
        first.controller.updateLight { $0.warmth = -0.4 }
        first.controller.updateLight { $0.ringInset = 0.27 }
        first.controller.updateLight { $0.swatchId = "rose" }
        first.controller.updateLight { $0.isOn = true }
        let expected = first.controller.lightSettings
        XCTAssertEqual(expected.brightness, 0.55, accuracy: 1e-9)
        XCTAssertEqual(expected.swatchId, "rose")

        let second = try makeController(defaults: defaults)
        XCTAssertEqual(second.controller.lightSettings, expected)
        XCTAssertEqual(second.controller.lightSettings.warmth, -0.4, accuracy: 1e-9)
        XCTAssertEqual(second.controller.lightSettings.ringInset, 0.27, accuracy: 1e-9)
        XCTAssertTrue(second.controller.lightSettings.isOn)
    }

    // MARK: close and library

    func testCloseOpensTheLibraryStopsTheCameraAndRestartsOnReturn() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        XCTAssertTrue(controller.engine.isRunning)
        XCTAssertFalse(controller.coverUp)

        // Close is available with nothing recorded: the draft is simply kept.
        controller.openLibrary()
        XCTAssertTrue(controller.showLibrary)
        XCTAssertTrue(controller.coverUp)
        controller.coverPresented()
        XCTAssertFalse(controller.engine.isRunning)

        controller.closeLibrary()
        XCTAssertFalse(controller.coverUp)
        await controller.start()
        XCTAssertTrue(controller.engine.isRunning)
        controller.onDisappear()
    }

    func testSwitchToProjectRestoresThatDraftIntoTheMachine() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        try await recordSegment(controller, seconds: 0.7, expected: 1)
        let firstId = controller.projectId
        let firstFile = controller.machine.segments[0].fileName

        controller.startNewDraft()
        XCTAssertNotEqual(controller.projectId, firstId)
        XCTAssertEqual(controller.machine.phase, .idle)
        try await recordSegment(controller, seconds: 0.7, expected: 1)
        try await recordSegment(controller, seconds: 0.7, expected: 2)
        let secondId = controller.projectId

        controller.switchToProject(firstId)
        XCTAssertEqual(controller.projectId, firstId)
        XCTAssertEqual(controller.machine.segments.map { $0.fileName }, [firstFile])
        XCTAssertEqual(controller.machine.phase, .paused)

        controller.switchToProject(secondId)
        XCTAssertEqual(controller.machine.segments.count, 2)
        XCTAssertEqual(parts.store.libraryItems(status: .draft).count, 2)
        controller.onDisappear()
    }

    func testStartNewDraftReusesAnEmptyDraft() async throws {
        let parts = try makeController()
        let controller = parts.controller
        await controller.start()
        let id = controller.projectId
        controller.startNewDraft()
        XCTAssertEqual(controller.projectId, id, "a blank draft is reused, not piled up")
        XCTAssertEqual(parts.store.summaries().count, 1)
        controller.onDisappear()
    }
}
