import Foundation
import Observation
import SwiftUI
import UIKit
import AVFoundation
import os
import GrandBladeCore

private let exportLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.grandblademedia.grandblade",
                               category: "export")

/// Which Library tab is showing.
enum LibraryTab: String {
    case drafts, finished
}

/// The export the user just made, shown on the finished screen.
struct FinishedExport: Equatable {
    let projectId: UUID
    let url: URL
    let title: String
    let durationMs: Int
    let sizeBytes: Int64
    var savedToPhotos: Bool
}

enum CameraPermission: Equatable {
    case checking
    case granted
    case denied
}

/// Single owner of the Camera screen state. RecorderMachine decides; this class executes.
/// Created once at app level (D11) and handed to the screens.
@Observable
@MainActor
final class RecordController {
    // MARK: Observed state

    private(set) var machine: RecorderMachine
    var lightSettings: LightSettings
    private(set) var toast: String?
    private(set) var permission: CameraPermission = .checking
    private(set) var cameraPosition: CameraPosition = .front
    private(set) var torchOn: Bool = false
    private(set) var audioLevel: Double = 0
    private(set) var engineError: String?
    private(set) var zoomFactor: Double = 1
    private(set) var focusLocked: Bool = false
    private(set) var focusPoint: CGPoint?
    private(set) var exposureBias: Double = 0
    private(set) var isFlipping: Bool = false

    var showUndoCard: Bool = false
    var showLightPanel: Bool = false
    /// D28: the in-view microphone chooser.
    var showMicCard: Bool = false
    private(set) var micInputs: [MicInput] = []
    private(set) var micActive: MicInput?
    /// The user's saved choice (nil = Automatic).
    private(set) var micPreferredUID: String?
    /// The user's own light look (nil until saved).
    private(set) var lightMine: LightSettings?

    /// D17: the Library is a full-screen cover over the Camera.
    private(set) var showLibrary: Bool = false
    var libraryTab: LibraryTab = .drafts
    /// Bumped whenever stored projects or clips change, so the Library and Review can reload.
    private(set) var dataRevision: Int = 0
    private(set) var finishedExport: FinishedExport?
    /// False once the export has been written and only bookkeeping remains.
    private(set) var exportCancellable: Bool = true
    /// Project ids whose export is being saved to Photos right now (a second tap is ignored).
    private(set) var savingProjectIds: Set<UUID> = []

    let engine: any CaptureEngine

    // MARK: Not observed

    @ObservationIgnored private let photoSaver: any PhotoSaving
    @ObservationIgnored private let lightStore: LightSettingsStore
    @ObservationIgnored private let audio: any AudioRouting
    @ObservationIgnored private let brightness: BrightnessController
    @ObservationIgnored let projects: ProjectStore
    @ObservationIgnored let videoOps: any VideoOps
    @ObservationIgnored private let exportDefaults: UserDefaults
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var exportGeneration = 0
    /// Set when going to the background stopped a running export (D24); the notice shows on return.
    @ObservationIgnored private var exportStoppedByBackground = false
    @ObservationIgnored private var exportBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private let skipPermissions: Bool
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var levelTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var focusSquareTask: Task<Void, Never>?
    @ObservationIgnored private var storageTask: Task<Void, Never>?
    @ObservationIgnored private let freeBytes: () -> Int64
    @ObservationIgnored private let storageCheckInterval: TimeInterval
    @ObservationIgnored private var finalizeBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var finalizeTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var engineReady = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var draftLoaded = false
    @ObservationIgnored private var cameraVisible = false
    @ObservationIgnored private var sceneIsActive = true

