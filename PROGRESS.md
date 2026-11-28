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

## Waiting on the owner

1. Build 2 finished Apple processing (ready in TestFlight). In App Store Connect > TestFlight, add yourself to an internal
   testing group if it is not offered automatically.
2. Install TestFlight on the iPhone (same Apple ID), install Grand Blade, run every check in
   `TESTING.md` (M0 and M1) and report pass/fail with the iPhone model and iOS version.

## Known risks (device-only, watch these in TESTING.md)

- Mic meter source (`audioChannels` on the movie output's audio connection) may sit still while
  not recording (M1.3). Fallback: an `AVCaptureAudioDataOutput` for metering.
- HDR-off, 30 fps lock and sRGB depend on the real device's formats (M0.5).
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
