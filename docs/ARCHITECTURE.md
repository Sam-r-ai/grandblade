# Grand Blade architecture and contracts

This file pins the interfaces that separate pieces of the code agree on. `docs/PLAN.md` says
*what* to build; this file says *how the pieces fit*. If you need to change a signature here,
change this file in the same commit and say why in `PROGRESS.md`.

## Decisions taken while building (on top of PLAN.md)

| # | Decision | Why |
|---|---|---|
| D1 | Raw segments are `seg_<n>.mov`, not `.mp4`. The exported video is `export.mp4`. | `AVCaptureMovieFileOutput` always writes a QuickTime container on iOS; naming it `.mp4` would lie about the format. Export writes a real MP4. |
| D2 | Segment numbers only go up (`nextSegmentIndex` = highest ever used + 1). | A late-finishing file can never be overwritten by the next take after an undo. |
| D3 | The fake capture engine draws synthetic frames with `AVAssetWriter` instead of copying a bundled clip. | No binary asset in the repo; every fake segment has the real elapsed length, so progress-bar and merge tests are meaningful. |
| D4 | App target uses Swift 5 language mode with minimal concurrency checking. The core package uses Swift 6 mode. | Each app compile error costs a 10 to 20 minute cloud round trip; core errors are caught locally in seconds. |
| D5 | Capture results always arrive as events (`segmentFinished` / `segmentFailed`), never as a return value of `stopSegment`. | A call, a lock or backgrounding also ends a segment. One code path handles both. |
| D6 | Bundle ID `com.grandblademedia.grandblade`, display name "Grand Blade". | Matches grandblademedia.com. It can change freely until the App Store Connect record exists. |
| D7 | Signing for TestFlight is manual (distribution `.p12` + App Store profile in GitHub secrets), made from Windows with the App Store Connect API by `scripts/signing/setup-signing.mjs`. | No Mac, no portal clicking beyond creating the API key; the known no-Mac flow from the plan. |
| D8 | Minimum iOS 17; capture rotation uses `videoRotationAngle` (iOS 17 API), fixed at 90 degrees (portrait). | Portrait 9:16 only in V1. |
| D9 | With the light on, every control sits on a light pill (white, ~85% opacity) with dark icons and text, instead of bare dark icons. | The M0 screenshot showed bare dark icons straddling the ring and the preview edge; a pill reads on both, at every ring size. Still "dark icons for contrast" as the plan asks. |
| D10 | Confirmations (undo, discard draft) are in-view cards, not system alerts. | SwiftUI alert buttons do not reliably carry accessibility identifiers; UI tests need them. |
| D11 | The `RecordController` is created once at app level, not in `CameraScreen.init`. | A SwiftUI view's `init` can run many times; each run built a throwaway engine and project folder. |
| D12 | With the ring on, the preview hole keeps the recording's 9:16 shape (side inset as the plan says, height from the aspect, centered). | The ring changes the hole's proportions; an aspect-filled odd-shaped hole showed far less than the file records. Creators need exact framing. |
| D13 | Free space is re-checked every 5 s while recording; under 500 MB the take is stopped and kept (`RecorderMachine.storageChecked`). | The plan blocks recording under 500 MB; checking only at the start let a long take fill the phone. |
| D14 | Only `.background` (plus capture-session interruptions) ends a take; `.inactive` (Control Center, banners, app-switcher peek) only restores brightness. | The plan lists call, lock and background. The session keeps running while inactive, so stopping there lost takes for nothing. |
| D15 | HDR video is switched off on the device (`automaticallyAdjustsVideoHDREnabled = false`, `isVideoHDREnabled = false`); `movieFragmentInterval` is 2 s; finishing a segment runs inside a background task. | SDR output as the plan requires; a force-quit loses at most ~2 s of a take; a lock mid-take still finalizes the file. |
| D16 | Save to Photos after export is ON by default (`UserDefaults` key `export.autoSaveToPhotos`); the Settings toggle arrives in M3. | A creator expects the finished video in Photos; the plan makes it a toggle, and M2 has no Settings screen yet. |
| D17 | Camera stays the home screen. Review and Library are full-screen covers over it; the capture session stops while a cover is up and restarts on return. `camera.close` now opens the Library (the draft is kept); deleting a draft moves to the Library. | Matches "after onboarding the app opens straight into Camera"; no camera running unseen behind other screens. |
| D18 | Export always re-encodes through an `AVMutableVideoComposition` (1080x1920, 30 fps, BT.709 color properties, H.264 via `AVAssetExportPreset1920x1080`), never passthrough. Audio and video of each clip are inserted with one shared time range (timescale 600), so the two tracks cannot drift apart over many clips. Raw clips stay until the user runs cleanup. | Frame-accurate trims, uniform SDR output for any editor, audio in sync on long videos (the M2 check). |
| D19 | Reorder by dragging in the clip strip, plus Move earlier / Move later buttons for the selected clip. Trim with two sliders (start, end) over the clip's filmstrip. | Drag is what the plan asks; the buttons and sliders keep it accessible and drivable by UI tests. |
| D20 | The fake capture engine also writes an AAC tone track. | Lets simulator tests check that merged audio and video come out the same length (the sync proxy CI can run). |
| D21 | The D17 covers (Review, Library, the video player) are layers inside `CameraScreen`'s root `ZStack`, not system `fullScreenCover`s; the camera layer is accessibility-hidden and non-interactive while one is up. Review, export progress and the finished screen share one layer (driven by the machine phase). | Presenting one system cover while another dismisses (export.library, delete last clip) is a known SwiftUI race; layers switch in the same update, and UI tests see exactly one screen. |
| D22 | After a successful export the store moves to a fresh draft at once; the machine stays in `.finished` (showing the exported project) until the user picks Library or New video. `newestDraft` ignores finished projects, so a kill on that screen also reopens on a fresh draft. | The finished project can never be recorded into again, whatever the user picks. |
| D23 | While a preview or a finished video plays (Review play-all, the trim card, the Library video screen, the export-done Play) the audio session is set to `.playback` / `.moviePlayback`. When the cover closes, and again at the top of `RecordController.start()` before the capture session restarts, `RecordingAudio` re-applies the RECORDING configuration and the preferred microphone explicitly (D28); nothing is saved and restored any more. One helper owns the playback half: `App/Services/PlaybackAudio.swift`. | The silent switch must not mute previews and sound should use the speaker. Since D28 the app owns the recording configuration, so putting back "whatever was there" is replaced by setting the one configuration we want. |
| D24 | Export writes `export.tmp.mp4` and moves it to `export.mp4` (replacing any file) only after the encode finished and the measured duration is above zero, right before the project is marked finished. Cancel, failure or a zero-length result deletes the temp; launch reconcile deletes any leftover temp. Free space below `max(500 MB, seconds x 1.5 MB x 2)` (`ExportSpacePolicy`) refuses the export. Errors are logged with `os.Logger` (subsystem = bundle id, category `export`) and shown as "Export failed (<code>)". iOS interrupts composition exports when the app leaves the foreground even inside a background task, so going to `.background` while exporting cancels back to Review (raw clips untouched) and the next `.active` shows a toast; the progress screen says to keep the app open. | A kill or interruption can never leave a half-written `export.mp4` that looks finished; a full disk fails fast instead of mid-encode; a background interruption is explained instead of being a silent failure. |
| D25 | The current project id is kept in `UserDefaults` under `project.currentId` whenever the store's current project changes. Launch opens that project if it still exists and is a draft, else the newest draft. | Relaunch returns to the draft the user resumed, not merely the newest one. |
| D26 | The Review player reports its own state in the value of `review.player` (see the identifier table) and the play button is disabled until the item is ready; a failed item shows "Preview unavailable. Export still works." The preview composition leaves the BT.709 color properties unset (they are set for the export only). The player model creates its `AVPlayer` lazily, so a re-rendered parent never allocates one. | Nobody could tell why the preview was black; state and error are now visible to the user and to UI tests. |
| D27 | The Review preview plays the composition WITHOUT a video composition when every clip shares one preferredTransform and naturalSize (always true on device, D8): the composition video track carries that transform and the player layer orients and scales it. The hand-built 1080x1920 video composition stays as the fallback for mixed transforms and is always used by the export. | On the CI simulator any AVVideoComposition on a playback item (even the system-built one) never displayed a frame, while the plain composition did. Plain playback is also cheaper. |
| D28 | The app owns `AVAudioSession` (`App/Services/RecordingAudio.swift`); `AVCaptureSession.automaticallyConfiguresApplicationAudioSession = false`. Category `.playAndRecord`, mode `.videoRecording`, options `.defaultToSpeaker` + Bluetooth HFP (`.allowBluetoothHFP` on iOS 26, `.allowBluetooth` before), activated before the capture session runs. Which mic records is the core policy `MicPolicy.pick`: the user's saved choice (`audio.preferredInputUID`) if plugged in, else USB > wired headset mic > built-in. **Bluetooth is never picked automatically** (AirPods must not silently take over the recording mic); only when the user chose it. The app maps `availableInputs` (`USBAudio` -> usb, `MicrophoneWired` -> wired, `BluetoothHFP`/`BluetoothLE` -> bluetooth, `MicrophoneBuiltIn` -> builtIn) and calls `setPreferredInput` at setup, on `routeChangeNotification` (new / old device only), after a media-services reset, and when playback ends. **Never during a take**: a choice made mid-take is saved at once and applied when the take stops; if iOS itself drops a device mid-take (unplug) it falls back by itself. The simulator and `-uitest` use `FakeAudioRouting` (iPhone + "USB Mic", the latter of a kind the policy does not pick on its own). | In the automatic mode iOS configures the session for the built-in mic and ignores USB, wired and Bluetooth inputs (owner check M1.3: a DJI Mic 3 on USB-C was ignored). |
| D29 | Light presets: `LightPresets` in the core. Default = `LightSettings.default` (what a fresh install gets); Warm = brightness 1.0, warmth -0.6; Soft = brightness 0.55, neutral, ring inset 0.09 (a slightly smaller ring). Applying a preset keeps the light's on/off state and persists like the sliders. "Mine" is a slot in `UserDefaults` key `light.mine` (JSON `LightSettings`, on/off state never stored): empty = the chip reads "Save mine" and saves the current look, filled = it applies, and a small "Save" button overwrites it. | The owner changed settings and wanted a way back to default, plus a place for his own look. |
| D30 | Review: tapping a clip selects it and seeks the stitched preview to that clip's start (`PreviewTimeline.startMs`, from the cumulative trimmed lengths of `ExportPlan.spans`); zero tolerance, so a paused preview shows that clip's first frame and a playing one keeps playing. While the preview plays, the clip under the playhead (`PreviewTimeline.position`) shows a thin progress bar along the bottom of its cell; the selection never changes by itself. The export-done screen has a Play button (`export.play`) that opens the finished file in `VideoScreen`. | The owner wants to watch the clips in the app, stitched and one by one. |

