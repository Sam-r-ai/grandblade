import Foundation
import SwiftData
import GrandBladeCore

/// One row of the Library: a draft or a finished project, ready to display.
struct ProjectSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let createdAt: Date
    let status: ProjectStatus
    let durationMs: Int
    let sizeBytes: Int64
    let savedToPhotos: Bool
    let segmentCount: Int
    let exportExists: Bool
    let rawClipsKept: Bool
    /// File name of the first clip in order (its frame is the draft's thumbnail).
    let firstSegmentFile: String?
    /// Bytes cleanup would free (finished projects with an export only).
    let reclaimableBytes: Int64
}

/// Plain values read from one project row, so the folder walking can run off the main actor.
struct ProjectRowInput: Sendable {
    let id: UUID
    let title: String
    let createdAt: Date
    let status: ProjectStatus
    let durationMs: Int
    let sizeBytes: Int64
    let savedToPhotos: Bool
    let segments: [SegmentInfo]
}

/// Everything the Library shows, computed from ONE pass over the project folders.
struct LibrarySnapshot: Sendable {
    let all: [ProjectSummary]
    let usedBytes: Int64
    let reclaimableBytes: Int64
    let freeBytes: Int64

    func items(status: ProjectStatus) -> [ProjectSummary] {
        return all.filter { $0.status == status && (status == .finished || $0.segmentCount > 0) }
    }
}

/// Owns the current project (usually a draft): its database rows and its folder in Documents,
/// and knows every other project for the Library.
/// Every change is saved immediately so a force-quit right after a stop loses nothing.
@MainActor
final class ProjectStore {
    let context: ModelContext
    let documentsURL: URL
    /// UserDefaults key holding the id of the project the Camera is on (D25).
    nonisolated static let currentIdKey = "project.currentId"

    private let videoOps: any VideoOps
    private let defaults: UserDefaults
    private(set) var project: ProjectRecord {
        didSet { rememberCurrent() }
    }

    init(context: ModelContext, documentsURL: URL, videoOps: any VideoOps = AVVideoOps(),
         defaults: UserDefaults = .standard) {
        self.context = context
        self.documentsURL = documentsURL
        self.videoOps = videoOps
        self.defaults = defaults
        if let remembered = ProjectStore.rememberedDraft(in: context, defaults: defaults) {
            self.project = remembered
        } else if let existing = ProjectStore.newestDraft(in: context) {
            self.project = existing
        } else {
            self.project = ProjectStore.makeDraft(in: context)
        }
        rememberCurrent()
        ensureFolder()
    }

    private func rememberCurrent() {
        defaults.set(project.id.uuidString, forKey: ProjectStore.currentIdKey)
    }

    /// The draft the user was last on, if it still exists and is still a draft.
    private static func rememberedDraft(in context: ModelContext, defaults: UserDefaults) -> ProjectRecord? {
        guard let text = defaults.string(forKey: currentIdKey), let id = UUID(uuidString: text) else { return nil }
        let descriptor = FetchDescriptor<ProjectRecord>()
        let all = (try? context.fetch(descriptor)) ?? []
        return all.first { $0.id == id && $0.status == ProjectStatus.draft.rawValue }
    }

    var projectId: UUID { project.id }

    var projectURL: URL {
        return ProjectStore.folderURL(documentsURL: documentsURL, projectId: project.id)
    }

    nonisolated static func folderURL(documentsURL: URL, projectId: UUID) -> URL {
        return documentsURL.appendingPathComponent(ProjectFiles.folderPath(projectId: projectId), isDirectory: true)
    }

    // MARK: Rows

    /// The current project's segments, in order.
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

    /// Persists a changed order or trim (M2).
    func updateSegment(_ info: SegmentInfo) {
        guard let record = project.segments.first(where: { $0.id == info.id }) else { return }
        record.order = info.order
        record.trimStartMs = info.trimStartMs
        record.trimEndMs = info.trimEndMs
        save()
    }

    func removeSegment(id: UUID) {
        let matches = project.segments.filter { $0.id == id }
        for record in matches {
            context.delete(record)
        }
        save()
    }

    /// Deletes the current project (rows and folder) and starts a fresh draft in a new folder.
    func discardDraft() {
        deleteProject(id: project.id)
    }

    // MARK: Multi-project (M2)

    /// Default title, e.g. "Video, Nov 28, 2:41 PM".
    static func defaultTitle(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d, h:mm a"
        return "Video, " + formatter.string(from: date)
    }

