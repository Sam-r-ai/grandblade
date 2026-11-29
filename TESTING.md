# On-device checks

Everything that can be tested on the iPhone simulator is tested by CI on every push. These are
the checks only a real iPhone can answer. Install the build from TestFlight, run the checks for
the milestone, and report each one as pass or fail (a photo or screen recording helps when
something looks wrong).

Before you start: note your iPhone model and iOS version (Settings > General > About).

From build 3 on, clips go through the editor: tap **Done** to open Review, then **Export**. The
export is one video and is saved to Photos automatically. (Build 2 had a simple "Save to Photos"
sheet instead; the M0 and M1 checks below work the same way with either.)

## M0 Pipeline

| # | Check | Pass when |
|---|---|---|
| M0.1 | Install | The build shows up in TestFlight, installs, and opens straight into the camera. |
| M0.2 | Permissions | The app asks for camera and microphone the first time the camera opens. After you allow both, you see yourself. |
| M0.3 | Not mirrored | Wear a shirt with text (or hold up a page with writing). Record a few seconds, tap Done, then Export. In the Photos app the text in the clip reads correctly, left to right. |
| M0.4 | Saved to Photos | The first export asks permission to add to Photos, then shows "Saved to Photos". The video plays in Photos with sound. |
| M0.5 | Not HDR | In Photos, open the clip and swipe up (or tap the i). It shows no "HDR" or "Dolby Vision" label. |
| M0.6 | Ring light | Tap the light button. A bright ring appears around a smaller preview and the screen jumps to full brightness. |
| M0.7 | Brightness restores | Tap the light button again: the ring goes away and the screen returns to the brightness it had before. Turn the light on, swipe home: your normal brightness comes back. Reopen the app: the light is still on and bright. |
| M0.8 | Ring not in the video | Record a clip with the light on. The saved clip shows only the camera picture, no ring. |
| M0.9 | Framing | With the light on, what you see inside the ring is the same framing as the saved clip (nothing important cut off at the sides). |
| M0.10 | Screen stays awake | Leave the camera open without touching it for longer than your Auto-Lock time. The screen does not dim or lock. |

## M1 Recorder

| # | Check | Pass when |
|---|---|---|
| M1.1 | Segments and draft | Record 6 segments over about 5 minutes. Undo one (confirm). Force-quit the app (swipe it away). Reopen: the draft is there with 5 segments and the progress bar shows them. |
| M1.2 | Long take with the light | With the light on, record one 10-minute take. The screen does not dim, the recording does not stop, and the phone does not show a heat warning. Note how warm the phone feels. |
| M1.3 | Mic meter and external mic | The mic level meter moves when you talk, both while recording and while not recording. Plug in a wired or USB-C microphone (a DJI Mic receiver counts): from build 4 the mic pill shows its name, the meter follows it, and the clip has clean sound from that mic. Tap the pill to choose a mic yourself. With AirPods connected, the pill still says iPhone unless you pick the AirPods. |
| M1.4 | Flip | Record a segment on the front camera, flip, record one on the back camera. Flip is disabled while recording. |
| M1.5 | Torch | On the back camera, the light button turns the LED torch on and off. Turn it on, swipe home, come back: the torch is off and the button shows off. |
| M1.6 | Focus and exposure lock | Tap the preview to lock focus and exposure. Moving the exposure slider visibly brightens and darkens the picture. Turn the ring light on and off: the picture does not pump brighter and darker between takes. |
| M1.7 | Interruptions | While recording, pull down Control Center and close it: the take keeps going. While recording, receive a call (or lock the phone, or swipe home): the segment so far is kept, and the app is paused, not recording, when you come back. |
| M1.8 | Timer and zoom | The 3 s and 10 s countdowns start recording on zero. Pinch zoom and the zoom button work while recording. |
| M1.9 | Light panel | Long-press the light button. Brightness, warmth and ring size sliders and the color swatches change the ring live. Close and reopen the app: every setting is remembered. From build 4: Default puts every slider back, Warm and Soft change the ring, "Save mine" keeps your look and Mine brings it back. |

## M2 Edit, export, library

To let Claude check an exported video's format, AirDrop or copy it to the PC (as you did with
the first clip); Claude measures it there and nothing is uploaded anywhere.

| # | Check | Pass when |
|---|---|---|
| M2.1 | Long export in sync | Record about 5 minutes in several segments. Clap on camera at the start of the first and the last segment. Tap Done, then Export. The video plays in Photos and the clap sound lines up with your hands at the start and at the end. |
| M2.2 | Deleted clip is gone | In Review, delete one clip before exporting. It is not in the exported video. |
| M2.3 | Trim | Trim the start and end of one clip. The exported video starts and ends that clip where you set. |
| M2.4 | Reorder | Drag a clip to a new place (or use Move earlier / later). The export plays the clips in the new order. |
| M2.5 | Export details | Send the exported video to the PC: Claude confirms H.264, SDR, 1080x1920, 30 fps. |
| M2.6 | Progress and cancel | The export shows progress; Cancel stops it and leaves you in Review with every clip intact. |
| M2.7 | Library | Close (X) on the camera opens the Library. The video is under Finished with its thumbnail, length, date and size; the draft tab is empty. Rename it, share it, save it to Photos, then delete it. |
| M2.8 | Resume a draft | Record a segment, open the Library, then reopen the draft from Drafts: the camera has that segment and you can keep recording. |
| M2.9 | Files app | Files > On My iPhone > Grand Blade > projects shows the project folder with `export.mp4` in it. |
| M2.10 | Storage and cleanup | The Library shows free space and what Grand Blade uses. "Clean up raw clips" frees space and the finished video still plays. |
| M2.11 | Preview sound | Flip the side switch to silent (or turn on Silent Mode). Play the clips in Review: the picture moves and you hear sound from the speaker. Go back to the camera and record a clip: the mic meter moves and the clip has sound. |
| M2.12 | Leaving during export | Start exporting a long video and swipe home. Come back: the app says the export stopped, every clip is still in Review, and Export works again. |
| M2.13 | Watch before export (build 4) | In Review, tap the third clip: the preview jumps to it. Play: a white bar fills under the clip that is playing. After exporting, Play on the done screen plays the video in the app. |