## Module boundary

- `Packages/GrandBladeCore` — pure Swift. **Allowed imports: `Foundation` only.** No UIKit,
  SwiftUI, AVFoundation, Combine, CoreGraphics, os, SwiftData. It must build and pass
  `swift test` on Windows (`scripts/swift-core.ps1`) and on macOS.
- `App/` — SwiftUI views and Apple-framework services. Imports `GrandBladeCore`.
- Every decision that can be made without Apple frameworks lives in the core: state machine,
  file naming, light colors and geometry, storage thresholds, formatting, progress-bar layout,
  draft reconciliation. The app executes the core's decisions.

## Core API (GrandBladeCore) — pinned

All types are `public`, value types, `Sendable`, `Equatable`, and `Codable` where listed.

### Models.swift
```swift
public enum CameraPosition: String, Codable, Sendable, CaseIterable {
    case front, back
    public var flipped: CameraPosition { get }
}

public enum ProjectStatus: String, Codable, Sendable { case draft, finished }

public struct SegmentInfo: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var order: Int            // 0-based position in the draft
    public var fileName: String      // "seg_3.mov", relative to the project folder
    public var durationMs: Int
    public var trimStartMs: Int      // default 0
    public var trimEndMs: Int        // default durationMs (untrimmed)
    public var camera: CameraPosition
    public var beatId: UUID?
    public init(id: UUID = UUID(), order: Int, fileName: String, durationMs: Int,
                trimStartMs: Int = 0, trimEndMs: Int? = nil,
                camera: CameraPosition, beatId: UUID? = nil)
    public var trimmedDurationMs: Int { get }   // max(0, trimEndMs - trimStartMs)
}
```

