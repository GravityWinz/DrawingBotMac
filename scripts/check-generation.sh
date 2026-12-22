#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
build=.build/generation-check
flags=()
if [[ $# -gt 0 ]]; then
    : "${DRAWINGBOT_ENGINE_ARCHIVE:?Run the bridge build and set DRAWINGBOT_ENGINE_ARCHIVE}"
    build="$build/linked"
    flags=(-D DRAWINGBOT_ENGINE -I Engine/Bridge/include "$DRAWINGBOT_ENGINE_ARCHIVE")
fi
mkdir -p "$build"
swiftc -swift-version 6 -O ${flags[@]+"${flags[@]}"} \
    Sources/DrawingBotMac/{DrawingSource,SketchLinesConfiguration,PreviewFixture,StrokePreview,Generation,NativeGeneration,ProjectDocument}.swift \
    scripts/check_generation.swift -o "$build/check-generation"
"$build/check-generation" "$@"