    private func allRecords() -> [ProjectRecord] {
        let descriptor = FetchDescriptor<ProjectRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    private func record(id: UUID) -> ProjectRecord? {
        return allRecords().first { $0.id == id }
    }

    /// Every project, newest first. Empty drafts are included; the Library filters them out.
    /// Walks every project folder on the calling thread; the Library uses `loadLibrary()` instead.
    func summaries() -> [ProjectSummary] {
        return ProjectStore.buildSummaries(rowInputs(), documentsURL: documentsURL)
    }

    /// Drafts with at least one clip, or finished projects; newest first.
    func libraryItems(status: ProjectStatus) -> [ProjectSummary] {
        return summaries().filter { item in
            item.status == status && (status == .finished || item.segmentCount > 0)
        }
    }

    func summary(of record: ProjectRecord) -> ProjectSummary {
        return ProjectStore.buildSummary(rowInput(of: record), documentsURL: documentsURL)
    }

    /// Cheap, database-only: no disk access.
    func rowInputs() -> [ProjectRowInput] {
        return allRecords().map { rowInput(of: $0) }
    }

    private func rowInput(of record: ProjectRecord) -> ProjectRowInput {
        return ProjectRowInput(id: record.id,
                               title: record.title,
                               createdAt: record.createdAt,
                               status: ProjectStatus(rawValue: record.status) ?? .draft,
                               durationMs: record.durationMs,
                               sizeBytes: record.sizeBytes,
                               savedToPhotos: record.savedToPhotos,
                               segments: record.segments.map { $0.info })
    }

    /// One pass over the project folders, off the main actor: summaries, totals and reclaimable
    /// bytes all derive from the same array.
    func loadLibrary() async -> LibrarySnapshot {
        let inputs = rowInputs()
        let root = documentsURL
        return await Task.detached(priority: .userInitiated) {
            let all = ProjectStore.buildSummaries(inputs, documentsURL: root)
            return LibrarySnapshot(all: all,
                                   usedBytes: ProjectStore.totalSize(documentsURL: root),
                                   reclaimableBytes: all.reduce(0) { $0 + $1.reclaimableBytes },
                                   freeBytes: StorageInfo.freeBytes())
        }.value
    }

    nonisolated static func buildSummaries(_ inputs: [ProjectRowInput], documentsURL: URL) -> [ProjectSummary] {
        return inputs.map { buildSummary($0, documentsURL: documentsURL) }
    }

    nonisolated static func buildSummary(_ input: ProjectRowInput, documentsURL: URL) -> ProjectSummary {
        let folder = folderURL(documentsURL: documentsURL, projectId: input.id)
        let exportExists = FileManager.default.fileExists(atPath: folder.appendingPathComponent(ProjectFiles.exportFileName).path)
        let raw = rawClipBytes(in: folder)
        let duration = input.status == .finished ? input.durationMs : ExportPlan.totalMs(for: input.segments)
        let size = input.status == .finished ? input.sizeBytes : directorySize(folder)
        let canClean = CleanupPolicy.canRemoveRawClips(status: input.status, exportExists: exportExists)
        return ProjectSummary(id: input.id,
                              title: input.title,
                              createdAt: input.createdAt,
                              status: input.status,
                              durationMs: duration,
                              sizeBytes: size,
                              savedToPhotos: input.savedToPhotos,
                              segmentCount: input.segments.count,
                              exportExists: exportExists,
                              rawClipsKept: raw.count > 0,
                              firstSegmentFile: input.segments.sorted { $0.order < $1.order }.first?.fileName,
                              reclaimableBytes: canClean ? raw.bytes : 0)
    }

    /// Segments of any project, in order.
    func segments(ofProject id: UUID) -> [SegmentInfo] {
        guard let target = record(id: id) else { return [] }
        return target.segments.sorted { $0.order < $1.order }.map { $0.info }
    }

    func folderURL(projectId: UUID) -> URL {
        return ProjectStore.folderURL(documentsURL: documentsURL, projectId: projectId)
    }

    func exportURL(projectId: UUID) -> URL {
        return folderURL(projectId: projectId).appendingPathComponent(ProjectFiles.exportFileName)
    }

    /// Makes another project current. Returns false if it does not exist. An empty draft that
    /// was current is deleted so switching never litters the Library with blank drafts.
    @discardableResult
    func openProject(id: UUID) -> Bool {
        guard let target = record(id: id) else { return false }
        if target.id == project.id { return true }
        let previous = project
        project = target
        if previous.status == ProjectStatus.draft.rawValue && previous.segments.isEmpty {
            removeProject(previous)
        }
        ensureFolder()
        return true
    }

    /// Makes a fresh draft current. An empty current draft is reused instead of piling up blanks.
    func startNewDraft() {
        if project.status == ProjectStatus.draft.rawValue && project.segments.isEmpty { return }
        project = ProjectStore.makeDraft(in: context)
        ensureFolder()
    }

    /// Marks the current project finished with its export.
    func markFinished(exportFile: String, durationMs: Int, sizeBytes: Int64) {
        project.status = ProjectStatus.finished.rawValue
        project.exportPath = exportFile
        project.durationMs = durationMs
        project.sizeBytes = sizeBytes
        save()
    }

    /// Records that a project's export is in Photos (the current project when `projectId` is nil).
    func setSavedToPhotos(_ saved: Bool, projectId: UUID? = nil) {
        let target: ProjectRecord
        if let projectId = projectId {
            guard let found = record(id: projectId) else { return }
            target = found
        } else {
            target = project
        }
        target.savedToPhotos = saved
        save()
    }

    /// Renames a project; the title is trimmed, capped at 100 characters and may not be empty.
    @discardableResult
    func rename(projectId: UUID, to title: String) -> Bool {
        guard let trimmed = ProjectTitle.normalized(title), let target = record(id: projectId) else { return false }
        target.title = trimmed
        save()
        return true
    }

    /// Deletes a project's rows and folder. Deleting the current project starts a fresh draft.
    func deleteProject(id: UUID) {
        guard let target = record(id: id) else { return }
        let wasCurrent = target.id == project.id
        removeProject(target)
        if wasCurrent {
            project = ProjectStore.makeDraft(in: context)
            ensureFolder()
        }
    }

    private func removeProject(_ target: ProjectRecord) {
        let folder = ProjectStore.folderURL(documentsURL: documentsURL, projectId: target.id)
        context.delete(target)
        save()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Total bytes in one project's folder.
    func folderSize(projectId: UUID) -> Int64 {
        return ProjectStore.directorySize(folderURL(projectId: projectId))
    }

    /// Total bytes in Documents/projects.
    func totalSize() -> Int64 {
        return ProjectStore.totalSize(documentsURL: documentsURL)
    }

    nonisolated static func totalSize(documentsURL: URL) -> Int64 {
        let root = documentsURL.appendingPathComponent(ProjectFiles.projectsFolderName, isDirectory: true)
        return directorySize(root)
    }

    /// Sum of the finished projects' raw clips that cleanup may remove.
    func reclaimableBytes() -> Int64 {
        return summaries().reduce(0) { $0 + $1.reclaimableBytes }
    }

    /// Removes the raw clips (seg_* files, their thumbnails and segment rows) of one finished
    /// project, keeping export.mp4 and thumb.jpg. Refused (returns 0) unless CleanupPolicy allows.
    @discardableResult
    func removeRawClips(projectId: UUID) -> Int64 {
        guard let target = record(id: projectId) else { return 0 }
        let folder = ProjectStore.folderURL(documentsURL: documentsURL, projectId: projectId)
        let status = ProjectStatus(rawValue: target.status) ?? .draft
        let exportExists = FileManager.default.fileExists(atPath: folder.appendingPathComponent(ProjectFiles.exportFileName).path)
        guard CleanupPolicy.canRemoveRawClips(status: status, exportExists: exportExists) else { return 0 }
        var freed: Int64 = 0
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where ProjectStore.isRawClipOrCache(name) {
            let url = folder.appendingPathComponent(name)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            do {
                try FileManager.default.removeItem(at: url)
                if ProjectFiles.segmentIndex(fromFileName: name) != nil {
                    freed += Int64(size)
                }
            } catch {
                continue
            }
        }
        for row in Array(target.segments) {
            context.delete(row)
        }
        save()
        return freed
    }

    /// Removes the cached thumbnails of one segment file (after a delete or undo).
    func removeThumbnailCaches(forSegmentFile fileName: String) {
        let stem = (fileName as NSString).deletingPathExtension
        let names = (try? FileManager.default.contentsOfDirectory(atPath: projectURL.path)) ?? []
        for name in names where name.hasPrefix("thumb_\(stem).") || name.hasPrefix("film_\(stem)_") {
            try? FileManager.default.removeItem(at: projectURL.appendingPathComponent(name))
        }
    }

    private nonisolated static func rawClipBytes(in folder: URL) -> (count: Int, bytes: Int64) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var count = 0
        var bytes: Int64 = 0
        for name in names where ProjectFiles.segmentIndex(fromFileName: name) != nil {
            count += 1
            let size = (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            bytes += Int64(size)
        }
        return (count, bytes)
    }

    private static func isRawClipOrCache(_ name: String) -> Bool {
        return ProjectFiles.segmentIndex(fromFileName: name) != nil
            || name.hasPrefix("thumb_seg_") || name.hasPrefix("film_seg_")
    }

    private nonisolated static func directorySize(_ url: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(at: url,
                                                          includingPropertiesForKeys: [.fileSizeKey],
                                                          options: []) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in walker {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return total
    }

    // MARK: Reconcile

    /// Makes rows and files agree after a crash or kill: rows without a file are dropped,
    /// files without a row (app killed mid-take) become segments if long enough, else are deleted.
    func reconcile() async {
        removeLeftoverExportTemps()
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

    /// A kill mid-export leaves `export.tmp.mp4` behind; it is never a real export (D24).
    private func removeLeftoverExportTemps() {
        let root = documentsURL.appendingPathComponent(ProjectFiles.projectsFolderName, isDirectory: true)
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in folders {
            let temp = root.appendingPathComponent(name, isDirectory: true)
                .appendingPathComponent(ProjectFiles.exportTempFileName)
            if FileManager.default.fileExists(atPath: temp.path) {
                try? FileManager.default.removeItem(at: temp)
            }
        }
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
        let record = ProjectRecord(title: defaultTitle())
        context.insert(record)
        try? context.save()
        return record
    }
}
