import SwiftUI
import GrandBladeCore

/// M1 placeholder for the review screen; M2 replaces it with the clip strip and trimming.
struct ReviewPlaceholderView: View {
    let controller: RecordController

    var body: some View {
        ZStack {
            Color(white: 0.06)
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel("Review")
                .accessibilityIdentifier("review.screen")

            VStack(alignment: .leading, spacing: 16) {
                Text("Review")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Total \(Formatting.duration(ms: controller.machine.totalRecordedMs))")
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.75))

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(controller.machine.segments.enumerated()), id: \.element.id) { index, segment in
                            HStack {
                                Text("Segment \(index + 1)")
                                    .font(.system(size: 16, weight: .semibold))
                                Spacer()
                                Text(segment.camera == .front ? "Front" : "Back")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Color.white.opacity(0.7))
                                Text(Formatting.duration(ms: segment.durationMs))
                                    .font(.system(size: 15, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.1)))
                        }
                    }
                }

                if let toast = controller.toast {
                    Text(toast)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("review.toast")
                }

                HStack(spacing: 12) {
                    Button(action: { controller.returnToCamera() }) {
                        Text("Back to camera")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("review.back")

                    Button(action: { controller.saveAllToPhotos() }) {
                        Text("Save to Photos")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(Color(red: 1.0, green: 0.71, blue: 0.42)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("review.saveAll")
                }
            }
            .foregroundStyle(Color.white)
            .padding(20)
        }
        .preferredColorScheme(.dark)
    }
}
