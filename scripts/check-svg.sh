#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
export CARGO_TARGET_DIR="$root/.build/svg"
manifest=Engine/SVG/Cargo.toml
cargo fmt --manifest-path "$manifest" --check
cargo test --manifest-path "$manifest" --locked
cargo clippy --manifest-path "$manifest" --locked --all-targets -- -D warnings
cargo build --manifest-path "$manifest" --locked --release
swiftc -swift-version 6 -O -D DRAWINGBOT_SVG -I Engine/SVG/include \
    Sources/DrawingBotMac/{PreviewFixture,SVGExport}.swift scripts/check_svg.swift \
    "$CARGO_TARGET_DIR/release/libdrawingbot_svg.a" -o "$CARGO_TARGET_DIR/check-svg"
"$CARGO_TARGET_DIR/check-svg" "$@"
