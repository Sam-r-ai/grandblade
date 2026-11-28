import SwiftUI
import GrandBladeCore

@MainActor
struct CameraScreen: View {
    @State private var controller: RecordController
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _controller = State(initialValue: AppEnvironment.makeController())
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let ringOn = controller.ringVisible
            let inset = controller.lightSettings.ringInset
            let hole = LightGeometry.previewFrame(screenWidth: Double(size.width),
                                                  screenHeight: Double(size.height),
                                                  inset: inset)
            let holeRect = CGRect(x: hole.x, y: hole.y, width: hole.width, height: hole.height)
            let radius = CGFloat(LightGeometry.cornerRadius(screenWidth: Double(size.width), inset: inset))
            let fullRect = CGRect(origin: .zero, size: size)
            let previewRect = ringOn ? holeRect : fullRect
            let iconColor: Color = ringOn ? Color(white: 0.08) : Color.white

            ZStack {
                Color.black
                    .accessibilityElement()
                    .accessibilityLabel("Camera")
                    .accessibilityIdentifier("camera.screen")

                if controller.permission == .granted && controller.engineError == nil {
                    CameraPreview(engine: controller.engine)
                        .frame(width: previewRect.width, height: previewRect.height)
                        .clipShape(RoundedRectangle(cornerRadius: ringOn ? radius : 0, style: .continuous))
                        .position(x: previewRect.midX, y: previewRect.midY)
                }

                if ringOn {
                    LightRingView(color: controller.lightSettings.ringColor.swiftUIColor,
                                  hole: holeRect,
                                  radius: radius)
                        .transition(.opacity)
                }

                if controller.permission == .granted && controller.engineError == nil {
                    controls(iconColor: iconColor)
                    toastView
                } else if controller.permission == .denied {
                    DeniedView(action: { controller.openSettings() })
                } else if let message = controller.engineError {
                    MessageView(text: message)
                }
            }
            .frame(width: size.width, height: size.height)
            .animation(.easeInOut(duration: 0.25), value: ringOn)
        }
        .ignoresSafeArea()
        .background(Color.black)
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .task {
            await controller.start()
        }
        .onDisappear {
            controller.onDisappear()
        }
        .onChange(of: scenePhase) { _, newPhase in
            controller.scenePhaseChanged(newPhase)
        }
    }

    // MARK: Controls

    private func controls(iconColor: Color) -> some View {
        VStack {
            HStack(alignment: .center) {
                elapsedLabel(iconColor: iconColor)
                Spacer()
                segmentCountChip(iconColor: iconColor)
            }
            .padding(.horizontal, 24)
            .padding(.top, 58)

            Spacer()

            ZStack {
                RecordButton(isRecording: controller.isRecording,
                             tint: iconColor,
                             action: { controller.toggleRecord() })
                HStack {
                    lightButton(iconColor: iconColor)
                    Spacer()
                }
                .padding(.horizontal, 32)
            }
            .padding(.bottom, 44)
        }
    }

    private func elapsedLabel(iconColor: Color) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let ms = controller.machine.elapsedMs(nowMs: RecordController.monotonicMs())
            Text(Formatting.duration(ms: ms))
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(iconColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.black.opacity(controller.ringVisible ? 0.0 : 0.35)))
                .accessibilityIdentifier("camera.elapsed")
        }
    }

    private func segmentCountChip(iconColor: Color) -> some View {
        let count = controller.savedCount
        return Text(count == 1 ? "1 clip" : "\(count) clips")
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(iconColor.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(controller.ringVisible ? 0.0 : 0.35)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Clips saved this session")
            .accessibilityValue("\(count)")
            .accessibilityIdentifier("camera.segmentCount")
    }

    private func lightButton(iconColor: Color) -> some View {
        let isOn = controller.isLightOn
        return Button(action: { controller.toggleLight() }) {
            Image(systemName: isOn ? "sun.max.fill" : "sun.max")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.black.opacity(controller.ringVisible ? 0.0 : 0.35)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("camera.light")
        .accessibilityLabel("Light")
        .accessibilityValue(isOn ? "on" : "off")
    }

    @ViewBuilder
    private var toastView: some View {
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
                    .padding(.bottom, 160)
            }
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }
}

private struct DeniedView: View {
    let action: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text("Camera and microphone access is needed to record.")
                .font(.system(size: 17, weight: .regular))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.white)
            Button(action: action) {
                Text("Open Settings")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color(red: 1.0, green: 0.71, blue: 0.42)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("camera.openSettings")
        }
        .padding(32)
    }
}

private struct MessageView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 17, weight: .regular))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.white)
            .padding(32)
    }
}
