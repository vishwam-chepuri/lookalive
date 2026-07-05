#!/bin/bash
#
# Double-click to install LookAlive (an ad-hoc-signed app). This removes the
# "downloaded app" quarantine, re-signs it locally, installs it to
# ~/Applications, and launches it. No admin password required.
#
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$DIR/LookAlive.app"

echo "──────────────────────────────"
echo "  Installing LookAlive"
echo "──────────────────────────────"

finish() {
  echo ""
  read -n 1 -s -r -p "Press any key to close this window."
  echo ""
  exit "${1:-0}"
}

# Apple Silicon only (the binary has no Intel slice).
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" != "1" ]; then
  echo "✗ LookAlive requires an Apple Silicon Mac (M1/M2/M3/M4)."
  echo "  It cannot run on Intel Macs."
  finish 1
fi

if [ ! -d "$APP" ]; then
  echo "✗ LookAlive.app was not found next to this installer."
  echo "  Keep 'install-unsigned.command' in the same folder as LookAlive.app,"
  echo "  then double-click it again."
  finish 1
fi

DEST="$HOME/Applications/LookAlive.app"
echo "• Installing to ~/Applications …"
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
if ! cp -R "$APP" "$DEST"; then
  echo "✗ Could not copy LookAlive to ~/Applications."
  finish 1
fi

echo "• Clearing download quarantine …"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null

echo "• Re-signing locally …"
codesign --force --deep --sign - "$DEST" >/dev/null 2>&1

echo "• Launching …"
open "$DEST"

echo ""
echo "✓ Installed to ~/Applications and launched."
echo "  • Look for the eye icon in the menu bar (top-right)."
echo "  • Click \"Allow\" when macOS asks for camera access."
echo "  • Quit anytime: eye icon → gear → Quit LookAlive."
finish 0
