#!/bin/bash
# Compiles MacBolt into build/MacBolt.app and signs it for this Mac. Changes nothing else.
# Needs macOS 26 and the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v swiftc >/dev/null 2>&1; then
  echo "MacBolt needs the Swift compiler. Install the Command Line Tools with: xcode-select --install" >&2
  exit 1
fi
major="$(sw_vers -productVersion | cut -d. -f1)"
if [ "$major" -lt 26 ]; then
  echo "MacBolt needs macOS 26 or later; this Mac runs $(sw_vers -productVersion)." >&2
  exit 1
fi

APP="build/MacBolt.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos26.0" Sources/*.swift -o "$APP/Contents/MacOS/MacBolt"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns Resources/commands.json "$APP/Contents/Resources/"
cp scripts/uninstall.sh "$APP/Contents/Resources/uninstall.sh"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built $APP"
