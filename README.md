# LookAlive

A macOS **menu-bar app** that uses the built-in camera to notice when you're **at
your desk but looking away from the screen**, and nudges you after a configurable
time (default 10s). Head-pose only — no eye-gaze tracking. **100% on-device; no
network; no frame is ever recorded, saved, or uploaded.**

![LookAlive menu-bar popover — live preview with a face box and head-direction line, focus stats, and controls](docs/screenshot.png)

## What it does

Every ~¼ second it grabs one camera frame, runs Apple's Vision framework to find
your face and head pose, and classifies you as one of:

- **Away** — no face in frame
- **Looking** — face + head facing the screen
- **Not looking** — face + head turned away (off to the side / down)

When you stay *Not looking* continuously past the threshold, it fires an alert: a
notification **plus an alarm sound that repeats every few seconds until you look
back** (sound and interval are configurable). Looking back resets the timer
immediately.

The menu-bar popover shows a **live camera preview** with a face box and a
head-direction line, color-coded by state (green = looking, orange = looking away,
gray = away), alongside today's focus stats.

## Requirements

- macOS 13 or later (built and tested on macOS 26, Apple Silicon).
- Swift toolchain — **Command Line Tools are enough; full Xcode is not required.**
  Check with `swift --version`; if missing, run `xcode-select --install`.

## Build & run

```sh
Scripts/build_app.sh
```

This runs `swift build`, assembles a signed `LookAlive.app`, and prints run
instructions. Then:

```sh
open LookAlive.app          # first launch asks for camera permission
```

On first launch macOS asks to allow camera access — click **Allow**. The app has
no Dock icon or window; look for the eye icon in the **menu bar**. Click it for the
status, live readout, settings, and today's stats.

**Recommended:** install at a fixed path so the camera grant persists across
rebuilds (an ad-hoc signature changes each build):

```sh
mkdir -p ~/Applications && cp -R LookAlive.app ~/Applications/ && open ~/Applications/LookAlive.app
```

### Menu-bar icon states

| Icon | Meaning |
|------|---------|
| `eye` | looking at screen |
| `eye.slash` | looking away (timer running) |
| `figure.walk` | away from desk |
| `pause.circle` | monitoring paused |
| `exclamationmark.triangle` | camera access denied / unavailable |

## Calibrating head-pose thresholds

Vision reports **yaw** (turn left/right) and **pitch** (tilt up/down) in degrees.
You're counted as "looking" when both are within their thresholds of center:

```
|yaw  - yawOffset|   ≤ yawThreshold      (default ±20°)
|pitch - pitchOffset| ≤ pitchThreshold   (default ±10°)
```

Absolute values are used, so it doesn't matter that the camera mirrors the image.

- **Calibrate center:** because a laptop webcam sits below eye level, looking at
  the screen often reads as a constant downward pitch. Sit normally, look at the
  screen, and click **Calibrate center** — the current pose becomes the zero point.
- **Sensitivity sliders:** lower yaw/pitch = stricter (small turns count as "not
  looking"); higher = more lenient.
- **Steadiness (frames):** how many consecutive not-looking frames are required
  before the timer starts (default 10 ≈ 2.5s at ~4 fps). Higher = fewer false
  triggers from brief glances.

To watch the raw numbers while you tune, run the console mode:

```sh
LookAlive.app/Contents/MacOS/LookAlive --console
```

It prints `state / raw / face / yaw / pitch / notLooking` per frame. Run it from
Terminal and grant **Terminal** camera access when prompted. Turn your head and
note the yaw/pitch at the point you consider yourself "not looking"; set the
thresholds just inside those angles.

## Settings & stats

Click the menu-bar icon:

- **Live camera preview** with a face box + head-direction line (color-coded by state)
- Alert-after seconds, yaw/pitch sensitivity, steadiness frames
- **Alert sound:** pick a synthesized alarm (Alarm, Siren, Two-Tone, Chime, Pulse) or
  a macOS system sound, with a ▶ preview button; toggle sound on/off
- **Repeat until you look back**, every *N* seconds (configurable; default 5s)
- Calibrate center
- Pause / Resume (Pause stops the camera — the green camera light turns off)
- Launch at login (best-effort for a locally-signed app; see below)
- **Today:** focused vs not-looking time, alert count, focus %

## Privacy

- No networking code and **zero third-party dependencies** — only Apple frameworks.
- Frames are analyzed in memory and immediately discarded; nothing is written to
  disk. Stored data is timestamps/durations only (no images).
- macOS shows the orange camera indicator whenever the camera is on; the menu-bar
  icon reflects when it's watching; **Pause** turns the camera off entirely.

## Testing / verifying

`swift test` / XCTest aren't available with Command Line Tools, so the logic tests
run as a built-in mode that exits non-zero on failure:

```sh
swift run LookAlive --self-test
# or, on the built bundle:
LookAlive.app/Contents/MacOS/LookAlive --self-test
```

It checks the classifier, smoothing, timer, settings persistence, and stats, and
runs a blank-frame Vision pass.

## Troubleshooting

- **No camera prompt / access denied:** System Settings › Privacy & Security ›
  Camera → enable LookAlive (or Terminal for `--console`). After a rebuild:
  `tccutil reset Camera com.vishwam.LookAlive`.
- **"Camera unavailable":** no camera device could be started (e.g. none connected,
  or another app has it exclusively). Connect a camera and click **Retry** in the popover.
- **No notifications:** System Settings › Notifications › LookAlive → Allow. If run
  as a bare binary (not the `.app`), it falls back to a system beep.
- **Launch-at-login won't stick:** ad-hoc-signed apps often need manual approval —
  toggle it, then approve LookAlive in System Settings › General › Login Items.
- **`swift build` can't find the SDK:** run `xcode-select --install`.

## Project layout

```
Package.swift                 SPM manifest (macOS 13+, two targets)
Info.plist                    bundle id, LSUIElement, NSCameraUsageDescription, icon, version
AppIcon.icns                  app icon (regenerate with Scripts/make_icon.sh)
Scripts/build_app.sh          build + assemble + sign the .app
Scripts/make_icon.sh          regenerate AppIcon.icns from the in-app renderer
Scripts/package_dist.sh       build a shareable dist/LookAlive.zip (app + installer)
install-unsigned.command      double-click installer bundled into the shared zip
INSTALL.txt                   recipient-facing install instructions
Sources/LookAliveCore/        pure, testable logic (no camera/UI/network)
Sources/LookAlive/            camera, Vision, engine, notifications, SwiftUI UI
RELEASE.md                    packaging status + steps to distribute to others
```

## Distributing to other people

**Share a prebuilt copy (Apple Silicon):** `Scripts/package_dist.sh` builds
`dist/LookAlive.zip` (app + double-click installer + `INSTALL.txt`). The recipient
unzips and double-clicks `install-unsigned.command` — right-click → Open the first
time if macOS warns — and it installs to `~/Applications` and launches. It's
ad-hoc signed and arm64-only.

**Zero-friction, any Mac, or the App Store:** needs a universal build, Developer ID
signing, and notarization — all require full Xcode + an Apple Developer account.
See **RELEASE.md**.

## License

Licensed under the [Apache License 2.0](LICENSE) — © 2026 Vishwam Chepuri.
