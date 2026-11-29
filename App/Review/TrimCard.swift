import SwiftUI
import AVFoundation
import GrandBladeCore

/// D19: trim one clip with two sliders over its filmstrip, with a live preview that seeks to the
/// handle being moved. An in-view card (not a system sheet) so UI tests can drive it.
@MainActor
struct TrimCard: View {
    let controller: RecordController
    let segment: SegmentInfo
    let onClose: () -> Void

    @State private var startMs: Int
    @State private var endMs: Int
    @State private var player: AVPlayer?

    private static let filmstripCount = 6

    init(controller: RecordController, segment: SegmentInfo, onClose: @escaping () -> Void) {
        self.controller = controller
        self.segment = segment
        self.onClose = onClose
        _startMs = State(initialValue: segment.trimStartMs)
        _endMs = State(initialValue: segment.trimEndMs)
    }

    private var durationMs: Int { max(1, segment.durationMs) }
    private var minimumMs: Int { min(RecorderMachine.minimumSegmentMs, durationMs) }
    private var sliderMax: Double { max(0.001, Double(durationMs) / 1000) }
    private var clipURL: URL { controller.projects.projectURL.appendingPathComponent(segment.fileName) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text("Trim clip")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .accessibilityIdentifier("trim.sheet")

                preview
                filmstrip

                Text("\(EditorFormat.stamp(ms: startMs)) \u{2013} \(EditorFormat.stamp(ms: endMs))")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityIdentifier("trim.value")

                VStack(spacing: 6) {
                    sliderRow(title: "Start", identifier: "trim.start",
                              value: Binding(get: { Double(startMs) / 1000 },
                                             set: { setStart(Int(($0 * 1000).rounded())) }))
                    sliderRow(title: "End", identifier: "trim.end",
                              value: Binding(get: { Double(endMs) / 1000 },
                                             set: { setEnd(Int(($0 * 1000).rounded())) }))
                }

                HStack(spacing: 12) {
                    Button(action: { onClose() }) {
                        Text("Cancel")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trim.cancel")

                    Button(action: apply) {
                        Text("Done")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(AppTheme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("trim.done")
                }
            }
            .foregroundStyle(Color.white)
            .padding(18)
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(AppTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(AppTheme.cardStroke, lineWidth: 1))
            .padding(16)
        }
        .onAppear {
            PlaybackAudio.shared.begin()
            if player == nil {
                let created = AVPlayer(url: clipURL)
                created.isMuted = true
                player = created
                seek(to: startMs)
            }
        }
        .onDisappear {
            player?.pause()
            PlaybackAudio.shared.end()
        }
    }

    private var preview: some View {
        Group {
            if let player = player {
                PlayerLayerView(player: player)
            } else {
                Color.black
            }
        }
        .frame(width: 112, height: 199)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityHidden(true)
    }

    private var filmstrip: some View {
        let folder = controller.projects.projectURL
        return HStack(spacing: 2) {
            ForEach(0..<TrimCard.filmstripCount, id: \.self) { index in
                ClipThumbnail(source: clipURL,
                              cache: folder.appendingPathComponent(ThumbnailCache.filmstripName(forSegmentFile: segment.fileName, index: index)),
                              atMs: durationMs * (2 * index + 1) / (2 * TrimCard.filmstripCount),
                              maxDimension: 160)
                    .frame(height: 52)
                    .frame(maxWidth: .infinity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    private func sliderRow(title: String, identifier: String, value: Binding<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.65))
                .frame(width: 40, alignment: .leading)
            Slider(value: value, in: 0...sliderMax)
                .tint(AppTheme.accent)
                .accessibilityLabel(title)
                .accessibilityIdentifier(identifier)
        }
    }

    // The handle being moved is limited so the clip never gets shorter than the minimum.

    private func setStart(_ ms: Int) {
        let limited = min(max(0, ms), max(0, endMs - minimumMs))
        startMs = limited
        seek(to: limited)
    }

    private func setEnd(_ ms: Int) {
        let limited = min(max(ms, startMs + minimumMs), durationMs)
        endMs = limited
        seek(to: max(startMs, limited - 100))
    }

    private func seek(to ms: Int) {
        player?.seek(to: CMTime(value: Int64(ms), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func apply() {
        let clamped = TrimMath.clamp(startMs: startMs, endMs: endMs, durationMs: segment.durationMs)
        controller.trimSegment(id: segment.id, startMs: clamped.startMs, endMs: clamped.endMs)
        onClose()
    }
}
