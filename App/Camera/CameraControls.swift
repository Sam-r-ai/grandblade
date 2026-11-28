import SwiftUI
import GrandBladeCore

/// Every on-screen control of the Camera screen. All controls sit on pills (see CameraTheme),
/// and the whole layer stays inside the safe area.
struct CameraControls: View {
    let controller: RecordController
    let ringOn: Bool

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                topBar
                // Room for the director card under the lens (not built yet).
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            rightRail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 12)

            leftFocusColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.leading, 12)

            if let seconds = controller.countdownSecondsLeft {
                Text("\(seconds)")
                    .font(.system(size: 140, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white)
                    .shadow(color: Color.black.opacity(0.6), radius: 12)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Countdown")
                    .accessibilityValue("\(seconds)")
                    .accessibilityIdentifier("camera.countdown")
            }

            if let text = controller.toast {
                VStack {
                    Spacer()
                    Text(text)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .accessibilityIdentifier("camera.toast")
                        .padding(.bottom, 150)
                }
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: Top

    private var topBar: some View {
        VStack(spacing: 10) {
            SegmentBarView(controller: controller, ringOn: ringOn)
            HStack(spacing: 8) {
                closeButton
                elapsedLabel
                MicMeterView(controller: controller, ringOn: ringOn)
                Spacer(minLength: 0)
                segmentCountChip
            }
        }
    }

    private var closeButton: some View {
        Button(action: { controller.requestDiscard() }) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .frame(width: 40, height: 40)
                .controlPill(Circle(), ringOn: ringOn)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!controller.canDiscard)
        .opacity(controller.canDiscard ? 1 : 0.45)
        .accessibilityLabel("Close")
        .accessibilityIdentifier("camera.close")
    }

    private var elapsedLabel: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let ms = controller.machine.elapsedMs(nowMs: RecordController.monotonicMs())
            Text(Formatting.duration(ms: ms))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .controlPill(Capsule(), ringOn: ringOn)
                .accessibilityIdentifier("camera.elapsed")
        }
    }

    private var segmentCountChip: some View {
        let count = controller.segmentCount
        return Text(count == 1 ? "1 clip" : "\(count) clips")
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .controlPill(Capsule(), ringOn: ringOn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clips in this draft")
            .accessibilityValue("\(count)")
            .accessibilityIdentifier("camera.segmentCount")
    }

    // MARK: Right rail

    private var rightRail: some View {
        VStack(spacing: 14) {
            railButton(identifier: "camera.flip",
                       label: "Flip camera",
                       value: controller.cameraPosition.rawValue,
                       enabled: controller.canFlip,
                       action: { controller.flipCamera() }) {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 20, weight: .semibold))
            }

            lightButton

            railButton(identifier: "camera.timer",
                       label: "Timer",
                       value: controller.machine.countdown.label,
                       enabled: controller.canChangeTimer,
                       action: { controller.cycleTimer() }) {
                if controller.machine.countdown == .off {
                    Image(systemName: "timer")
                        .font(.system(size: 20, weight: .semibold))
                } else {
                    Text(controller.machine.countdown.label)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
            }

            railButton(identifier: "camera.zoom",
                       label: "Zoom",
                       value: ZoomMath.label(controller.zoomFactor),
                       enabled: true,
                       action: { controller.cycleZoom() }) {
                Text(ZoomMath.label(controller.zoomFactor))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
        }
    }

    private func railButton<Content: View>(identifier: String,
                                           label: String,
                                           value: String,
                                           enabled: Bool,
                                           action: @escaping () -> Void,
                                           @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: 50, height: 50)
                .controlPill(Circle(), ringOn: ringOn)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityIdentifier(identifier)
    }

    /// Tap toggles the light; a 0.4 s long press opens the light panel. Not a Button, so the
    /// long press can win; VoiceOver gets the same two actions.
    private var lightButton: some View {
        let isOn = controller.isLightOn
        return Image(systemName: isOn ? "sun.max.fill" : "sun.max")
            .font(.system(size: 21, weight: .semibold))
            .frame(width: 50, height: 50)
            .controlPill(Circle(), ringOn: ringOn)
            .contentShape(Circle())
            .gesture(
                LongPressGesture(minimumDuration: 0.4)
                    .exclusively(before: TapGesture())
                    .onEnded { value in
                        switch value {
                        case .first:
                            controller.showLightPanel = true
                        case .second:
                            controller.toggleLight()
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Light")
            .accessibilityValue(isOn ? "on" : "off")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { controller.toggleLight() }
            .accessibilityAction(named: "Light settings") { controller.showLightPanel = true }
            .accessibilityIdentifier("camera.light")
    }

    // MARK: Left column (focus lock and exposure)

    @ViewBuilder
    private var leftFocusColumn: some View {
        if controller.focusLocked {
            VStack(spacing: 12) {
                Button(action: { controller.unlockFocus() }) {
                    Text("AE/AF lock")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .controlPill(Capsule(), ringOn: ringOn)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("AE/AF lock")
                .accessibilityHint("Tap to unlock")
                .accessibilityIdentifier("camera.focusLock")

                exposureSlider
            }
        }
    }

    private var exposureSlider: some View {
        let range = controller.exposureSliderRange
        return Group {
            if range.lowerBound < range.upperBound {
                Slider(value: Binding(get: { controller.exposureBias },
                                      set: { controller.setExposure($0) }),
                       in: range)
                    .tint(CameraTheme.ink(ringOn))
                    .frame(width: 150)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 34, height: 150)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
                    .controlPill(Capsule(), ringOn: ringOn)
                    .accessibilityLabel("Exposure")
                    .accessibilityIdentifier("camera.exposure")
            }
        }
    }

    // MARK: Bottom

    private var bottomBar: some View {
        ZStack {
            RecordButton(isRecording: controller.isRecording,
                         ringOn: ringOn,
                         action: { controller.toggleRecord() })
            HStack {
                undoButton
                Spacer()
                doneButton
            }
        }
    }

    private var undoButton: some View {
        let enabled = controller.machine.canUndo
        return Button(action: { controller.requestUndo() }) {
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 52, height: 52)
                .controlPill(Circle(), ringOn: ringOn)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel("Undo last segment")
        .accessibilityIdentifier("camera.undo")
    }

    private var doneButton: some View {
        let enabled = controller.machine.canFinish
        return Button(action: { controller.finish() }) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .bold))
                Text("Done")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, 18)
            .frame(height: 52)
            .controlPill(Capsule(), ringOn: ringOn)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel("Done")
        .accessibilityIdentifier("camera.done")
    }
}
