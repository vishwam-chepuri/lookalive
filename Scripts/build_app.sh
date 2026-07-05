#!/usr/bin/env bash
#
# Build LookAlive with Swift Package Manager and assemble a signed .app bundle.
# Works with Command Line Tools only (no full Xcode required).
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

APP_NAME="LookAlive"
BUNDLE_ID="com.vishwam.LookAlive"
CONFIG="release"
APP_DIR="$PROJECT_DIR/$APP_NAME.app"
BIN_PATH="$PROJECT_DIR/.build/$CONFIG/$APP_NAME"

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "error: built binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> assembling $APP_NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp "$PROJECT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
if [[ -f "$PROJECT_DIR/AppIcon.icns" ]]; then
  cp "$PROJECT_DIR/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

echo "==> validating Info.plist"
plutil -lint "$APP_DIR/Contents/Info.plist"

echo "==> ad-hoc code signing"
codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_DIR"
codesign --verify --verbose "$APP_DIR"

cat <<EOF

Built: $APP_DIR

Run it (grants camera permission on first launch):
  open "$APP_DIR"

Recommended — install at a fixed path so the camera grant sticks across rebuilds:
  mkdir -p ~/Applications && rm -rf ~/Applications/$APP_NAME.app \\
    && cp -R "$APP_DIR" ~/Applications/ && open ~/Applications/$APP_NAME.app

Self-test (no camera needed):
  "$APP_DIR/Contents/MacOS/$APP_NAME" --self-test

Console calibration (prints live yaw/pitch to the terminal):
  "$APP_DIR/Contents/MacOS/$APP_NAME" --console
  (Run from Terminal; grant *Terminal* camera access when prompted. For normal
   use, launch via 'open' so the camera prompt is attributed to LookAlive.)

If the camera prompt misbehaves after a rebuild (ad-hoc signature changes):
  tccutil reset Camera $BUNDLE_ID
EOF
