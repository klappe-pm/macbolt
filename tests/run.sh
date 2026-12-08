#!/bin/bash
# Runs every test. Nothing here touches your Dock, Applications folder, preferences,
# permissions or running apps: install and uninstall run against a temporary folder with
# every system step switched off.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d -t bolt-tests)"
trap 'rm -rf "$work"' EXIT

echo "== Unit tests"
swiftc -O Sources/Core.swift Sources/Discovery.swift tests/main.swift -o "$work/core-tests"
"$work/core-tests"

echo "== Bundled files"
plutil -lint Resources/Info.plist >/dev/null
/usr/bin/python3 - <<'PY'
import json, sys
nodes = json.load(open("Resources/commands.json"))
def walk(items):
    for n in items:
        assert "title" in n, n
        if "children" in n: walk(n["children"])
        elif n["title"] != "-": assert isinstance(n.get("command"), str) and n["command"], n
walk(nodes)
print("commands.json ok")
PY

echo "== Shell scripts"
cmp -s scripts/uninstall.sh site/uninstall.sh || { echo "FAIL site/uninstall.sh differs from scripts/uninstall.sh"; exit 1; }
# macOS's bash 3.2 reads bytes after $name as part of the name when the locale is not
# UTF-8, as under curl | bash, so the scripts stay plain ASCII.
if LC_ALL=C grep -nE $'[\x80-\xff]' scripts/*.sh site/*.sh tests/run.sh build.sh; then echo "FAIL non-ASCII text in a shell script"; exit 1; fi
if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/*.sh site/*.sh tests/run.sh build.sh && echo "shellcheck ok"; else echo "shellcheck not installed, skipped"; fi

echo "== App build"
./scripts/build.sh >/dev/null
codesign --verify build/MacBolt.app
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' build/MacBolt.app/Contents/Info.plist)" = "dev.macbolt.MacBolt"
test -x build/MacBolt.app/Contents/Resources/uninstall.sh
echo "bundle ok"

echo "== Install and uninstall into a temporary folder"
BOLT_INSTALL_DIR="$work/Applications" BOLT_SKIP_DOCK=1 BOLT_SKIP_OPEN=1 ./scripts/install.sh >/dev/null
test -d "$work/Applications/MacBolt.app"
mkdir -p "$work/Other/MacBolt.app/Contents"
cat > "$work/Other/MacBolt.app/Contents/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.someone.else</string></dict></plist>
PL
if BOLT_INSTALL_DIR="$work/Other" BOLT_SKIP_DOCK=1 BOLT_SKIP_OPEN=1 ./scripts/install.sh >/dev/null 2>&1; then
  echo "FAIL install replaced an app that is not MacBolt"; exit 1
fi
HOME="$work/home" BOLT_APPS_DIRS="$work/Applications $work/Other" BOLT_SKIP_DOCK=1 BOLT_SKIP_TCC=1 BOLT_SKIP_DEFAULTS=1 BOLT_SKIP_QUIT=1 ./scripts/uninstall.sh --keep-settings >/dev/null
test ! -e "$work/Applications/MacBolt.app"
test -d "$work/Other/MacBolt.app"
echo "install ok"

echo "== No personal paths or secrets in tracked files"
# Generic patterns here; add your own names, one regular expression per line, to the
# untracked file .private-patterns to check for them too.
patterns='/Users/[a-z][a-z0-9_-]*/|/home/[a-z][a-z0-9_-]*/|ghp_[A-Za-z0-9]{20}|github_pat_[A-Za-z0-9_]{20}|sk-[A-Za-z0-9]{20}|xox[bpa]-[A-Za-z0-9-]{10}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY'
if [ -f .private-patterns ]; then patterns="$patterns|$(grep -v '^#' .private-patterns | grep -v '^$' | paste -sd '|' -)"; fi
if git ls-files -z --cached --others --exclude-standard | grep -zv '^tests/run.sh$' | xargs -0 grep -nIE "$patterns" -- 2>/dev/null | grep -vE '/(Users|home)/(you|x|me|name)/' | grep .; then
  echo "FAIL personal or secret text found above"; exit 1
fi
echo "clean"
echo "All tests passed."
