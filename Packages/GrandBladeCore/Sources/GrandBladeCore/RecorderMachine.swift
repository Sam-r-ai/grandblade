import Foundation

/// Where the recorder is in its life cycle.
public enum RecorderPhase: Equatable, Sendable {
    case idle
    case countdown(secondsLeft: Int)
    case recording(startedAtMs: Int64)
    case stopping
    case paused
    case review
    case exporting(progress: Double)
    case finished
}

/// Something the app must do as a result of an event.
public enum RecorderEffect: Equatable, Sendable {
    case startCapture(fileName: String)
    case stopCapture
    case deleteFile(fileName: String)
    case saveSegment(SegmentInfo)
    case removeSegment(id: UUID)
    case switchCamera(to: CameraPosition)
    case warnLowStorage(freeBytes: Int64)
    case refuseLowStorage(freeBytes: Int64)
    case discardedTooShort(fileName: String, durationMs: Int)
    case beginExport
    case cancelExport
    case updateSegment(SegmentInfo)
}

/// The pure recording state machine: events in, effects out.
public struct RecorderMachine: Equatable, Sendable {
    public static let minimumSegmentMs = 300
    public private(set) var phase: RecorderPhase
    public private(set) var segments: [SegmentInfo]
    public private(set) var camera: CameraPosition
    public var countdown: CountdownOption
    public private(set) var nextSegmentIndex: Int
    public private(set) var pendingFileName: String?

    public init(camera: CameraPosition = .front, countdown: CountdownOption = .off) {
        self.phase = .idle
        self.segments = []
        self.camera = camera
        self.countdown = countdown
        self.nextSegmentIndex = 1
        self.pendingFileName = nil
    }

    public var hasSegments: Bool { !segments.isEmpty }

    public var isRecording: Bool {
        switch phase {
        case .recording, .stopping: return true
        default: return false
        }
    }

    public var canFlip: Bool {
        switch phase {
        case .idle, .paused: return true
        default: return false
        }
    }

    public var canUndo: Bool { phase == .paused && hasSegments }
    public var canFinish: Bool { phase == .paused && hasSegments }

    public var totalRecordedMs: Int { segments.reduce(0) { $0 + $1.durationMs } }

    public func elapsedMs(nowMs: Int64) -> Int {
        if case .recording(let startedAtMs) = phase {
            let live = max(0, nowMs - startedAtMs)
            return totalRecordedMs + Int(clamping: live)
        }
        return totalRecordedMs
    }

    /// Loads a saved draft.
    public mutating func restore(segments: [SegmentInfo], camera: CameraPosition) {
        let sorted = segments.enumerated()
            .sorted { a, b in
                a.element.order != b.element.order ? a.element.order < b.element.order : a.offset < b.offset
            }
            .map { $0.element }
        var renumbered = sorted
        for index in renumbered.indices { renumbered[index].order = index }
        self.segments = renumbered
        self.camera = camera
        self.nextSegmentIndex = ProjectFiles.nextSegmentIndex(existingFileNames: renumbered.map(\.fileName))
        self.pendingFileName = nil
        self.phase = renumbered.isEmpty ? .idle : .paused
    }

    // MARK: Events

    public mutating func tapRecord(nowMs: Int64, freeBytes: Int64) -> [RecorderEffect] {
        switch phase {
        case .idle, .paused:
            var effects: [RecorderEffect] = []
            switch StoragePolicy.status(freeBytes: freeBytes) {
            case .blocked: return [.refuseLowStorage(freeBytes: freeBytes)]
            case .low: effects.append(.warnLowStorage(freeBytes: freeBytes))
            case .ok: break
            }
            if countdown == .off {
                effects.append(beginRecording(nowMs: nowMs))
            } else {
                phase = .countdown(secondsLeft: countdown.rawValue)
            }
            return effects
        case .countdown:
            settleToRest()
            return []
        case .recording:
            return tapStop()
        default:
            return []
        }
    }

    public mutating func countdownTick(nowMs: Int64) -> [RecorderEffect] {
        guard case .countdown(let n) = phase else { return [] }
        if n > 1 {
            phase = .countdown(secondsLeft: n - 1)
            return []
        }
        return [beginRecording(nowMs: nowMs)]
    }

    public mutating func tapStop() -> [RecorderEffect] {
        guard case .recording = phase else { return [] }
        phase = .stopping
        return [.stopCapture]
    }

    public mutating func captureFinished(fileName: String, durationMs: Int) -> [RecorderEffect] {
        guard isRecording else { return [] }
        pendingFileName = nil
        if durationMs < Self.minimumSegmentMs {
            settleToRest()
            return [.deleteFile(fileName: fileName),
                    .discardedTooShort(fileName: fileName, durationMs: durationMs)]
        }
        let segment = SegmentInfo(order: segments.count, fileName: fileName,
                                  durationMs: durationMs, camera: camera)
        segments.append(segment)
        settleToRest()
        return [.saveSegment(segment)]
    }