    init(engine: any CaptureEngine,
         photoSaver: any PhotoSaving,
         lightStore: LightSettingsStore,
         brightness: BrightnessController,
         projects: ProjectStore,
         skipPermissions: Bool = false,
         freeBytes: @escaping () -> Int64 = { StorageInfo.freeBytes() },
         storageCheckInterval: TimeInterval = 5,
         videoOps: any VideoOps = AVVideoOps(),
         exportDefaults: UserDefaults = .standard,
         audio: (any AudioRouting)? = nil) {
        let audio: any AudioRouting = audio ?? FakeAudioRouting()
        self.audio = audio
        self.videoOps = videoOps
        self.exportDefaults = exportDefaults
        self.engine = engine
        self.freeBytes = freeBytes
        self.storageCheckInterval = storageCheckInterval
        self.photoSaver = photoSaver
        self.lightStore = lightStore
        self.brightness = brightness
        self.projects = projects
        self.skipPermissions = skipPermissions
        self.machine = RecorderMachine(camera: .front)
        self.lightSettings = lightStore.load()
        self.lightMine = lightStore.loadMine()
        self.micPreferredUID = audio.preferredUID

        startConsumers()
        audio.onRouteChange = { [weak self] in self?.micRouteChanged() }
        refreshMic()
    }

    // MARK: Derived

    var projectId: UUID { projects.projectId }
    var projectURL: URL { projects.projectURL }

    var isRecording: Bool { machine.isRecording }

    var segmentCount: Int { machine.segments.count }

    /// The ring is drawn only for the front camera with the light on.
    var ringVisible: Bool { lightSettings.isOn && cameraPosition == .front }

    /// What the light button shows: the ring on the front camera, the torch on the back.
    var isLightOn: Bool { cameraPosition == .front ? lightSettings.isOn : torchOn }

    var countdownSecondsLeft: Int? {
        if case .countdown(let seconds) = machine.phase {
            return seconds
        }
        return nil
    }

    var isRecordingPhase: Bool {
        if case .recording = machine.phase {
            return true
        }
        return false
    }

    var canChangeTimer: Bool {
        return countdownSecondsLeft == nil && !machine.isRecording
    }

    var canFlip: Bool { machine.canFlip && !isFlipping }

    var isInReview: Bool { machine.phase == .review }

    /// Review, the export progress and the finished screen share one full-screen cover.
    var reviewVisible: Bool {
        switch machine.phase {
        case .review, .exporting, .finished: return true
        default: return false
        }
    }

    /// While any cover is up the capture session is stopped.
    var coverUp: Bool { showLibrary || reviewVisible }

    nonisolated static func monotonicMs() -> Int64 {
        return Int64(ProcessInfo.processInfo.systemUptime * 1000)
    }

    /// Milliseconds of the take in progress (nil unless recording).
    func liveMs(nowMs: Int64) -> Int? {
        guard isRecordingPhase else { return nil }
        return max(0, machine.elapsedMs(nowMs: nowMs) - machine.totalRecordedMs)
    }

    // MARK: Lifecycle

    func start() async {
        // D23: put the audio session back exactly as it was before any preview played.
        PlaybackAudio.shared.end()
        prepareAudioForRecording()
        cameraVisible = true
        UIApplication.shared.isIdleTimerDisabled = true

        if engineReady {
            engine.start()
            updateBrightness()
            return
        }
        guard !starting else { return }
        starting = true
        defer { starting = false }

        if !draftLoaded {
            await projects.reconcile()
            machine.restore(segments: projects.segments(), camera: .front)
            draftLoaded = true
        }

        if skipPermissions {
            permission = .granted
        } else {
            let granted = await Permissions.requestCameraAndMicrophone()
            permission = granted ? .granted : .denied
        }
        guard permission == .granted else { return }

        do {
            try await engine.configure(position: .front)
            engine.setPreviewMirrored(MirrorPolicy.previewMirrored(camera: .front, userWantsMirror: true))
            engine.start()
            cameraPosition = engine.position
            engineReady = true
            engineError = nil
        } catch {
            engineError = "The camera could not be started."
        }
        updateBrightness()
    }

