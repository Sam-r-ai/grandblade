# On-device checks

Everything that can be tested on the iPhone simulator is tested by CI on every push. These are
the checks only a real iPhone can answer. Install the build from TestFlight, run the checks for
the milestone, and report each one as pass or fail (a photo or screen recording helps when
something looks wrong).

Before you start: note your iPhone model and iOS version (Settings > General > About).

## M0 Pipeline

| # | Check | Pass when |
|---|---|---|
| M0.1 | Install | The build shows up in TestFlight, installs, and opens straight into the camera. |
| M0.2 | Permissions | The app asks for camera and microphone the first time the camera opens. After you allow both, you see yourself. |
| M0.3 | Not mirrored | Wear a shirt with text (or hold up a page with writing). Tap record, wait a few seconds, tap stop. Open the Photos app: the text in the saved clip reads correctly, left to right. |
| M0.4 | Saved to Photos | After stopping, "Saved to Photos" appears, and the first time the app asks permission to add to Photos. The clip plays in Photos with sound. |
| M0.5 | Ring light | Tap the light button. A bright ring appears around a smaller preview and the screen jumps to full brightness. |
| M0.6 | Brightness restores | Tap the light button again: the ring goes away and the screen returns to the brightness it had before. Turn the light on, swipe home: your normal brightness comes back. Reopen the app: the light is still on and bright. |
| M0.7 | Ring not in the video | Record a clip with the light on. The saved clip shows only the camera picture, no ring. |
| M0.8 | Screen stays awake | Leave the camera open without touching it for longer than your Auto-Lock time. The screen does not dim or lock. |

## M1 Recorder

| # | Check | Pass when |
|---|---|---|
| M1.1 | Segments and draft | Record 6 segments over about 5 minutes. Undo one (confirm). Force-quit the app (swipe it away). Reopen: the draft is there with 5 segments and the progress bar shows them. |
| M1.2 | Long take with the light | With the light on, record one 10-minute take. The screen does not dim, the recording does not stop, and the phone does not show a heat warning. Note how warm the phone feels. |
| M1.3 | External mic | Plug in a wired or USB-C microphone. The mic level meter moves when you talk; the clip has clean sound from that mic. |
| M1.4 | Flip | Record a segment on the front camera, flip, record one on the back camera. Flip is disabled while recording. |
| M1.5 | Torch | On the back camera, the light button turns the LED torch on and off. |
| M1.6 | Focus and exposure lock | Tap the preview to lock focus and exposure; move the exposure slider. Turn the ring light on and off: the picture does not pump brighter and darker between takes. |
| M1.7 | Interruptions | While recording, receive a call (or lock the phone, or swipe home). The segment so far is kept, and the app is paused, not recording, when you come back. |
| M1.8 | Timer and zoom | The 3 s and 10 s countdowns start recording on zero. Pinch zoom and the zoom button work while recording. |
| M1.9 | Light panel | Long-press the light button. Brightness, warmth and ring size sliders and the color swatches change the ring live. Close and reopen the app: the settings are remembered. |
