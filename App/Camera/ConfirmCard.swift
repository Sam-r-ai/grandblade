import SwiftUI

/// In-view confirmation (D10): system alerts do not reliably carry accessibility identifiers.
struct ConfirmCard: View {
    let title: String
    let message: String
    let confirmTitle: String
    let confirmIdentifier: String
    let cancelIdentifier: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onCancel() }
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(white: 0.08))
                        .multilineTextAlignment(.center)
                    Text(message)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Color(white: 0.35))
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Cancel")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(white: 0.08))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color(white: 0.9)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(cancelIdentifier)

                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Color(red: 0.86, green: 0.18, blue: 0.16)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(confirmIdentifier)
                }
            }
            .padding(22)
            .frame(maxWidth: 320)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white))
            .padding(24)
        }
        .transition(.opacity)
    }
}
