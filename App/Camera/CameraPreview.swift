import SwiftUI
import UIKit

/// Hosts the engine's preview view. The engine hands back the same view every time.
struct CameraPreview: UIViewRepresentable {
    let engine: any CaptureEngine

    func makeUIView(context: Context) -> UIView {
        return engine.makePreviewView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {
    }
}
