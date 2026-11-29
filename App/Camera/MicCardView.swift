import SwiftUI
import GrandBladeCore

/// D28: in-view card listing the available microphones; the active one is checked.
/// Picking one saves it and closes the card; "Automatic" clears the choice.
struct MicCardView: View {
    let controller: RecordController

    var body: some View {
        let inputs = controller.micInputs
        let activeUID = controller.micActive?.uid
        let automatic = controller.micPreferredUID == nil
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { controller.showMicCard = false }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Microphone")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                    Spacer()
                    Button(action: { controller.showMicCard = false }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close microphone list")
                    .accessibilityIdentifier("mic.close")
                }

                ForEach(Array(inputs.enumerated()), id: \.element.uid) { index, input in
                    optionRow(title: input.name,
                              checked: input.uid == activeUID,
                              identifier: "mic.option.\(index)",
                              value: input.uid == activeUID ? "selected" : "") {
                        controller.chooseMic(uid: input.uid)
                    }
                }

                optionRow(title: "Automatic",
                          checked: false,
                          identifier: "mic.auto",
                          value: automatic ? "selected" : "") {
                    controller.chooseMic(uid: nil)
                }
                Text("Automatic uses a USB or wired mic when one is plugged in, otherwise the iPhone. Bluetooth is only used when you pick it.")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.65))
                if controller.isRecording {
                    Text("A change takes effect when this clip stops.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
            }
            .foregroundStyle(Color.white)
            .padding(18)
            .frame(maxWidth: 340)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(white: 0.09))
                    .accessibilityElement()
                    .accessibilityLabel("Microphone")
                    .accessibilityIdentifier("mic.card")
            )
            .padding(24)
        }
    }

    private func optionRow(title: String, checked: Bool, identifier: String, value: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                Spacer()
                if checked || value == "selected" {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(value == "selected" ? 0.22 : 0.1)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityIdentifier(identifier)
    }
}
