#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
build="$root/.build/preview-fixture-check"
mkdir -p "$build"
swiftc -swift-version 6 -O "$root/Sources/DrawingBotMac/PreviewFixture.swift" \
    "$root/Sources/DrawingBotMac/StrokePreview.swift" "$root/scripts/check_preview_fixture.swift" -o "$build/check-preview-fixture"
"$build/check-preview-fixture" "$@"
