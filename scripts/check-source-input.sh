#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
build="$root/.build/source-input-check"
mkdir -p "$build"
swiftc -swift-version 6 -O "$root/Sources/DrawingBotMac/DrawingSource.swift" \
    "$root/Sources/DrawingBotMac/SketchLinesConfiguration.swift" \
    "$root/scripts/check_source_input.swift" -o "$build/check-source-input"
"$build/check-source-input" "$@"
