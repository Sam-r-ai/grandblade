import Foundation
import SwiftData
import GrandBladeCore

/// Owns the current draft project: its database rows and its folder in Documents.
/// Every change is saved immediately so a force-quit right after a stop loses nothing.
@MainActor
final class ProjectStore {
    let context: ModelContext
    let documentsURL: URL
    private let videoOps: any VideoOps
    private(set) var project: ProjectRecord

    init(context: ModelContext, documentsURL: URL, videoOps: any VideoOps = AVVideoOps()) {
        self.context = context
        self.documentsURL = documentsURL
        self.videoOps = videoOps
        if let existing = ProjectStore.newestDraft(in: context) {
            self.project = existing
        } else {
            self.project = ProjectStore.makeDraft(in: context)
        }
        ensureFolder()
    }

    var projectId: UUID { project.id }

    var projectURL: URL {
        return ProjectStore.folderURL(documentsURL: documentsURL, projectId: project.id)
    }

    static func folderURL(documentsURL: URL, projectId: UUID) -> URL {
        return documentsURL.appendingPathComponent(ProjectFiles.folderPath(projectId: projectId), isDirectory: true)
    }

    // MARK: Rows

    /// The draft's segments, in order.
    func segments() -> [SegmentInfo] {
        let sorted = project.segments.sorted { $0.order < $1.order }
        return sorted.map { $0.info }
    }

    func addSegment(_ info: SegmentInfo) {
        let record = SegmentRecord(info: info)
        context.insert(record)
        record.project = project
        save()
    }

    func removeSegment(id: UUID) {
        let matches = project.segments.filter { $0.id == id }
        for record in matches {
            context.delete(record)
        }
        save()
    }

    /// Deletes the draft (rows and folder) and starts a fresh one in a new folder.
    func discardDraft() {
        let oldFolder = projectURL
        context.delete(project)
        save()
        try? FileManager.default.removeItem(at: oldFolder)
        project = ProjectStore.makeDraft(in: context)
        ensureFolder()
    }

    // MARK: Reconcile

    /// Makes rows and files agree after a crash or kill: rows without a file are dropped,
    /// files without a row (app killed mid-take) become segments if long enough, else are deleted.
    func reconcile() async {
        let rows = segments()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectURL.path)) ?? []
        let result = DraftReconciler.reconcile(rows: rows, segmentFilesOnDisk: names)

        var orders: [UUID: Int] = [:]
        for kept in result.keep {
            orders[kept.id] = kept.order
        }
        for record in Array(project.segments) {
            if let order = orders[record.id] {
                record.order = order
            } else {
                context.delete(record)
            }
        }

        var next = result.keep.count
        for name in result.orphanFileNames {
            let url = projectURL.appendingPathComponent(name)
            var ms = 0
            do {
                ms = try await videoOps.durationMs(of: url)
            } catch {
                ms = 0
            }
            if ms >= RecorderMachine.minimumSegmentMs {
                let info = SegmentInfo(order: next, fileName: name, durationMs: ms, camera: .front)
                let record = SegmentRecord(info: info)
                context.insert(record)
                record.project = project
                next += 1
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        save()
    }

    // MARK: Helpers

    private func ensureFolder() {
        try? FileManager.default.createDirectory(at: projectURL, withIntermediateDirectories: true)
    }

    private func save() {
        try? context.save()
    }

    private static func newestDraft(in context: ModelContext) -> ProjectRecord? {
        let descriptor = FetchDescriptor<ProjectRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let all = (try? context.fetch(descriptor)) ?? []
        return all.first { $0.status == ProjectStatus.draft.rawValue }
    }

    private static func makeDraft(in context: ModelContext) -> ProjectRecord {
        let record = ProjectRecord()
        context.insert(record)
        try? context.save()
        return record
    }
}
