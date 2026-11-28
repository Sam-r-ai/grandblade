import SwiftUI
import GrandBladeCore

extension RGBColor {
    var swiftUIColor: Color {
        return Color(red: red, green: green, blue: blue)
    }
}

/// The full-screen rectangle minus a rounded hole where the preview sits.
struct RingShape: Shape {
    var hole: CGRect
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius))
        return path
    }
}

/// The ring light: a solid color around the preview. UI only; never part of the video file.
struct LightRingView: View {
    let color: Color
    let hole: CGRect
    let radius: CGFloat

    var body: some View {
        RingShape(hole: hole, radius: radius)
            .fill(color, style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Ring light")
            .accessibilityIdentifier("camera.ring")
    }
}
