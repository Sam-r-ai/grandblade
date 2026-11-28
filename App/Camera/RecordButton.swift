import SwiftUI

struct RecordButton: View {
    let isRecording: Bool
    let ringOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(CameraTheme.ink(ringOn), lineWidth: 4)
                    .frame(width: 80, height: 80)
                RoundedRectangle(cornerRadius: isRecording ? 8 : 30, style: .continuous)
                    .fill(CameraTheme.recordRed)
                    .frame(width: isRecording ? 30 : 60, height: isRecording ? 30 : 60)
            }
            .frame(width: 92, height: 92)
            .controlPill(Circle(), ringOn: ringOn)
            .contentShape(Circle())
            .animation(.easeInOut(duration: 0.18), value: isRecording)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("camera.record")
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        .accessibilityValue(isRecording ? "recording" : "idle")
    }
}
