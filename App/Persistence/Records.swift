import Foundation
import SwiftData
import GrandBladeCore

/// One recording project (a draft until it is exported).
@Model
final class ProjectRecord {
    var id: UUID = UUID()
    var title: String = "Draft"
    var createdAt: Date = Date()
    var status: String = ProjectStatus.draft.rawValue
    var planId: UUID?
    var exportPath: String?
    var durationMs: Int = 0
    var sizeBytes: Int64 = 0
    var savedToPhotos: Bool = false
    var syncedAt: Date?
    var transcriptStatus: String = "none"

    @Relationship(deleteRule: .cascade, inverse: \SegmentRecord.project)
    var segments: [SegmentRecord] = []

    init(id: UUID = UUID(), title: String = "Draft", createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
    }
}

/// One recorded clip. `filePath` is the file name relative to the project folder.
@Model
final class SegmentRecord {
    var id: UUID = UUID()
    var order: Int = 0
    var filePath: String = ""
    var durationMs: Int = 0
    var trimStartMs: Int = 0
    var trimEndMs: Int = 0
    var camera: String = CameraPosition.front.rawValue
    var beatId: UUID?
    var project: ProjectRecord?

    init(info: SegmentInfo) {
        self.id = info.id
        self.order = info.order
        self.filePath = info.fileName
        self.durationMs = info.durationMs
        self.trimStartMs = info.trimStartMs
        self.trimEndMs = info.trimEndMs
        self.camera = info.camera.rawValue
        self.beatId = info.beatId
    }

    var info: SegmentInfo {
        return SegmentInfo(id: id,
                           order: order,
                           fileName: filePath,
                           durationMs: durationMs,
                           trimStartMs: trimStartMs,
                           trimEndMs: trimEndMs,
                           camera: CameraPosition(rawValue: camera) ?? .front,
                           beatId: beatId)
    }
}

enum Persistence {
    static var schema: Schema {
        return Schema([ProjectRecord.self, SegmentRecord.self])
    }

    /// A throwaway store for unit tests.
    static func makeInMemoryContainer() throws -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// A store at an explicit file URL (the UI tests' "uitest.store").
    static func makeContainer(at url: URL) throws -> ModelContainer {
        let config = ModelConfiguration(schema: schema, url: url)
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// The app's default on-disk store.
    static func makeDefaultContainer() throws -> ModelContainer {
        // The store lives in Application Support, which does not exist yet on a fresh install.
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        }
        let config = ModelConfiguration(schema: schema)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
