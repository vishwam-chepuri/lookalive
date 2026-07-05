# Releasing LookAlive

## What's already done (works with Command Line Tools only)

- **App icon** — `AppIcon.icns` (regenerate with `Scripts/make_icon.sh`), referenced by `Info.plist` (`CFBundleIconFile`).
- **Build + bundle + ad-hoc sign** — `Scripts/build_app.sh` produces a signed `LookAlive.app`.
- **Dev tools stripped from release** — `--render-ui`, `--gen-sounds`, `--gen-iconset`, and the render-mock are behind `#if DEBUG`, so `swift build -c release` (what `build_app.sh` uses) excludes them. `--self-test` and `--console` remain.
- **Version** — `1.0.0` (`CFBundleShortVersionString`).
- **Zero dependencies, zero network** — Apple frameworks only.

## Install for personal use (now)

```sh
Scripts/build_app.sh
mkdir -p ~/Applications && rm -rf ~/Applications/LookAlive.app \
  && cp -R LookAlive.app ~/Applications/ && open ~/Applications/LookAlive.app
```

A fixed install path keeps the camera permission from re-prompting on every rebuild.
If it ever does, reset it: `tccutil reset Camera com.vishwam.LookAlive`.

## Share with other Apple-Silicon users (no Apple account needed)

Produces a zip with the app + a double-click installer that clears quarantine,
re-signs locally, installs to `~/Applications`, and launches it:

```sh
Scripts/package_dist.sh    # -> dist/LookAlive.zip
```

Send `dist/LookAlive.zip`. The recipient unzips and double-clicks
`install-unsigned.command` (right-click → Open the first time if macOS warns).
Caveats: **Apple Silicon only** (arm64), macOS 13+, and there's still a one-time
security prompt because it isn't notarized. For a zero-friction, any-Mac experience,
do the notarized path below.

## Remaining steps to distribute to OTHER people (zero-friction, any Mac)

These require **full Xcode** and a **paid Apple Developer account** — they cannot be
done with Command Line Tools alone.

### 1. Universal binary (arm64 + Intel)
The current binary is arm64-only. A universal build needs Xcode's build backend:
```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
swift build -c release --arch arm64 --arch x86_64
```
Then point `build_app.sh`'s `BIN_PATH` at `$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/LookAlive`.

### 2. Developer ID signing (so Gatekeeper trusts it)
Ad-hoc signing (`codesign -s -`) only works on this machine. For distribution:
```sh
codesign --force --deep --options runtime --timestamp \
  --sign "Developer ID Application: Your Name (TEAMID)" LookAlive.app
```
Hardened runtime (`--options runtime`) is required for notarization.

### 3. Notarize + staple
```sh
ditto -c -k --keepParent LookAlive.app LookAlive.zip
xcrun notarytool submit LookAlive.zip \
  --apple-id you@example.com --team-id TEAMID --password <app-specific-password> --wait
xcrun stapler staple LookAlive.app
```

### 4. Package for delivery
Ship a signed/notarized `.dmg` or `.zip`. `SMAppService` launch-at-login becomes
reliable once the app is Developer-ID signed and installed at a stable path.

## Optional polish
- Localize user-facing strings (currently English only).
- Accessibility audit of the popover controls.
- A short screen-recording / GIF for the README.
