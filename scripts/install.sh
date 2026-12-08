#!/bin/bash
# Builds MacBolt, installs it in Applications, pins it to the Dock and opens it.
#
#   ./scripts/install.sh              install in /Applications (or ~/Applications if that is not writable)
#   ./scripts/install.sh --user       install in ~/Applications
#   ./scripts/install.sh --no-dock    do not pin it to the Dock
#   ./scripts/install.sh --no-open    do not open it afterwards
#
# No administrator password is needed.
set -euo pipefail
cd "$(dirname "$0")/.."

dest=""
dock=1
open_app=1
for arg in "$@"; do
  case "$arg" in
    --user) dest="$HOME/Applications" ;;
    --no-dock) dock=0 ;;
    --no-open) open_app=0 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done
dest="${BOLT_INSTALL_DIR:-$dest}"
if [ -z "$dest" ]; then
  if [ -w /Applications ]; then dest="/Applications"; else dest="$HOME/Applications"; fi
fi
mkdir -p "$dest"
target="$dest/MacBolt.app"

./scripts/build.sh

# Replace only a MacBolt this script installed, never another app that happens to share the name.
if [ -e "$target" ]; then
  existing="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist" 2>/dev/null || true)"
  case "$existing" in
    dev.macbolt.MacBolt|com.local.bolt) ;;
    *) echo "$target exists and is not MacBolt (bundle id: ${existing:-none}). Move it aside first." >&2; exit 1 ;;
  esac
  osascript -e 'tell application id "dev.macbolt.MacBolt" to quit' >/dev/null 2>&1 || true
  pkill -x MacBolt 2>/dev/null || true
  rm -rf "$target"
fi
cp -R build/MacBolt.app "$target"
echo "Installed $target"

if [ "$dock" = 1 ] && [ -z "${BOLT_SKIP_DOCK:-}" ]; then
  url="file://$(cd "$dest" && pwd)/MacBolt.app/"
  url="${url// /%20}"
  xml_url="${url//&/&amp;}"; xml_url="${xml_url//</&lt;}"; xml_url="${xml_url//>/&gt;}"
  dock_apps="$(defaults read com.apple.dock persistent-apps 2>/dev/null || true)"
  if grep -qF -e "dev.macbolt.MacBolt" -e "$url" <<<"$dock_apps"; then
    echo "MacBolt is already in your Dock."
  else
    defaults write com.apple.dock persistent-apps -array-add \
      "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$xml_url</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"
    killall Dock
    echo "Pinned MacBolt to your Dock."
  fi
fi

if [ "$open_app" = 1 ] && [ -z "${BOLT_SKIP_OPEN:-}" ]; then
  open "$target"
fi
echo "Done. Click the bolt in your Dock to open it; click again or press Esc to close."
