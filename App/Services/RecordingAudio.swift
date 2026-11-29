import AVFoundation
import GrandBladeCore

/// UserDefaults key of the microphone the user chose (absent = Automatic).
let preferredInputDefaultsKey = "audio.preferredInputUID"

/// D28: the app owns the audio session and the choice of microphone.
@MainActor
protocol AudioRouting: AnyObject {
    /// Every input iOS offers right now.
    var inputs: [MicInput] { get }
    /// The input the session is using right now.
    var activeInput: MicInput? { get }
    /// The user's saved choice (nil = Automatic); persisted.
    var preferredUID: String? { get set }
    /// Called (on the main actor) after a route change that may need a new pick, and after a
    /// media-services reset.
    var onRouteChange: (() -> Void)? { get set }

    /// Category, mode and activation for recording. Call before the capture session runs.
    func activateForRecording()
    /// Sets the preferred input from `MicPolicy`. The caller never calls this during a take.
    func applyPreferredInput()
}

/// The real thing: `AVAudioSession` configured for video recording, with the input chosen by `MicPolicy`.
@MainActor
final class RecordingAudio: AudioRouting {
    static let shared = RecordingAudio()

    var onRouteChange: (() -> Void)?
    private var observing = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var preferredUID: String? {
        get { defaults.string(forKey: preferredInputDefaultsKey) }
        set {
            if let value = newValue {
                defaults.set(value, forKey: preferredInputDefaultsKey)
            } else {
                defaults.removeObject(forKey: preferredInputDefaultsKey)
            }
        }
    }

    var inputs: [MicInput] {
        (AVAudioSession.sharedInstance().availableInputs ?? []).map(RecordingAudio.map)
    }

    var activeInput: MicInput? {
        AVAudioSession.sharedInstance().currentRoute.inputs.first.map(RecordingAudio.map)
    }

    static func map(_ port: AVAudioSessionPortDescription) -> MicInput {
        MicInput(uid: port.uid, name: port.portName,
                 kind: MicPolicy.kind(forPortType: port.portType.rawValue))
    }

    func activateForRecording() {
        startObservingIfNeeded()
        let session = AVAudioSession.sharedInstance()
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker]
        if #available(iOS 26.0, *) {
            options.insert(.allowBluetoothHFP)
        } else {
            options.insert(.allowBluetooth)
        }
        try? session.setCategory(.playAndRecord, mode: .videoRecording, options: options)
        try? session.setActive(true)
    }

    func applyPreferredInput() {
        let session = AVAudioSession.sharedInstance()
        let pick = MicPolicy.pick(inputs: inputs, savedUID: preferredUID)
        // Nothing to change: avoids a route-change feedback loop.
        if session.preferredInput?.uid == pick?.uid { return }
        let port = pick.flatMap { chosen in session.availableInputs?.first { $0.uid == chosen.uid } }
        try? session.setPreferredInput(port)
    }

    /// End of playback: the recording configuration and the preferred input go back in place.
    func reapplyAfterPlayback() {
        activateForRecording()
        applyPreferredInput()
    }

    private func startObservingIfNeeded() {
        guard !observing else { return }
        observing = true
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = raw.flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            Task { @MainActor in
                guard let self = self else { return }
                // Only a device coming or going can change what the policy picks.
                if reason == .newDeviceAvailable || reason == .oldDeviceUnavailable {
                    self.onRouteChange?()
                }
            }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.activateForRecording()
                self.onRouteChange?()
            }
        }
    }
}

/// Simulator and UI tests: no real inputs, so a fixed list. The second input is not a kind the
/// policy picks on its own, so "Automatic" shows the iPhone and choosing it shows a change.
@MainActor
final class FakeAudioRouting: AudioRouting {
    static let builtIn = MicInput(uid: "fake.builtin", name: "iPhone", kind: .builtIn)
    static let usb = MicInput(uid: "fake.usb", name: "USB Mic", kind: .other)

    var onRouteChange: (() -> Void)?
    private let defaults: UserDefaults
    private var applied: MicInput = FakeAudioRouting.builtIn

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        applied = MicPolicy.pick(inputs: inputs, savedUID: preferredUID) ?? FakeAudioRouting.builtIn
    }

    var inputs: [MicInput] { [FakeAudioRouting.builtIn, FakeAudioRouting.usb] }
    var activeInput: MicInput? { applied }

    var preferredUID: String? {
        get { defaults.string(forKey: preferredInputDefaultsKey) }
        set {
            if let value = newValue {
                defaults.set(value, forKey: preferredInputDefaultsKey)
            } else {
                defaults.removeObject(forKey: preferredInputDefaultsKey)
            }
        }
    }

    func activateForRecording() {}

    func applyPreferredInput() {
        applied = MicPolicy.pick(inputs: inputs, savedUID: preferredUID) ?? FakeAudioRouting.builtIn
    }
}
