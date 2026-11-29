import Foundation
import SwiftUI
import GrandBladeCore

/// The segmented progress bar across the top: one piece per clip, a pulsing red piece while recording.
struct SegmentBarView: View {
    let controller: RecordController
    let ringOn: Bool

    private let gap: CGFloat = 2

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let nowMs = RecordController.monotonicMs()
            let durations = controller.machine.segments.map { $0.durationMs }
            let pieces = SegmentBarLayout.pieces(segmentDurationsMs: durations,
                                                 liveMs: controller.liveMs(nowMs: nowMs))
            let pulse = 0.65 + 0.35 * sin(timeline.date.timeIntervalSinceReferenceDate * 6)
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                        let x = CGFloat(piece.start) * width
                        let w = max(3, CGFloat(piece.width) * width - gap)
                        Capsule()
                            .fill(piece.isLive ? CameraTheme.recordRed : CameraTheme.ink(ringOn))
                            .opacity(piece.isLive ? pulse : 1.0)
                            .frame(width: w)
                            .offset(x: x)
                    }
                }
                .frame(width: width, height: proxy.size.height, alignment: .leading)
            }
        }
        .frame(height: 8)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .controlPill(Capsule(), ringOn: ringOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(controller.segmentCount) segments, \(Formatting.duration(ms: controller.machine.totalRecordedMs))")
        .accessibilityIdentifier("camera.segmentBar")
    }
}

/// Small mic pill: the active input's short name and the level meter. Tapping it opens the
/// microphone card (D28).
struct MicMeterView: View {
    let controller: RecordController
    let ringOn: Bool

    var body: some View {
        let level = max(0, min(1, controller.audioLevel))
        let fullName = controller.micActive?.name ?? "iPhone"
        HStack(spacing: 6) {
            Image(systemName: "mic.fill")
                .font(.system(size: 11, weight: .semibold))
                .accessibilityHidden(true)
            Button(action: { controller.openMicCard() }) {
                Text(MicPolicy.shortName(fullName))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fullName)
            .accessibilityHint("Choose the microphone")
            .accessibilityIdentifier("camera.micName")
            ZStack(alignment: .leading) {
                Capsule().fill(CameraTheme.ink(ringOn).opacity(0.25))
                GeometryReader { proxy in
                    Capsule()
                        .fill(CameraTheme.ink(ringOn))
                        .frame(width: max(2, proxy.size.width * CGFloat(level)))
                }
            }
            .frame(width: 36, height: 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Microphone level")
            .accessibilityValue("\(Int((level * 100).rounded()))%")
            .accessibilityIdentifier("camera.micLevel")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .controlPill(Capsule(), ringOn: ringOn)
        .contentShape(Capsule())
        .onTapGesture { controller.openMicCard() }
    }
}
