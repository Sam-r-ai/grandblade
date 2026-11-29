import AVFoundation

/// D23: while a preview or a finished video plays, the audio session is `.playback` (so the silent
/// switch does not mute it and sound uses the speaker). Since D28 the app owns the recording
/// configuration, so when playback ends `RecordingAudio` re-applies it (category, mode, options
/// and the preferred microphone) explicitly, before the capture session restarts, instead of
/// restoring whatever was there.
@MainActor
final class PlaybackAudio {
    static let shared = PlaybackAudio()

    private var playing = false

    private init() {}

    var isActive: Bool { playing }

    /// Idempotent: every call (re)applies playback.
    func begin() {
        playing = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    /// Puts the recording configuration back. Does nothing when playback never began.
    func end() {
        guard playing else { return }
        playing = false
        RecordingAudio.shared.reapplyAfterPlayback()
    }
}
