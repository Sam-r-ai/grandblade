import XCTest
import AVFoundation
@testable import GrandBlade

@MainActor
final class VideoOpsTests: XCTestCase {
    func testDurationAndThumbnailOnFakeClip() async throws {
        let dir = TestSupport.tempDirectory()
        let clip = try await TestSupport.recordFakeClip(seconds: 1.0, name: "seg_1.mov", in: dir)
        let ops = AVVideoOps()

        let ms = try await ops.durationMs(of: clip.url)
        XCTAssertEqual(Double(ms), Double(clip.durationMs), accuracy: 400)

        let thumb = dir.appendingPathComponent("thumb.jpg")
        try await ops.thumbnail(of: clip.url, atMs: 0, to: thumb, maxDimension: 512)
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumb.path))
        let data = try Data(contentsOf: thumb)
        XCTAssertGreaterThan(data.count, 0)
        // JPEG files start with FF D8.
        XCTAssertEqual(data.prefix(2), Data([0xFF, 0xD8]))
    }

    func testMergeTwoFakeClips() async throws {
        let dir = TestSupport.tempDirectory()
        let first = try await TestSupport.recordFakeClip(seconds: 0.9, name: "seg_1.mov", in: dir)
        let second = try await TestSupport.recordFakeClip(seconds: 0.9, name: "seg_2.mov", in: dir)
        let ops = AVVideoOps()

        let firstMs = try await ops.durationMs(of: first.url)
        let secondMs = try await ops.durationMs(of: second.url)
        let output = dir.appendingPathComponent("export.mp4")
        try await ops.merge([
            ClipRange(url: first.url, startMs: 0, endMs: firstMs),
            ClipRange(url: second.url, startMs: 0, endMs: secondMs)
        ], to: output, progress: { _ in })

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        let asset = AVURLAsset(url: output)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(videoTracks.count, 1)

        let mergedMs = try await ops.durationMs(of: output)
        XCTAssertEqual(Double(mergedMs), Double(firstMs + secondMs), accuracy: 300)

        if let track = videoTracks.first {
            let natural = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let oriented = CGRect(origin: .zero, size: natural).applying(transform)
            XCTAssertEqual(abs(oriented.width), 1080, accuracy: 1)
            XCTAssertEqual(abs(oriented.height), 1920, accuracy: 1)
        }
    }
}