    public mutating func captureFailed(fileName: String) -> [RecorderEffect] {
        guard isRecording else { return [] }
        pendingFileName = nil
        settleToRest()
        return [.deleteFile(fileName: fileName)]
    }

    public mutating func interrupted() -> [RecorderEffect] {
        switch phase {
        case .countdown:
            settleToRest()
            return []
        case .recording:
            phase = .stopping
            return [.stopCapture]
        default:
            return []
        }
    }

    /// D13: called every few seconds while recording. A take is stopped (and kept) when
    /// free space has fallen below the block threshold.
    public mutating func storageChecked(freeBytes: Int64) -> [RecorderEffect] {
        guard case .recording = phase,
              StoragePolicy.status(freeBytes: freeBytes) == .blocked else { return [] }
        phase = .stopping
        return [.refuseLowStorage(freeBytes: freeBytes), .stopCapture]
    }

    public mutating func undoLast() -> [RecorderEffect] {
        guard canUndo, let last = segments.popLast() else { return [] }
        settleToRest()
        return [.removeSegment(id: last.id), .deleteFile(fileName: last.fileName)]
    }

    public mutating func discardAll() -> [RecorderEffect] {
        switch phase {
        case .idle, .paused, .review:
            var effects: [RecorderEffect] = []
            for segment in segments {
                effects.append(.removeSegment(id: segment.id))
                effects.append(.deleteFile(fileName: segment.fileName))
            }
            segments = []
            phase = .idle
            return effects
        default:
            return []
        }
    }

    public mutating func flip() -> [RecorderEffect] {
        guard canFlip else { return [] }
        camera = camera.flipped
        return [.switchCamera(to: camera)]
    }

    public mutating func finish() -> [RecorderEffect] {
        guard canFinish else { return [] }
        phase = .review
        return []
    }

    public mutating func returnToCamera() -> [RecorderEffect] {
        guard phase == .review else { return [] }
        settleToRest()
        return []
    }

    public mutating func startExport() -> [RecorderEffect] {
        guard phase == .review else { return [] }
        phase = .exporting(progress: 0)
        return [.beginExport]
    }

    public mutating func exportProgressed(_ progress: Double) {
        guard case .exporting = phase else { return }
        let value = progress.isNaN ? 0 : min(1, max(0, progress))
        phase = .exporting(progress: value)
    }

    public mutating func exportFinished() {
        guard case .exporting = phase else { return }
        phase = .finished
    }

    public mutating func exportFailed() {
        guard case .exporting = phase else { return }
        phase = .review
    }

    public mutating func cancelExport() -> [RecorderEffect] {
        guard case .exporting = phase else { return [] }
        phase = .review
        return [.cancelExport]
    }

    // MARK: M2 review-phase edits

    public mutating func moveSegment(fromIndex: Int, toIndex: Int) -> [RecorderEffect] {
        guard phase == .review,
              segments.indices.contains(fromIndex), segments.indices.contains(toIndex),
              fromIndex != toIndex else { return [] }
        let moved = segments.remove(at: fromIndex)
        segments.insert(moved, at: toIndex)
        return renumber()
    }

    public mutating func trimSegment(id: UUID, startMs: Int, endMs: Int) -> [RecorderEffect] {
        guard phase == .review, let index = segments.firstIndex(where: { $0.id == id }) else { return [] }
        let clamped = TrimMath.clamp(startMs: startMs, endMs: endMs, durationMs: segments[index].durationMs)
        if clamped.startMs == segments[index].trimStartMs && clamped.endMs == segments[index].trimEndMs {
            return []
        }
        segments[index].trimStartMs = clamped.startMs
        segments[index].trimEndMs = clamped.endMs
        return [.updateSegment(segments[index])]
    }

    public mutating func deleteSegment(id: UUID) -> [RecorderEffect] {
        guard phase == .review, let index = segments.firstIndex(where: { $0.id == id }) else { return [] }
        let removed = segments.remove(at: index)
        var effects: [RecorderEffect] = [.removeSegment(id: removed.id), .deleteFile(fileName: removed.fileName)]
        effects.append(contentsOf: renumber())
        if segments.isEmpty { phase = .idle }
        return effects
    }

    // MARK: Helpers

    /// Renumbers `order` 0..n-1 and returns `.updateSegment` for each segment whose order changed.
    private mutating func renumber() -> [RecorderEffect] {
        var effects: [RecorderEffect] = []
        for index in segments.indices where segments[index].order != index {
            segments[index].order = index
            effects.append(.updateSegment(segments[index]))
        }
        return effects
    }

    private mutating func beginRecording(nowMs: Int64) -> RecorderEffect {
        let name = ProjectFiles.segmentFileName(index: nextSegmentIndex)
        nextSegmentIndex += 1
        pendingFileName = name
        phase = .recording(startedAtMs: nowMs)
        return .startCapture(fileName: name)
    }

    private mutating func settleToRest() {
        phase = segments.isEmpty ? .idle : .paused
    }
}