### ProjectFiles.swift
```swift
public enum ProjectFiles {
    public static let projectsFolderName = "projects"
    public static let exportFileName = "export.mp4"
    public static let thumbnailFileName = "thumb.jpg"
    public static let transcriptFileName = "transcript.json"
    public static let segmentExtension = "mov"
    /// "projects/<UUID().uuidString>"
    public static func folderPath(projectId: UUID) -> String
    /// "seg_<index>.mov"; indices start at 1.
    public static func segmentFileName(index: Int) -> String
    /// "seg_12.mov" or "seg_12.mp4" -> 12; anything else -> nil.
    public static func segmentIndex(fromFileName name: String) -> Int?
    /// Highest index among valid segment names + 1, or 1 if none.
    public static func nextSegmentIndex(existingFileNames: [String]) -> Int
}
```

### StoragePolicy.swift
```swift
public enum StorageStatus: Equatable, Sendable { case ok, low, blocked }
public enum StoragePolicy {
    public static let warnBelowBytes: Int64 = 2_000_000_000
    public static let blockBelowBytes: Int64 = 500_000_000
    /// < block -> .blocked, < warn -> .low, else .ok
    public static func status(freeBytes: Int64) -> StorageStatus
}
```

### Countdown.swift
```swift
public enum CountdownOption: Int, Codable, Sendable, CaseIterable {
    case off = 0, three = 3, ten = 10
    public var next: CountdownOption { get }   // off -> three -> ten -> off
    public var label: String { get }           // "Off", "3s", "10s"
}
```

### RecorderMachine.swift — the recording state machine
```swift
public enum RecorderPhase: Equatable, Sendable {
    case idle                              // no segments
    case countdown(secondsLeft: Int)
    case recording(startedAtMs: Int64)     // monotonic clock, ms
    case stopping                          // stop sent, waiting for the file
    case paused                            // >= 1 segment, not recording
    case review
    case exporting(progress: Double)
    case finished
}

public enum RecorderEffect: Equatable, Sendable {
    case startCapture(fileName: String)
    case stopCapture
    case deleteFile(fileName: String)
    case saveSegment(SegmentInfo)          // persist the row
    case removeSegment(id: UUID)           // delete the row
    case switchCamera(to: CameraPosition)
    case warnLowStorage(freeBytes: Int64)
    case refuseLowStorage(freeBytes: Int64)
    case discardedTooShort(fileName: String, durationMs: Int)
    case beginExport
    case cancelExport
    case updateSegment(SegmentInfo)        // M2: persist a changed order or trim
}

public struct RecorderMachine: Equatable, Sendable {
    public static let minimumSegmentMs = 300
    public private(set) var phase: RecorderPhase
    public private(set) var segments: [SegmentInfo]
    public private(set) var camera: CameraPosition
    public var countdown: CountdownOption
    public private(set) var nextSegmentIndex: Int      // starts at 1
    public private(set) var pendingFileName: String?   // file currently being recorded

    public init(camera: CameraPosition = .front, countdown: CountdownOption = .off)

    public var hasSegments: Bool { get }
    public var isRecording: Bool { get }   // .recording or .stopping
    public var canFlip: Bool { get }       // .idle or .paused
    public var canUndo: Bool { get }       // .paused and hasSegments
    public var canFinish: Bool { get }     // .paused and hasSegments
    public var totalRecordedMs: Int { get }            // sum of durationMs
    public func elapsedMs(nowMs: Int64) -> Int         // total + live time while .recording

    /// Loads a saved draft: sorts by order, renumbers order 0..n-1, sets camera,
    /// nextSegmentIndex = ProjectFiles.nextSegmentIndex(of the file names),
    /// phase = .paused if any segments else .idle.
    public mutating func restore(segments: [SegmentInfo], camera: CameraPosition)

    // Events. Each returns the effects the app must perform, in order.
    public mutating func tapRecord(nowMs: Int64, freeBytes: Int64) -> [RecorderEffect]
    public mutating func countdownTick(nowMs: Int64) -> [RecorderEffect]
    public mutating func tapStop() -> [RecorderEffect]
    public mutating func captureFinished(fileName: String, durationMs: Int) -> [RecorderEffect]
    public mutating func captureFailed(fileName: String) -> [RecorderEffect]
    public mutating func interrupted() -> [RecorderEffect]
    public mutating func storageChecked(freeBytes: Int64) -> [RecorderEffect]   // D13
    public mutating func undoLast() -> [RecorderEffect]
    public mutating func discardAll() -> [RecorderEffect]
    public mutating func flip() -> [RecorderEffect]
    public mutating func finish() -> [RecorderEffect]
    public mutating func returnToCamera() -> [RecorderEffect]
    public mutating func startExport() -> [RecorderEffect]
    public mutating func exportProgressed(_ progress: Double)
    public mutating func exportFinished()
    public mutating func exportFailed()
    public mutating func cancelExport() -> [RecorderEffect]

    // M2 review-phase edits (only in .review; anything else returns [] and changes nothing)
    public mutating func moveSegment(fromIndex: Int, toIndex: Int) -> [RecorderEffect]
    public mutating func trimSegment(id: UUID, startMs: Int, endMs: Int) -> [RecorderEffect]
    public mutating func deleteSegment(id: UUID) -> [RecorderEffect]
}
```
M2 edit rules:
- `moveSegment`: either index out of range, or equal -> `[]`. Otherwise move, renumber `order`
  0..n-1, and emit `.updateSegment` for every segment whose `order` changed, in the new order.
