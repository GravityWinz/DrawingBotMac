#!/bin/bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || (${2:-} != "" && ${2:-} != "--compare") ]]; then
    echo "Usage: $0 /path/to/source-image [--compare]" >&2
    exit 2
fi

root=$(cd "$(dirname "$0")/.." && pwd -P)
bridge="$root/Engine/Bridge"
reference_path=${DRAWINGBOT_V4_CHECKOUT:-"$root/../DrawingBotV4"}
if [[ ! -f "$reference_path/crates/drawing-engine/Cargo.toml" ]]; then
    echo "V4 engine crate missing. Set DRAWINGBOT_V4_CHECKOUT to the DrawingBotV4 checkout." >&2
    exit 2
fi
if ! command -v cargo >/dev/null; then
    echo "Install a macOS Rust toolchain and put cargo on PATH." >&2
    exit 2
fi
reference=$(cd "$reference_path" && pwd -P)
if [[ -z ${DRAWINGBOT_BRIDGE_BUILD_DIR:-} ]]; then
    mkdir -p "$root/.build"
fi
build_dir=${DRAWINGBOT_BRIDGE_BUILD_DIR:-"$root/.build/rust-bridge"}
if [[ -d "$build_dir" ]]; then
    stage=$(cd "$build_dir" && pwd -P)
else
    parent=$(cd "$(dirname "$build_dir")" && pwd -P)
    stage="$parent/$(basename "$build_dir")"
fi
case "$stage" in
    "$reference"|"$reference"/*)
        echo "Choose a bridge build directory outside the V4 checkout." >&2
        exit 2
        ;;
esac
mkdir -p "$stage"

reference_link="$stage/DrawingBotV4"
if [[ -L "$reference_link" ]]; then
    if [[ "$(readlink "$reference_link")" != "$reference" ]]; then
        echo "This build directory uses another V4 checkout. Set DRAWINGBOT_BRIDGE_BUILD_DIR to a new directory." >&2
        exit 2
    fi
else
    ln -s "$reference" "$reference_link"
fi

adapter="$stage/adapter"
mkdir -p "$adapter"
cp "$bridge/Cargo.toml" "$bridge/Cargo.lock" "$adapter/"
if [[ ! -L "$adapter/src" ]]; then
    ln -s "$bridge/src" "$adapter/src"
fi
if [[ "$(readlink "$adapter/src")" != "$bridge/src" ]]; then
    echo "This build directory uses another adapter. Set DRAWINGBOT_BRIDGE_BUILD_DIR to a new directory." >&2
    exit 2
fi

# Capture provenance without upgrading dependencies or modifying V4.
git -C "$reference" rev-parse HEAD > "$stage/reference-commit.txt"
git -C "$reference" status --porcelain=v1 > "$stage/reference-status.txt"
(cd "$reference" && shasum -a 256 crates/drawing-engine/{Cargo.toml,Cargo.lock,src/lib.rs,src/main.rs}) \
    > "$stage/reference-sha256.txt"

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
