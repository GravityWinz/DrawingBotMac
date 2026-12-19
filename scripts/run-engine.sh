#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
stage=$(scripts/stage-rust-bridge.sh)
export DRAWINGBOT_ENGINE_PROVENANCE
DRAWINGBOT_ENGINE_PROVENANCE=$(cat "$stage/provenance.json")
export CARGO_TARGET_DIR="$stage/target/c"
cargo build --manifest-path "$stage/adapter/Cargo.toml" --locked --release --lib

export DRAWINGBOT_ENGINE_ARCHIVE="$CARGO_TARGET_DIR/release/libdrawingbot_native_bridge.a"
if [[ ${1:-} == --build ]]; then
    shift
    exec swift build "$@"
fi
exec swift run DrawingBotMac "$@"
