#!/bin/bash
# Sign the already-published archive locally, then commit appcast.xml.
set -euo pipefail
cd "$(dirname "$0")"
key="${POMODORO_SIGNING_KEY:-../.PomodoroBar-signing/ed25519}"
test -r "$key" || { echo "Set POMODORO_SIGNING_KEY to the private Sparkle key file." >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
build=$(plutil -extract CFBundleVersion raw Info.plist)
bundle=$(plutil -extract CFBundleIdentifier raw Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Info.plist)
archive="PomodoroBar-v$version-macOS-arm64.zip"
base="https://github.com/Dyanmiccode/PomodoroBar/releases/download/v$version"
./sparkle.sh "$work"
curl -fsSL --retry 3 "$base/$archive" -o "$work/$archive"
curl -fsSL --retry 3 "$base/SHA256SUMS.txt" -o "$work/SHA256SUMS.txt"
(cd "$work" && shasum -a 256 "$archive" | cmp - SHA256SUMS.txt)
ditto -x -k "$work/$archive" "$work/check"
app="$work/check/PomodoroBar.app"
cmp Info.plist "$app/Contents/Info.plist"
codesign --verify --deep --strict "$app"
cmp "$work/Sparkle.framework/Versions/B/Sparkle" "$app/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"
sign="$work/bin/sign_update"
signature=$("$sign" --ed-key-file "$key" -p "$work/$archive")
length=$(stat -f %z "$work/$archive")
# Verify the signature against the public key shipped in the app, independently of the signer.
cat > "$work/verify.swift" <<'SWIFT'
import CryptoKit
import Foundation
let args = CommandLine.arguments
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: args[1])!)
let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]))
guard key.isValidSignature(Data(base64Encoded: args[2])!, for: archive) else {
    fatalError("Signing key does not match the app's public key")
}
SWIFT
xcrun swift -module-cache-path "${TMPDIR:-/tmp}/PomodoroModules" "$work/verify.swift" \
    "$(plutil -extract SUPublicEDKey raw Info.plist)" "$signature" "$work/$archive"
cat > "$work/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>PomodoroBar</title>
    <sparkle:bundleIdentifier>$bundle</sparkle:bundleIdentifier>
    <item>
      <title>PomodoroBar $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <link>https://github.com/Dyanmiccode/PomodoroBar/releases/tag/v$version</link>
      <enclosure url="$base/$archive" length="$length" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
"$sign" --ed-key-file "$key" "$work/appcast.xml"
"$sign" --verify --ed-key-file "$key" "$work/appcast.xml"
mv "$work/appcast.xml" appcast.xml
