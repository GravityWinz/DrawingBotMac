#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || (${2:-} != "" && ${2:-} != "--compare") ]]; then
    echo "Usage: $0 /path/to/source-image [--compare]" >&2
    exit 2
fi

root=$(cd "$(dirname "$0")/.." && pwd -P)
bridge="$root/Engine/Bridge"
if ! command -v cargo >/dev/null; then
    echo "Install a macOS Rust toolchain and put cargo on PATH." >&2
    exit 2
fi
stage=$("$root/scripts/stage-rust-bridge.sh")
adapter="$stage/adapter"
export DRAWINGBOT_ENGINE_PROVENANCE
DRAWINGBOT_ENGINE_PROVENANCE=$(cat "$stage/provenance.json")

export ENGINE_SEGMENT_SAFETY_BUDGET=500000
manifest="$adapter/Cargo.toml"
export CARGO_TARGET_DIR="$stage/target/c"
cargo fmt --manifest-path "$manifest" --check
cargo test --manifest-path "$manifest" --locked --lib
cargo clippy --manifest-path "$manifest" --locked --lib -- -D warnings
cargo build --manifest-path "$manifest" --locked --release --lib

c_library="$CARGO_TARGET_DIR/release/libdrawingbot_native_bridge.a"
swiftc -swift-version 6 -O -I "$bridge/include" \
    "$bridge/Probe/Probe.swift" "$bridge/Probe/CAdapter.swift" "$c_library" -o "$stage/c-probe"
"$stage/c-probe" "$1" > "$stage/c-result.txt"
cat "$stage/c-result.txt"

if [[ ${2:-} == "--compare" ]]; then
    export CARGO_TARGET_DIR="$stage/target/uniffi"
    cargo build --manifest-path "$manifest" --locked --release --features uniffi-probe
    uni_library="$CARGO_TARGET_DIR/release/libdrawingbot_native_bridge.a"
    generated="$stage/generated"
    mkdir -p "$generated"
    (cd "$adapter" && "$CARGO_TARGET_DIR/release/bridge-bindgen" "$uni_library" "$generated" \
        --swift-sources --headers --modulemap --modulemap-filename module.modulemap \
        --module-name drawingbot_native_bridgeFFI)
    swiftc -swift-version 6 -O -I "$generated" \
        "$bridge/Probe/Probe.swift" "$bridge/Probe/UniFFIAdapter.swift" \
        "$generated/"*.swift "$uni_library" -o "$stage/uniffi-probe"
    "$stage/uniffi-probe" "$1" > "$stage/uniffi-result.txt"
    diff -u "$stage/c-result.txt" "$stage/uniffi-result.txt"
    wc -c "$c_library" "$uni_library" "$stage/c-probe" "$stage/uniffi-probe"
fi
