import XCTest
import AVFoundation
@testable import GrandBlade

/// M2: the shared composition behind export and "play all" (D18).
@MainActor
final class VideoOpsExportTests: XCTestCase {
    func testFakeClipsCarryAnAudioTrack() async throws {
        let dir = TestSupport.tempDirectory()
        let clip = try await TestSupport.recordFakeClip(seconds: 1.0, name: "seg_1.mov", in: dir)
        let asset = AVURLAsset(url: clip.url)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, 1)
        let seconds = try await audio.first?.load(.timeRange).duration.seconds ?? 0
        XCTAssertEqual(seconds * 1000, Double(clip.durationMs), accuracy: 250)
    }

    func testMergeHonorsTrimsAndKeepsAudioInSyncWithVideo() async throws {
        let dir = TestSupport.tempDirectory()
        var clips: [FakeClip] = []
        for index in 1...3 {
            clips.append(try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_\(index).mov", in: dir))
        }
        let ops = AVVideoOps()
        var ranges: [ClipRange] = []
        var expectedMs = 0
        for (index, clip) in clips.enumerated() {
            let ms = try await ops.durationMs(of: clip.url)
            // Clips 2 and 3 are trimmed.
            let start = index == 1 ? 250 : (index == 2 ? 100 : 0)
            let end = index == 1 ? ms - 300 : (index == 2 ? ms - 200 : ms)
            ranges.append(ClipRange(url: clip.url, startMs: start, endMs: end))
            expectedMs += end - start
        }
        // The export order is 3, 1, 2.
        let ordered = [ranges[2], ranges[0], ranges[1]]

        let output = dir.appendingPathComponent("export.mp4")
        try await ops.merge(ordered, to: output, progress: { _ in })

        let mergedMs = try await ops.durationMs(of: output)
        XCTAssertEqual(Double(mergedMs), Double(expectedMs), accuracy: 150)

        // The CI proxy for lip sync: both tracks come out the same length.
        let asset = AVURLAsset(url: output)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(audioTracks.count, 1, "the merged file carries audio")
        XCTAssertEqual(videoTracks.count, 1)
        let audioMs = (try await audioTracks.first?.load(.timeRange).duration.seconds ?? 0) * 1000
        let videoMs = (try await videoTracks.first?.load(.timeRange).duration.seconds ?? 0) * 1000
        XCTAssertEqual(audioMs, videoMs, accuracy: 100)
        XCTAssertEqual(videoMs, Double(expectedMs), accuracy: 150)

        // The file itself: 1080x1920 after the transform, 30 fps, H.264, BT.709.
        let track = try XCTUnwrap(videoTracks.first)
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let oriented = CGRect(origin: .zero, size: natural).applying(transform)
        XCTAssertEqual(abs(oriented.width), 1080, accuracy: 1)
        XCTAssertEqual(abs(oriented.height), 1920, accuracy: 1)
        let frameRate = try await track.load(.nominalFrameRate)
        XCTAssertEqual(Double(frameRate), 30, accuracy: 2)
        let descriptions = try await track.load(.formatDescriptions)
        let description = try XCTUnwrap(descriptions.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(description), kCMVideoCodecType_H264, "codec avc1")
        let transfer = CMFormatDescriptionGetExtension(description,
                                                       extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        XCTAssertEqual(transfer, kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
    }

    func testMakePlayerItemDurationMatchesTheTrimmedTotal() async throws {
        let dir = TestSupport.tempDirectory()
        let first = try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_1.mov", in: dir)
        let second = try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_2.mov", in: dir)
        let ops = AVVideoOps()
        let firstMs = try await ops.durationMs(of: first.url)
        let secondMs = try await ops.durationMs(of: second.url)
        let ranges = [ClipRange(url: first.url, startMs: 200, endMs: firstMs),
                      ClipRange(url: second.url, startMs: 0, endMs: secondMs - 400)]
        let item = try await ops.makePlayerItem(ranges)
        let seconds = try await item.asset.load(.duration).seconds
        XCTAssertEqual(seconds * 1000, Double((firstMs - 200) + (secondMs - 400)), accuracy: 150)
        XCTAssertNil(item.videoComposition, "D27: clips sharing one transform play without a video composition")
    }
}
