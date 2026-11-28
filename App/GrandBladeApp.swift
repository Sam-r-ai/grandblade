import SwiftUI

enum AppEnvironment {
    /// True when launched by the UI tests (`-uitest`).
    static var isUITest: Bool {
        return ProcessInfo.processInfo.arguments.contains("-uitest")
    }

    /// The simulator and UI tests have no camera, so they use the synthetic engine.
    static var usesFakeEngine: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return isUITest
        #endif
    }

    @MainActor
    static func makeEngine() -> any CaptureEngine {
        if usesFakeEngine {
            return FakeCaptureEngine()
        }
        return AVCaptureEngine()
    }

    static func makePhotoSaver() -> any PhotoSaving {
        if isUITest {
            return FakePhotoSaver()
        }
        return PhotoLibrarySaver()
    }

    static func makeLightStore() -> LightSettingsStore {
        let store = LightSettingsStore()
        if isUITest {
            store.reset()
        }
        return store
    }

    @MainActor
    static func makeController() -> RecordController {
        return RecordController(engine: makeEngine(),
                                photoSaver: makePhotoSaver(),
                                store: makeLightStore(),
                                brightness: BrightnessController(screen: LiveScreenBrightness()),
                                documentsURL: nil,
                                skipPermissions: usesFakeEngine)
    }
}

@main
struct GrandBladeApp: App {
    var body: some Scene {
        WindowGroup {
            CameraScreen()
        }
    }
}
