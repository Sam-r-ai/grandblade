# Progress

Last updated 2026-11-27. Read this first in every session; update it at the end of every session.

## Where things stand

**M0 Pipeline and M1 Recorder are built and green on the simulator.** Nothing has run on a real
iPhone yet: that needs the Apple Developer Program enrollment (see "Waiting on the owner").
Per the plan, the next milestone (M2) starts only after the owner's on-device results.

Latest green CI: https://github.com/Sam-r-ai/grandblade/actions/runs/46122128163 (about 10 min).

| Suite | Where | Result |
|---|---|---|
| GrandBladeCore (97 XCTest cases) | Windows (`scripts\swift-core.ps1`) and macOS CI | pass |
| App unit tests (29) | iOS simulator, CI | pass |
| UI tests (8, with screenshots) | iOS simulator, CI | pass |

## Built

**M0**
- XcodeGen `project.yml`, Foundation-only `GrandBladeCore` package, app target, unit and UI test targets.
- `CaptureEngine` protocol with `AVCaptureEngine` (1080p, 30 fps, H.264, SDR with HDR off,
  unmirrored front-camera file, mirrored preview, 2 s movie fragments) and a synthetic-frame
  `FakeCaptureEngine` for the simulator.
- `VideoOps` with `AVVideoOps` (trim, merge to 1080x1920 MP4, extract audio, thumbnail).
- Ring light: preview inside a 9:16 rounded hole, solid ring color around it, screen brightness
  1.0 while on and restored on light off / background / inactive / camera close.
- `ci.yml` (core tests, simulator build and tests, screenshots, host-load log, one retry for
  flaky runner stalls) and `release.yml` (manual signing from GitHub secrets, TestFlight upload).
- `scripts/signing/setup-signing.mjs`: makes the distribution certificate and App Store profile
  from Windows through the App Store Connect API and stores the 7 GitHub secrets. Its offline
  self-test passes; it has not run against Apple yet.

**M1**
- Segments with a growing segmented progress bar, undo with confirmation, discard draft.
- SwiftData drafts (`ProjectRecord`, `SegmentRecord`) saved on every stop; on launch the draft is
  reconciled with the files on disk, and orphan clips from a killed take are recovered.
- Flip (disabled while recording), back-camera torch, countdown (off / 3 s / 10 s), pinch zoom
  and 1x/2x button, tap to lock focus and exposure with an exposure slider, live mic meter.
- Light panel (long-press): power, brightness, warmth, ring size, six swatches; all remembered.
- Interruptions: background or a capture-session interruption stops and keeps the take (inside a
  background task); Control Center / banners no longer end a take. A stop can never be lost
  (watchdog). Free space re-checked every 5 s while recording; under 500 MB the take stops.
- Placeholder review sheet (Done): segment list and "Save to Photos" until M2's real editor.

Decisions taken on top of the plan are D1-D15 in `docs/ARCHITECTURE.md`.

## How it was built (2026-11-27)

Opus planned and pinned the contracts; Sonnet agents built the core, the app and the pipeline in
parallel, a Sonnet fixer got M0 green in two commits, a Sonnet builder did M1, two independent
Sonnet reviewers (device correctness; spec, tests and CI) found 28 issues, and a fixer
landed the 21 accepted ones. One reviewer refuted the lead's diagnosis of slow UI tests: the
stall was runner contention, not the fake engine, so the fake engine was left alone.

## TestFlight (2026-11-28)

- The owner enrolled, created the API key and the app record. `setup-signing.mjs` made the
  distribution certificate and App Store profile and set the 7 GitHub secrets on the first try.
  The signing files live only in the owner's private folder outside the repo.
- Release run 1 failed: XcodeGen's preset forced a development identity (fixed with
  `GB_CODE_SIGN_IDENTITY`). Release run 2 archived, exported and **uploaded build 2 to TestFlight**.
- Release logs are public, so `release.yml` masks the account holder's name and identity strings,
  keeps build logs on the runner and uploads no log artifact. Both release logs were scanned:
  no IDs, name or email in them.

## Device results, build 2 (2026-11-28)

First run on a real iPhone (a 1170x2532-screen model). Evidence: the owner's screenshots, a
screen recording, and one saved clip probed with ffprobe and checked frame by frame.

| Check | Result | Evidence |
|---|---|---|
| M0.1 Install, M0.2 Permissions | pass | App opens to a live front camera with sound |
| M0.3 Not mirrored | pass | Scene features sit on opposite sides in the preview vs the saved file (preview mirrored, file true). A text test would make it certain. |
| M0.4 Saved to Photos | pass | "Saved 1 clip to Photos"; the clip has real audio (mean -37 dB, peak -18 dB) |
| M0.5 Not HDR | pass | H.264 High, yuv420p 8-bit, bt709 transfer (not HLG), 1080x1920 portrait, 30/1 fps exactly, AAC 48 kHz |
| M0.6 Ring light | pass (visual) | White ring, 9:16 hole, light pills readable; toggled on and off mid-take without stopping the recording |
| M0.9 Framing | pass (approx.) | Ring-on preview and saved clip show the same framing |
| M1.1 Segments, undo, discard | pass (partly) | Two segments, undo with confirmation, discard card; force-quit resume not yet shown |
| M1.3 Mic meter | pass (idle part) | The meter shows different levels at 0:00 across screenshots, so it updates while not recording (the reviewers' main worry) |

Not yet shown: brightness jump and restore (M0.6/M0.7), ring not in a ring-on clip (M0.8, true
by construction), screen stays awake (M0.10), force-quit resume (M1.1), 10-minute take (M1.2),
external mic (M1.3), flip and torch (M1.4/M1.5), focus/exposure (M1.6), interruptions (M1.7),
timer and zoom (M1.8), light panel (M1.9). No bugs found so far.

## Known risks (device-only, watch these in TESTING.md)

- HDR-off held on the owner's iPhone; other models may expose different formats.
- Focus/exposure lock polls `isAdjustingFocus`/`isAdjustingExposure` (M1.6).
- Stop watchdog, background-task finalize and media-services restart cannot be triggered on the
  simulator (M1.7).
- Long-press vs tap on the light button with a real finger (M1.9).

## Deferred / small gaps

- Preview-mirror toggle is fixed at "mirrored" until Settings (M3).
- Recovered orphan clips are labelled front camera (camera unknown after a kill).
- While the light panel is open, the top controls are blocked by its tap-outside area.
- `docs/PLAN.md` still says `seg_<n>.mp4`; D1 (`.mov`) supersedes it.
- Swift 6 would flag `PhotoSaver` (NSLock in async) and `VideoOps` (non-Sendable export session);
  the app is in Swift 5 mode (D4), so these are warnings only.
- `docs/PLAN.md` is public in this repo as written; trim it if any of its personal context
  should not be public.

## Next

M2 (Edit, export, library), after the owner's M0/M1 device results.