- `trimSegment`: unknown id -> `[]`. Clamp with `TrimMath.clamp`; if nothing changed -> `[]`;
  else `[.updateSegment(updated)]`.
- `deleteSegment`: unknown id -> `[]`. Remove it -> `[.removeSegment(id), .deleteFile(name)]`
  followed by `.updateSegment` for each segment whose `order` was renumbered. If no segments are
  left, phase becomes `.idle`.

### Editing.swift (M2)
```swift
public enum TrimMath {
    /// start in 0...(duration - minimumMs), end in (start + minimumMs)...duration.
    /// If durationMs < minimumMs, returns (0, max(0, durationMs)).
    public static func clamp(startMs: Int, endMs: Int, durationMs: Int,
                             minimumMs: Int = RecorderMachine.minimumSegmentMs) -> (startMs: Int, endMs: Int)
}

public struct ClipSpan: Equatable, Sendable {
    public var fileName: String; public var startMs: Int; public var endMs: Int
    public init(fileName: String, startMs: Int, endMs: Int)
    public var durationMs: Int { get }   // max(0, endMs - startMs)
}

public enum ExportPlan {
    /// Segments sorted by order, each as its trimmed span; spans with durationMs <= 0 are skipped.
    public static func spans(for segments: [SegmentInfo]) -> [ClipSpan]
    public static func totalMs(for segments: [SegmentInfo]) -> Int
}

public enum CleanupPolicy {
    /// Raw clips may be removed only from a finished project whose export file exists.
    public static func canRemoveRawClips(status: ProjectStatus, exportExists: Bool) -> Bool
}
```
Transition rules (tests must cover every line):

- `tapRecord` in `.idle`/`.paused`: storage `.blocked` -> `[.refuseLowStorage]`, nothing else
  changes. Storage `.low` -> `.warnLowStorage` is the first effect, then continue.
  Countdown `.off` -> phase `.recording(startedAtMs: nowMs)`, `pendingFileName` =
  `segmentFileName(nextSegmentIndex)`, `nextSegmentIndex += 1`, effect `.startCapture(name)`.
  Countdown on -> phase `.countdown(secondsLeft: countdown.rawValue)`, no capture effect.
- `tapRecord` in `.countdown` cancels it: back to `.paused` if segments else `.idle`, `[]`.
- `tapRecord` in `.recording` behaves exactly like `tapStop`. Any other phase: `[]`.
- `countdownTick` in `.countdown(n)`: n > 1 -> `.countdown(n - 1)`, `[]`; n == 1 -> start
  recording as above (no second storage check). Other phases: `[]`.
- `tapStop` in `.recording` -> `.stopping`, `[.stopCapture]`. Otherwise `[]`.
- `captureFinished(fileName, durationMs)` in `.recording` or `.stopping` (a finish can arrive
  without a tap, e.g. an interruption): clears `pendingFileName`. If
  `durationMs < minimumSegmentMs` -> `[.deleteFile(name), .discardedTooShort(name, ms)]`.
  Else appends `SegmentInfo(order: segments.count, fileName, durationMs, camera)` ->
  `[.saveSegment(segment)]`. Phase -> `.paused` if segments else `.idle`.
  In any other phase -> `[]` (stale event).
- `captureFailed(fileName)` in `.recording`/`.stopping` -> `[.deleteFile(name)]`, clears
  pending, phase -> `.paused`/`.idle`. Otherwise `[]`.
- `interrupted()`: `.countdown` -> cancelled as above, `[]`; `.recording` -> `.stopping`,
  `[.stopCapture]`; otherwise `[]`.
