import XCTest
import SwiftData
@testable import GrandBlade
import GrandBladeCore

/// M2: several drafts and finished projects in one store.
@MainActor
final class ProjectStoreLibraryTests: XCTestCase {
    private func writeDummyFile(_ name: String, in folder: URL) {
        try? Data("clip".utf8).write(to: folder.appendingPathComponent(name))
    }

    private func writeBytes(_ count: Int, _ name: String, in folder: URL) {
        try? Data(repeating: 7, count: count).write(to: folder.appendingPathComponent(name))
    }

    private func info(_ order: Int, _ index: Int, ms: Int = 1000) -> SegmentInfo {
        return SegmentInfo(order: order,
                           fileName: ProjectFiles.segmentFileName(index: index),
                           durationMs: ms,
                           camera: .front)
    }

    private func makeStore(root: URL? = nil, container: ModelContainer? = nil) throws -> ProjectStore {
        let box = try container ?? Persistence.makeInMemoryContainer()
        return ProjectStore(context: ModelContext(box), documentsURL: root ?? TestSupport.tempDirectory())
    }

    /// Makes the store's current project finished (two raw clips, an export, a thumbnail),
    /// then moves the store to a fresh draft. Returns the finished project's id.
    private func makeFinishedProject(_ store: ProjectStore) -> UUID {
        let id = store.projectId
        for index in 1...2 {
            let name = ProjectFiles.segmentFileName(index: index)
            writeBytes(1000, name, in: store.projectURL)
            writeBytes(50, "thumb_seg_\(index).jpg", in: store.projectURL)
            store.addSegment(info(index - 1, index))
        }
        writeBytes(400, "export.mp4", in: store.projectURL)
        writeBytes(30, "thumb.jpg", in: store.projectURL)
        store.markFinished(exportFile: "export.mp4", durationMs: 2000, sizeBytes: 400)
        store.startNewDraft()
        return id
    }

    func testDefaultTitleIsAReadableDateTime() throws {
        let title = ProjectStore.defaultTitle(for: Date(timeIntervalSince1970: 1_700_000_000))
        let pattern = "^Video, [A-Z][a-z]{2} [0-9]{1,2}, [0-9]{1,2}:[0-9]{2}.(AM|PM)$"
        XCTAssertNotNil(title.range(of: pattern, options: .regularExpression), title)
        let store = try makeStore()
        XCTAssertTrue(store.project.title.hasPrefix("Video, "))
    }

