import XCTest
import AVFoundation
import UIKit
@testable import GrandBlade

/// D27: the Review preview plays the composition without a video composition when every clip shares
/// one transform (the simulator never displays composition-backed playback).
@MainActor
final class PreviewPlaybackTests: XCTestCase {
    func testPreviewItemHasNoVideoCompositionAndCarriesTheSourceTransform() async throws {
        let dir = TestSupport.tempDirectory()
        let first = try await TestSupport.recordFakeClip(seconds: 1.0, name: "seg_1.mov", in: dir)
        let second = try await TestSupport.recordFakeClip(seconds: 1.0, name: "seg_2.mov", in: dir)
        let ranges = [ClipRange(url: first.url, startMs: 0, endMs: first.durationMs),
                      ClipRange(url: second.url, startMs: 0, endMs: second.durationMs)]
        let ops = AVVideoOps()
        let item = try await ops.makePlayerItem(ranges)
        XCTAssertNil(item.videoComposition)

        let sourceTracks = try await AVURLAsset(url: first.url).loadTracks(withMediaType: .video)
        let sourceTrack = try XCTUnwrap(sourceTracks.first)
        let sourceTransform = try await sourceTrack.load(.preferredTransform)
        let tracks = try await item.asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let transform = try await track.load(.preferredTransform)
        XCTAssertEqual(transform, sourceTransform)

        // The export still re-encodes through the hand-built composition.
        let built = try await ops.buildComposition(ranges, forExport: true)
        XCTAssertNotNil(built.uniformTransform)
        XCTAssertEqual(built.videoComposition.renderSize, CGSize(width: 1080, height: 1920))
    }

    func testPreviewLayerReachesReadyForDisplay() async throws {
        let dir = TestSupport.tempDirectory()
        let clip = try await TestSupport.recordFakeClip(seconds: 1.0, name: "seg_1.mov", in: dir)
        let item = try await AVVideoOps().makePlayerItem([ClipRange(url: clip.url, startMs: 0, endMs: clip.durationMs)])
        let player = AVPlayer(playerItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.frame = CGRect(x: 0, y: 0, width: 270, height: 480)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        scenes.flatMap { $0.windows }.first?.rootViewController?.view.layer.addSublayer(layer)
        let ready = await TestSupport.waitUntil(timeout: 10) { layer.isReadyForDisplay }
        XCTAssertTrue(ready, "the preview layer should show a frame")
        layer.removeFromSuperlayer()
    }
}
