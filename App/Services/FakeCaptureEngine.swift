import AVFoundation
import UIKit
import CoreVideo
import CoreMedia
import GrandBladeCore

/// Animated stand-in for the camera preview (simulator and UI tests).
final class FakePreviewView: UIView {
    private var displayLink: CADisplayLink?
    private var hue: CGFloat = 0.6
    private var hueBase: CGFloat = 0.6
    private var wobble: CGFloat = 0
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = UIColor(hue: hue, saturation: 0.55, brightness: 0.55, alpha: 1)
        label.text = "Simulator camera"
        label.textColor = UIColor.white.withAlphaComponent(0.85)
        label.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFramesPerSecond = 30
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
    }

    /// The front camera drifts through blues, the back camera through oranges and reds.
    func apply(position: CameraPosition) {
        hueBase = (position == .front) ? 0.6 : 0.04
        label.text = (position == .front) ? "Simulator camera" : "Simulator camera · back"
        hue = hueBase
        backgroundColor = UIColor(hue: hue, saturation: 0.55, brightness: 0.55, alpha: 1)
    }

    @objc private func tick() {
        wobble += 0.01
        hue = hueBase + 0.08 * sin(wobble)
        if hue < 0 { hue += 1 }
        backgroundColor = UIColor(hue: hue, saturation: 0.55, brightness: 0.55, alpha: 1)
    }
}

enum FakeWriterError: Error {
    case setupFailed(String)
    case writeFailed(String)
}

/// Writes synthetic 540x960 H.264 frames in real time. Not main-actor isolated; owns its own queue.
final class FakeSegmentWriter: @unchecked Sendable {
    static let width = 540
    static let height = 960

    private let url: URL
    private let queue = DispatchQueue(label: "com.grandblademedia.grandblade.fakewriter")
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    /// D20: a 440 Hz tone (-20 dBFS) as AAC mono 48 kHz, timed from the same clock as the video.
    private var audioInput: AVAssetWriterInput?
    private var audioSamplesWritten: Int64 = 0
    private static let sampleRate = 48_000
    private var timer: DispatchSourceTimer?
    private var frameCount = 0
    private var lastPts = CMTime.invalid
    private var startUptime: TimeInterval = 0
    private var finished = false

