import SwiftUI

/// Colors for camera controls. With the ring on, every control sits on a light pill with
/// dark ink (D9); with the ring off, a dark translucent pill with white ink.
enum CameraTheme {
    static let recordRed = Color(red: 1.0, green: 0.27, blue: 0.23)

    static func ink(_ ringOn: Bool) -> Color {
        return ringOn ? Color(white: 0.08) : Color.white
    }

    static func pill(_ ringOn: Bool) -> Color {
        return ringOn ? Color.white.opacity(0.85) : Color.black.opacity(0.4)
    }
}

private struct PillStyle<S: InsettableShape>: ViewModifier {
    let shape: S
    let ringOn: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(CameraTheme.ink(ringOn))
            .background(shape.fill(CameraTheme.pill(ringOn)))
            .overlay(shape.strokeBorder(Color.black.opacity(ringOn ? 0.15 : 0.0), lineWidth: 1))
    }
}

extension View {
    /// Puts the view on the control pill for the current ring state.
    func controlPill<S: InsettableShape>(_ shape: S, ringOn: Bool) -> some View {
        return modifier(PillStyle(shape: shape, ringOn: ringOn))
    }
}
