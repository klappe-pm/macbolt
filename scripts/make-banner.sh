#!/bin/bash
# Renders assets/github/banner.html into the README banner and the GitHub social preview.
# The README banner is drawn at twice its size so it stays sharp on Retina screens. Needs Firefox. Run from the repository: ./scripts/make-banner.sh
set -euo pipefail
cd "$(dirname "$0")/.."
firefox="${FIREFOX:-/Applications/Firefox.app/Contents/MacOS/firefox}"
profile="$(mktemp -d -t macbolt-banner)"
trap 'rm -rf "$profile"' EXIT
page="file://$PWD/assets/github/banner.html"
"$firefox" --headless -no-remote -profile "$profile" --window-size=3200,1120 --screenshot "$PWD/assets/github/banner.png" "$page#wide-2x" >/dev/null 2>&1
"$firefox" --headless -no-remote -profile "$profile" --window-size=1280,640 --screenshot "$PWD/assets/github/social-preview.png" "$page" >/dev/null 2>&1
echo "Wrote assets/github/banner.png and assets/github/social-preview.png"