    init(url: URL) throws {
        self.url = url
        try? FileManager.default.removeItem(at: url)
        let w: AVAssetWriter
        do {
            w = try AVAssetWriter(outputURL: url, fileType: .mov)
        } catch {
            throw FakeWriterError.setupFailed(error.localizedDescription)
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: FakeSegmentWriter.width,
            AVVideoHeightKey: FakeSegmentWriter.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_000_000]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: FakeSegmentWriter.width,
            kCVPixelBufferHeightKey as String: FakeSegmentWriter.height
        ]
        let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput,
                                                                 sourcePixelBufferAttributes: attributes)
        guard w.canAdd(videoInput) else {
            throw FakeWriterError.setupFailed("Cannot add the video input")
        }
        w.add(videoInput)
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: FakeSegmentWriter.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000
        ]
        let toneInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        toneInput.expectsMediaDataInRealTime = true
        if w.canAdd(toneInput) {
            w.add(toneInput)
            self.audioInput = toneInput
        }
        self.writer = w
        self.input = videoInput
        self.adaptor = pixelAdaptor
    }

    func start() {
        startUptime = ProcessInfo.processInfo.systemUptime
        queue.async {
            guard self.writer.startWriting() else { return }
            self.writer.startSession(atSourceTime: .zero)
            self.appendFrame(pts: .zero)
            let source = DispatchSource.makeTimerSource(queue: self.queue)
            source.schedule(deadline: .now() + .milliseconds(33), repeating: .milliseconds(33))
            source.setEventHandler { [weak self] in
                self?.tick()
            }
            self.timer = source
            source.resume()
        }
    }

    private func tick() {
        if finished { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - startUptime
        appendFrame(pts: CMTime(seconds: elapsed, preferredTimescale: 600))
        appendAudio(upTo: elapsed)
    }

    /// Must run on `queue`. Writes the tone from the last written sample up to `seconds`.
    private func appendAudio(upTo seconds: Double) {
        guard let audio = audioInput, writer.status == .writing else { return }
        let target = Int64(seconds * Double(FakeSegmentWriter.sampleRate))
        let count = Int(target - audioSamplesWritten)
        guard count > 0, audio.isReadyForMoreMediaData else { return }
        guard let buffer = makeToneBuffer(startSample: audioSamplesWritten, count: count) else { return }
        if audio.append(buffer) {
            audioSamplesWritten += Int64(count)
        }
    }

    private func makeToneBuffer(startSample: Int64, count: Int) -> CMSampleBuffer? {
        var asbd = AudioStreamBasicDescription(mSampleRate: Float64(FakeSegmentWriter.sampleRate),
                                               mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                               mBytesPerPacket: 2,
                                               mFramesPerPacket: 1,
                                               mBytesPerFrame: 2,
                                               mChannelsPerFrame: 1,
                                               mBitsPerChannel: 16,
                                               mReserved: 0)
        var format: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                             magicCookieSize: 0, magicCookie: nil, extensions: nil,
                                             formatDescriptionOut: &format) == noErr, let formatDescription = format else {
            return nil
        }
        // -20 dBFS is 0.1 of full scale.
        let amplitude = 0.1 * Double(Int16.max)
        let rate = Double(FakeSegmentWriter.sampleRate)
        var samples = [Int16](repeating: 0, count: count)
        for index in 0..<count {
            let phase = 2 * Double.pi * 440 * Double(startSample + Int64(index)) / rate
            samples[index] = Int16(amplitude * sin(phase))
        }
        let byteCount = count * 2
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: byteCount,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &block) == kCMBlockBufferNoErr, let blockBuffer = block else {
            return nil
        }
        let copied = samples.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer,
                                                 offsetIntoDestination: 0, dataLength: byteCount)
        }
        guard copied == kCMBlockBufferNoErr else { return nil }
        var sampleBuffer: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: count,
            presentationTimeStamp: CMTime(value: startSample, timescale: Int32(FakeSegmentWriter.sampleRate)),
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer)
        return status == noErr ? sampleBuffer : nil
    }

    /// Must run on `queue`.
    private func appendFrame(pts: CMTime) {
        guard writer.status == .writing else { return }
        if lastPts.isValid && pts <= lastPts { return }
        guard input.isReadyForMoreMediaData else { return }
        guard let pool = adaptor.pixelBufferPool else { return }
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return }
        fill(buffer, seconds: pts.seconds)
        if adaptor.append(buffer, withPresentationTime: pts) {
            lastPts = pts
            frameCount += 1
        }
    }

    private func fill(_ buffer: CVPixelBuffer, seconds: Double) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let strideWords = CVPixelBufferGetBytesPerRow(buffer) / 4
        let pixels = base.assumingMemoryBound(to: UInt32.self)

        let hue = (seconds * 0.15).truncatingRemainder(dividingBy: 1.0)
        let color = FakeSegmentWriter.bgra(hue: hue, brightness: 0.55)
        let bandColor = FakeSegmentWriter.bgra(hue: hue, brightness: 0.95)
        let bandHeight = 48
        let bandTop = Int((seconds * 240).truncatingRemainder(dividingBy: Double(height - bandHeight)))
        for row in 0..<height {
            let rowPtr = pixels + row * strideWords
            let value = (row >= bandTop && row < bandTop + bandHeight) ? bandColor : color
            rowPtr.initialize(repeating: value, count: width)
        }
    }

    private static func bgra(hue: Double, brightness: Double) -> UInt32 {
        let h = hue * 6
        let i = Int(h) % 6
        let f = h - Double(Int(h))
        let s = 0.6
        let v = brightness
        let p = v * (1 - s)
        let q = v * (1 - s * f)
        let t = v * (1 - s * (1 - f))
        var r = v, g = t, b = p
        switch i {
        case 0: r = v; g = t; b = p
        case 1: r = q; g = v; b = p
        case 2: r = p; g = v; b = t
        case 3: r = p; g = q; b = v
        case 4: r = t; g = p; b = v
        default: r = v; g = p; b = q
        }
        let r8 = UInt32(max(0, min(255, r * 255)))
        let g8 = UInt32(max(0, min(255, g * 255)))
        let b8 = UInt32(max(0, min(255, b * 255)))
        // Little-endian BGRA in memory == 0xAARRGGBB as a UInt32.
        return (UInt32(255) << 24) | (r8 << 16) | (g8 << 8) | b8
    }

    /// Finishes the file and reports the real elapsed length in milliseconds.
    func stop(completion: @escaping @Sendable (Result<Int, Error>) -> Void) {
        let elapsed = max(0, ProcessInfo.processInfo.systemUptime - startUptime)
        queue.async {
            self.finished = true
            self.timer?.cancel()
            self.timer = nil
            guard self.writer.status == .writing else {
                let message = self.writer.error?.localizedDescription ?? "The writer is not running"
                completion(.failure(FakeWriterError.writeFailed(message)))
                return
            }
            if self.frameCount == 0 {
                self.appendFrame(pts: .zero)
            }
            let endTime = CMTime(seconds: elapsed, preferredTimescale: 600)
            if !self.lastPts.isValid || endTime > self.lastPts {
                // Closing frame so the track really spans the elapsed time.
                var attempts = 0
                while !self.input.isReadyForMoreMediaData && attempts < 20 {
                    Thread.sleep(forTimeInterval: 0.01)
                    attempts += 1
                }
                self.appendFrame(pts: endTime)
            }
            if self.audioInput != nil {
                var audioAttempts = 0
                while audioAttempts < 20 {
                    self.appendAudio(upTo: elapsed)
                    if self.audioSamplesWritten >= Int64(elapsed * Double(FakeSegmentWriter.sampleRate)) - 1 { break }
                    Thread.sleep(forTimeInterval: 0.01)
                    audioAttempts += 1
                }
                self.audioInput?.markAsFinished()
            }
            self.input.markAsFinished()
            self.writer.endSession(atSourceTime: endTime)
            self.writer.finishWriting {
                if self.writer.status == .completed {
                    completion(.success(Int((elapsed * 1000).rounded())))
                } else {
                    let message = self.writer.error?.localizedDescription ?? "Writing failed"
                    completion(.failure(FakeWriterError.writeFailed(message)))
                }
            }
        }
    }
}

