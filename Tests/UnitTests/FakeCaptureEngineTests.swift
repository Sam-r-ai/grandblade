import XCTest
import AVFoundation
@testable import GrandBlade

@MainActor
final class FakeCaptureEngineTests: XCTestCase {
    func testFakeEngineWritesPlayableMovieWithRealDuration() async throws {
        let dir = TestSupport.tempDirectory()
        let clip = try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_1.mov", in: dir)

        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.url.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: clip.url.path)
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        XCTAssertGreaterThan(size, 0)

        let asset = AVURLAsset(url: clip.url)
        let playable = try await asset.load(.isPlayable)
        XCTAssertTrue(playable)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)

        let fileMs = try await AVVideoOps().durationMs(of: clip.url)
        XCTAssertEqual(Double(fileMs), clip.wallMs, accuracy: 400)
        XCTAssertEqual(Double(clip.durationMs), clip.wallMs, accuracy: 400)
    }

    func testStopBeforeAnyFrameStillWritesOneFrame() async throws {
        let dir = TestSupport.tempDirectory()
        let engine = FakeCaptureEngine()
        try await engine.configure(position: .front)
        engine.start()
        let collector = SegmentCollector(engine: engine)
        let url = dir.appendingPathComponent("seg_1.mov")

        try engine.startSegment(url: url)
        engine.stopSegment()

        let done = await TestSupport.waitUntil(timeout: 20) { collector.finished != nil || collector.failure != nil }
        collector.cancel()
        engine.stop()
        XCTAssertTrue(done)
        XCTAssertNotNil(collector.finished)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
    }
}
