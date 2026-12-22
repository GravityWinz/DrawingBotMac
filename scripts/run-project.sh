#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
CARGO_TARGET_DIR="$root/.build/project" cargo build --manifest-path Engine/Project/Cargo.toml --locked --release
export DRAWINGBOT_PROJECT_ARCHIVE="$root/.build/project/release/libdrawingbot_project.a"
if [[ ${1:-} == --build ]]; then
    shift
    exec swift build "$@"
fi
exec swift run DrawingBotMac "$@"
