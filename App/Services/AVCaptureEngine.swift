import AVFoundation
import UIKit
import GrandBladeCore

/// UIView whose backing layer is the camera preview layer.
final class PreviewLayerView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // layerClass guarantees the type.
        return layer as! AVCaptureVideoPreviewLayer
    }
}

/// Owns the AVCaptureSession and does ALL session work on its private serial queue.
/// Deliberately not main-actor isolated: delegate callbacks and notifications arrive on
/// arbitrary threads and results leave through thread-safe AsyncStream continuations.
final class CaptureSessionController: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.grandblademedia.grandblade.capture")
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private var device: AVCaptureDevice?
    private var levelTimer: DispatchSourceTimer?
    /// Queue-confined: whether the owner wants the session running (for media-services resets).
    private var shouldRun = false

    private struct State {
        var configured = false
        var isRecording = false
        var position: CameraPosition = .front
        var zoomMin: Double = 1
        var zoomMax: Double = 1
        var biasMin: Double = -2
        var biasMax: Double = 2
        var hasTorch = false
        var recordStart = Date()
        /// The file the engine has been asked to record and has not yet heard back about.
        var recordingURL: URL?
        /// Bumped by unlock, configure/flip and every new lock; a delayed lock aborts if it changed.
        var lockGeneration = 0
    }
    private let lock = NSLock()
    private var state = State()

    private let events: AsyncStream<CaptureEvent>.Continuation
    private let levels: AsyncStream<Double>.Continuation

    init(events: AsyncStream<CaptureEvent>.Continuation, levels: AsyncStream<Double>.Continuation) {
        self.events = events
        self.levels = levels
        super.init()
        // D28: the app owns AVAudioSession (RecordingAudio). In the automatic mode iOS configures it
        // for the built-in mic and ignores USB, wired and Bluetooth inputs.
        session.automaticallyConfiguresApplicationAudioSession = false
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sessionWasInterrupted(_:)),
                           name: AVCaptureSession.wasInterruptedNotification, object: session)
        center.addObserver(self, selector: #selector(sessionInterruptionEnded(_:)),
                           name: AVCaptureSession.interruptionEndedNotification, object: session)
        center.addObserver(self, selector: #selector(sessionRuntimeError(_:)),
                           name: AVCaptureSession.runtimeErrorNotification, object: session)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: Thread-safe state

    private func read<T>(_ body: (State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(state)
    }

    private func write(_ body: (inout State) -> Void) {
        lock.lock()
        body(&state)
        lock.unlock()
    }

    var position: CameraPosition { read { $0.position } }
    var isRecording: Bool { read { $0.isRecording } }
    var hasTorch: Bool { read { $0.hasTorch } }
    var zoomRange: ClosedRange<Double> {
        let s = read { ($0.zoomMin, $0.zoomMax) }
        return s.0 <= s.1 ? s.0...s.1 : 1...1
    }
    var exposureBiasRange: ClosedRange<Double> {
        let s = read { ($0.biasMin, $0.biasMax) }
        return s.0 <= s.1 ? s.0...s.1 : -2...2
    }

    // MARK: Configuration

    func configure(position: CameraPosition) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.configureSync(position: position)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func configureSync(position: CameraPosition) throws {
        let avPosition: AVCaptureDevice.Position = (position == .front) ? .front : .back
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: avPosition) else {
            throw CaptureError.cameraUnavailable
        }
        let newVideoInput: AVCaptureDeviceInput
        do {
            newVideoInput = try AVCaptureDeviceInput(device: dev)
        } catch {
            throw CaptureError.configurationFailed(error.localizedDescription)
        }

        bumpLockGeneration()
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
        session.automaticallyConfiguresCaptureDeviceForWideColor = false

        let oldVideoInput = videoInput
        if let old = oldVideoInput {
            session.removeInput(old)
            videoInput = nil
        }
        guard session.canAddInput(newVideoInput) else {
            // Never leave the session without a video input: put the old one back.
            if let old = oldVideoInput, session.canAddInput(old) {
                session.addInput(old)
                videoInput = old
            }
            session.commitConfiguration()
            throw CaptureError.configurationFailed("Cannot add the camera input")
        }
        session.addInput(newVideoInput)
        videoInput = newVideoInput
        device = dev

        if audioInput == nil, let audioDevice = AVCaptureDevice.default(for: .audio) {
            if let ain = try? AVCaptureDeviceInput(device: audioDevice), session.canAddInput(ain) {
                session.addInput(ain)
                audioInput = ain
            }
        }

        if !session.outputs.contains(movieOutput) {
            guard session.canAddOutput(movieOutput) else {
                session.commitConfiguration()
                throw CaptureError.configurationFailed("Cannot add the movie output")
            }
            // D15: a force-quit or crash loses at most ~2 s of a take.
            movieOutput.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
            session.addOutput(movieOutput)
        }
        session.commitConfiguration()

        configureMovieConnection()
        configureDevice(dev)

        write { s in
            s.configured = true
            s.position = position
            s.zoomMin = Double(dev.minAvailableVideoZoomFactor)
            s.zoomMax = min(Double(dev.maxAvailableVideoZoomFactor), 10)
            s.biasMin = Double(dev.minExposureTargetBias)
            s.biasMax = Double(dev.maxExposureTargetBias)
            s.hasTorch = dev.hasTorch && dev.isTorchAvailable
        }
    }

    private func configureMovieConnection() {
        guard let connection = movieOutput.connection(with: .video) else { return }
        if movieOutput.availableVideoCodecTypes.contains(.h264) {
            movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for: connection)
        }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        connection.automaticallyAdjustsVideoMirroring = false
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = MirrorPolicy.recordedFileMirrored
        }
    }

    private func configureDevice(_ dev: AVCaptureDevice) {
        do {
            try dev.lockForConfiguration()
        } catch {
            return
        }
        defer { dev.unlockForConfiguration() }
        if dev.activeFormat.supportedColorSpaces.contains(.sRGB), dev.activeColorSpace != .sRGB {
            dev.activeColorSpace = .sRGB
        }
        // D15: SDR output. The automatic flag must be turned off first or setting the other raises.
        if dev.activeFormat.isVideoHDRSupported {
            dev.automaticallyAdjustsVideoHDREnabled = false
            dev.isVideoHDREnabled = false
        }
        let supports30 = dev.activeFormat.videoSupportedFrameRateRanges.contains { range in
            range.minFrameRate <= 30 && range.maxFrameRate >= 30
        }
        if supports30 {
            let frameDuration = CMTime(value: 1, timescale: 30)
            dev.activeVideoMinFrameDuration = frameDuration
            dev.activeVideoMaxFrameDuration = frameDuration
        }
    }

    // MARK: Running

    var isRunning: Bool { session.isRunning }

    func start() {
        queue.async {
            self.shouldRun = true
            if !self.session.isRunning {
                self.session.startRunning()
            }
            self.startLevelTimer()
        }
    }

    func stop() {
        queue.async {
            self.shouldRun = false
            self.levelTimer?.cancel()
            self.levelTimer = nil
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func startLevelTimer() {
        guard levelTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(66))
        timer.setEventHandler { [weak self] in
            self?.pollLevel()
        }
        levelTimer = timer
        timer.resume()
    }

    private func pollLevel() {
        guard session.isRunning else { return }
        guard let connection = movieOutput.connection(with: .audio),
              let channel = connection.audioChannels.first else {
            levels.yield(0)
            return
        }
        levels.yield(AudioMeter.level(fromDecibels: Double(channel.averagePowerLevel)))
    }

    // MARK: Recording

    func startRecording(to url: URL) throws {
        let snapshot = read { ($0.configured, $0.isRecording) }
        guard snapshot.0 else { throw CaptureError.notConfigured }
        guard !snapshot.1 else { throw CaptureError.alreadyRecording }
        try? FileManager.default.removeItem(at: url)
        write { s in
            s.isRecording = true
            s.recordStart = Date()
            s.recordingURL = url
        }
        queue.async {
            guard self.session.isRunning, self.movieOutput.connection(with: .video)?.isActive == true else {
                self.write { s in
                    s.isRecording = false
                    s.recordingURL = nil
                }
                self.events.yield(.segmentFailed(url: url, message: "The camera is not running"))
                return
            }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    /// A stop is never dropped: it is not gated on `movieOutput.isRecording` (which can lag a
    /// just-started recording). If no result arrives, ask again, then give up with a failure
    /// event so the state machine leaves `.stopping`.
    func stopRecording() {
        queue.async {
            guard let url = self.read({ $0.recordingURL }) else { return }
            self.movieOutput.stopRecording()
            self.queue.asyncAfter(deadline: .now() + 3) {
                guard self.read({ $0.recordingURL }) == url else { return }
                self.movieOutput.stopRecording()
                self.queue.asyncAfter(deadline: .now() + 3) {
                    guard self.read({ $0.recordingURL }) == url else { return }
                    self.write { s in
                        s.isRecording = false
                        s.recordingURL = nil
                    }
                    self.events.yield(.segmentFailed(url: url, message: "The recording did not stop"))
                }
            }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        var success = (error == nil)
        if let nsError = error as NSError?,
           let finished = nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool,
           finished {
            success = true
        }
        let started = read { $0.recordStart }
        write { s in
            s.isRecording = false
            if s.recordingURL == outputFileURL { s.recordingURL = nil }
        }
        if success {
            var seconds = output.recordedDuration.seconds
            if !seconds.isFinite || seconds <= 0 {
                seconds = Date().timeIntervalSince(started)
            }
            let ms = Int((max(0, seconds) * 1000).rounded())
            events.yield(.segmentFinished(CapturedSegment(url: outputFileURL, durationMs: ms)))
        } else {
            let message = error?.localizedDescription ?? "Recording failed"
            events.yield(.segmentFailed(url: outputFileURL, message: message))
        }
    }

    // MARK: Notifications

    @objc private func sessionWasInterrupted(_ note: Notification) {
        events.yield(.interruptionBegan)
    }

    @objc private func sessionInterruptionEnded(_ note: Notification) {
        events.yield(.interruptionEnded)
    }

    @objc private func sessionRuntimeError(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
        events.yield(.runtimeError(error?.localizedDescription ?? "Camera error"))
        if let error, error.code == AVError.Code.mediaServicesWereReset.rawValue {
            queue.async {
                if self.shouldRun && !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
    }

    @discardableResult
    private func bumpLockGeneration() -> Int {
        lock.lock()
        defer { lock.unlock() }
        state.lockGeneration += 1
        return state.lockGeneration
    }

    // MARK: Device controls

    func setZoom(_ factor: Double) {
        queue.async {
            guard let dev = self.device else { return }
            let range = self.zoomRange
            let value = ZoomMath.clamp(factor, min: range.lowerBound, max: range.upperBound)
            do {
                try dev.lockForConfiguration()
                dev.videoZoomFactor = CGFloat(value)
                dev.unlockForConfiguration()
            } catch {
                return
            }
        }
    }

    func setTorch(_ on: Bool) {
        queue.async {
            guard let dev = self.device, dev.hasTorch, dev.isTorchAvailable else { return }
            do {
                try dev.lockForConfiguration()
                if on {
                    try dev.setTorchModeOn(level: 1.0)
                } else {
                    dev.torchMode = .off
                }
                dev.unlockForConfiguration()
            } catch {
                return
            }
        }
    }

    func lockFocusExposure(atDevicePoint point: CGPoint) {
        queue.async {
            guard let dev = self.device else { return }
            let generation = self.bumpLockGeneration()
            do {
                try dev.lockForConfiguration()
            } catch {
                return
            }
            if dev.isFocusPointOfInterestSupported {
                dev.focusPointOfInterest = point
            }
            if dev.isFocusModeSupported(.autoFocus) {
                dev.focusMode = .autoFocus
            }
            if dev.isExposurePointOfInterestSupported {
                dev.exposurePointOfInterest = point
            }
            if dev.isExposureModeSupported(.autoExpose) {
                dev.exposureMode = .autoExpose
            }
            dev.unlockForConfiguration()
            self.lockWhenSettled(generation: generation, deadline: Date().addingTimeInterval(1.5))
        }
    }

    /// Polls every 0.1 s (on the session queue) until focus and exposure stop adjusting, capped
    /// by `deadline`, then locks. Aborts if the lock generation changed meanwhile.
    private func lockWhenSettled(generation: Int, deadline: Date) {
        queue.asyncAfter(deadline: .now() + 0.1) {
            guard self.read({ $0.lockGeneration }) == generation, let dev = self.device else { return }
            if (dev.isAdjustingFocus || dev.isAdjustingExposure) && Date() < deadline {
                self.lockWhenSettled(generation: generation, deadline: deadline)
                return
            }
            do {
                try dev.lockForConfiguration()
            } catch {
                return
            }
            if dev.isFocusModeSupported(.locked) {
                dev.focusMode = .locked
            }
            if dev.isExposureModeSupported(.locked) {
                dev.exposureMode = .locked
            }
            dev.unlockForConfiguration()
        }
    }

    func unlockFocusExposure() {
        queue.async {
            self.bumpLockGeneration()
            guard let dev = self.device else { return }
            do {
                try dev.lockForConfiguration()
            } catch {
                return
            }
            if dev.isFocusModeSupported(.continuousAutoFocus) {
                dev.focusMode = .continuousAutoFocus
            }
            if dev.isExposureModeSupported(.continuousAutoExposure) {
                dev.exposureMode = .continuousAutoExposure
            }
            dev.unlockForConfiguration()
        }
    }

    func setExposureBias(_ bias: Double) {
        queue.async {
            guard let dev = self.device else { return }
            let range = self.exposureBiasRange
            let value = ExposureMath.clampBias(bias, min: range.lowerBound, max: range.upperBound)
            do {
                try dev.lockForConfiguration()
                dev.setExposureTargetBias(Float(value), completionHandler: nil)
                dev.unlockForConfiguration()
            } catch {
                return
            }
        }
    }
}

@MainActor
final class AVCaptureEngine: CaptureEngine {
    private let controller: CaptureSessionController
    let events: AsyncStream<CaptureEvent>
    let audioLevels: AsyncStream<Double>

    private var previewView: PreviewLayerView?
    private var previewMirrored: Bool = MirrorPolicy.previewMirrored(camera: .front, userWantsMirror: true)

    init() {
        let eventPair = AsyncStream.makeStream(of: CaptureEvent.self)
        let levelPair = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        self.events = eventPair.stream
        self.audioLevels = levelPair.stream
        self.controller = CaptureSessionController(events: eventPair.continuation,
                                                   levels: levelPair.continuation)
    }

    var position: CameraPosition { controller.position }
    var isRunning: Bool { controller.isRunning }
    var isRecording: Bool { controller.isRecording }
    var zoomRange: ClosedRange<Double> { controller.zoomRange }
    var exposureBiasRange: ClosedRange<Double> { controller.exposureBiasRange }
    var hasTorch: Bool { controller.hasTorch }

    func configure(position: CameraPosition) async throws {
        try await controller.configure(position: position)
        previewMirrored = MirrorPolicy.previewMirrored(camera: position, userWantsMirror: true)
        applyPreviewConnection()
    }

    func start() {
        controller.start()
    }

    func stop() {
        controller.stop()
    }

    func makePreviewView() -> UIView {
        if let existing = previewView {
            return existing
        }
        let view = PreviewLayerView()
        view.backgroundColor = .black
        view.previewLayer.session = controller.session
        view.previewLayer.videoGravity = .resizeAspectFill
        previewView = view
        applyPreviewConnection()
        return view
    }

    func setPreviewMirrored(_ mirrored: Bool) {
        previewMirrored = mirrored
        applyPreviewConnection()
    }

    private func applyPreviewConnection() {
        guard let layer = previewView?.previewLayer, let connection = layer.connection else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        connection.automaticallyAdjustsVideoMirroring = false
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = previewMirrored
        }
    }

    func startSegment(url: URL) throws {
        try controller.startRecording(to: url)
    }

    func stopSegment() {
        controller.stopRecording()
    }

    func flip() async throws -> CameraPosition {
        let target = controller.position.flipped
        try await controller.configure(position: target)
        previewMirrored = MirrorPolicy.previewMirrored(camera: target, userWantsMirror: true)
        applyPreviewConnection()
        return target
    }

    func setZoom(_ factor: Double) {
        controller.setZoom(factor)
    }

    func setTorch(_ on: Bool) {
        controller.setTorch(on)
    }

    func lockFocusExposure(atPreviewPoint point: CGPoint) {
        guard let layer = previewView?.previewLayer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: point)
        controller.lockFocusExposure(atDevicePoint: devicePoint)
    }

    func unlockFocusExposure() {
        controller.unlockFocusExposure()
    }

    func setExposureBias(_ bias: Double) {
        controller.setExposureBias(bias)
    }
}
