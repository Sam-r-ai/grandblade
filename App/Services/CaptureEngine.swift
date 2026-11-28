import UIKit
import GrandBladeCore

struct CapturedSegment: Equatable {
    let url: URL
    let durationMs: Int
}

enum CaptureEvent {
    case interruptionBegan
    case interruptionEnded
    case segmentFinished(CapturedSegment)          // normal stop OR interruption
    case segmentFailed(url: URL, message: String)
    case runtimeError(String)
}

enum CaptureError: Error {
    case cameraUnavailable, microphoneUnavailable, notConfigured
    case alreadyRecording, notRecording
    case configurationFailed(String)
}

@MainActor
protocol CaptureEngine: AnyObject {
    var position: CameraPosition { get }
    var isRunning: Bool { get }
    var isRecording: Bool { get }
    var zoomRange: ClosedRange<Double> { get }          // device min...min(max, 10)
    var exposureBiasRange: ClosedRange<Double> { get }
    var hasTorch: Bool { get }
    var events: AsyncStream<CaptureEvent> { get }       // one consumer: RecordController
    var audioLevels: AsyncStream<Double> { get }        // 0...1 (AudioMeter.level), ~15 Hz

    func configure(position: CameraPosition) async throws
    func start()
    func stop()
    func makePreviewView() -> UIView
    func setPreviewMirrored(_ mirrored: Bool)
    func startSegment(url: URL) throws
    func stopSegment()                                  // result arrives as an event
    func flip() async throws -> CameraPosition
    func setZoom(_ factor: Double)
    func setTorch(_ on: Bool)
    func lockFocusExposure(atPreviewPoint point: CGPoint)   // point in the preview view's coordinates
    func unlockFocusExposure()
    func setExposureBias(_ bias: Double)
}