- `storageChecked(freeBytes)` in `.recording` with `StoragePolicy.status == .blocked` ->
  `.stopping`, `[.refuseLowStorage(freeBytes), .stopCapture]`. Any other case -> `[]`.
- `undoLast()` only when `canUndo`: removes the last segment ->
  `[.removeSegment(id), .deleteFile(name)]`, phase -> `.paused`/`.idle`.
- `discardAll()` in `.idle`/`.paused`/`.review`: for each segment, in order,
  `.removeSegment(id)` then `.deleteFile(name)`; segments empty; phase `.idle`;
  `nextSegmentIndex` is NOT reset.
- `flip()` only when `canFlip`: camera toggled -> `[.switchCamera(to: newCamera)]`.
- `finish()` when `canFinish` -> `.review`, `[]`. `returnToCamera()` in `.review` -> `.paused`.
- `startExport()` in `.review` -> `.exporting(progress: 0)`, `[.beginExport]`.
  `exportProgressed(p)` in `.exporting` clamps p to 0...1. `exportFinished()` in
  `.exporting` -> `.finished`. `exportFailed()` in `.exporting` -> `.review`.
  `cancelExport()` in `.exporting` -> `.review`, `[.cancelExport]`.
- Every event not listed for the current phase returns `[]` and changes nothing.

### MicPolicy.swift (D28)
```swift
public enum MicKind: String, Codable, Sendable, CaseIterable { case usb, wired, bluetooth, builtIn, other }
public struct MicInput: Equatable, Sendable, Identifiable { public var uid: String; public var name: String; public var kind: MicKind }
public enum MicPolicy {
    /// Saved choice if present, else usb > wired > builtIn. Never bluetooth/other automatically.
    public static func pick(inputs: [MicInput], savedUID: String?) -> MicInput?
    /// AVAudioSession.Port raw value -> kind ("USBAudio", "MicrophoneWired", "BluetoothHFP", "MicrophoneBuiltIn").
    public static func kind(forPortType portType: String) -> MicKind
    /// Drops a trailing " Microphone", truncates with an ellipsis.
    public static func shortName(_ name: String, maxLength: Int = 12) -> String
}
```

### LightPresets.swift (D29)
```swift
public enum LightPreset: String, CaseIterable, Codable, Sendable { case standard, warm, soft }
public enum MineResult: Equatable, Sendable { case saved(LightSettings), applied(LightSettings) }
public enum LightPresets {
    public static func look(_ preset: LightPreset) -> LightSettings
    public static func apply(_ preset: LightPreset, to current: LightSettings) -> LightSettings   // keeps isOn
    public static func tapMine(saved: LightSettings?, current: LightSettings) -> MineResult
    public static func overwriteMine(current: LightSettings) -> LightSettings
    public static func matches(_ look: LightSettings, _ settings: LightSettings) -> Bool         // ignores isOn
}
```

### PreviewTimeline.swift (D30)
```swift
public struct PreviewPosition: Equatable, Sendable { public var index: Int; public var fraction: Double }
public enum PreviewTimeline {
    public static func startOffsetsMs(durationsMs: [Int]) -> [Int]
    public static func startMs(ofClip index: Int, durationsMs: [Int]) -> Int
    public static func position(atMs ms: Int, durationsMs: [Int]) -> PreviewPosition?
}
```

### LightSettings.swift
```swift
public struct RGBColor: Codable, Equatable, Sendable {
    public var red: Double; public var green: Double; public var blue: Double   // 0...1
    public init(red: Double, green: Double, blue: Double)
    public init?(hex: String)                 // "#FFB46B" or "FFB46B"
    public var hex: String { get }            // "#FFB46B", uppercase, rounded
    public func scaled(by factor: Double) -> RGBColor   // multiplies channels, clamps 0...1
    public static func lerp(_ a: RGBColor, _ b: RGBColor, _ t: Double) -> RGBColor  // t clamped
}

public struct LightSwatch: Codable, Equatable, Sendable, Identifiable {
    public var id: String; public var name: String; public var color: RGBColor
    /// Exactly these, in this order:
    /// warm "Warm" #FFB46B, daylight "Daylight" #FFFFFF, cool "Cool" #CFE4FF,
    /// rose "Rose" #FFB3C7, lavender "Lavender" #D9C2FF, mint "Mint" #C2FFE0
    public static let all: [LightSwatch]
    public static func swatch(id: String) -> LightSwatch?
}

public struct LightSettings: Codable, Equatable, Sendable {
    public static let brightnessRange: ClosedRange<Double> = 0.10...1.0
    public static let warmthRange: ClosedRange<Double> = -1.0...1.0
    public static let ringInsetRange: ClosedRange<Double> = 0.04...0.30
    public static let warm = RGBColor(hex: "#FFB46B")!      // warmth -1
    public static let neutral = RGBColor(hex: "#FFFFFF")!   // warmth 0
    public static let cool = RGBColor(hex: "#CFE4FF")!      // warmth +1
    public var isOn: Bool          // default false
    public var brightness: Double  // default 1.0
    public var warmth: Double      // default 0
    public var ringInset: Double   // default 0.12 (fraction of screen width, per side)
    public var swatchId: String?   // default nil; when set and valid, overrides warmth
    public init(isOn: Bool = false, brightness: Double = 1.0, warmth: Double = 0,
                ringInset: Double = 0.12, swatchId: String? = nil)
    public static let `default`: LightSettings
    public func clamped() -> LightSettings
    /// Swatch color if swatchId is valid; else warmth blend: lerp(neutral, warm, -w) for w < 0,
    /// lerp(neutral, cool, w) for w >= 0 (w clamped to warmthRange).
    public var baseColor: RGBColor { get }
    /// baseColor scaled by clamped brightness.
    public var ringColor: RGBColor { get }
}

public struct Rect: Equatable, Sendable {
    public var x: Double; public var y: Double; public var width: Double; public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double)
}

public enum LightGeometry {
    public static let screenBrightnessWhileOn: Double = 1.0
    /// clamp(inset, ringInsetRange) * screenWidth
    public static func ringThickness(screenWidth: Double, inset: Double) -> Double
    /// The preview frame inside the ring, keeping the recording's 9:16 shape (D12):
    /// t = ringThickness; width = screenWidth - 2t; height = width * 16 / 9;
    /// if height > screenHeight - 2t: height = screenHeight - 2t, width = height * 9 / 16;
    /// centered on the screen; width and height floored at 0.
    public static func previewFrame(screenWidth: Double, screenHeight: Double, inset: Double) -> Rect
    /// max(12, min(40, ringThickness))
    public static func cornerRadius(screenWidth: Double, inset: Double) -> Double
}
```

