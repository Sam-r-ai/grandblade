import AVFoundation
import UIKit

enum Permissions {
    /// Asks for camera, then microphone. True only when both are granted.
    static func requestCameraAndMicrophone() async -> Bool {
        let camera = await request(.video)
        guard camera else { return false }
        let microphone = await request(.audio)
        return microphone
    }

    static func request(_ mediaType: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: mediaType)
        default:
            return false
        }
    }

    @MainActor
    static func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