@MainActor
final class FakeCaptureEngine: CaptureEngine {
    let events: AsyncStream<CaptureEvent>
    let audioLevels: AsyncStream<Double>
    private let eventContinuation: AsyncStream<CaptureEvent>.Continuation
    private let levelContinuation: AsyncStream<Double>.Continuation

    private(set) var position: CameraPosition = .front
    private(set) var isRunning = false
    private(set) var isRecording = false
    let zoomRange: ClosedRange<Double> = 1...5
    let exposureBiasRange: ClosedRange<Double> = -2...2
    private(set) var zoom: Double = 1
    var hasTorch: Bool { position == .back }

    private var previewView: FakePreviewView?
    private var writer: FakeSegmentWriter?
    private var currentURL: URL?
    private var levelTask: Task<Void, Never>?

    init() {
        let eventPair = AsyncStream.makeStream(of: CaptureEvent.self)
        let levelPair = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        self.events = eventPair.stream
        self.eventContinuation = eventPair.continuation
        self.audioLevels = levelPair.stream
        self.levelContinuation = levelPair.continuation
    }

    func configure(position: CameraPosition) async throws {
        self.position = position
        previewView?.apply(position: position)
    }

    func start() {
        isRunning = true
        guard levelTask == nil else { return }
        let continuation = levelContinuation
        levelTask = Task {
            var t = 0.0
            while !Task.isCancelled {
                t += 0.066
                let level = 0.35 + 0.25 * sin(t * 3) + 0.1 * sin(t * 11)
                continuation.yield(max(0, min(1, level)))
                try? await Task.sleep(nanoseconds: 66_000_000)
            }
        }
    }

    func stop() {
        isRunning = false
        levelTask?.cancel()
        levelTask = nil
    }

    func makePreviewView() -> UIView {
        if let existing = previewView {
            return existing
        }
        let view = FakePreviewView()
        view.apply(position: position)
        previewView = view
        return view
    }

    func setPreviewMirrored(_ mirrored: Bool) {
        // The synthetic preview has readable text, so it is never flipped.
    }

    func startSegment(url: URL) throws {
        guard writer == nil, !isRecording else { throw CaptureError.alreadyRecording }
        let newWriter = try FakeSegmentWriter(url: url)
        newWriter.start()
        writer = newWriter
        currentURL = url
        isRecording = true
    }

    func stopSegment() {
        guard let activeWriter = writer, let url = currentURL else { return }
        writer = nil
        currentURL = nil
        let continuation = eventContinuation
        activeWriter.stop { [weak self] result in
            switch result {
            case .success(let ms):
                continuation.yield(.segmentFinished(CapturedSegment(url: url, durationMs: ms)))
            case .failure(let error):
                continuation.yield(.segmentFailed(url: url, message: error.localizedDescription))
            }
            Task { @MainActor in
                self?.isRecording = false
            }
        }
    }

    func flip() async throws -> CameraPosition {
        position = position.flipped
        zoom = 1
        previewView?.apply(position: position)
        return position
    }

    func setZoom(_ factor: Double) {
        zoom = factor
    }

    func setTorch(_ on: Bool) {}

    func lockFocusExposure(atPreviewPoint point: CGPoint) {}

    func unlockFocusExposure() {}

    func setExposureBias(_ bias: Double) {}
}