### SegmentBarLayout.swift
```swift
public struct BarPiece: Equatable, Sendable {
    public var start: Double; public var width: Double; public var isLive: Bool  // fractions 0...1
}
public enum SegmentBarLayout {
    /// There is no time cap, so the bar's full width is a scale that grows:
    /// the smallest of 60_000, 180_000, 300_000, 600_000 ms that is >= totalMs,
    /// else the next multiple of 600_000 that is >= totalMs.
    public static func scaleMs(totalMs: Int) -> Int
    /// One piece per segment (in order) plus a trailing live piece when liveMs != nil.
    /// Fractions are relative to scaleMs(totalMs: sum + (liveMs ?? 0)).
    public static func pieces(segmentDurationsMs: [Int], liveMs: Int?) -> [BarPiece]
}
```

### CaptureMath.swift
```swift
public enum ZoomMath {
    public static func clamp(_ factor: Double, min: Double, max: Double) -> Double
    public static func pinched(base: Double, scale: Double, min: Double, max: Double) -> Double
    public static func label(_ factor: Double) -> String   // 1 -> "1x", 1.5 -> "1.5x", 2.04 -> "2x"
    public static let presets: [Double] = [1, 2]            // zoom button cycles through these
    public static func nextPreset(after current: Double) -> Double
}
public enum ExposureMath {
    public static let uiRange: ClosedRange<Double> = -2...2
    public static func clampBias(_ bias: Double, min: Double, max: Double) -> Double
}
public enum AudioMeter {
    /// dBFS (-160...0) to 0...1 with a -60 dB floor: clamp((db + 60) / 60, 0, 1)
    public static func level(fromDecibels db: Double) -> Double
    /// Instant attack, slow release: next >= previous ? next : max(next, previous - releasePerTick)
    public static func smoothed(previous: Double, next: Double, releasePerTick: Double = 0.08) -> Double
}
public enum MirrorPolicy {
    public static func previewMirrored(camera: CameraPosition, userWantsMirror: Bool) -> Bool
    public static let recordedFileMirrored = false
}
```

### Formatting.swift
```swift
public enum Formatting {
    /// Floors to whole seconds: 0 -> "0:00", 7_900 -> "0:07", 65_000 -> "1:05", 3_723_000 -> "1:02:03"
    public static func duration(ms: Int) -> String
    /// Decimal units: 999 -> "999 B", 1_500 -> "1.5 KB", 2_000_000 -> "2.0 MB", 1_234_000_000 -> "1.23 GB"
    public static func bytes(_ bytes: Int64) -> String
}
```

### DraftReconciler.swift
```swift
public struct DraftReconciliation: Equatable, Sendable {
    public var keep: [SegmentInfo]          // rows whose file exists, sorted, order renumbered 0..n-1
    public var missingFileRowIds: [UUID]    // rows whose file is gone: delete the row
    public var orphanFileNames: [String]    // segment files with no row (app killed mid-take), sorted by index
}
public enum DraftReconciler {
    /// Only names that ProjectFiles.segmentIndex accepts count as segment files.
    public static func reconcile(rows: [SegmentInfo], segmentFilesOnDisk: [String]) -> DraftReconciliation
}
```

## App contracts — pinned

