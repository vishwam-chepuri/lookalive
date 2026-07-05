#!/usr/bin/env bash
#
# Generate AppIcon.icns from the in-app icon renderer (dev-only --gen-iconset).
# Run this whenever the icon design changes; commit the resulting AppIcon.icns.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

ICONSET="/tmp/LookAlive.iconset"
rm -rf "$ICONSET"
swift run LookAlive --gen-iconset "$ICONSET"
iconutil -c icns "$ICONSET" -o "$PROJECT_DIR/AppIcon.icns"
echo "wrote $PROJECT_DIR/AppIcon.icns"
