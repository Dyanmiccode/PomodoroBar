#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=PomodoroBar.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp PomodoroBar.icns "$app/Contents/Resources/"
xcrun swiftc -module-cache-path "${TMPDIR:-/tmp}/PomodoroModules" -parse-as-library -target arm64-apple-macosx26.0 -O PomodoroBar.swift -o "$app/Contents/MacOS/PomodoroBar"
codesign --force --sign - "$app"