    func onDisappear() {
        cameraVisible = false
        UIApplication.shared.isIdleTimerDisabled = false
        if machine.isRecording {
            perform(machine.interrupted())
        }
        turnTorchOff()
        brightness.restore()
        engine.stop()
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            sceneIsActive = true
            if exportStoppedByBackground {
                exportStoppedByBackground = false
                showToast("Export stopped because Grand Blade left the screen. Tap Export to try again.")
            }
            if cameraVisible {
                UIApplication.shared.isIdleTimerDisabled = true
                if engineReady {
                    prepareAudioForRecording()
                    engine.start()
                } else if permission != .checking {
                    Task { await self.start() }
                }
            }
            updateBrightness()
        case .inactive:
            // D14: Control Center, banners and the app-switcher peek do not end a take.
            sceneIsActive = false
            brightness.restore()
        case .background:
            sceneIsActive = false
            stopExportForBackground()
            UIApplication.shared.isIdleTimerDisabled = false
            interruptCapture()
            turnTorchOff()
            brightness.restore()
            if engineReady {
                engine.stop()
            }
        @unknown default:
            break
        }
    }

    /// iOS interrupts video-composition exports when the app leaves the foreground, even inside a
    /// background task, so a running export is stopped cleanly and the user starts it again (D24).
    private func stopExportForBackground() {
        guard case .exporting = machine.phase, exportCancellable else { return }
        exportStoppedByBackground = true
        perform(machine.cancelExport())
    }

    private func turnTorchOff() {
        if torchOn {
            engine.setTorch(false)
            torchOn = false
        }
    }

    private func interruptCapture() {
        if machine.isRecording || countdownSecondsLeft != nil {
            perform(machine.interrupted())
        }
    }

    // MARK: Record, countdown, timer

    func toggleRecord() {
        guard engineReady, !isFlipping else { return }
        let effects = machine.tapRecord(nowMs: RecordController.monotonicMs(),
                                        freeBytes: freeBytes())
        perform(effects)
    }

    func flipCamera() {
        guard canFlip else { return }
        perform(machine.flip())
    }

    func cycleTimer() {
        guard canChangeTimer else { return }
        machine.countdown = machine.countdown.next
    }

    // MARK: Undo, discard, done

    func requestUndo() {
        guard machine.canUndo else { return }
        showUndoCard = true
    }

    func confirmUndo() {
        showUndoCard = false
        perform(machine.undoLast())
    }

    func finish() {
        perform(machine.finish())
    }

    func returnToCamera() {
        guard machine.phase == .review else { return }
        perform(machine.returnToCamera())
    }

    // MARK: Navigation (D17)

    /// Camera close: opens the Library; the draft is kept.
    func openLibrary(tab: LibraryTab? = nil) {
        guard !reviewVisible else { return }
        interruptCapture()
        libraryTab = tab ?? .drafts
        showLibrary = true
    }

    func closeLibrary() {
        showLibrary = false
    }

    /// Called when a cover goes up: stops the session, restores brightness and the idle timer.
    /// A take that is still finalizing is allowed to finish before the session stops.
    func coverPresented() {
        let wasFinalizing = machine.isRecording || countdownSecondsLeft != nil
        if wasFinalizing {
            interruptCapture()
        }
        cameraVisible = false
        UIApplication.shared.isIdleTimerDisabled = exportBackgroundTask != .invalid
        turnTorchOff()
        brightness.restore()
        if wasFinalizing {
            Task { [weak self] in
                for _ in 0..<100 {
                    guard let self = self, self.machine.isRecording else { break }
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                guard let self = self, !self.cameraVisible else { return }
                self.engine.stop()
            }
        } else {
            engine.stop()
        }
    }

    /// `library.newVideo`: a fresh draft on Camera (the current one stays in the Library if it has clips).
    func newVideoFromLibrary() {
        if startNewDraft() {
            showLibrary = false
        } else {
            showToast("Finishing the last clip, try again in a moment.")
        }
    }

    /// Library row or "Open draft": resumes the draft and closes the Library, unless the switch
    /// was refused (a clip is still finishing).
    func openDraftFromLibrary(_ id: UUID) {
        if !canSwitchProject {
            showToast("Finishing the last clip, try again in a moment.")
            return
        }
        if switchToProject(id) {
            showLibrary = false
        }
    }

    // MARK: Projects (M2)

    private var canSwitchProject: Bool {
        switch machine.phase {
        case .idle, .paused, .finished: return true
        default: return false
        }
    }

    /// Starts a fresh draft and loads it into the machine. A draft with clips stays in the Library.
    @discardableResult
    func startNewDraft() -> Bool {
        guard canSwitchProject else { return false }
        projects.startNewDraft()
        machine.restore(segments: projects.segments(), camera: machine.camera)
        finishedExport = nil
        dataRevision += 1
        return true
    }

    /// Restores another draft into the machine (resume from the Library, M2.8).
    @discardableResult
    func switchToProject(_ id: UUID) -> Bool {
        guard canSwitchProject else { return false }
        guard projects.openProject(id: id) else { return false }
        machine.restore(segments: projects.segments(), camera: machine.camera)
        finishedExport = nil
        dataRevision += 1
        return true
    }

    func renameProject(_ id: UUID, to title: String) -> Bool {
        let ok = projects.rename(projectId: id, to: title)
        dataRevision += 1
        return ok
    }

    func deleteProject(_ id: UUID) {
        let wasCurrent = id == projects.projectId
        projects.deleteProject(id: id)
        if wasCurrent {
            // Camera starts a fresh draft.
            machine.restore(segments: [], camera: machine.camera)
        }
        dataRevision += 1
    }

    func saveProjectToPhotos(_ id: UUID) {
        let url = projects.exportURL(projectId: id)
        guard FileManager.default.fileExists(atPath: url.path) else {
            showToast("The video file is missing")
            return
        }
        guard !savingProjectIds.contains(id) else { return }
        savingProjectIds.insert(id)
        let saver = photoSaver
        Task {
            defer { self.savingProjectIds.remove(id) }
            do {
                try await saver.saveVideo(at: url)
                self.projects.setSavedToPhotos(true, projectId: id)
                self.dataRevision += 1
                self.showToast("Saved to Photos")
            } catch {
                self.showToast("Could not save to Photos")
            }
        }
    }

    /// Removes the raw clips of every finished project (their export stays). Returns bytes freed.
    @discardableResult
    func cleanUpRawClips() -> Int64 {
        var freed: Int64 = 0
        for item in projects.summaries() where item.status == .finished {
            freed += projects.removeRawClips(projectId: item.id)
        }
        dataRevision += 1
        return freed
    }

    // MARK: Review edits (M2)

    func moveSegment(from: Int, to: Int) {
        perform(machine.moveSegment(fromIndex: from, toIndex: to))
    }

    func trimSegment(id: UUID, startMs: Int, endMs: Int) {
        perform(machine.trimSegment(id: id, startMs: startMs, endMs: endMs))
    }

    func deleteSegment(id: UUID) {
        perform(machine.deleteSegment(id: id))
    }

    func clipRanges() -> [ClipRange] {
        let folder = projects.projectURL
        return ExportPlan.spans(for: machine.segments).map {
            ClipRange(url: folder.appendingPathComponent($0.fileName), startMs: $0.startMs, endMs: $0.endMs)
        }
    }

    /// "Play all": the composition the export would produce, as a player item.
    func makePlayerItem() async throws -> AVPlayerItem {
        return try await videoOps.makePlayerItem(clipRanges())
    }

    // MARK: Export (D18)

    var exportProgress: Double {
        if case .exporting(let progress) = machine.phase { return progress }
        return 0
    }

    func startExport() {
        guard machine.phase == .review else { return }
        let totalMs = ExportPlan.totalMs(for: machine.segments)
        guard totalMs > 0 else { return }
        guard ExportSpacePolicy.hasRoom(freeBytes: freeBytes(), totalMs: totalMs) else {
            showToast("Not enough free space to export.")
            return
        }
        perform(machine.startExport())
    }

    func cancelExport() {
        guard exportCancellable else { return }
        perform(machine.cancelExport())
    }

    private func beginExport() {
        let clips = clipRanges()
        let folder = projects.projectURL
        let output = folder.appendingPathComponent(ProjectFiles.exportFileName)
        // D24: the encoder writes to a temp file; it becomes export.mp4 only after it is verified.
        let temp = folder.appendingPathComponent(ProjectFiles.exportTempFileName)
        let thumbURL = folder.appendingPathComponent(ProjectFiles.thumbnailFileName)
        let exportedId = projects.projectId
        let ops = videoOps
        exportGeneration += 1
        let generation = exportGeneration
        exportCancellable = true
        UIApplication.shared.isIdleTimerDisabled = true
        beginExportBackgroundTask()
        exportTask?.cancel()
        try? FileManager.default.removeItem(at: temp)
        exportTask = Task { [weak self] in
            do {
                try await ops.merge(clips, to: temp, progress: { value in
                    Task { @MainActor in
                        guard let self = self, self.exportGeneration == generation else { return }
                        self.machine.exportProgressed(value)
                    }
                })
                try Task.checkCancellation()
                guard let self = self, self.exportGeneration == generation else { return }
                self.exportCancellable = false
                try? await ops.thumbnail(of: temp, atMs: 1000, to: thumbURL, maxDimension: 720)
                let durationMs = (try? await ops.durationMs(of: temp)) ?? 0
                guard durationMs > 0 else { throw VideoOpsError.encodingFailed }
                let attributes = try? FileManager.default.attributesOfItem(atPath: temp.path)
                let sizeBytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                try ExportFileMover.promote(temp: temp, to: output)
                await self.finishExport(projectId: exportedId, output: output, durationMs: durationMs,
                                        sizeBytes: sizeBytes, generation: generation)
            } catch {
                // A user cancel bumps the generation first, so only real failures get here.
                guard let self = self, self.exportGeneration == generation else { return }
                let code = (error as NSError).code
                exportLog.error("export failed: \(String(describing: error), privacy: .public) (domain \((error as NSError).domain, privacy: .public) code \(code))")
                try? FileManager.default.removeItem(at: temp)
                self.exportCancellable = true
                self.endExportBackgroundTask()
                if case .exporting = self.machine.phase {
                    self.machine.exportFailed()
                    self.showToast("Export failed (\(code))")
                }
            }
        }
    }

    private func finishExport(projectId: UUID, output: URL, durationMs: Int, sizeBytes: Int64, generation: Int) async {
        let title = projects.project.title
        projects.markFinished(exportFile: ProjectFiles.exportFileName, durationMs: durationMs, sizeBytes: sizeBytes)
        let autoSave = (exportDefaults.object(forKey: "export.autoSaveToPhotos") as? Bool) ?? true
        var saved = false
        if autoSave {
            do {
                try await photoSaver.saveVideo(at: output)
                saved = true
            } catch {
                saved = false
            }
        }
        if saved {
            projects.setSavedToPhotos(true, projectId: projectId)
        }
        finishedExport = FinishedExport(projectId: projectId, url: output, title: title,
                                        durationMs: durationMs, sizeBytes: sizeBytes,
                                        savedToPhotos: saved)
        // Whatever the user picks next, the Camera uses a fresh draft: the finished project
        // is never recorded into again.
        projects.startNewDraft()
        machine.exportFinished()
        exportCancellable = true
        endExportBackgroundTask()
        dataRevision += 1
        if autoSave && !saved {
            showToast("Could not save to Photos")
        }
    }

    private func abortExportTask() {
        exportGeneration += 1
        exportTask?.cancel()
        exportTask = nil
        try? FileManager.default.removeItem(at: projects.projectURL.appendingPathComponent(ProjectFiles.exportTempFileName))
        endExportBackgroundTask()
    }

    /// Leaves the finished screen for a fresh Camera (the store already moved to a new draft).
    func leaveFinished() {
        guard machine.phase == .finished else { return }
        finishedExport = nil
        machine.restore(segments: projects.segments(), camera: machine.camera)
        dataRevision += 1
    }

    /// `export.library`: the Library on the Finished tab.
    func openFinishedInLibrary() {
        leaveFinished()
        libraryTab = .finished
        showLibrary = true
    }

    private func beginExportBackgroundTask() {
        guard exportBackgroundTask == .invalid else { return }
        exportBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "export") { [weak self] in
            Task { @MainActor in
                self?.endExportBackgroundTask()
            }
        }
    }

    private func endExportBackgroundTask() {
        if exportBackgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(exportBackgroundTask)
            exportBackgroundTask = .invalid
        }
        UIApplication.shared.isIdleTimerDisabled = cameraVisible
    }

    // MARK: Zoom, focus, exposure

    func pinchZoom(base: Double, scale: Double) {
        let range = engine.zoomRange
        applyZoom(ZoomMath.pinched(base: base, scale: scale, min: range.lowerBound, max: range.upperBound))
    }

    func cycleZoom() {
        let range = engine.zoomRange
        let next = ZoomMath.nextPreset(after: zoomFactor)
        applyZoom(ZoomMath.clamp(next, min: range.lowerBound, max: range.upperBound))
    }

    private func applyZoom(_ value: Double) {
        zoomFactor = value
        engine.setZoom(value)
    }

    func lockFocus(atPreviewPoint point: CGPoint) {
        guard engineReady else { return }
        engine.lockFocusExposure(atPreviewPoint: point)
        if !focusLocked {
            exposureBias = 0
            engine.setExposureBias(0)
        }
        focusLocked = true
        focusPoint = point
        focusSquareTask?.cancel()
        focusSquareTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if !Task.isCancelled {
                self.focusPoint = nil
            }
        }
    }

    func unlockFocus() {
        engine.unlockFocusExposure()
        clearFocusState()
        exposureBias = 0
        engine.setExposureBias(0)
    }

    private func clearFocusState() {
        focusLocked = false
        focusPoint = nil
        focusSquareTask?.cancel()
        focusSquareTask = nil
    }

    func setExposure(_ value: Double) {
        let range = exposureSliderRange
        let clamped = ExposureMath.clampBias(value, min: range.lowerBound, max: range.upperBound)
        exposureBias = clamped
        engine.setExposureBias(clamped)
    }

    /// The slider range: the UI range clamped to what the device supports.
    var exposureSliderRange: ClosedRange<Double> {
        let range = engine.exposureBiasRange
        let lower = max(ExposureMath.uiRange.lowerBound, range.lowerBound)
        let upper = min(ExposureMath.uiRange.upperBound, range.upperBound)
        return lower < upper ? lower...upper : 0...0
    }

    // MARK: Microphone (D28)

    /// Session configuration, then the pick, before the capture session runs. Never mid-take.
    private func prepareAudioForRecording() {
        guard !machine.isRecording else { return }
        audio.activateForRecording()
        audio.applyPreferredInput()
        refreshMic()
    }

    private func refreshMic() {
        micInputs = audio.inputs
        micActive = audio.activeInput
        micPreferredUID = audio.preferredUID
    }

    /// A device came or went, or media services reset. A take in progress keeps whatever iOS
    /// does (a pulled cable falls back by itself); the pick is re-applied when the take stops.
    private func micRouteChanged() {
        if !machine.isRecording {
            audio.applyPreferredInput()
        }
        refreshMic()
    }

    /// The take stopped: the pick that had to wait is applied now.
    private func applyMicAfterTake() {
        guard !machine.isRecording else { return }
        audio.applyPreferredInput()
        refreshMic()
    }

    func openMicCard() {
        refreshMic()
        showMicCard = true
    }

    /// `nil` = Automatic. Saved at once; applied now unless a take is recording, then at stop.
    func chooseMic(uid: String?) {
        audio.preferredUID = uid
        showMicCard = false
        if !machine.isRecording {
            audio.applyPreferredInput()
        }
        refreshMic()
    }

    // MARK: Light presets

    func applyLightPreset(_ preset: LightPreset) {
        updateLight { settings in settings = LightPresets.apply(preset, to: settings) }
    }

    /// The "Mine" chip: saves the current look when the slot is empty, applies it otherwise.
    func tapLightMine() {
        switch LightPresets.tapMine(saved: lightMine, current: lightSettings) {
        case .saved(let stored):
            lightMine = stored
            lightStore.saveMine(stored)
        case .applied(let next):
            updateLight { settings in settings = next }
        }
    }

    /// The small "Save" button next to a filled "Mine".
    func overwriteLightMine() {
        let stored = LightPresets.overwriteMine(current: lightSettings)
        lightMine = stored
        lightStore.saveMine(stored)
    }

    // MARK: Light and brightness

    /// Tap on the light button: the ring on the front camera, the torch on the back.
    func toggleLight() {
        if cameraPosition == .front {
            updateLight { $0.isOn.toggle() }
        } else if !engine.hasTorch {
            showToast("No light on this camera")
        } else {
            torchOn.toggle()
            engine.setTorch(torchOn)
        }
    }

    /// Changes the light settings, saves them at once and refreshes the screen brightness.
    func updateLight(_ change: (inout LightSettings) -> Void) {
        var next = lightSettings
        change(&next)
        lightSettings = next.clamped()
        lightStore.save(lightSettings)
        updateBrightness()
    }

    func openSettings() {
        Permissions.openSettings()
    }

    private func updateBrightness() {
        if ringVisible && sceneIsActive && cameraVisible {
            brightness.boost()
        } else {
            brightness.restore()
        }
    }

    // MARK: Effects

    private func perform(_ effects: [RecorderEffect]) {
        for effect in effects {
            switch effect {
            case .startCapture(let fileName):
                let url = projectURL.appendingPathComponent(fileName)
                do {
                    try engine.startSegment(url: url)
                } catch {
                    perform(machine.captureFailed(fileName: fileName))
                    showToast("Could not start recording")
                }
            case .stopCapture:
                beginFinalizeBackgroundTask()
                engine.stopSegment()
            case .deleteFile(let fileName):
                let url = projectURL.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: url)
                projects.removeThumbnailCaches(forSegmentFile: fileName)
            case .saveSegment(let segment):
                projects.addSegment(segment)
                dataRevision += 1
            case .removeSegment(let id):
                projects.removeSegment(id: id)
                dataRevision += 1
            case .updateSegment(let segment):
                projects.updateSegment(segment)
                dataRevision += 1
            case .beginExport:
                beginExport()
            case .cancelExport:
                abortExportTask()
            case .switchCamera:
                startFlip()
            case .warnLowStorage:
                showToast("Storage is running low")
            case .refuseLowStorage:
                showToast("Not enough storage to record")
            case .discardedTooShort:
                showToast("Too short, not saved")
            }
        }
        syncCountdownTask()
        syncStorageTask()
    }

    // MARK: Storage check while recording (D13)

    /// Runs exactly one repeating free-space check while a take is recording; cancels it otherwise.
    private func syncStorageTask() {
        if isRecordingPhase {
            guard storageTask == nil else { return }
            let nanoseconds = UInt64(max(0.01, storageCheckInterval) * 1_000_000_000)
            storageTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: nanoseconds)
                    guard let self = self, !Task.isCancelled else { return }
                    guard self.isRecordingPhase else { return }
                    let effects = self.machine.storageChecked(freeBytes: self.freeBytes())
                    self.perform(effects)
                    if !effects.isEmpty {
                        self.showToast("Storage is full, recording stopped")
                    }
                }
            }
        } else if let task = storageTask {
            task.cancel()
            storageTask = nil
        }
    }

    // MARK: Finalizing a segment survives a lock or background (D15)

    private func beginFinalizeBackgroundTask() {
        guard finalizeBackgroundTask == .invalid else { return }
        finalizeBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "finalize-segment") { [weak self] in
            Task { @MainActor in
                self?.endFinalizeBackgroundTask()
            }
        }
        finalizeTimeoutTask?.cancel()
        finalizeTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled {
                self?.endFinalizeBackgroundTask()
            }
        }
    }

    private func endFinalizeBackgroundTask() {
        finalizeTimeoutTask?.cancel()
        finalizeTimeoutTask = nil
        guard finalizeBackgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(finalizeBackgroundTask)
        finalizeBackgroundTask = .invalid
    }

    // MARK: Countdown ticking

    /// Runs exactly one ticking task while the machine is counting down; cancels it otherwise.
    private func syncCountdownTask() {
        if countdownSecondsLeft != nil {
            guard countdownTask == nil else { return }
            countdownTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self = self, !Task.isCancelled else { return }
                    guard self.countdownSecondsLeft != nil else { return }
                    let effects = self.machine.countdownTick(nowMs: RecordController.monotonicMs())
                    self.perform(effects)
                }
            }
        } else if let task = countdownTask {
            task.cancel()
            countdownTask = nil
        }
    }

    // MARK: Flip

    private func startFlip() {
        isFlipping = true
        let hadTorch = torchOn
        Task { [weak self] in
            guard let self = self else { return }
            if hadTorch {
                self.engine.setTorch(false)
            }
            do {
                let position = try await self.engine.flip()
                self.cameraPosition = position
                self.engine.setPreviewMirrored(MirrorPolicy.previewMirrored(camera: position, userWantsMirror: true))
                self.torchOn = false
                self.applyZoom(1)
                self.clearFocusState()
                self.exposureBias = 0
                self.updateBrightness()
            } catch {
                self.machine.restore(segments: self.machine.segments, camera: self.engine.position)
                self.showToast("Could not switch camera")
            }
            self.isFlipping = false
        }
    }

    // MARK: Engine events

    private func startConsumers() {
        let events = engine.events
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self = self else { return }
                self.handle(event)
            }
        }
        let levels = engine.audioLevels
        levelTask = Task { [weak self] in
            for await level in levels {
                guard let self = self else { return }
                self.audioLevel = AudioMeter.smoothed(previous: self.audioLevel, next: level)
            }
        }
    }

    private func handle(_ event: CaptureEvent) {
        switch event {
        case .segmentFinished(let segment):
            perform(machine.captureFinished(fileName: segment.url.lastPathComponent,
                                            durationMs: segment.durationMs))
            endFinalizeBackgroundTask()
            applyMicAfterTake()
        case .segmentFailed(let url, _):
            perform(machine.captureFailed(fileName: url.lastPathComponent))
            showToast("Recording failed")
            endFinalizeBackgroundTask()
            applyMicAfterTake()
        case .interruptionBegan:
            interruptCapture()
        case .interruptionEnded:
            // D28: the app owns the audio session and iOS deactivates it for a call or Siri. When the
            // interruption ends without the app leaving the screen (call declined from the banner),
            // no .active transition follows, so turn recording audio back on here.
            if cameraVisible && engineReady {
                prepareAudioForRecording()
            }
        case .runtimeError:
            showToast("Camera error")
        }
    }

    // MARK: Toast

    private func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled {
                self.toast = nil
            }
        }
    }
}

/// Moves a verified temp export into place (D24).
enum ExportFileMover {
    static func promote(temp: URL, to output: URL) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: output.path) {
            try manager.removeItem(at: output)
        }
        try manager.moveItem(at: temp, to: output)
    }
}
