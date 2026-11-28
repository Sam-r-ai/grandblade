# Grand Blade build plan: a native iPhone camera app, built without a Mac

Nov 27, 2026 · @Justin

## Summary

Grand Blade is a public iPhone camera app written in native Swift: TikTok-style segmented recording, an adjustable selfie light, no length cap, unmirrored front-camera files, and a video library. Smart features are off by default and unlock only with the user's own API key or your Studio link. Claude writes, builds and tests it on GitHub's cloud Macs, so no Mac is needed. The last section is the prompt to start the coding model with.

| Decision | Choice | Why |
| --- | --- | --- |
| Language and frameworks | Swift, SwiftUI, AVFoundation | Apple's own camera and video stack; the highest ceiling for a camera app |
| Building without a Mac | GitHub Actions macOS runners build and test every change | Claude drives the loop from Windows; standard runners are free on public repos ([GitHub](https://docs.github.com/en/billing/concepts/product-billing/github-actions)) |
| Getting it on phones | TestFlight, then the App Store | Needs the Apple Developer Program at $99/year; only paid members get distribution signing ([Expo](https://expo.dev/blog/apple-developer-program-explained-free-vs-paid)) |
| Smart features | Off by default, so the public app is just the camera. Transcripts, ideas and plans unlock with the user's own API key or Studio link | No backend to run and no per-user cost to you |
| Your personal extras | Studio link: an optional server on your PC for sync, Send to Claude and the Claude connector | Uses your Claude plan for your work only; other users never touch it |
| Platform | iPhone only | Android would be a separate app |

Options not taken:

- **React Native with Expo:** faster to iterate from Windows and covers Android, but a lower ceiling for camera work.
- **Flutter:** the same trade-off, and you ruled it out.
- **A custom C++ media engine:** what the big apps use to share code across iPhone and Android. Apple's frameworks already do that work on iPhone.
- **Buying a Mac:** not required. It would cut each test loop from minutes to seconds, and can be added later without changing the code.

## Features

The first public release is the camera app on its own; AI and Studio link follow as updates.

| Area | V1 | Later |
| --- | --- | --- |
| Camera | Front and back camera, flip between segments. Portrait 9:16, 1080p 30 fps, H.264 SDR. No time limit; storage is the only cap. Front-camera files saved unmirrored, preview mirror is a toggle. Pinch zoom, countdown timer (off, 3 s, 10 s), screen stays awake. Tap to lock focus and exposure, exposure slider, live mic level meter. | 4K and 60 fps, hold-to-record, speed (0.5x to 2x), filters, landscape |
| Light | Ring of light around the preview on the front camera. Screen brightness forced to 100% while on, restored after. Sliders for brightness, warmth and ring size, plus color swatches. Settings remembered. Back camera uses the LED torch. | Full-screen flash with a small preview by the lens |
| Segments | Tap to record, tap to stop, continue any time. Segmented progress bar. Undo last segment. Discard all. Drafts survive app kill, calls and backgrounding. | Target-length presets, re-record one segment in place |
| Edit | Clip strip with thumbnails, play all in order. Per clip: trim start and end, delete, drag to reorder. Export merges clips into one MP4. | Speed per clip, mute, text, burned-in captions, music |
| Library | Drafts and Finished tabs with thumbnail, title, length, date, size and status badges. Save to Photos, share sheet, rename, delete. Folder visible in the Files app. Storage meter and raw-clip cleanup. | Search by transcript text, tags |
| Smart features | Locked by default; the public app is just the camera. Unlocked by the user's own API key or Studio link: transcript with word timestamps per finished video, idea generator, shot plans, director cards near the lens. Hand-written scripts and the teleprompter work without unlocking. | Coach between takes, take review (fillers, pacing, hook), auto titles and descriptions, a paid smart tier |
| Studio link | Sync to your own PC, Send to Claude with a voice note, Edited tab, Claude connector. Hidden unless a server is set. | Cloud editing with no PC |
| Public release | Onboarding, permission prompts in context, privacy policy link. No account, no tracking, no ads. | Android app, more languages |

## Screens and flows

Six screens plus the light panel; after onboarding the app opens straight into Camera.

| Screen | What is on it | Rules |
| --- | --- | --- |
| Onboarding | Three short cards on first launch. | Camera, microphone and Photos permissions are asked when first needed, not up front. |
| Camera | Top: segmented progress bar, elapsed time, close. Top center under the lens: director card or teleprompter. Right rail: flip, light, timer, zoom, plan. Bottom: undo, record, done. | With the light on, icons switch to dark for contrast on the ring. Flip is disabled while recording. |
| Light panel | Bottom sheet over Camera: brightness, warmth and ring-size sliders, color swatches, on/off. | Changes apply live. One tap on the light button toggles; long-press opens the panel. |
| Review | Clip strip, player, per-clip trim handles, delete, drag to reorder, Export. | Back returns to Camera with the draft intact so you can add more segments. |
| Library | Drafts and Finished tabs, storage meter, item actions, transcript view. With Studio link on: Edited tab and the Send to Claude sheet. | Opening a draft resumes it in Camera. |
| Ideas and Plans | Content profiles, idea cards, plan editor. Plans are written by hand, generated with the user's key, or sent from Claude through Studio link. | "Film this" opens Camera in director mode. |
| Settings | Video quality, preview mirror, auto-save to Photos, AI provider and API key, privacy policy. Advanced: Studio link URL, token and Wi-Fi-only sync. | Keys and tokens live in the Keychain, never in the repo or in logs. |

Main flow:

1. Open the app. Optionally pick a plan to film in director mode.
2. Tap record for segment 1, tap stop. Repeat. Undo removes the last segment.
3. Tap done to open Review. Trim, reorder or delete clips.
4. Tap Export. One MP4 lands in Library under Finished and saves to Photos if the toggle is on.
5. The transcript is made on the phone after export.
6. With Studio link on, the video syncs to your PC and Send to Claude is available.

## App architecture

Native Swift with SwiftUI and Apple frameworks only; capture, video work and AI sit behind protocols so they can be tested and replaced.

| Concern | Framework | Notes |
| --- | --- | --- |
| UI | SwiftUI | UIKit only where SwiftUI cannot do it, such as the camera preview layer |
| Capture | AVFoundation | One capture session, one movie file per segment, H.264, SDR, 30 fps |
| Trim and merge | AVFoundation | Composition plus an export session; no third-party video library |
| Light | Screen brightness through UIKit | Set to 1.0 while the light is on, restore after |
| Transcripts | Speech framework, on-device | Use the newest on-device API the minimum iOS supports; keep word timestamps |
| Storage | SwiftData, files in Documents | Projects, segments, plans, transcripts |
| Photos and sharing | PhotoKit, share sheet | Add-only Photos permission |
| Secrets | Keychain | API key and Studio link token |
| Network | URLSession | Direct calls to the AI provider; background uploads for Studio link |
| Tests | XCTest and XCUITest | Run on the simulator in CI, saving screenshots |
| Project file | XcodeGen | `project.yml` in the repo; the Xcode project is generated in CI |

No third-party dependencies in V1. Minimum iOS is 17.

Three protocols isolate the risky parts:

- `CaptureEngine`: configure, startSegment(url), stopSegment, flip, setZoom, setTorch, lockFocusExposure, setExposureBias, audioLevel stream. A fake version plays a sample clip on the simulator.
- `VideoOps`: trim, merge, extractAudio, thumbnail.
- `AIProvider`: ideas and plans. Implementations: Claude API key, OpenAI-compatible key, Studio link.

Two modules:

- `GrandBladeCore`: a Swift package with no Apple-only imports. Models, the recording state machine, plan and transcript types, AI request and response parsing. It builds and tests on Windows with the Swift toolchain, so Claude checks logic locally in seconds.
- The app target: SwiftUI views, AVFoundation, Speech, PhotoKit, Keychain. It compiles only on macOS runners.

Data model:

| Entity | Fields |
| --- | --- |
| Project | id, title, createdAt, status (draft or finished), planId, exportPath, durationMs, sizeBytes, savedToPhotos, syncedAt, transcriptStatus |
| Segment | id, projectId, order, filePath, durationMs, trimStartMs, trimEndMs, camera, beatId |
| Plan | id, title, source (ai, manual or claude), profileId, beats |
| Beat | id, order, label, script, note, targetSec |
| Transcript | projectId, text, language, words (w, startMs, endMs) |
| ContentProfile | id, name, description, styleNotes |
| EditJob | id, projectId, preset, directionText, status, question, sessionId, versions (file, notes, createdAt) |

Files on the phone: `Documents/projects/<projectId>/` holds `seg_<n>.mp4`, `export.mp4`, `thumb.jpg` and `transcript.json`.

Info.plist: camera, microphone, speech recognition and add-to-Photos usage strings; `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` so the folder shows in Files; portrait only.

```
grandblade/
  CLAUDE.md                 standing rules for the coding model
  PROGRESS.md               what is built, tested and next
  docs/PLAN.md              this plan
  project.yml               XcodeGen project definition
  Packages/GrandBladeCore/  pure Swift logic and its tests (builds on Windows)
  App/
    Onboarding/
    Camera/                 camera screen, record controller, light overlay, progress bar, director overlay
    Review/                 review screen, trim sheet, export service
    Library/
    Ideas/                  profiles, idea cards, plan editor
    Settings/
    Services/               capture engine, video ops, brightness, transcripts, AI providers, studio link
  Tests/                    unit tests, UI tests with screenshots
  .github/workflows/        ci.yml (build and test), release.yml (TestFlight)
  server/                   Studio link: FastAPI app, prompts/, edit runner, .env.example
```

## Light and recording specs

The light is the phone screen itself: a bright colored ring around a smaller preview, with screen brightness pushed to maximum.

**Light**

- The preview sits in a rounded rectangle; the area around it is a solid color. That area is the light.
- Ring size slider: inset from 4% to 30% of screen width per side. Bigger ring means more light and a smaller preview.
- Brightness slider, 10% to 100%: scales the ring color. While the light is on, app screen brightness is 1.0.
- Restore the previous screen brightness when the light turns off, the app backgrounds, or Camera closes.
- Warmth slider: blend warm `#FFB46B` to neutral `#FFFFFF` to cool `#CFE4FF`. Swatches override with a fixed color.
- The ring is UI only and never appears in the video file.
- Front camera only. On the back camera the same button toggles the LED torch.

**Recording**

- States: idle, recording, paused (has segments), review, exporting, finished.
- Format: H.264 video, AAC audio, SDR, 30 fps, MP4. No HDR, so files work in any editing pipeline without conversion.
- Each segment is its own file, written straight into the project folder. Its database row is added on stop, so a draft can be reloaded at any moment.
- All segments in a project share resolution and frame rate. Changing quality starts a new project.
- Mirroring: preview mirrored by default; the recorded front-camera file is not. Set this on the movie output connection and confirm it on device in M0.
- Focus and exposure: tap to lock both, with an exposure slider. The lock holds across segments until released, so the ring light does not cause drift between takes.
- Audio: live level meter on the Camera screen. Use the system default input and verify an external mic in M1.
- Interruptions (call, lock, background): stop and save the current segment, then stay paused.
- Taps shorter than 0.3 s are discarded.
- Storage: warn under 2 GB free, block recording under 500 MB.
- Undo asks for confirmation, then deletes the last segment file and row.

**Export**

- Apply trims, merge clips in order, write `export.mp4`, make a thumbnail, mark the project finished.
- Show progress and allow cancel. Keep raw segments until the user runs cleanup.
- If auto-save is on, save to Photos right after export.

## Smart features: unlocked with the user's own key

The public app is the camera with no AI. Smart features stay hidden until a user adds their own API key or a Studio link. You run no backend and pay nothing per user.

**Transcripts**

- Made on the phone with Apple's Speech framework after export, once smart features are unlocked.
- Stored as text plus word timestamps in `transcript.json`. Viewable, copyable and shareable.
- If on-device recognition does not support the language, say so plainly and skip.

**Ideas and plans**

- Settings offers three providers: a Claude API key, an OpenAI-compatible key with a base URL, or Studio link. Adding one unlocks smart features.
- A key is stored in the Keychain and sent only to the chosen provider. Requests go straight from the phone to that provider.
- Ideas and plans go through the `AIProvider` protocol. Output is JSON checked against a schema, with one retry.
- With no key the app is the camera, with hand-written scripts and the teleprompter.
- API usage is billed to the user by the provider, separately from any chat subscription ([Anthropic](https://support.claude.com/en/articles/9876003)).
- Never ship your own key inside the app.

**Director mode**

- Plan beats render as a card pinned top center, just under the front camera, so your eyes stay near the lens.
- The card shows beat number, label, and bullets or script. Long scripts scroll as a teleprompter with a speed slider, starting on record.
- Stopping a segment tags it with the current beat and advances. Redo deletes that segment and stays on the beat.
- Works offline once the plan is on the phone.

## Studio link: your optional PC server

Studio link is a small server on your own PC. It adds sync, Send to Claude and the Claude connector for you; the public app works fully without it.

&#91;embedded content: runtime architecture · phone, Claude app, optional PC server, three services\]

Everything public runs on the phone; only Studio link features go through the tunnel.

**Server**

- Python with FastAPI and uvicorn, native Windows 11 in a venv. No Docker, no WSL. Started at logon by Task Scheduler.
- Reached through a new public hostname on your existing Cloudflare Tunnel, pointing at `http://localhost:8787`.
- Bearer token required on every request.
- Cloudflare caps request bodies at 100 MB on the Free plan ([limits](https://developers.cloudflare.com/workers/platform/limits)), so video uploads go in 32 MB chunks.
- Keep it yours. Anthropic does not allow routing other people's requests through your Claude plan ([terms](https://code.claude.com/docs/en/legal-and-compliance)).

| Route | Purpose |
| --- | --- |
| GET /v1/health | Reachability and the list of available models |
| POST /v1/transcribe | Audio file in, text plus word timestamps out, via faster-whisper |
| POST /v1/ideas | Profile, count and recent titles in; ideas out (title, hook, angle) |
| POST /v1/plans | Idea or prompt, target length and profile in; plan with beats out |
| POST /v1/uploads, PUT /v1/uploads/{id}, GET /v1/uploads/{id}, POST /v1/uploads/{id}/complete | Resumable chunked upload with SHA-256 check, then move into the inbox |
| GET /v1/plans/inbox | Plans waiting for the phone; the app pulls on launch |
| POST /v1/edits | Create an edit job from a synced video, with a preset and an optional typed note |
| PUT /v1/edits/{id}/voice | Voice note audio for the job or for a revision |
| GET /v1/edits, GET /v1/edits/{id} | Job list and status, outputs, Claude's notes, any question |
| POST /v1/edits/{id}/revise | New direction for the same job; resumes the same Claude session |
| GET /v1/edits/{id}/outputs/{file} | Download an edited video, with range requests so downloads resume |
| /mcp | Remote MCP endpoint for the Claude custom connector |

**Transcription on the PC**

- Video transcripts are made on the phone. The server transcribes voice notes and edit-job audio with faster-whisper.
- CUDA by default; `WHISPER_DEVICE=cpu` for when the GPU is busy with other jobs.

**Inbox folder**

- `<INBOX_DIR>\<YYYY-MM-DD>_<title>\` holds `video.mp4`, `transcript.json` and `meta.json` (title, duration, plan, beat per segment).
- Your AI editing pipeline can watch this folder.
- Video sync runs only while the app is open. A Wi-Fi-only toggle is on by default so large videos stay off cellular.

**Model routing**

- When Studio link is your AI provider, ideas and plans run through Claude Code in headless mode: the server calls `claude -p` with JSON output and no tools ([headless docs](https://docs.claude.com/en/docs/claude-code/headless)).
- Signed in with your Claude plan, `claude -p` draws from your subscription limits ([Anthropic](https://support.claude.com/en/articles/15036540)).
- Fallback is local Ollama. The app shows which model answered.
- Axon is left out. Anthropic says subscription login is meant for ordinary use of Claude Code and its own apps, so check how Axon authenticates before adding it back.
- Prompts live in `server/prompts/*.md` so you can edit them without code changes.

**Claude connector**

- Tools: `list_videos`, `get_transcript`, `search_transcripts`, `list_plans`, `create_plan`.
- Add it once in Claude as a custom connector: URL `https://<host>/mcp`, with the bearer token as a request header ([setup](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp)).
- Claude connects from Anthropic's servers, so the endpoint must be public and on the standard HTTPS port. The tunnel covers both.
- Example: ask Claude to read your last five transcripts and send a plan for tomorrow's video. The plan shows up under Plans in the app.

## Send to Claude

Send to Claude is a Studio link feature. One button sends a finished video and a voice note to a Claude Code session on your PC, which edits it with your editing skills and returns the result to the app. It is hidden for anyone without a server.

On the phone:

1. On a finished video, tap Send to Claude.
2. Hold to record a voice note with your direction. A typed note and an edit preset are optional.
3. The app uploads the voice note first, then the video if it is not already synced.
4. The job shows its status: uploading, queued, editing, ready, needs input or failed.
5. When ready, the edit appears under Edited with Claude's notes. Preview it, save to Photos or share.
6. To revise, record another voice note on the result. The same Claude session continues and produces a new version.

On the PC:

- The server transcribes the voice note with faster-whisper into `direction.txt` and keeps the audio.
- It builds a job folder: `input\video.mp4`, `input\transcript.json`, `input\direction.txt`, `input\meta.json` (plan beats, content profile, preset) and an empty `output\`.
- It runs Claude Code headless in the edit workspace: `claude -p` with JSON output ([headless docs](https://docs.claude.com/en/docs/claude-code/headless)).
- Tools come from an allow list: file access plus ffmpeg, ffprobe and Python. Never run with permission checks skipped.
- It stores the returned session ID. A revision runs `claude -p --resume <session id>` with the new direction, so Claude keeps the context of the first edit.
- Claude writes the edited video, `edit_notes.md` and `result.json` into `output\`. The server checks each file with ffprobe before marking the job ready.
- If Claude needs a decision, it writes `question.txt`. The app shows it and your reply goes back as a revision.
- Jobs run one at a time, with a 30-minute timeout, one automatic retry, and a full log in the job folder.

Edit workspace:

- One folder on the PC, outside the repo, holding a `CLAUDE.md` of standing rules, your editing skills under `.claude/skills/`, and the path to your music library.
- The app sends footage and direction. The editing rules live in your skills, so you can change your style without changing the app.
- Presets in the app are the skills found in this folder.

Limits:

- Edit jobs use your Claude plan's usage, the same as any other `claude -p` run ([Anthropic](https://support.claude.com/en/articles/15036540)).
- The app checks job status when it is open. A Discord webhook can ping you when an edit is ready; real push notifications can come later.
- The PC must be on. Recording and the library still work without it.

Other routes, not built in V1:

- **Cloud session:** the server calls a Claude Code cloud task's fire URL and the edit runs on Anthropic's servers, with a session link you can open in the Claude app to keep talking. It needs your hostname in the environment's allowed domains and your skills in a GitHub repo. It is a research preview, so the API may change ([docs](https://code.claude.com/docs/en/routines)).
- **Share sheet:** with no server at all, share a video from Library to the Claude app by hand. Chat uploads cap at 500 MB per file ([limits](https://support.claude.com/en/articles/8241126-does-claude-ai-have-a-file-upload-limit)).

## Build and test without a Mac

Claude writes Swift on Windows, GitHub's cloud Macs compile and test it, and TestFlight puts it on your phone. You test only what needs a real camera.

| Check | Who | Where |
| --- | --- | --- |
| Core logic builds and passes unit tests | Claude | Windows, with the Swift toolchain, in seconds |
| The app compiles | Claude | macOS runner |
| Unit tests and UI tests pass | Claude | iPhone simulator on the runner |
| Screens look right | Claude | Screenshots saved by the UI tests, downloaded and viewed |
| Camera, light, audio, heat, real performance | You | Your iPhone, from TestFlight |

The simulator has no real camera, so on the simulator the capture engine is a fake that plays a sample clip.

One-time setup:

1. Enroll in the Apple Developer Program at $99/year. Individuals enroll under their legal name; an organization account needs a registered business ([guide](https://newly.app/guides/build-an-ios-app-without-a-mac)).
2. In App Store Connect, create the Grand Blade app record and an API key for uploads. Creating the record is also how you learn whether the name is free.
3. Create the GitHub repo and add the API key and signing material as secrets. Public repos build free; private repos pay about $0.06 per macOS minute after a small allowance ([rates](https://dev.to/kalemi/github-actions-macos-runner-cost-4b8i)).
4. Install on the PC: Git, GitHub CLI, Claude Code and the Swift toolchain for Windows.
5. Install TestFlight on the iPhone.

Every change:

1. Claude edits code and runs `swift build` and `swift test` on the core package locally.
2. Claude pushes. `ci.yml` generates the Xcode project, builds, and runs unit and UI tests on the simulator. Expect 10 to 20 minutes.
3. Claude reads failures with `gh run view --log-failed`, downloads screenshots with `gh run download`, and fixes until the run is green.
4. At a milestone, `release.yml` archives, signs and uploads to TestFlight.
5. You install from TestFlight, run the milestone checks and report back.

Signing without a Mac: the certificate request can be made on Windows and the certificate, profile and API key stored as GitHub secrets ([example flow](https://pypi.org/project/flutter-ios-bridge-mcp/)).

Costs: Apple at $99/year, GitHub free if the repo is public, and each user's AI on their own key.

```yaml
name: ci
on:
  push: { branches: [main] }
  workflow_dispatch: {}
jobs:
  test:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      - run: brew install xcodegen
      - run: xcodegen generate
      - run: |
          xcodebuild test \
            -project GrandBlade.xcodeproj -scheme GrandBlade \
            -destination 'platform=iOS Simulator,name=iPhone 16' \
            -resultBundlePath TestResults.xcresult
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: test-results
          path: |
            TestResults.xcresult
            Screenshots/
```

This workflow is a skeleton; the coding model should confirm the runner image, simulator name and action versions.

## Milestones

Eight milestones, one per coding session; the next starts only after its check passes. M0 proves the no-Mac pipeline end to end, and M3 ships the first public version before any AI work.

| # | Build | Done when |
| --- | --- | --- |
| M0 Pipeline | XcodeGen project, core package, `ci.yml`, `release.yml`, signing. App with front-camera preview, one record/stop clip, save to Photos, white ring at max brightness. `CLAUDE.md` and `PROGRESS.md`. | CI is green. The build arrives in TestFlight and opens on your iPhone. The clip in Photos is not mirrored (text on a shirt reads correctly). Brightness jumps with the ring on and returns after. |
| M1 Recorder | Segments, progress bar, undo, flip, timer, zoom, full light panel, focus and exposure lock, exposure slider, mic level meter, draft persistence, interruption handling. Fake capture engine for simulator tests. | UI tests cover record, undo and resume on the simulator. On the iPhone: record 6 segments over 5 minutes, undo one, force-quit, reopen, and the draft has 5. A 10-minute take with the light on finishes without the screen dimming or recording stopping. An external mic records cleanly. |
| M2 Edit, export, library | Review screen with trim, reorder, delete and play-all. Export merge. Library tabs, Save to Photos, share, Files access, storage meter. | An exported 5-minute video plays in Photos with audio in sync. A deleted clip is absent. Files shows the project folder. The export details read H.264, SDR, 30 fps. |
| M3 Public beta | Onboarding, permission prompts, settings, privacy policy link, app icon, empty states, accessibility labels. App Store listing with name, subtitle, keywords, screenshots and preview video. Feedback link and rating prompt. UI tests on three screen sizes. | Outside testers install from TestFlight and record a video. The camera app is submitted to App Review. |
| M4 Smart features | On-device transcripts. Smart features switch. AI provider setting with Keychain storage. Ideas, plans, plan editor, director cards, teleprompter. | With no key, no smart features show. With a key pasted in: a finished video gets its transcript, ideas generate, and a plan films beat by beat with cards on screen. |
| M5 Studio link | FastAPI server, tunnel hostname, token auth, chunked upload, inbox folder. Studio link settings and Wi-Fi-only toggle in the app. | A video over 1 GB lands in the inbox with a matching SHA-256. With Wi-Fi-only on, nothing uploads over cellular. |
| M6 Send to Claude | Edit routes, job queue, Claude Code runner with resume, edit workspace with `CLAUDE.md` and your skills, Send sheet with voice note, Edited tab, revisions. | Send a video with a voice note from the phone; an edited video and notes appear under Edited without touching the PC. A second voice note produces a version 2 that reflects it. |
| M7 Claude connector | `/mcp` with the five tools. Plans inbox pull in the app. | From the Claude app: list videos, read a transcript, send a plan. The plan appears in Grand Blade. |

TestFlight builds happen only at milestone checks; everything in between is tested by Claude on the simulator.

## Getting downloads

People download a camera app for one clear reason they can see in the store listing, so the listing and launch are built around the selfie light and the no-limit, no-posting recorder.

| Piece | What to do |
| --- | --- |
| Positioning | One line: the creator camera with a real selfie light, no time limit and no forced posting. Lead with what the big apps make annoying. |
| Store name | Grand Blade alone says nothing in search. Add a descriptor and subtitle, such as Grand Blade: Selfie Light Camera. |
| Listing | Keywords, five screenshots that show the light and the segments, and a 20-second preview video recorded in the app. Keep TikTok and Snapchat names out of the listing. |
| Required pages | A simple site with a support contact and the privacy policy. The listing needs both URLs. |
| Feedback loop | In-app feedback link, a rating prompt after a few successful exports, crash and usage numbers from App Store Connect. No third-party tracking. |
| Share loop | Export shares straight to other apps. An optional "Shot on Grand Blade" end tag, off by default, lets users spread it if they choose. |
| More devices | UI tests on three screen sizes in CI, and 10 to 20 TestFlight testers with different iPhones before release. |
| Launch | Use the app to film its own launch videos. Decide where the first 1,000 downloads will come from before M3. |

## Risks and setup checklist

The biggest risk is the slow cloud test loop; the answer is to keep as much logic as possible testable on Windows.

| Risk | How you will know | Fallback |
| --- | --- | --- |
| The cloud loop is slow | Each fix takes 10 to 20 minutes | Keep logic in the core package so most checks run on Windows; add a Mac later |
| Claude cannot test the real camera | Bugs show up only on your phone | Short, specific on-device checklists per milestone; a log export button in Settings |
| Signing or TestFlight upload fails without a Mac | The release workflow errors | Follow a known no-Mac signing flow; let Claude read the logs and retry |
| You cannot read Swift | Hard to judge the code yourself | Tests, screenshots and `PROGRESS.md` are the evidence; ask Claude to explain any file |
| Build minutes cost money on a private repo | GitHub usage page | Make the repo public, or budget about $0.06 a minute |
| App Review rejects the app | Message in App Store Connect | Fix and resubmit; keep the first release to the plain camera app |
| The name Grand Blade is taken | App Store Connect refuses it | Add a word, such as Grand Blade Camera |
| Phone overheats on long takes with the light on | Screen dims or recording stops in the M1 heat test | Lower ring brightness or record in shorter segments |
| Merge is slow or drifts audio on long videos | M2 check | Export clips separately for now; adjust the composition and export settings |
| Few users add an API key | Smart features go unused | Expected: the public app is the camera. A paid smart tier is the later answer |
| Phone storage fills | Storage meter | Run raw-clip cleanup; sync to PC, then delete |
| PC or tunnel is offline | Health check fails | The app is unaffected; Studio link features queue and retry |
| Your editing skills do not run on Windows as written | First M6 job errors on a script or path | Have the coding model port the skill scripts to PowerShell and Python, or use the cloud session route |
| A Claude edit job fails or stalls | Job status is failed, or no output by the timeout | Read the job log, fix the skill or `CLAUDE.md`, resend; the footage stays in the job folder |
| Claude plan usage runs out mid-job | Job fails with a usage-limit message | Retry after the limit resets; jobs already run one at a time |

Before the first coding session:

- [ ] Enroll in the Apple Developer Program and choose individual or organization.
- [ ] Create the Grand Blade app record and an App Store Connect API key.
- [ ] Create the GitHub repo and decide public or private.
- [ ] Install Git, GitHub CLI, Claude Code and the Swift toolchain on the PC, and TestFlight on the iPhone.
- [ ] Note your iPhone model and iOS version for the coding model.
- [ ] Put up a simple site with a support contact and a one-page privacy policy before M3.
- [ ] For Studio link later: tunnel hostname, token, inbox and edit folders, your editing skills, music library path.

## Kickoff prompt for the coding model

Save this doc into the repo as `docs/PLAN.md`, then paste the prompt below. For each later milestone, start a fresh session, change the milestone name and paste your on-device results. `CLAUDE.md` and `PROGRESS.md` carry the context between sessions.

```
You are building Grand Blade, a public iPhone camera app in native Swift. The full build plan is in docs/PLAN.md. Read it first, follow it exactly, and do not swap the stack. If PROGRESS.md exists, read it before anything else.

Environment: Windows 11, native tools only (PowerShell). No WSL, no Docker. No Mac is available. The app compiles and tests only on GitHub Actions macOS runners. Locally you can run swift build and swift test on the GrandBladeCore package.

You do the testing. Push, watch the run with gh run watch, read failures with gh run view --log-failed, download screenshots with gh run download, look at them, and fix until CI is green. Ask me only for checks that need a real iPhone camera.

Build milestone M0 only. Deliver:
1. The repo layout from the plan: project.yml for XcodeGen, the GrandBladeCore package, the app target, unit and UI test targets.
2. CLAUDE.md with the standing rules from this prompt and the plan, and PROGRESS.md recording what was built, what was tested and what is next.
3. CaptureEngine and VideoOps protocols with AVFoundation implementations, plus a fake capture engine for the simulator.
4. A camera screen: front-camera preview, record and stop one clip, save it to Photos, and a light toggle that draws the ring and sets screen brightness to maximum.
5. ci.yml that builds, runs tests on the simulator and uploads screenshots. release.yml that signs and uploads to TestFlight using the App Store Connect API key from GitHub secrets.
6. TESTING.md listing the on-device checks for M0 from the plan.

Rules:
- Swift, SwiftUI and Apple frameworks only. No third-party dependencies without asking.
- Keep logic that does not need Apple frameworks in GrandBladeCore so it tests on Windows.
- Keep keys, tokens, URLs and personal details out of the repo. Secrets go in GitHub secrets.
- Original design only: no TikTok or Snapchat names, icons or layouts copied.
- Update PROGRESS.md at the end of every session.
- After the milestone, stop and wait for my on-device results.
```

## Sources

- [GitHub Actions billing: free for public repos](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [GitHub Actions macOS runner cost](https://dev.to/kalemi/github-actions-macos-runner-cost-4b8i)
- [Apple Developer Program, free versus paid signing](https://expo.dev/blog/apple-developer-program-explained-free-vs-paid)
- [Building an iOS app without a Mac: enrollment and cloud builds](https://newly.app/guides/build-an-ios-app-without-a-mac)
- [Signing and TestFlight upload from Windows through GitHub Actions, example tool](https://pypi.org/project/flutter-ios-bridge-mcp/)
- [Cloudflare request body limits](https://developers.cloudflare.com/workers/platform/limits)
- [Claude custom connectors using remote MCP](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp)
- [Claude API billing versus paid plans](https://support.claude.com/en/articles/9876003)
- [Claude Code headless mode](https://docs.claude.com/en/docs/claude-code/headless)
- [Claude Agent SDK and claude -p with your Claude plan](https://support.claude.com/en/articles/15036540)
- [Claude Code legal and compliance](https://code.claude.com/docs/en/legal-and-compliance)
- [Claude Code cloud scheduled tasks and API trigger](https://code.claude.com/docs/en/routines)
- [Claude file upload limits](https://support.claude.com/en/articles/8241126-does-claude-ai-have-a-file-upload-limit)
