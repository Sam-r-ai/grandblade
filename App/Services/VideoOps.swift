import AVFoundation
import UIKit

struct ClipRange: Equatable {
    let url: URL
    let startMs: Int
    let endMs: Int
}

protocol VideoOps {
    func durationMs(of url: URL) async throws -> Int
    func trim(_ url: URL, startMs: Int, endMs: Int, to output: URL) async throws
    func merge(_ clips: [ClipRange], to output: URL, progress: @escaping (Double) -> Void) async throws
    func extractAudio(from url: URL, to output: URL) async throws          // .m4a
    func thumbnail(of url: URL, atMs: Int, to output: URL, maxDimension: Int) async throws  // JPEG
}

enum VideoOpsError: Error {
    case noVideoTrack
    case invalidRange
    case exportUnavailable
    case exportFailed(String)
    case cancelled
    case encodingFailed
}

struct AVVideoOps: VideoOps {
    static let renderWidth: CGFloat = 1080
    static let renderHeight: CGFloat = 1920

    init() {}

    // MARK: Duration

    func durationMs(of url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let seconds = duration.seconds
        guard seconds.isFinite else { throw VideoOpsError.invalidRange }
        return Int((seconds * 1000).rounded())
    }

    // MARK: Trim

    func trim(_ url: URL, startMs: Int, endMs: Int, to output: URL) async throws {
        guard endMs > startMs, startMs >= 0 else { throw VideoOpsError.invalidRange }
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw VideoOpsError.exportUnavailable
        }
        try prepareOutput(output)
        session.outputURL = output
        session.outputFileType = (output.pathExtension.lowercased() == "mp4") ? .mp4 : .mov
        session.timeRange = CMTimeRange(start: CMTime(value: Int64(startMs), timescale: 1000),
                                        end: CMTime(value: Int64(endMs), timescale: 1000))
        try await runExport(session, progress: nil)
    }

    // MARK: Merge

    func merge(_ clips: [ClipRange], to output: URL, progress: @escaping (Double) -> Void) async throws {
        guard !clips.isEmpty else { throw VideoOpsError.invalidRange }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video,
                                                           preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw VideoOpsError.exportUnavailable
        }
        var audioTrack: AVMutableCompositionTrack?

        var cursor = CMTime.zero
        var instructions: [AVMutableVideoCompositionInstruction] = []
        let target = CGSize(width: AVVideoOps.renderWidth, height: AVVideoOps.renderHeight)

        for clip in clips {
            guard clip.endMs > clip.startMs, clip.startMs >= 0 else { throw VideoOpsError.invalidRange }
            let asset = AVURLAsset(url: clip.url)
            let sourceVideoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let source = sourceVideoTracks.first else { throw VideoOpsError.noVideoTrack }

            let start = CMTime(value: Int64(clip.startMs), timescale: 1000)
            let duration = CMTime(value: Int64(clip.endMs - clip.startMs), timescale: 1000)
            let range = CMTimeRange(start: start, duration: duration)

            try videoTrack.insertTimeRange(range, of: source, at: cursor)

            let sourceAudioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let sourceAudio = sourceAudioTracks.first {
                if audioTrack == nil {
                    audioTrack = composition.addMutableTrack(withMediaType: .audio,
                                                             preferredTrackID: kCMPersistentTrackID_Invalid)
                }
                try audioTrack?.insertTimeRange(range, of: sourceAudio, at: cursor)
            }

            let preferred = try await source.load(.preferredTransform)
            let natural = try await source.load(.naturalSize)
            let transform = AVVideoOps.aspectFillTransform(preferred: preferred, naturalSize: natural, target: target)

            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
            layer.setTransform(transform, at: cursor)

            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: cursor, duration: duration)
            instruction.layerInstructions = [layer]
            instructions.append(instruction)

            cursor = CMTimeAdd(cursor, duration)
        }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = target
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        videoComposition.instructions = instructions

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1920x1080) else {
            throw VideoOpsError.exportUnavailable
        }
        try prepareOutput(output)
        session.outputURL = output
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true
        try await runExport(session, progress: progress)
    }

    /// Source track's preferredTransform, then an aspect-fill scale and centering into `target`.
    static func aspectFillTransform(preferred: CGAffineTransform, naturalSize: CGSize, target: CGSize) -> CGAffineTransform {
        let oriented = CGRect(origin: .zero, size: naturalSize).applying(preferred)
        let width = abs(oriented.width)
        let height = abs(oriented.height)
        guard width > 0, height > 0 else { return preferred }
        let scale = max(target.width / width, target.height / height)
        var result = preferred
        // Move the oriented rect's origin to (0, 0).
        result = result.concatenating(CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY))
        result = result.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let scaledWidth = width * scale
        let scaledHeight = height * scale
        result = result.concatenating(CGAffineTransform(translationX: (target.width - scaledWidth) / 2,
                                                        y: (target.height - scaledHeight) / 2))
        return result
    }

    // MARK: Audio

    func extractAudio(from url: URL, to output: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw VideoOpsError.exportUnavailable
        }
        try prepareOutput(output)
        session.outputURL = output
        session.outputFileType = .m4a
        try await runExport(session, progress: nil)
    }

    // MARK: Thumbnail

    func thumbnail(of url: URL, atMs: Int, to output: URL, maxDimension: Int) async throws {
        let asset = AVURLAsset(url: url)
        let totalMs = try await durationMs(of: url)
        let clampedMs = min(max(0, atMs), max(0, totalMs - 1))

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity

        let time = CMTime(value: Int64(clampedMs), timescale: 1000)
        let result = try await generator.image(at: time)
        let cgImage = result.image

        guard let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8) else {
            throw VideoOpsError.encodingFailed
        }
        try prepareOutput(output)
        try data.write(to: output, options: .atomic)
    }

    // MARK: Helpers

    private func prepareOutput(_ output: URL) throws {
        let fm = FileManager.default
        let folder = output.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if fm.fileExists(atPath: output.path) {
            try fm.removeItem(at: output)
        }
    }

    private func runExport(_ session: AVAssetExportSession, progress: ((Double) -> Void)?) async throws {
        let poller = Task {
            while !Task.isCancelled {
                progress?(Double(session.progress))
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        defer { poller.cancel() }

        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.exportAsynchronously {
                    switch session.status {
                    case .completed:
                        continuation.resume()
                    case .cancelled:
                        continuation.resume(throwing: VideoOpsError.cancelled)
                    default:
                        let error: Error = session.error ?? VideoOpsError.exportFailed("Export failed")
                        continuation.resume(throwing: error)
                    }
                }
            }
        }, onCancel: {
            session.cancelExport()
        })
        progress?(1.0)
    }
}
