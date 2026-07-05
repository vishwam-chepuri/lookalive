#!/usr/bin/env bash
#
# Build LookAlive and assemble a shareable zip containing the app, a
# double-click installer, and instructions — for handing to other people
# (Apple Silicon). This does NOT notarize; recipients use the installer to
# clear quarantine. For notarized distribution see RELEASE.md.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

echo "==> building app"
"$SCRIPT_DIR/build_app.sh" >/dev/null

DIST="$PROJECT_DIR/dist"
STAGE="$DIST/LookAlive"
rm -rf "$DIST"
mkdir -p "$STAGE"

cp -R "$PROJECT_DIR/LookAlive.app" "$STAGE/LookAlive.app"
cp "$PROJECT_DIR/install-unsigned.command" "$STAGE/install-unsigned.command"
cp "$PROJECT_DIR/INSTALL.txt" "$STAGE/INSTALL.txt"
chmod +x "$STAGE/install-unsigned.command"

echo "==> zipping (preserving permissions)"
( cd "$DIST" && ditto -c -k --sequesterRsrc --keepParent "LookAlive" "LookAlive.zip" )

echo ""
echo "Created: $DIST/LookAlive.zip"
echo "Contents: LookAlive.app + install-unsigned.command + INSTALL.txt"
echo "Share the zip. Recipient unzips, then double-clicks install-unsigned.command."
