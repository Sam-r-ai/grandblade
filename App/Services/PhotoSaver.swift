import Foundation
import Photos

protocol PhotoSaving {
    func saveVideo(at url: URL) async throws
}

enum PhotoSaveError: Error {
    case denied
}

/// Saves finished clips to the user's photo library (add-only permission).
struct PhotoLibrarySaver: PhotoSaving {
    init() {}

    func saveVideo(at url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoSaveError.denied
        }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false
            request.addResource(with: .video, fileURL: url, options: options)
        }
    }
}

/// UI tests and unit tests: records the URLs it was asked to save, never prompts.
final class FakePhotoSaver: PhotoSaving, @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    init() {}

    var savedURLs: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }

    func saveVideo(at url: URL) async throws {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }
}
