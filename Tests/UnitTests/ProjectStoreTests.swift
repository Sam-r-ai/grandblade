import XCTest
import SwiftData
@testable import GrandBlade
import GrandBladeCore

@MainActor
final class ProjectStoreTests: XCTestCase {
    private func writeDummyFile(_ name: String, in folder: URL) {
        try? Data("clip".utf8).write(to: folder.appendingPathComponent(name))
    }

    private func info(_ order: Int, _ index: Int, ms: Int = 1000) -> SegmentInfo {
        return SegmentInfo(order: order,
                           fileName: ProjectFiles.segmentFileName(index: index),
                           durationMs: ms,
                           camera: .front)
    }

    func testCreatesDraftWithFolder() throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = ProjectStore(context: ModelContext(container), documentsURL: root)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.projectURL.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(store.segments().count, 0)
        XCTAssertEqual(store.project.status, ProjectStatus.draft.rawValue)
    }

    func testSegmentsReloadInOrderThroughANewStore() async throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let first = ProjectStore(context: ModelContext(container), documentsURL: root)
        for index in 1...3 {
            writeDummyFile(ProjectFiles.segmentFileName(index: index), in: first.projectURL)
            first.addSegment(info(index - 1, index, ms: index * 1000))
        }

        let second = ProjectStore(context: ModelContext(container), documentsURL: root)
        XCTAssertEqual(second.projectId, first.projectId)
        await second.reconcile()
        let rows = second.segments()
        XCTAssertEqual(rows.map { $0.fileName }, ["seg_1.mov", "seg_2.mov", "seg_3.mov"])
        XCTAssertEqual(rows.map { $0.order }, [0, 1, 2])
        XCTAssertEqual(rows.map { $0.durationMs }, [1000, 2000, 3000])
    }

    func testRowWhoseFileIsGoneIsDropped() async throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = ProjectStore(context: ModelContext(container), documentsURL: root)
        for index in 1...3 {
            writeDummyFile(ProjectFiles.segmentFileName(index: index), in: store.projectURL)
            store.addSegment(info(index - 1, index))
        }
        try FileManager.default.removeItem(at: store.projectURL.appendingPathComponent("seg_2.mov"))

        let reloaded = ProjectStore(context: ModelContext(container), documentsURL: root)
        await reloaded.reconcile()
        let rows = reloaded.segments()
        XCTAssertEqual(rows.map { $0.fileName }, ["seg_1.mov", "seg_3.mov"])
        XCTAssertEqual(rows.map { $0.order }, [0, 1])
    }

    func testOrphanClipIsRecoveredAndGarbageIsDeleted() async throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = ProjectStore(context: ModelContext(container), documentsURL: root)
        writeDummyFile("seg_1.mov", in: store.projectURL)
        store.addSegment(info(0, 1))

        // An orphan that is a real clip (the app was killed mid-take) and one that is garbage.
        let clip = try await TestSupport.recordFakeClip(seconds: 0.8, name: "seg_2.mov", in: store.projectURL)
        XCTAssertGreaterThanOrEqual(clip.durationMs, RecorderMachine.minimumSegmentMs)
        writeDummyFile("seg_3.mov", in: store.projectURL)

        let reloaded = ProjectStore(context: ModelContext(container), documentsURL: root)
        await reloaded.reconcile()
        let rows = reloaded.segments()
        XCTAssertEqual(rows.map { $0.fileName }, ["seg_1.mov", "seg_2.mov"])
        XCTAssertEqual(rows.map { $0.order }, [0, 1])
        XCTAssertGreaterThanOrEqual(rows[1].durationMs, RecorderMachine.minimumSegmentMs)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reloaded.projectURL.appendingPathComponent("seg_3.mov").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: reloaded.projectURL.appendingPathComponent("seg_2.mov").path))
    }

    func testRemoveSegmentAndDiscardDraft() throws {
        let container = try Persistence.makeInMemoryContainer()
        let root = TestSupport.tempDirectory()
        let store = ProjectStore(context: ModelContext(container), documentsURL: root)
        let one = info(0, 1)
        let two = info(1, 2)
        writeDummyFile(one.fileName, in: store.projectURL)
        writeDummyFile(two.fileName, in: store.projectURL)
        store.addSegment(one)
        store.addSegment(two)

        store.removeSegment(id: two.id)
        XCTAssertEqual(store.segments().map { $0.id }, [one.id])

        let oldId = store.projectId
        let oldFolder = store.projectURL
        store.discardDraft()
        XCTAssertNotEqual(store.projectId, oldId)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldFolder.path))
        XCTAssertEqual(store.segments().count, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.projectURL.path))
    }
}
