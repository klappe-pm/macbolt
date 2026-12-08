#!/bin/bash
# Removes MacBolt: the app, its Dock tile, its preferences and permissions.
#
#   ./scripts/uninstall.sh                 asks before deleting your commands and settings
#   ./scripts/uninstall.sh --all           also deletes ~/Library/Application Support/MacBolt without asking
#   ./scripts/uninstall.sh --keep-settings keeps ~/Library/Application Support/MacBolt
#
# Only things that carry MacBolt's bundle identifier are removed.
set -euo pipefail

ids=("dev.macbolt.MacBolt" "com.local.bolt")
config="$HOME/Library/Application Support/MacBolt"
mode="ask"
for arg in "$@"; do
  case "$arg" in
    --all) mode="all" ;;
    --keep-settings) mode="keep" ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

is_bolt() {
  local id
  id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true)"
  for known in "${ids[@]}"; do [ "$id" = "$known" ] && return 0; done
  return 1
}

# Quit it, asking by bundle identifier so no other app is touched.
if [ -z "${BOLT_SKIP_QUIT:-}" ]; then
  for id in "${ids[@]}"; do osascript -e "tell application id \"$id\" to quit" >/dev/null 2>&1 || true; done
fi

# The app.
for dir in ${BOLT_APPS_DIRS:-/Applications "$HOME/Applications"}; do
  for name in MacBolt.app Bolt.app; do
    app="$dir/$name"
    if [ -d "$app" ]; then
      if is_bolt "$app"; then rm -rf "$app" && echo "Removed $app"; else echo "Left $app alone: it is not MacBolt."; fi
    fi
  done
done

# Its Dock tile, matched by bundle identifier; every other tile is untouched.
if [ -z "${BOLT_SKIP_DOCK:-}" ]; then
  plist="$(mktemp -t bolt-dock).plist"
  if defaults export com.apple.dock "$plist" 2>/dev/null; then
    count="$(/usr/libexec/PlistBuddy -c 'Print :persistent-apps' "$plist" 2>/dev/null | grep -c '^    Dict {' || true)"
    changed=0
    for ((i = count - 1; i >= 0; i--)); do
      id="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:bundle-identifier" "$plist" 2>/dev/null || true)"
      url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$plist" 2>/dev/null || true)"
      for known in "${ids[@]}"; do
        # A tile the installer just added may not carry an identifier yet; match its exact path.
        if [ "$id" = "$known" ] || { [ -z "$id" ] && { [ "$url" = "file:///Applications/MacBolt.app/" ] || [ "$url" = "file://${HOME// /%20}/Applications/MacBolt.app/" ]; }; }; then
          /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$plist" && changed=1
          break
        fi
      done
    done
    if [ "$changed" = 1 ]; then
      defaults import com.apple.dock "$plist"
      killall Dock 2>/dev/null || true
      echo "Removed MacBolt from the Dock."
    fi
  fi
  rm -f "$plist"
fi

# Preferences and the permissions macOS granted it.
for id in "${ids[@]}"; do
  [ -z "${BOLT_SKIP_DEFAULTS:-}" ] && { defaults delete "$id" >/dev/null 2>&1 || true; }
  if [ -z "${BOLT_SKIP_TCC:-}" ]; then
    tccutil reset Accessibility "$id" >/dev/null 2>&1 || true
    tccutil reset AppleEvents "$id" >/dev/null 2>&1 || true
  fi
done
rm -rf "${config:?}/run" "${config:?}/wallpapers"

# Your commands and settings.
if [ -d "$config" ]; then
  remove=0
  case "$mode" in
    all) remove=1 ;;
    keep) remove=0 ;;
    ask)
      if [ -t 0 ]; then
        read -r -p "Also delete your commands, settings and workspaces in $config? [y/N] " answer
        [[ "$answer" =~ ^[Yy] ]] && remove=1
      fi ;;
  esac
  if [ "$remove" = 1 ]; then rm -rf "$config" && echo "Deleted $config"; else echo "Kept $config"; fi
fi
echo "MacBolt is uninstalled."
