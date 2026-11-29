import SwiftUI
import GrandBladeCore

@MainActor
struct CameraScreen: View {
    let controller: RecordController
    @Environment(\.scenePhase) private var scenePhase
    @State private var zoomAtGestureStart: Double?

    var body: some View {
        let ringOn = controller.ringVisible
        let ready = controller.permission == .granted && controller.engineError == nil

        ZStack {
            cameraLayers(ringOn: ringOn, ready: ready)
                .accessibilityHidden(controller.coverUp)
                .allowsHitTesting(!controller.coverUp)

            if controller.reviewVisible {
                ReviewView(controller: controller)
                    .transition(.opacity)
                    .zIndex(1)
            }
            if controller.showLibrary {
                LibraryView(controller: controller)
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.25), value: ringOn)
        .animation(.easeInOut(duration: 0.2), value: controller.showLightPanel)
        .animation(.easeInOut(duration: 0.15), value: controller.showUndoCard)
        .animation(.easeInOut(duration: 0.15), value: controller.showMicCard)
        .animation(.easeInOut(duration: 0.2), value: controller.reviewVisible)
        .animation(.easeInOut(duration: 0.2), value: controller.showLibrary)
        .task {
            await controller.start()
        }
        .onDisappear {
            controller.onDisappear()
        }
        .onChange(of: scenePhase) { _, newPhase in
            controller.scenePhaseChanged(newPhase)
        }
        .onChange(of: controller.coverUp) { _, up in
            if up {
                controller.coverPresented()
            } else {
                Task { await controller.start() }
            }
        }
    }

    /// The camera itself: preview, controls and the cards that belong to it.
    private func cameraLayers(ringOn: Bool, ready: Bool) -> some View {
        ZStack {
            // While Review or Library is up, nothing of the camera stays in the accessibility tree
            // (the preview below keeps its place so the session can restart quickly).
            if controller.coverUp {
                Color.black
                    .ignoresSafeArea()
            } else {
                Color.black
                    .ignoresSafeArea()
                    .accessibilityElement()
                    .accessibilityLabel("Camera")
                    .accessibilityIdentifier("camera.screen")
            }

            if ready {
                stage(ringOn: ringOn)

                if !controller.coverUp {
                    CameraControls(controller: controller, ringOn: ringOn)

                    if controller.showLightPanel {
                        VStack(spacing: 0) {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { controller.showLightPanel = false }
                            LightPanelView(controller: controller)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if controller.showMicCard {
                        MicCardView(controller: controller)
                            .transition(.opacity)
                    }

                    if controller.showUndoCard {
                        ConfirmCard(title: "Delete the last segment?",
                                    message: "This removes the clip from this draft.",
                                    confirmTitle: "Delete",
                                    confirmIdentifier: "undo.confirm",
                                    cancelIdentifier: "undo.cancel",
                                    onConfirm: { controller.confirmUndo() },
                                    onCancel: { controller.showUndoCard = false })
                    }
                }
            } else if controller.permission == .denied {
                DeniedView(action: { controller.openSettings() })
            } else if let message = controller.engineError {
                MessageView(text: message)
            }
        }
    }

    // MARK: Preview and ring

    /// Full-screen layer (ignores the safe area): the camera preview, the ring and the touch layer.
    private func stage(ringOn: Bool) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            let inset = controller.lightSettings.ringInset
            let hole = LightGeometry.previewFrame(screenWidth: Double(size.width),
                                                  screenHeight: Double(size.height),
                                                  inset: inset)
            let holeRect = CGRect(x: hole.x, y: hole.y, width: hole.width, height: hole.height)
            let radius = CGFloat(LightGeometry.cornerRadius(screenWidth: Double(size.width), inset: inset))
            let fullRect = CGRect(origin: .zero, size: size)
            let previewRect = ringOn ? holeRect : fullRect

            ZStack {
                CameraPreview(engine: controller.engine)
                    .frame(width: previewRect.width, height: previewRect.height)
                    .clipShape(RoundedRectangle(cornerRadius: ringOn ? radius : 0, style: .continuous))
                    .overlay(touchLayer)
                    .position(x: previewRect.midX, y: previewRect.midY)

                if ringOn {
                    LightRingView(color: controller.lightSettings.ringColor.swiftUIColor,
                                  hole: holeRect,
                                  radius: radius)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
    }

    /// Covers exactly the preview, so tap locations are in the preview view's own coordinates.
    private var touchLayer: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 1, coordinateSpace: .local) { location in
                    controller.lockFocus(atPreviewPoint: location)
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if zoomAtGestureStart == nil {
                                zoomAtGestureStart = controller.zoomFactor
                            }
                            controller.pinchZoom(base: zoomAtGestureStart ?? 1, scale: Double(value.magnification))
                        }
                        .onEnded { _ in
                            zoomAtGestureStart = nil
                        }
                )

            if let point = controller.focusPoint {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.yellow, lineWidth: 2)
                    .frame(width: 74, height: 74)
                    .position(x: point.x, y: point.y)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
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
