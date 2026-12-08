#!/bin/bash
# MacBolt web installer: https://macbolt.dev/install.sh
# Downloads a tagged release of the source from GitHub, builds it on your Mac, installs it
# in Applications and pins it to the Dock. Read it before you run it; it is short.
#
#   curl -fsSL https://macbolt.dev/install.sh | bash
#   curl -fsSL https://macbolt.dev/install.sh | bash -s -- --no-dock
#
# Needs macOS 26 and the Xcode Command Line Tools. No administrator password.
# Everything is inside main, so a download cut short runs nothing.
set -euo pipefail

main() {
  local repo="https://github.com/klappe-pm/macbolt.git"
  local ref="${MACBOLT_REF:-v1.1.0}"

  if [ "$(uname -s)" != "Darwin" ]; then echo "MacBolt runs on macOS only." >&2; exit 1; fi
  if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
    echo "MacBolt is built on your Mac, which needs the Command Line Tools." >&2
    echo "Run: xcode-select --install   then run this installer again." >&2
    exit 1
  fi

  # Global, not local: the EXIT trap runs after main returns.
  work="$(mktemp -d -t macbolt-install)"
  trap 'rm -rf "$work"' EXIT
  echo "Downloading MacBolt ${ref}..."
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ref" "$repo" "$work/macbolt"
  echo "Building commit $(git -C "$work/macbolt" rev-parse --short HEAD)."
  "$work/macbolt/scripts/install.sh" "$@"
}

main "$@"
