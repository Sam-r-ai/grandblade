import AVFoundation

/// D23: while a preview or a finished video plays, the audio session is `.playback` (so the silent
/// switch does not mute it and sound uses the speaker). The category, mode and options that were
/// in force before are saved and put back exactly when the cover closes, before the capture
/// session restarts. This never builds a recording configuration of its own: the capture
/// session configures its audio automatically and the external-mic routing stays untouched.
@MainActor
final class PlaybackAudio {
    static let shared = PlaybackAudio()

    private struct Saved {
        let category: AVAudioSession.Category
        let mode: AVAudioSession.Mode
        let options: AVAudioSession.CategoryOptions
    }

    private var saved: Saved?

    private init() {}

    var isActive: Bool { saved != nil }

    /// Idempotent: the first call saves the current configuration, every call (re)applies playback.
    func begin() {
        let session = AVAudioSession.sharedInstance()
        if saved == nil {
            saved = Saved(category: session.category, mode: session.mode, options: session.categoryOptions)
        }
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    /// Restores what `begin()` saved. Does nothing when playback never began.
    func end() {
        guard let previous = saved else { return }
        saved = nil
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(previous.category, mode: previous.mode, options: previous.options)
    }
}