### Capture (App/Services/CaptureEngine.swift)
```swift
import UIKit
import GrandBladeCore

struct CapturedSegment: Equatable { let url: URL; let durationMs: Int }

enum CaptureEvent {
    case interruptionBegan
    case interruptionEnded
    case segmentFinished(CapturedSegment)          // normal stop OR interruption
    case segmentFailed(url: URL, message: String)
    case runtimeError(String)
}

enum CaptureError: Error {
    case cameraUnavailable, microphoneUnavailable, notConfigured
    case alreadyRecording, notRecording
    case configurationFailed(String)
}

@MainActor
protocol CaptureEngine: AnyObject {
    var position: CameraPosition { get }
    var isRunning: Bool { get }
    var isRecording: Bool { get }
    var zoomRange: ClosedRange<Double> { get }          // device min...min(max, 10)
    var exposureBiasRange: ClosedRange<Double> { get }
    var hasTorch: Bool { get }
    var events: AsyncStream<CaptureEvent> { get }       // one consumer: RecordController
    var audioLevels: AsyncStream<Double> { get }        // 0...1 (AudioMeter.level), ~15 Hz

    func configure(position: CameraPosition) async throws
    func start()
    func stop()
    func makePreviewView() -> UIView
    func setPreviewMirrored(_ mirrored: Bool)
    func startSegment(url: URL) throws
    func stopSegment()                                  // result arrives as an event
    func flip() async throws -> CameraPosition
    func setZoom(_ factor: Double)
    func setTorch(_ on: Bool)
    func lockFocusExposure(atPreviewPoint point: CGPoint)   // point in the preview view's coordinates
    func unlockFocusExposure()
    func setExposureBias(_ bias: Double)
}
```
- `AVCaptureEngine` (device): one `AVCaptureSession`, preset `.hd1920x1080`, H.264 via
  `setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for:)`, 30 fps locked
  (`activeVideoMin/MaxFrameDuration = 1/30`), SDR (`automaticallyConfiguresCaptureDeviceForWideColor
  = false`, `activeColorSpace = .sRGB`), audio from the default input, `AVCaptureMovieFileOutput`.
  Movie connection: `videoRotationAngle = 90`, `automaticallyAdjustsVideoMirroring = false`,
  `isVideoMirrored = MirrorPolicy.recordedFileMirrored`. Preview layer connection: rotation 90,
  mirroring from `setPreviewMirrored`. All session work on a private serial queue. Audio level
  by polling the movie output's audio connection `audioChannels.first?.averagePowerLevel`.
  Observes `AVCaptureSession.wasInterruptedNotification`, `interruptionEndedNotification`,
  `runtimeErrorNotification`. A recording that ends with an error but
  `AVErrorRecordingSuccessfullyFinishedKey == true` is a `segmentFinished`.
- `FakeCaptureEngine` (simulator and UI tests): preview is an animated color view labelled
  "Simulator camera"; `startSegment` writes synthetic 30 fps H.264 frames with `AVAssetWriter`
  in real time until `stopSegment`, then emits `segmentFinished` with the real elapsed length.
  Audio level is a gentle synthetic wave.
- Engine choice: `#if targetEnvironment(simulator)` or launch argument `-uitest` -> fake.

### Video operations (App/Services/VideoOps.swift)
```swift
struct ClipRange: Equatable { let url: URL; let startMs: Int; let endMs: Int }

protocol VideoOps {
    func durationMs(of url: URL) async throws -> Int
    func trim(_ url: URL, startMs: Int, endMs: Int, to output: URL) async throws
    func merge(_ clips: [ClipRange], to output: URL, progress: @escaping (Double) -> Void) async throws
    func extractAudio(from url: URL, to output: URL) async throws          // .m4a
    func thumbnail(of url: URL, atMs: Int, to output: URL, maxDimension: Int) async throws  // JPEG
    /// M2: the same composition merge() exports, as a playable item for "play all".
    func makePlayerItem(_ clips: [ClipRange]) async throws -> AVPlayerItem
}
```
`AVVideoOps`: `AVMutableComposition` + `AVMutableVideoComposition` with one layer instruction per
clip applying that track's `preferredTransform`, render size 1080x1920, frame duration 1/30,
`AVAssetExportSession` preset `AVAssetExportPreset1920x1080`, file type `.mp4`. Clips without an
audio track are allowed (silence for that span).

### Launch arguments (UI tests and debugging)
| Argument | Effect |
|---|---|
| `-uitest` | Fake capture engine, fake Photos saver (records success, no prompt), permissions skipped, separate on-disk store `uitest.store` (so a relaunch can test draft resume). |
| `-uitest-reset` | With `-uitest`: before anything loads, delete the uitest store, every project folder, and reset light settings to default. Used on the first launch of each UI test. |
| `-uitest-slow-export` | With `-uitest`: the export waits about 4 s (progress 5% to 40%) before running the real merge, so the cancel test never races a fast export. |

