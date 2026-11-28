import Foundation
import Observation
import SwiftUI
import UIKit
import GrandBladeCore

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
    var showDiscardCard: Bool = false
    var showLightPanel: Bool = false

    let engine: any CaptureEngine

    // MARK: Not observed

    @ObservationIgnored private let photoSaver: any PhotoSaving
    @ObservationIgnored private let lightStore: LightSettingsStore
    @ObservationIgnored private let brightness: BrightnessController
    @ObservationIgnored private let projects: ProjectStore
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
         storageCheckInterval: TimeInterval = 5) {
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

        startConsumers()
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

    /// Discarding is only possible when nothing is being captured.
    var canDiscard: Bool {
        return machine.phase == .idle || machine.phase == .paused
    }

    /// Close (discard draft) needs something to discard and nothing being captured.
    var canClose: Bool { canDiscard && segmentCount > 0 }

    var canChangeTimer: Bool {
        return countdownSecondsLeft == nil && !machine.isRecording
    }

    var canFlip: Bool { machine.canFlip && !isFlipping }

    var isInReview: Bool { machine.phase == .review }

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
            if cameraVisible {
                UIApplication.shared.isIdleTimerDisabled = true
                if engineReady {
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

    func requestDiscard() {
        guard canDiscard, segmentCount > 0 else { return }
        showDiscardCard = true
    }

    func confirmDiscard() {
        showDiscardCard = false
        perform(machine.discardAll())
        projects.discardDraft()
        machine.restore(segments: [], camera: machine.camera)
    }

    func finish() {
        perform(machine.finish())
    }

    func returnToCamera() {
        guard machine.phase == .review else { return }
        perform(machine.returnToCamera())
    }

    /// Placeholder for the M1 review sheet: puts every clip in Photos.
    func saveAllToPhotos() {
        let urls = machine.segments.map { projectURL.appendingPathComponent($0.fileName) }
        let saver = photoSaver
        Task {
            var saved = 0
            for url in urls {
                do {
                    try await saver.saveVideo(at: url)
                    saved += 1
                } catch {
                    continue
                }
            }
            if saved == urls.count {
                self.showToast(saved == 1 ? "Saved 1 clip to Photos" : "Saved \(saved) clips to Photos")
            } else {
                self.showToast("Could not save to Photos")
            }
        }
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
            case .saveSegment(let segment):
                projects.addSegment(segment)
            case .removeSegment(let id):
                projects.removeSegment(id: id)
            case .switchCamera:
                startFlip()
            case .warnLowStorage:
                showToast("Storage is running low")
            case .refuseLowStorage:
                showToast("Not enough storage to record")
            case .discardedTooShort:
                showToast("Too short, not saved")
            default:
                break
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
        case .segmentFailed(let url, _):
            perform(machine.captureFailed(fileName: url.lastPathComponent))
            showToast("Recording failed")
            endFinalizeBackgroundTask()
        case .interruptionBegan:
            interruptCapture()
        case .interruptionEnded:
            break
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
