#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
unset DRAWINGBOT_ENGINE_ARCHIVE
CARGO_TARGET_DIR="$root/.build/project" cargo build --manifest-path Engine/Project/Cargo.toml --locked --release
export DRAWINGBOT_PROJECT_ARCHIVE="$root/.build/project/release/libdrawingbot_project.a"
CARGO_TARGET_DIR="$root/.build/svg" cargo build --manifest-path Engine/SVG/Cargo.toml --locked --release
export DRAWINGBOT_SVG_ARCHIVE="$root/.build/svg/release/libdrawingbot_svg.a"
if [[ ${1:-} == --build ]]; then
    shift
    exec swift build "$@"
fi
exec swift run DrawingBotMac "$@"
