import XCTest
import AVFoundation
@testable import GrandBlade

enum TestSupportError: Error {
    case recordingFailed(String)
}

struct FakeClip {
    let url: URL
    let durationMs: Int
    let wallMs: Double
}

/// Collects segment events from an engine so tests can poll for them.
@MainActor
final class SegmentCollector {
    private(set) var finished: CapturedSegment?
    private(set) var failure: String?
    private var task: Task<Void, Never>?

    init(engine: any CaptureEngine) {
        let stream = engine.events
        task = Task { [weak self] in
            for await event in stream {
                switch event {
                case .segmentFinished(let segment):
                    self?.finished = segment
                case .segmentFailed(_, let message):
                    self?.failure = message
                default:
                    break
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

@MainActor
enum TestSupport {
    /// Polls `condition` every 50 ms until it is true or `timeout` seconds pass.
    static func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    static func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("grandblade-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Records a synthetic clip with the fake engine for about `seconds` seconds.
    static func recordFakeClip(seconds: Double, name: String, in directory: URL) async throws -> FakeClip {
        let engine = FakeCaptureEngine()
        try await engine.configure(position: .front)
        engine.start()
        let collector = SegmentCollector(engine: engine)
        let url = directory.appendingPathComponent(name)

        // Start the wall clock after startSegment returns: the engine times from the end of
        // writer setup, which can take hundreds of ms on a slow CI simulator.
        try engine.startSegment(url: url)
        let startedAt = Date()
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        engine.stopSegment()
        let wallMs = Date().timeIntervalSince(startedAt) * 1000

        _ = await waitUntil(timeout: 20) { collector.finished != nil || collector.failure != nil }
        collector.cancel()
        engine.stop()

        guard let segment = collector.finished else {
            throw TestSupportError.recordingFailed(collector.failure ?? "no segmentFinished event")
        }
        return FakeClip(url: url, durationMs: segment.durationMs, wallMs: wallMs)
    }
}

/// A fake screen whose brightness the tests control.
@MainActor
final class FakeScreen: ScreenBrightnessControlling {
    var brightness: CGFloat

    init(brightness: CGFloat) {
        self.brightness = brightness
    }
}
