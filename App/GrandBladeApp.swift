import SwiftUI
import SwiftData
import GrandBladeCore

enum AppEnvironment {
    /// True when launched by the UI tests (`-uitest`).
    static var isUITest: Bool {
        return ProcessInfo.processInfo.arguments.contains("-uitest")
    }

    /// True on the first launch of a UI test (`-uitest -uitest-reset`).
    static var isUITestReset: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-uitest") && args.contains("-uitest-reset")
    }

    /// The simulator and UI tests have no camera, so they use the synthetic engine.
    static var usesFakeEngine: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return isUITest
        #endif
    }

    static var documentsURL: URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var applicationSupportURL: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var uitestStoreURL: URL {
        return applicationSupportURL.appendingPathComponent("uitest.store")
    }

    /// `-uitest-reset`: wipe the UI-test store, every project folder and the light settings.
    /// Must run BEFORE the model container is created.
    static func resetUITestStateIfRequested() {
        guard isUITestReset else { return }
        let manager = FileManager.default
        let base = uitestStoreURL
        for suffix in ["", "-shm", "-wal"] {
            let file = URL(fileURLWithPath: base.path + suffix)
            try? manager.removeItem(at: file)
        }
        let projects = documentsURL.appendingPathComponent(ProjectFiles.projectsFolderName, isDirectory: true)
        try? manager.removeItem(at: projects)
        LightSettingsStore().reset()
        UserDefaults.standard.removeObject(forKey: ProjectStore.currentIdKey)
        UserDefaults.standard.removeObject(forKey: preferredInputDefaultsKey)
    }

    static func makeContainer() -> ModelContainer {
        do {
            if isUITest {
                return try Persistence.makeContainer(at: uitestStoreURL)
            }
            return try Persistence.makeDefaultContainer()
        } catch {
            fatalError("Could not open the project database: \(error)")
        }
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

    static func makeVideoOps() -> any VideoOps {
        if ProcessInfo.processInfo.arguments.contains("-uitest-slow-export") {
            return SlowStartVideoOps()
        }
        return AVVideoOps()
    }

    /// The real session owner on a device; a fixed fake input list in the simulator and UI tests.
    @MainActor
    static func makeAudio() -> any AudioRouting {
        if usesFakeEngine {
            return FakeAudioRouting()
        }
        return RecordingAudio.shared
    }

    @MainActor
    static func makeController(container: ModelContainer) -> RecordController {
        let projects = ProjectStore(context: container.mainContext, documentsURL: documentsURL)
        return RecordController(engine: makeEngine(),
                                photoSaver: makePhotoSaver(),
                                lightStore: LightSettingsStore(),
                                brightness: BrightnessController(screen: LiveScreenBrightness()),
                                projects: projects,
                                skipPermissions: usesFakeEngine,
                                videoOps: makeVideoOps(),
                                audio: makeAudio())
    }
}

@main
@MainActor
struct GrandBladeApp: App {
    private let container: ModelContainer
    @State private var controller: RecordController

    init() {
        AppEnvironment.resetUITestStateIfRequested()
        let container = AppEnvironment.makeContainer()
        self.container = container
        _controller = State(initialValue: AppEnvironment.makeController(container: container))
    }

    var body: some Scene {
        WindowGroup {
            CameraScreen(controller: controller)
        }
        .modelContainer(container)
    }
}
