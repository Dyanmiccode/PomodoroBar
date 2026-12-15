#!/bin/bash
# Fetch the framework and signing tools from the same pinned distribution.
set -euo pipefail
version=2.11.0
sha256=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
mkdir -p "$1"
cd "$1"
curl -fsSL --retry 3 --max-time 180 "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o Sparkle.tar.xz
echo "$sha256  Sparkle.tar.xz" | shasum -a 256 -c -
tar -xf Sparkle.tar.xz Sparkle.framework bin LICENSE
