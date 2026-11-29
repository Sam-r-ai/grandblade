import XCTest
import AVFoundation
import SwiftData
@testable import GrandBlade
import GrandBladeCore

/// A VideoOps whose merge never finishes on its own (it waits until cancelled), so the cancel
/// path can be tested deterministically.
private struct SlowMergeOps: VideoOps {
    let real = AVVideoOps()

    func durationMs(of url: URL) async throws -> Int { try await real.durationMs(of: url) }
    func trim(_ url: URL, startMs: Int, endMs: Int, to output: URL) async throws {
        try await real.trim(url, startMs: startMs, endMs: endMs, to: output)
    }
    func merge(_ clips: [ClipRange], to output: URL, progress: @escaping (Double) -> Void) async throws {
        try? Data("partial".utf8).write(to: output)
        progress(0.3)
        try await Task.sleep(nanoseconds: 120_000_000_000)
    }
    func extractAudio(from url: URL, to output: URL) async throws {
        try await real.extractAudio(from: url, to: output)
    }
    func thumbnail(of url: URL, atMs: Int, to output: URL, maxDimension: Int) async throws {
        try await real.thumbnail(of: url, atMs: atMs, to: output, maxDimension: maxDimension)
    }
    func makePlayerItem(_ clips: [ClipRange]) async throws -> AVPlayerItem {
        try await real.makePlayerItem(clips)
    }
}

@MainActor
final class ExportFlowTests: XCTestCase {
    private struct Parts {
        let controller: RecordController
        let saver: FakePhotoSaver
        let store: ProjectStore
    }

    private func makeParts(videoOps: (any VideoOps)? = nil, autoSave: Bool? = nil,
                           freeBytes: (() -> Int64)? = nil) throws -> Parts {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let saver = FakePhotoSaver()
        let suite = "grandblade.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? UserDefaults.standard
        if let autoSave = autoSave {
            defaults.set(autoSave, forKey: "export.autoSaveToPhotos")
        }
        let store = ProjectStore(context: ModelContext(container), documentsURL: root)
        let controller = RecordController(engine: FakeCaptureEngine(),
                                          photoSaver: saver,
                                          lightStore: LightSettingsStore(defaults: defaults),
                                          brightness: BrightnessController(screen: FakeScreen(brightness: 0.4)),
                                          projects: store,
                                          skipPermissions: true,
                                          freeBytes: freeBytes ?? { 50_000_000_000 },
                                          videoOps: videoOps ?? AVVideoOps(),
                                          exportDefaults: defaults)
        return Parts(controller: controller, saver: saver, store: store)
    }

    private func recordSegment(_ controller: RecordController, seconds: Double, expected: Int) async throws {
        controller.toggleRecord()
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        controller.toggleRecord()
        let done = await TestSupport.waitUntil(timeout: 20) {
            controller.machine.segments.count == expected && !controller.isRecording
        }
        XCTAssertTrue(done)
    }

    private func recordAndFinish(_ controller: RecordController, clips: Int) async throws {
        await controller.start()
        for index in 1...clips {
            try await recordSegment(controller, seconds: 0.9, expected: index)
        }
        controller.finish()
        XCTAssertEqual(controller.machine.phase, .review)
    }

