import SwiftUI
import AVFoundation
import UIKit

/// Amber accent shared with the camera screen.
enum AppTheme {
    static let accent = Color(red: 1.0, green: 0.71, blue: 0.42)
    static let background = Color(white: 0.06)
    static let card = Color(white: 0.13)
    static let cardStroke = Color.white.opacity(0.08)
    static let danger = Color(red: 0.86, green: 0.18, blue: 0.16)
}

/// A UIView whose layer is an AVPlayerLayer (no system playback controls).
final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { return AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // layerClass guarantees the cast.
        return layer as! AVPlayerLayer
    }

    /// Called on the main queue whenever the layer's `isReadyForDisplay` changes.
    var onReadyForDisplay: ((Bool) -> Void)?
    private var readyObservation: NSKeyValueObservation?

    func observeReadiness() {
        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
            let ready = layer.isReadyForDisplay
            DispatchQueue.main.async { self?.onReadyForDisplay?(ready) }
        }
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect
    /// Optional: told when the layer has a frame to show (Review reports it in its accessibility value).
    var onReadyForDisplay: ((Bool) -> Void)?

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = gravity
        view.onReadyForDisplay = onReadyForDisplay
        view.observeReadiness()
        return view
    }

    func updateUIView(_ view: PlayerLayerUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
        view.onReadyForDisplay = onReadyForDisplay
        if let callback = onReadyForDisplay {
            let ready = view.playerLayer.isReadyForDisplay
            DispatchQueue.main.async { callback(ready) }
        }
    }
}

/// Thumbnails are generated once into a JPEG in the project folder and then loaded from disk.
enum ThumbnailCache {
    private static let memory = NSCache<NSString, UIImage>()

    /// File checks, frame extraction and JPEG decoding all run off the main actor.
    static func load(source: URL, cache: URL, atMs: Int, maxDimension: Int) async -> UIImage? {
        let key = cache.path as NSString
        if let hit = memory.object(forKey: key) {
            return hit
        }
        let image: UIImage? = await Task.detached(priority: .utility) {
            if !FileManager.default.fileExists(atPath: cache.path) {
                guard FileManager.default.fileExists(atPath: source.path) else { return nil }
                try? await AVVideoOps().thumbnail(of: source, atMs: atMs, to: cache, maxDimension: maxDimension)
            }
            guard let loaded = UIImage(contentsOfFile: cache.path) else { return nil }
            return loaded.preparingForDisplay() ?? loaded
        }.value
        if let image = image {
            memory.setObject(image, forKey: key)
        }
        return image
    }

    /// "seg_3.mov" -> "thumb_seg_3.jpg"
    static func clipThumbnailName(forSegmentFile fileName: String) -> String {
        return "thumb_" + (fileName as NSString).deletingPathExtension + ".jpg"
    }

    /// "seg_3.mov", 2 -> "film_seg_3_2.jpg"
    static func filmstripName(forSegmentFile fileName: String, index: Int) -> String {
        return "film_" + (fileName as NSString).deletingPathExtension + "_\(index).jpg"
    }
}

/// A frame of a video file, filled into whatever frame the caller gives it.
struct ClipThumbnail: View {
    let source: URL
    let cache: URL
    var atMs: Int = 200
    var maxDimension: Int = 360
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(white: 0.16)
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.3))
            }
        }
        .clipped()
        .task(id: cache.path) {
            image = await ThumbnailCache.load(source: source, cache: cache, atMs: atMs, maxDimension: maxDimension)
        }
    }
}

/// Shared time formats for the editor.
enum EditorFormat {
    /// "0:00.5" (tenth-of-second, floored)
    static func stamp(ms: Int) -> String {
        let value = max(0, ms)
        let minutes = value / 60_000
        let seconds = (value / 1000) % 60
        let tenths = (value % 1000) / 100
        return "\(minutes):\(seconds < 10 ? "0" : "")\(seconds).\(tenths)"
    }

    /// "1.2s" for the clip strip.
    static func shortSeconds(ms: Int) -> String {
        let value = max(0, ms)
        return "\(value / 1000).\((value % 1000) / 100)s"
    }
}

/// Pill-shaped toast used inside Review and Library.
struct ToastPill: View {
    let text: String
    let identifier: String

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.white.opacity(0.18)))
            .accessibilityIdentifier(identifier)
    }
}
