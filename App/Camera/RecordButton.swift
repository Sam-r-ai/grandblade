import SwiftUI

struct RecordButton: View {
    let isRecording: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(tint, lineWidth: 4)
                    .frame(width: 80, height: 80)
                RoundedRectangle(cornerRadius: isRecording ? 8 : 30, style: .continuous)
                    .fill(Color(red: 1.0, green: 0.27, blue: 0.23))
                    .frame(width: isRecording ? 30 : 60, height: isRecording ? 30 : 60)
            }
            .frame(width: 88, height: 88)
            .contentShape(Circle())
            .animation(.easeInOut(duration: 0.18), value: isRecording)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("camera.record")
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        .accessibilityValue(isRecording ? "recording" : "idle")
    }
}
