import XCTest
import AVFoundation
import SwiftData
@testable import GrandBlade
import GrandBladeCore

/// D28 and the light presets, at the controller level.
@MainActor
final class MicRoutingTests: XCTestCase {
    /// Records what the controller asked of the audio session.
    @MainActor
    private final class SpyAudio: AudioRouting {
        var inputs: [MicInput] = [MicInput(uid: "b", name: "iPhone", kind: .builtIn),
                                  MicInput(uid: "u", name: "DJI Mic 3", kind: .usb),
                                  MicInput(uid: "a", name: "AirPods", kind: .bluetooth)]
        var activeInput: MicInput?
        var preferredUID: String?
        var onRouteChange: (() -> Void)?
        var activations = 0
        var applications = 0

        func activateForRecording() { activations += 1 }
        func applyPreferredInput() {
            applications += 1
            activeInput = MicPolicy.pick(inputs: inputs, savedUID: preferredUID)
        }
    }

    private func makeController(audio: SpyAudio, defaults: UserDefaults) throws -> RecordController {
        let box = try Persistence.makeInMemoryContainer()
        let store = ProjectStore(context: ModelContext(box), documentsURL: TestSupport.tempDirectory())
        return RecordController(engine: FakeCaptureEngine(),
                                photoSaver: FakePhotoSaver(),
                                lightStore: LightSettingsStore(defaults: defaults),
                                brightness: BrightnessController(screen: FakeScreen(brightness: 0.4)),
                                projects: store,
                                skipPermissions: true,
                                audio: audio)
    }

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "grandblade.tests.\(UUID().uuidString)") ?? UserDefaults.standard
    }

    func testStartConfiguresAudioAndPicksUsbAutomatically() async throws {
        let audio = SpyAudio()
        let controller = try makeController(audio: audio, defaults: freshDefaults())
        await controller.start()
        XCTAssertGreaterThanOrEqual(audio.activations, 1)
        XCTAssertEqual(controller.micActive?.uid, "u")
        XCTAssertNil(controller.micPreferredUID)
        controller.onDisappear()
    }

    func testChoosingBluetoothSticksAndAutomaticClearsIt() async throws {
        let audio = SpyAudio()
        let controller = try makeController(audio: audio, defaults: freshDefaults())
        await controller.start()

        controller.chooseMic(uid: "a")
        XCTAssertEqual(audio.preferredUID, "a")
        XCTAssertEqual(controller.micActive?.uid, "a")
        XCTAssertEqual(controller.micPreferredUID, "a")

        controller.chooseMic(uid: nil)
        XCTAssertNil(audio.preferredUID)
        XCTAssertEqual(controller.micActive?.uid, "u")
        controller.onDisappear()
    }

    func testRouteChangeAppliesThePolicyWhenIdle() async throws {
        let audio = SpyAudio()
        audio.inputs = [MicInput(uid: "b", name: "iPhone", kind: .builtIn)]
        let controller = try makeController(audio: audio, defaults: freshDefaults())
        await controller.start()
        XCTAssertEqual(controller.micActive?.uid, "b")

        audio.inputs.append(MicInput(uid: "u", name: "DJI Mic 3", kind: .usb))
        audio.onRouteChange?()
        XCTAssertEqual(controller.micActive?.uid, "u")
        controller.onDisappear()
    }

    func testNothingIsSwitchedMidTakeAndTheChoiceAppliesAtStop() async throws {
        let audio = SpyAudio()
        audio.inputs = [MicInput(uid: "b", name: "iPhone", kind: .builtIn),
                        MicInput(uid: "u", name: "DJI Mic 3", kind: .usb)]
        let controller = try makeController(audio: audio, defaults: freshDefaults())
        await controller.start()
        XCTAssertEqual(controller.micActive?.uid, "u")

        controller.toggleRecord()
        XCTAssertTrue(controller.isRecording)
        let before = audio.applications

        // The user picks the iPhone mic and a new route event arrives while recording.
        controller.chooseMic(uid: "b")
        audio.onRouteChange?()
        XCTAssertEqual(audio.applications, before, "no preferred-input change during a take")
        XCTAssertEqual(controller.micActive?.uid, "u")
        XCTAssertEqual(audio.preferredUID, "b", "the choice is saved at once")

        try await Task.sleep(nanoseconds: 700_000_000)
        controller.toggleRecord()
        let stopped = await TestSupport.waitUntil(timeout: 20) {
            !controller.isRecording && controller.machine.segments.count == 1
        }
        XCTAssertTrue(stopped)
        XCTAssertGreaterThan(audio.applications, before)
        XCTAssertEqual(controller.micActive?.uid, "b")
        controller.onDisappear()
    }

    func testPortTypeRawValuesMatchTheCoreMapping() {
        XCTAssertEqual(MicPolicy.kind(forPortType: AVAudioSession.Port.usbAudio.rawValue), .usb)
        XCTAssertEqual(MicPolicy.kind(forPortType: AVAudioSession.Port.headsetMic.rawValue), .wired)
        XCTAssertEqual(MicPolicy.kind(forPortType: AVAudioSession.Port.bluetoothHFP.rawValue), .bluetooth)
        XCTAssertEqual(MicPolicy.kind(forPortType: AVAudioSession.Port.builtInMic.rawValue), .builtIn)
        XCTAssertEqual(MicPolicy.kind(forPortType: AVAudioSession.Port.bluetoothA2DP.rawValue), .other)
    }

    func testFakeRoutingFollowsThePolicy() {
        let defaults = freshDefaults()
        let fake = FakeAudioRouting(defaults: defaults)
        XCTAssertEqual(fake.activeInput?.name, "iPhone")
        fake.preferredUID = FakeAudioRouting.usb.uid
        fake.applyPreferredInput()
        XCTAssertEqual(fake.activeInput?.name, "USB Mic")
        fake.preferredUID = nil
        fake.applyPreferredInput()
        XCTAssertEqual(fake.activeInput?.name, "iPhone")
    }

    // MARK: Light presets

    func testLightPresetsApplyPersistAndKeepMine() async throws {
        let defaults = freshDefaults()
        let controller = try makeController(audio: SpyAudio(), defaults: defaults)

        controller.updateLight { $0.brightness = 0.3; $0.ringInset = 0.25 }
        controller.applyLightPreset(.warm)
        XCTAssertEqual(controller.lightSettings.warmth, LightPresets.look(.warm).warmth)
        XCTAssertEqual(LightSettingsStore(defaults: defaults).load().warmth, LightPresets.look(.warm).warmth)

        controller.applyLightPreset(.standard)
        XCTAssertEqual(controller.lightSettings, LightSettings.default)

        XCTAssertNil(controller.lightMine)
        controller.updateLight { $0.brightness = 0.42 }
        controller.tapLightMine()
        XCTAssertEqual(controller.lightMine?.brightness ?? 0, 0.42, accuracy: 0.0001)
        XCTAssertEqual(LightSettingsStore(defaults: defaults).loadMine()?.brightness ?? 0, 0.42, accuracy: 0.0001)

        controller.applyLightPreset(.soft)
        controller.tapLightMine()
        XCTAssertEqual(controller.lightSettings.brightness, 0.42, accuracy: 0.0001)

        controller.updateLight { $0.brightness = 0.77 }
        controller.overwriteLightMine()
        XCTAssertEqual(controller.lightMine?.brightness ?? 0, 0.77, accuracy: 0.0001)

        LightSettingsStore(defaults: defaults).reset()
        XCTAssertNil(LightSettingsStore(defaults: defaults).loadMine())
    }
}
