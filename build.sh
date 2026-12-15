#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
./sparkle.sh "$work"
app=PomodoroBar.app
mkdir -p "$app/Contents/"{MacOS,Resources,Frameworks}
cp Info.plist "$app/Contents/"
cp PomodoroBar.icns "$app/Contents/Resources/"
cp "$work/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
xcrun swiftc -module-cache-path "${TMPDIR:-/tmp}/PomodoroModules" -parse-as-library \
  -target arm64-apple-macosx26.0 -O -F "$work" -framework Sparkle \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  PomodoroBar.swift -o "$app/Contents/MacOS/PomodoroBar"
rm -rf "$app/Contents/Frameworks/Sparkle.framework"
ditto "$work/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