    func testDraftsAreListedNewestFirstAndBlankOnesAreHidden() throws {
        let store = try makeStore()
        let first = store.projectId
        XCTAssertEqual(store.libraryItems(status: .draft).count, 0, "a blank draft is not listed")

        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))
        store.startNewDraft()
        let second = store.projectId
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(store.libraryItems(status: .draft).map { $0.id }, [first])

        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))
        XCTAssertEqual(store.libraryItems(status: .draft).map { $0.id }, [second, first])

        XCTAssertTrue(store.openProject(id: first))
        XCTAssertEqual(store.projectId, first)
        XCTAssertEqual(store.segments().count, 1)
        XCTAssertFalse(store.openProject(id: UUID()))
        XCTAssertEqual(store.projectId, first)
    }

    func testOpeningAnotherProjectDeletesTheBlankDraftItLeaves() throws {
        let store = try makeStore()
        let first = store.projectId
        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))
        store.startNewDraft()
        let blank = store.projectId
        let blankFolder = store.projectURL

        XCTAssertTrue(store.openProject(id: first))
        XCTAssertFalse(FileManager.default.fileExists(atPath: blankFolder.path))
        XCTAssertFalse(store.summaries().contains { $0.id == blank })
    }

    func testStartNewDraftReusesABlankDraft() throws {
        let store = try makeStore()
        let id = store.projectId
        store.startNewDraft()
        XCTAssertEqual(store.projectId, id)
        XCTAssertEqual(store.summaries().count, 1)
    }

    func testFinishedRenameSavedFlagAndDeletePersistAcrossANewStore() throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = try makeStore(root: root, container: container)
        let id = makeFinishedProject(store)
        XCTAssertNotEqual(store.projectId, id, "a fresh draft follows the finished project")

        store.setSavedToPhotos(true, projectId: id)
        XCTAssertTrue(store.rename(projectId: id, to: "  My video  "))
        XCTAssertFalse(store.rename(projectId: id, to: "   "))
        XCTAssertFalse(store.rename(projectId: id, to: ""))
        XCTAssertFalse(store.rename(projectId: UUID(), to: "Nope"))

        let reopened = try makeStore(root: root, container: container)
        let finished = reopened.libraryItems(status: .finished)
        XCTAssertEqual(finished.count, 1)
        XCTAssertEqual(finished[0].id, id)
        XCTAssertEqual(finished[0].title, "My video")
        XCTAssertEqual(finished[0].durationMs, 2000)
        XCTAssertEqual(finished[0].sizeBytes, 400)
        XCTAssertTrue(finished[0].savedToPhotos)
        XCTAssertTrue(finished[0].exportExists)
        XCTAssertTrue(finished[0].rawClipsKept)
        XCTAssertNotEqual(reopened.projectId, id, "the app opens on a draft, never a finished project")

        let folder = reopened.folderURL(projectId: id)
        reopened.deleteProject(id: id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(reopened.libraryItems(status: .finished).count, 0)
    }

    func testUpdateSegmentPersistsOrderAndTrimThroughANewStore() throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = try makeStore(root: root, container: container)
        var one = info(0, 1, ms: 3000)
        var two = info(1, 2, ms: 3000)
        for item in [one, two] {
            writeDummyFile(item.fileName, in: store.projectURL)
            store.addSegment(item)
        }
        one.order = 1
        one.trimStartMs = 250
        one.trimEndMs = 2500
        two.order = 0
        store.updateSegment(one)
        store.updateSegment(two)

        let reopened = try makeStore(root: root, container: container)
        let rows = reopened.segments()
        XCTAssertEqual(rows.map { $0.id }, [two.id, one.id])
        XCTAssertEqual(rows[1].trimStartMs, 250)
        XCTAssertEqual(rows[1].trimEndMs, 2500)
        XCTAssertEqual(rows[0].trimEndMs, 3000)
    }

    func testCleanupRemovesRawClipsButKeepsTheExport() throws {
        let store = try makeStore()
        let id = makeFinishedProject(store)
        let folder = store.folderURL(projectId: id)

        let before = store.summaries().first { $0.id == id }
        XCTAssertEqual(before?.reclaimableBytes, 2000)
        XCTAssertEqual(store.reclaimableBytes(), 2000)

        let freed = store.removeRawClips(projectId: id)
        XCTAssertEqual(freed, 2000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("seg_1.mov").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("seg_2.mov").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("thumb_seg_1.jpg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("export.mp4").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("thumb.jpg").path))
        XCTAssertEqual(store.segments(ofProject: id).count, 0)
        let after = store.summaries().first { $0.id == id }
        XCTAssertEqual(after?.status, .finished)
        XCTAssertEqual(after?.rawClipsKept, false)
        XCTAssertEqual(after?.reclaimableBytes, 0)
        XCTAssertEqual(store.reclaimableBytes(), 0)
    }

    func testCleanupIsRefusedForDraftsAndForMissingExports() throws {
        let store = try makeStore()

        // A draft, even one with an export file lying around.
        let draftId = store.projectId
        writeBytes(500, "seg_1.mov", in: store.projectURL)
        writeBytes(500, "export.mp4", in: store.projectURL)
        store.addSegment(info(0, 1))
        XCTAssertEqual(store.removeRawClips(projectId: draftId), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.projectURL.appendingPathComponent("seg_1.mov").path))
        XCTAssertEqual(store.segments().count, 1)

        // A finished project whose export file is gone.
        store.markFinished(exportFile: "export.mp4", durationMs: 1000, sizeBytes: 500)
        try FileManager.default.removeItem(at: store.projectURL.appendingPathComponent("export.mp4"))
        XCTAssertEqual(store.removeRawClips(projectId: draftId), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.projectURL.appendingPathComponent("seg_1.mov").path))
        XCTAssertEqual(store.summaries().first { $0.id == draftId }?.reclaimableBytes, 0)
    }

    func testSizesCountTheProjectFolders() throws {
        let store = try makeStore()
        writeBytes(1234, "seg_1.mov", in: store.projectURL)
        XCTAssertEqual(store.folderSize(projectId: store.projectId), 1234)
        XCTAssertEqual(store.totalSize(), 1234)
    }

    // MARK: M2 fix pass

    func testRelaunchReopensTheDraftTheUserResumed() throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let defaults = UserDefaults(suiteName: "grandblade.tests.\(UUID().uuidString)") ?? .standard
        let store = ProjectStore(context: ModelContext(container), documentsURL: root, defaults: defaults)
        let older = store.projectId
        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))
        store.startNewDraft()
        let newer = store.projectId
        XCTAssertNotEqual(older, newer)
        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))

        // The user resumes the older draft, then the app is relaunched.
        XCTAssertTrue(store.openProject(id: older))
        let relaunched = ProjectStore(context: ModelContext(container), documentsURL: root, defaults: defaults)
        XCTAssertEqual(relaunched.projectId, older)

        // With nothing remembered, the newest draft opens as before.
        let fresh = UserDefaults(suiteName: "grandblade.tests.\(UUID().uuidString)") ?? .standard
        let fallback = ProjectStore(context: ModelContext(container), documentsURL: root, defaults: fresh)
        XCTAssertEqual(fallback.projectId, newer)

        // A remembered project that is no longer a draft is ignored.
        fresh.set(UUID().uuidString, forKey: ProjectStore.currentIdKey)
        let unknown = ProjectStore(context: ModelContext(container), documentsURL: root, defaults: fresh)
        XCTAssertEqual(unknown.projectId, newer)
    }

    func testRenameCapsTheTitleAtOneHundredCharacters() throws {
        let store = try makeStore()
        XCTAssertTrue(store.rename(projectId: store.projectId, to: "  " + String(repeating: "x", count: 150) + "  "))
        XCTAssertEqual(store.project.title.count, 100)
        XCTAssertFalse(store.rename(projectId: store.projectId, to: "   "))
        XCTAssertEqual(store.project.title.count, 100)
    }

    func testReconcileDeletesALeftoverExportTemp() async throws {
        let store = try makeStore()
        writeBytes(100, ProjectFiles.exportTempFileName, in: store.projectURL)
        await store.reconcile()
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: store.projectURL.appendingPathComponent(ProjectFiles.exportTempFileName).path))
    }

    func testLoadLibraryDerivesTotalsFromOnePass() async throws {
        let store = try makeStore()
        let id = makeFinishedProject(store)
        let snapshot = await store.loadLibrary()
        XCTAssertEqual(snapshot.items(status: .finished).map { $0.id }, [id])
        XCTAssertEqual(snapshot.reclaimableBytes, 2000)
        XCTAssertEqual(snapshot.usedBytes, store.totalSize())
    }
}