    func testEditThenExportFinishesTheProject() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 3)
        let projectId = controller.projectId
        let folder = controller.projectURL

        // Delete the middle clip: its row and file are gone.
        let deleted = controller.machine.segments[1]
        controller.deleteSegment(id: deleted.id)
        XCTAssertEqual(controller.machine.segments.count, 2)
        XCTAssertEqual(controller.machine.segments.map { $0.order }, [0, 1])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent(deleted.fileName).path))
        XCTAssertEqual(parts.store.segments().count, 2)

        // Trim the first clip and persist it.
        let first = controller.machine.segments[0]
        controller.trimSegment(id: first.id, startMs: 200, endMs: first.durationMs - 200)
        XCTAssertEqual(controller.machine.segments[0].trimStartMs, 200)
        XCTAssertEqual(parts.store.segments()[0].trimStartMs, 200)

        // Move it later: persisted order follows.
        controller.moveSegment(from: 0, to: 1)
        XCTAssertEqual(controller.machine.segments.last?.id, first.id)
        XCTAssertEqual(parts.store.segments().last?.id, first.id)

        let planMs = ExportPlan.totalMs(for: controller.machine.segments)
        controller.startExport()
        XCTAssertTrue(controller.machine.phase != .review)
        let finished = await TestSupport.waitUntil(timeout: 90) { controller.machine.phase == .finished }
        XCTAssertTrue(finished)

        let summary = parts.store.summaries().first { $0.id == projectId }
        XCTAssertEqual(summary?.status, .finished)
        XCTAssertGreaterThan(summary?.sizeBytes ?? 0, 0)
        XCTAssertEqual(Double(summary?.durationMs ?? 0), Double(planMs), accuracy: 150)
        XCTAssertEqual(summary?.savedToPhotos, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.mp4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("thumb.jpg").path))
        XCTAssertEqual(parts.saver.savedURLs.map { $0.lastPathComponent }, ["export.mp4"])
        XCTAssertEqual(controller.finishedExport?.savedToPhotos, true)

        // The next Camera session is a fresh draft; the finished project is never recorded into again.
        XCTAssertNotEqual(controller.projectId, projectId)
        XCTAssertEqual(parts.store.segments().count, 0)
        controller.leaveFinished()
        XCTAssertEqual(controller.machine.phase, .idle)
        XCTAssertNil(controller.finishedExport)
        controller.onDisappear()
    }

    func testAutoSaveOffDoesNotTouchPhotos() async throws {
        let parts = try makeParts(autoSave: false)
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 1)
        controller.startExport()
        let finished = await TestSupport.waitUntil(timeout: 90) { controller.machine.phase == .finished }
        XCTAssertTrue(finished)
        XCTAssertTrue(parts.saver.savedURLs.isEmpty)
        XCTAssertEqual(controller.finishedExport?.savedToPhotos, false)
        XCTAssertEqual(parts.store.summaries().filter { $0.status == .finished }.first?.savedToPhotos, false)
        controller.onDisappear()
    }

    func testCancelExportReturnsToReviewWithClipsIntact() async throws {
        let parts = try makeParts(videoOps: SlowMergeOps())
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 2)
        let folder = controller.projectURL
        let names = controller.machine.segments.map { $0.fileName }

        controller.startExport()
        let exporting = await TestSupport.waitUntil(timeout: 10) {
            if case .exporting(let progress) = controller.machine.phase { return progress > 0 }
            return false
        }
        XCTAssertTrue(exporting)

        controller.cancelExport()
        XCTAssertEqual(controller.machine.phase, .review)
        XCTAssertEqual(controller.machine.segments.map { $0.fileName }, names)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.mp4").path))
        for name in names {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path))
        }
        XCTAssertEqual(parts.store.segments().count, 2)
        XCTAssertNil(controller.finishedExport)
        XCTAssertEqual(parts.store.summaries().filter { $0.status == .finished }.count, 0)
        XCTAssertTrue(parts.saver.savedURLs.isEmpty)

        // The late failure of the cancelled task must not change anything.
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(controller.machine.phase, .review)
        controller.onDisappear()
    }

    func testDeletingTheLastClipLeavesReviewForAnEmptyCamera() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 1)
        XCTAssertTrue(controller.reviewVisible)
        controller.deleteSegment(id: controller.machine.segments[0].id)
        XCTAssertEqual(controller.machine.phase, .idle)
        XCTAssertFalse(controller.reviewVisible)
        XCTAssertEqual(parts.store.segments().count, 0)
        controller.onDisappear()
    }

    func testPlayerItemMatchesThePlan() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 2)
        let first = controller.machine.segments[0]
        controller.trimSegment(id: first.id, startMs: 100, endMs: first.durationMs - 100)
        let item = try await controller.makePlayerItem()
        let seconds = try await item.asset.load(.duration).seconds
        XCTAssertEqual(seconds * 1000, Double(ExportPlan.totalMs(for: controller.machine.segments)), accuracy: 150)
        controller.onDisappear()
    }

    // MARK: M2 fix pass

    func testCompositionSegmentsFollowReorderAndTrims() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 3)
        let originals = controller.machine.segments
        controller.trimSegment(id: originals[0].id, startMs: 100, endMs: originals[0].durationMs - 150)
        controller.moveSegment(from: 0, to: 2)   // order is now clip 2, clip 3, clip 1
        controller.trimSegment(id: originals[2].id, startMs: 0, endMs: originals[2].durationMs - 200)

        let spans = ExportPlan.spans(for: controller.machine.segments)
        XCTAssertEqual(spans.map { $0.fileName },
                       [originals[1].fileName, originals[2].fileName, originals[0].fileName])

        let built = try await AVVideoOps().buildComposition(controller.clipRanges(), forExport: false)
        let segments = try XCTUnwrap(built.composition.tracks(withMediaType: .video)[0].segments)
        XCTAssertEqual(segments.count, spans.count)
        var cursor = 0.0
        for (segment, span) in zip(segments, spans) {
            XCTAssertEqual(segment.sourceURL?.lastPathComponent, span.fileName)
            XCTAssertEqual(segment.timeMapping.source.start.seconds, Double(span.startMs) / 1000, accuracy: 0.12)
            XCTAssertEqual(segment.timeMapping.source.duration.seconds, Double(span.durationMs) / 1000, accuracy: 0.12)
            XCTAssertEqual(segment.timeMapping.target.start.seconds, cursor, accuracy: 0.05)
            cursor += segment.timeMapping.target.duration.seconds
        }
        // The preview item leaves the color properties unset; the export sets them.
        XCTAssertNil(built.videoComposition.colorPrimaries)
        let exportBuilt = try await AVVideoOps().buildComposition(controller.clipRanges(), forExport: true)
        XCTAssertEqual(exportBuilt.videoComposition.colorPrimaries, AVVideoColorPrimaries_ITU_R_709_2)
        controller.onDisappear()
    }

    func testExportStillPlaysAfterRawClipCleanup() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 2)
        let projectId = controller.projectId
        controller.startExport()
        let finished = await TestSupport.waitUntil(timeout: 90) { controller.machine.phase == .finished }
        XCTAssertTrue(finished)

        let freed = parts.store.removeRawClips(projectId: projectId)
        XCTAssertGreaterThan(freed, 0)
        let summary = parts.store.summaries().first { $0.id == projectId }
        let asset = AVURLAsset(url: parts.store.exportURL(projectId: projectId))
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds * 1000, Double(summary?.durationMs ?? -1), accuracy: 100)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: parts.store.folderURL(projectId: projectId).appendingPathComponent("export.tmp.mp4").path))
        controller.onDisappear()
    }

    func testLowFreeSpaceRefusesTheExport() async throws {
        let space = FreeSpaceBox()
        let parts = try makeParts(freeBytes: { space.bytes })
        try await recordAndFinish(controller, clips: 1)
        space.bytes = 100_000_000
        try await recordAndFinish(controller, clips: 1)
        controller.startExport()
        XCTAssertEqual(controller.machine.phase, .review)
        XCTAssertEqual(controller.toast, "Not enough free space to export.")
        controller.onDisappear()
    }

    func testLeavingTheScreenStopsTheExportAndSaysSoOnReturn() async throws {
        let parts = try makeParts(videoOps: SlowMergeOps())
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 1)
        let folder = controller.projectURL
        controller.startExport()
        let exporting = await TestSupport.waitUntil(timeout: 10) {
            if case .exporting(let progress) = controller.machine.phase { return progress > 0 }
            return false
        }
        XCTAssertTrue(exporting)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.tmp.mp4").path))

        controller.scenePhaseChanged(.background)
        XCTAssertEqual(controller.machine.phase, .review)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.tmp.mp4").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.mp4").path))
        XCTAssertEqual(controller.machine.segments.count, 1)

        controller.scenePhaseChanged(.active)
        XCTAssertEqual(controller.toast, "Export stopped because Grand Blade left the screen. Tap Export to try again.")
        controller.onDisappear()
    }

    func testAnExportThatMeasuresZeroLengthFails() async throws {
        let parts = try makeParts(videoOps: ZeroLengthOps())
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 1)
        let folder = controller.projectURL
        controller.startExport()
        let failed = await TestSupport.waitUntil(timeout: 30) { controller.toast?.hasPrefix("Export failed (") == true }
        XCTAssertTrue(failed, "toast was \(controller.toast ?? "nil")")
        XCTAssertEqual(controller.machine.phase, .review)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.mp4").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.tmp.mp4").path))
        XCTAssertEqual(parts.store.summaries().filter { $0.status == .finished }.count, 0)
        controller.onDisappear()
    }

    func testSecondSaveToPhotosWhileOneIsRunningIsIgnored() async throws {
        let parts = try makeParts()
        let controller = parts.controller
        try await recordAndFinish(controller, clips: 1)
        let projectId = controller.projectId
        controller.startExport()
        let finished = await TestSupport.waitUntil(timeout: 90) { controller.machine.phase == .finished }
        XCTAssertTrue(finished)
        XCTAssertEqual(parts.saver.savedURLs.count, 1, "auto-save on export")
        controller.saveProjectToPhotos(projectId)
        controller.saveProjectToPhotos(projectId)
        XCTAssertTrue(controller.savingProjectIds.contains(projectId))
        let done = await TestSupport.waitUntil(timeout: 10) { controller.savingProjectIds.isEmpty }
        XCTAssertTrue(done)
        XCTAssertEqual(parts.saver.savedURLs.count, 2, "two quick taps save once")
        controller.onDisappear()
    }
}

/// Measures every export as zero length.
private struct ZeroLengthOps: VideoOps {
    let real = AVVideoOps()

    func durationMs(of url: URL) async throws -> Int { 0 }
    func trim(_ url: URL, startMs: Int, endMs: Int, to output: URL) async throws {
        try await real.trim(url, startMs: startMs, endMs: endMs, to: output)
    }
    func merge(_ clips: [ClipRange], to output: URL, progress: @escaping (Double) -> Void) async throws {
        try Data("empty".utf8).write(to: output)
        progress(1)
    }
    func extractAudio(from url: URL, to output: URL) async throws {
        try await real.extractAudio(from: url, to: output)
    }
    func thumbnail(of url: URL, atMs: Int, to output: URL, maxDimension: Int) async throws {}
    func makePlayerItem(_ clips: [ClipRange]) async throws -> AVPlayerItem {
        try await real.makePlayerItem(clips)
    }
}

/// Lets a test change the free space the controller sees after recording.
private final class FreeSpaceBox {
    var bytes: Int64 = 50_000_000_000
}
