# Progress

Last updated 2026-11-28. Read this first in every session; update it at the end of every session.

## Where things stand

**M0, M1 and M2 (Edit, export, library) are built and green on the simulator.** Build 2 (M0+M1)
is on TestFlight and partly checked on the owner's iPhone (see "Device results"). The owner asked
for M2 to start while finishing the M1 checks; build 3 carries M2 and waits on TESTING.md
M2.1-M2.12 plus the remaining M0/M1 rows.

Latest green CI: https://github.com/Sam-r-ai/grandblade/actions/runs/46223153286 (build 4, no retries needed).

| Suite | Where | Result |
|---|---|---|
| GrandBladeCore (147 XCTest cases) | Windows (`scripts\swift-core.ps1`) and macOS CI | pass |
| App unit tests (67) | iOS simulator, CI | pass |
| UI tests (16, with screenshots) | iOS simulator, CI | pass |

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
- (Build 2 only) a placeholder review sheet with "Save to Photos"; M2 replaced it.

**M2**
- Core: `moveSegment` / `trimSegment` / `deleteSegment` in the review phase (renumbering, delete
  last -> idle), `TrimMath`, `ExportPlan`, `CleanupPolicy`, `ExportSpacePolicy`, `ProjectTitle`.
- Review: a preview of all clips in order with trims applied, a clip strip with thumbnails, drag
  reorder plus Move earlier/later, a trim card (two sliders, filmstrip), delete with confirmation.
- Export: one 1080x1920 30 fps H.264 MP4 through a video composition (D18), progress and cancel,
  written to `export.tmp.mp4` and moved into place only after success, free-space check first,
  stops cleanly back to Review if the app leaves the screen (D24), auto-saved to Photos (D16).
- Playback uses its own audio session category and restores the capture one afterwards (D23).
- Library: storage meter, Drafts/Finished tabs, rows with thumbnail/length/date/size/badges,
  play, rename (with clear button), share, save to Photos, delete, reopen a draft, raw-clip
  cleanup that keeps `export.mp4`. Summaries computed once per reload, off the main thread.
- Multi-project store; the draft you were in reopens after a kill (`project.currentId`, D25).
- Camera X opens the Library; Review and Library are in-tree layers with the session stopped (D21).

**Build 4** (owner feedback on build 2)
- The app owns the audio session; plugged-in USB/wired mics are used automatically, Bluetooth only when picked; mic pill shows the active mic and opens a picker; never switches mid-take; recording audio re-activated after an in-app interruption (D28).
- Light panel presets: Default, Warm, Soft, Mine (D29).
- Review: tap a clip to jump the stitched preview to it, white playhead bar under the playing clip, Play on the export-done screen (D30).

Decisions taken on top of the plan are D1-D30 in `docs/ARCHITECTURE.md`.

## How it was built (2026-11-27)

Opus planned and pinned the contracts; Sonnet agents built the core, the app and the pipeline in
parallel, a Sonnet fixer got M0 green in two commits, a Sonnet builder did M1, two independent
Sonnet reviewers (device correctness; spec, tests and CI) found 28 issues, and a fixer
landed the 21 accepted ones. One reviewer refuted the lead's diagnosis of slow UI tests: the
stall was runner contention, not the fake engine, so the fake engine was left alone.

## How M2 was built (2026-11-28)

A Sonnet builder did core then app (green after one retry absorbed two host-load flakes). Two
independent Sonnet reviewers (device correctness; spec, tests and UX) found 23 issues, all
accepted; a Sonnet fixer landed them. Main ones: export died with a vague error when the phone
locked; previews had no audio session (silent switch would mute them); export wrote straight to
`export.mp4`; audio was inserted without its own start offset; the Library rescanned every
folder 3-4 times per reload on the main thread; tests never checked export order or format.

The Review preview was black on the simulator. A diagnostic test ran five variants: any player
item carrying a video composition (hand-built or Apple's own) never displayed, while the bare
composition did in 0.2 s. The preview now plays without a video composition when every clip shares
one transform, which is always true on device (D27); export is unchanged.

## TestFlight (2026-11-28)

- The owner enrolled, created the API key and the app record. `setup-signing.mjs` made the
  distribution certificate and App Store profile and set the 7 GitHub secrets on the first try.
  The signing files live only in the owner's private folder outside the repo.
- Release run 1 failed: XcodeGen's preset forced a development identity (fixed with
  `GB_CODE_SIGN_IDENTITY`). Release run 2 archived, exported and **uploaded build 2 to TestFlight**.
- Release logs are public, so `release.yml` masks the account holder's name and identity strings,
  keeps build logs on the runner and uploads no log artifact. Both release logs were scanned:
  no IDs, name or email in them.
- Build 3 (M2) uploaded by release run 46219349251. Its log was scanned the same way: no key,
  issuer, team or certificate ID, no name or email. The provisioning profile's UUID was printed in
  every step's env header (it is also inside every TestFlight build, so low risk); `release.yml`
  now masks it.
- Build 4 (external mics, light presets, clip jump) uploaded by release run 46224548437. Log scan: no IDs,
  name or email; the profile UUID is now masked (0 hits); only the profile name ("Grand Blade App Store" + a
  date, no personal data) appears.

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

Second round (owner's notes, 2026-11-28):

| Check | Result |
|---|---|
| M0.6/M0.7 brightness jump and restore | pass |
| M0.10 screen stays awake | pass |
| M1.1 force-quit resume | pass |
| M1.2 long take with the light | partial: about 1 minute, light stayed on (10 minutes not tried) |
| M1.3 external mic | **fail**: a DJI Mic 3 receiver on USB-C was ignored; the phone mic recorded. Cause: the capture session configured the audio session itself, which picks the built-in mic. Fixed in build 4 (D28). |
| M1.4 flip, M1.5 torch, M1.6 focus/exposure, M1.8 timer and zoom | pass |
| M1.7 interruptions | a call came in during a take; whether the take was kept is not yet reported; lock not tried |
| M1.9 light panel | pass; owner asked for presets / back-to-default (build 4, D29) |

Owner request: watch the clips in the app before saving, like TikTok. M2 Review plays them stitched;
build 4 adds tap-a-clip-to-jump, a playhead bar per clip and Play on the done screen (D30).
Not yet shown: ring not in a ring-on clip (M0.8, true by construction).

## Known risks (device-only, watch these in TESTING.md)

- M2: lip sync on a real 5-minute export (M2.1), export format on device (M2.5), that restoring
  the capture audio session after a preview leaves recording audio and external mics intact
  (M2.11), the background-export stop (M2.12), drag-reorder feel, Photos prompt timing.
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

- No Dynamic Type: fonts are fixed sizes and the clip cells are fixed (M3 covers accessibility).
- The fake engine cannot make a clip whose audio starts after its video, so the audio-offset fix
  (insert at the audio's own start) has no automated test.

## Next

Owner runs TESTING.md M2.1-M2.12 on build 3 and the remaining M0/M1 rows. M3 (Public beta:
onboarding, settings, privacy link, icon, accessibility, store listing) starts after those results.
