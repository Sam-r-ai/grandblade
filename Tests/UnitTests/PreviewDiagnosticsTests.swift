import XCTest
import AVFoundation
import UIKit
@testable import GrandBlade

/// Diagnostic for the black Review preview: which composition variants reach isReadyForDisplay on
/// the CI simulator. It prints a PREVIEWDIAG line per variant and never fails on the outcome.
@MainActor
final class PreviewDiagnosticsTests: XCTestCase {
    private func host() -> UIView? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first?.rootViewController?.view
    }

    private func probe(_ name: String, item: AVPlayerItem) async {
        let player = AVPlayer(playerItem: item)
        let layer = AVPlayerLayer(player: player)
        layer.frame = CGRect(x: 0, y: 0, width: 270, height: 480)
        host()?.layer.addSublayer(layer)
        player.play()
        let started = Date()
        var readyAt: Double = -1
        while Date().timeIntervalSince(started) < 15 {
            if layer.isReadyForDisplay {
                readyAt = Date().timeIntervalSince(started)
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let err = (item.error as NSError?).map { "\($0.domain) \($0.code)" } ?? "none"
        print("PREVIEWDIAG \(name): readyForDisplayAfter=\(readyAt)s status=\(item.status.rawValue) error=\(err) size=\(item.presentationSize) time=\(player.currentTime().seconds) hostFound=\(host() != nil)")
        player.pause()
        layer.removeFromSuperlayer()
    }

    func testWhichPreviewVariantsRender() async throws {
        let dir = TestSupport.tempDirectory()
        let first = try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_1.mov", in: dir)
        let second = try await TestSupport.recordFakeClip(seconds: 1.2, name: "seg_2.mov", in: dir)
        let ranges = [ClipRange(url: first.url, startMs: 0, endMs: first.durationMs),
                      ClipRange(url: second.url, startMs: 0, endMs: second.durationMs)]
        let ops = AVVideoOps()
        let built = try await ops.buildComposition(ranges, forExport: false)

        // The instruction layout, and whether AVFoundation calls the composition valid.
        let total = built.composition.duration
        var coverage = ""
        for instruction in built.videoComposition.instructions {
            coverage += "[\(instruction.timeRange.start.seconds)-\(CMTimeRangeGetEnd(instruction.timeRange).seconds)] "
        }
        let valid = try await built.videoComposition.isValid(for: built.composition,
                                                   timeRange: CMTimeRange(start: .zero, duration: total),
                                                   validationDelegate: nil)
        print("PREVIEWDIAG layout: compositionDuration=\(total.seconds) instructions=\(coverage) isValid=\(valid) trackIDs=\(built.composition.tracks.map { $0.trackID })")

        let a = AVPlayerItem(asset: built.composition)
        a.videoComposition = built.videoComposition
        await probe("A composition+handBuiltVideoComposition", item: a)

        let b = AVPlayerItem(asset: built.composition)
        await probe("B composition only", item: b)

        let c = AVPlayerItem(asset: built.composition)
        c.videoComposition = AVVideoComposition(propertiesOf: built.composition)
        await probe("C composition+systemVideoComposition", item: c)

        let d = AVPlayerItem(url: first.url)
        await probe("D raw first clip", item: d)

        let e = AVPlayerItem(asset: built.composition)
        let small = built.videoComposition.mutableCopy() as? AVMutableVideoComposition
        small?.renderSize = CGSize(width: 540, height: 960)
        e.videoComposition = small
        await probe("E hand-built at half size (transforms not rescaled)", item: e)
    }
}