### Accessibility identifiers (UI tests depend on these exact strings)
| Identifier | Element |
|---|---|
| `camera.screen` | Camera screen root |
| `camera.record` | Record / stop button. Its accessibility value is `"recording"` or `"idle"`. |
| `camera.light` | Light button (tap toggles; long-press opens the light panel) |
| `camera.flip` | Flip camera (M1); value `"front"` or `"back"` |
| `camera.timer` | Countdown option (M1); value `"Off"`, `"3s"`, `"10s"` |
| `camera.zoom` | Zoom button (M1); value like `"1x"` |
| `camera.undo` | Undo last segment (M1) |
| `camera.done` | Done (M1) |
| `camera.close` | Opens the Library; the draft is kept (M2, D17). Always enabled. |
| `camera.elapsed` | Elapsed time label |
| `camera.segmentCount` | Label whose value is the number of saved segments, e.g. `"3"` |
| `camera.segmentBar` | Segmented progress bar (M1) |
| `camera.ring` | The light ring (exists only while the light is on, front camera) |
| `camera.toast` | Transient status message (e.g. "Saved to Photos") |
| `camera.micLevel` | Mic level meter (M1); lives inside the mic pill |
| `camera.micName` | D28: the mic pill's name button; label = the active input's full name (e.g. `"iPhone"`, `"DJI Mic 3"`); tap opens the mic card |
| `mic.card`, `mic.close` | D28: the in-view microphone list; its close button |
| `mic.option.<i>` | D28: input `i`; label = input name, value `"selected"` for the active one, else `""`; picking saves the choice and closes the card |
| `mic.auto` | D28: Automatic (clears the saved choice); value `"selected"` while no choice is saved |
| `camera.countdown` | Countdown overlay number (M1) |
| `undo.confirm`, `undo.cancel` | Buttons in the in-view undo confirmation card (M1) |
| `discard.confirm`, `discard.cancel` | Buttons in the in-view "discard draft" card opened by `camera.close` (M1) |
| `camera.focusLock` | Focus/exposure lock chip, shown while locked; tap to unlock (M1) |
| `camera.exposure` | Exposure bias slider, shown while locked (M1) |
| `review.screen`, `review.back` | M2 Review (full-screen): root; back to Camera with the draft intact. (`review.saveAll` is removed with the M1 placeholder.) |
| `light.close` | Close button of the light panel (M1) |
| `light.panel` | Light panel sheet (M1) |
| `light.brightness`, `light.warmth`, `light.ringSize` | Light panel sliders (M1) |
| `light.power` | Light on/off toggle in the panel (M1) |
| `light.swatch.<id>` | Swatch buttons, e.g. `light.swatch.rose` (M1) |
| `light.preset.default`, `light.preset.warm`, `light.preset.soft` | D29: preset chips above the sliders; value `"selected"` while the settings show that look |
| `light.preset.mine`, `light.preset.saveMine` | D29: label `"Save mine"` while the slot is empty (tap saves), `"Mine"` once set (tap applies); `saveMine` is the small "Save" button, shown only once the slot is set |
| `camera.openSettings` | "Open Settings" button on the permission-denied screen |
| `review.toast` | Status message inside Review |
| `export.play` | D30: Play button on the finished screen; opens `video.screen` |
| `review.player`, `review.playAll` | M2: player area; play-all-in-order toggle (value `"playing"` / `"paused"`) |
| `review.clip.<i>` | M2: clip thumbnail at 0-based position `i` in the strip; value = trimmed length, e.g. `"0:03"`; selected one has the `.isSelected` trait |
| `review.moveEarlier`, `review.moveLater`, `review.trim`, `review.deleteClip` | M2: actions for the selected clip |
| `review.deleteConfirm`, `review.deleteCancel` | M2: in-view card confirming a clip delete |
| `review.total` | M2: label whose value is the total trimmed length, e.g. `"0:07"` |
| `review.export` | M2: Export button |
| `trim.sheet`, `trim.start`, `trim.end`, `trim.value`, `trim.done` | M2: trim card; start/end sliders (normalized over the clip); label like `"0:00.5 – 0:03.0"`; done |
| `export.progress`, `export.cancel` | M2: export progress (value = percent, e.g. `"42%"`); cancel |
| `export.done`, `export.savedBadge`, `export.share`, `export.library`, `export.newVideo` | M2: finished state; "Saved to Photos" badge; share; open Library; start a new video |
| `library.screen`, `library.close`, `library.newVideo` | M2: Library root; back to Camera; new video (fresh draft in Camera) |
| `library.tab.drafts`, `library.tab.finished` | M2: tabs (selected one has `.isSelected`) |
| `library.item.<i>`, `library.item.<i>.more` | M2: row `i` in the visible tab (value = length, e.g. `"0:07"`); its "…" button |
| `library.empty` | M2: empty-state text of the visible tab |
| `library.storage` | M2: storage meter; value like `"12.3 GB free, Grand Blade uses 210 MB"` |
| `library.cleanup`, `cleanup.confirm`, `cleanup.cancel` | M2: remove raw clips of finished videos (value = reclaimable size); confirmation card |
| `item.open`, `item.rename`, `item.save`, `item.share`, `item.delete` | M2: actions card for one Library item (save/share only for finished videos) |
| `rename.field`, `rename.save`, `delete.confirm`, `delete.cancel` | M2: rename card; delete confirmation card |
| `video.screen`, `video.close` | M2: full-screen player for a finished video |
| `trim.cancel`, `rename.cancel` | M2: cancel buttons of the trim card and the rename card |
| `library.toast` | M2: status message inside the Library (e.g. "Saved to Photos") |
| `review.player` value | M2 fix pass: `loading`; `ready t=<s>` (item ready); `ready-frame t=<s>` (item ready AND the AVPlayerLayer has a frame, `isReadyForDisplay`); `failed <domain> <code>` (item or composition error). `<s>` is the current playback time in seconds with one decimal, e.g. `ready-frame t=1.2`. |
| `review.player.failed` | M2 fix pass: the "Preview unavailable. Export still works." text shown in the player area when the preview failed (`review.playAll` is hidden then; while `loading` it is disabled and shows a spinner) |
| `export.hint` | M2 fix pass: "Keep Grand Blade open while exporting." under the progress bar |
| `rename.clear` | M2 fix pass: xmark button inside the rename field (shown while the field has text) |
| `library.item.<i>` label/hint | M2 fix pass: the label is exactly the project title; the creation date is the accessibility hint |

Persisted keys: `project.currentId` (D25), `export.autoSaveToPhotos` (D16), `light.settings.v1`, `light.mine` (D29), `audio.preferredInputUID` (D28).

### Files on the phone
`Documents/projects/<projectId>/` holds `seg_<n>.mov`, `export.mp4` (written as `export.tmp.mp4` first, D24), `thumb.jpg`,
`transcript.json`. Light settings live in `UserDefaults` under `light.settings.v1` (JSON of
`LightSettings`). Secrets (M4+) live in the Keychain only.
