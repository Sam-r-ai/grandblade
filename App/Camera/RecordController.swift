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

/// Single owner of the Camera screen's state. RecorderMachine decides; this class executes.
@Observable
@MainActor
final class RecordController {
    // MARK: Observed state

    private(set) var machine: RecorderMachine
    var lightSettings: LightSettings
    private(set) var toast: String?
    private(set) var permission: CameraPermission = .checking
    private(set) var savedCount: Int = 0
    private(set) var cameraPosition: CameraPosition = .front
    private(set) var torchOn: Bool = false
    private(set) var audioLevel: Double = 0
    private(set) var engineError: String?

    let projectId: UUID
    let projectURL: URL
    let engine: any CaptureEngine

    // MARK: Not observed

    @ObservationIgnored private let photoSaver: any PhotoSaving
    @ObservationIgnored private let store: LightSettingsStore
    @ObservationIgnored private let brightness: BrightnessController
    @ObservationIgnored private let skipPermissions: Bool
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var levelTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var engineReady = false
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var cameraVisible = false
    @ObservationIgnored private var sceneIsActive = true

    init(engine: any CaptureEngine,
         photoSaver: any PhotoSaving,
         store: LightSettingsStore,
         brightness: BrightnessController,
         documentsURL: URL? = nil,
         skipPermissions: Bool = false) {
        self.engine = engine
        self.photoSaver = photoSaver
        self.store = store
        self.brightness = brightness
        self.skipPermissions = skipPermissions
        self.machine = RecorderMachine(camera: .front)
        self.lightSettings = store.load()

        let id = UUID()
        self.projectId = id
        let docs = documentsURL ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent(ProjectFiles.folderPath(projectId: id), isDirectory: true)
        self.projectURL = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        startConsumers()
    }

    // MARK: Derived

    var isRecording: Bool { machine.isRecording }

    /// The ring is drawn only for the front camera with the light on.
    var ringVisible: Bool { lightSettings.isOn && cameraPosition == .front }

    /// What the light button shows: the ring on the front camera, the torch on the back.
    var isLightOn: Bool { cameraPosition == .front ? lightSettings.isOn : torchOn }

    nonisolated static func monotonicMs() -> Int64 {
        return Int64(ProcessInfo.processInfo.systemUptime * 1000)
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
            sceneIsActive = false
            if machine.isRecording {
                perform(machine.interrupted())
            }
            brightness.restore()
        case .background:
            sceneIsActive = false
            if machine.isRecording {
                perform(machine.interrupted())
            }
            brightness.restore()
            if engineReady {
                engine.stop()
            }
        @unknown default:
            break
        }
    }

    // MARK: Intents

    func toggleRecord() {
        guard engineReady else { return }
        let effects = machine.tapRecord(nowMs: RecordController.monotonicMs(),
                                        freeBytes: StorageInfo.freeBytes())
        perform(effects)
    }

    func toggleLight() {
        if cameraPosition == .front {
            lightSettings.isOn.toggle()
            store.save(lightSettings)
            updateBrightness()
        } else {
            torchOn.toggle()
            engine.setTorch(torchOn)
        }
    }

    func openSettings() {
        Permissions.openSettings()
    }

    // MARK: Light and brightness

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
                engine.stopSegment()
            case .deleteFile(let fileName):
                let url = projectURL.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: url)
            case .saveSegment(let segment):
                savedCount += 1
                saveToPhotos(fileName: segment.fileName)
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
    }

    private func saveToPhotos(fileName: String) {
        let url = projectURL.appendingPathComponent(fileName)
        let saver = photoSaver
        Task {
            do {
                try await saver.saveVideo(at: url)
                self.showToast("Saved to Photos")
            } catch {
                self.showToast("Could not save to Photos")
            }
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
        case .segmentFailed(let url, _):
            perform(machine.captureFailed(fileName: url.lastPathComponent))
            showToast("Recording failed")
        case .interruptionBegan:
            perform(machine.interrupted())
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
