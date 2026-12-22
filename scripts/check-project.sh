#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"
export CARGO_TARGET_DIR="$root/.build/project"
manifest=Engine/Project/Cargo.toml
cargo fmt --manifest-path "$manifest" --check
cargo test --manifest-path "$manifest" --locked
cargo clippy --manifest-path "$manifest" --locked --all-targets -- -D warnings
cargo build --manifest-path "$manifest" --locked --release
engineFlags=()
if [[ $# -gt 0 ]]; then
    : "${DRAWINGBOT_ENGINE_ARCHIVE:?Set the linked reference engine archive to test generated drawings}"
    engineFlags=(-D DRAWINGBOT_ENGINE -I Engine/Bridge/include "$DRAWINGBOT_ENGINE_ARCHIVE")
fi
CARGO_TARGET_DIR="$root/.build/svg" cargo build --manifest-path Engine/SVG/Cargo.toml --locked --release
swiftc -swift-version 6 -O -D DRAWINGBOT_SVG -I Engine/SVG/include "$root/.build/svg/release/libdrawingbot_svg.a" ${engineFlags[@]+"${engineFlags[@]}"} -D DRAWINGBOT_PROJECT -I Engine/Project/include \
    Sources/DrawingBotMac/{DrawingSource,SketchLinesConfiguration,PreviewFixture,StrokePreview,Generation,NativeGeneration,ProjectDocument,SVGExport}.swift \
    scripts/check_project.swift "$CARGO_TARGET_DIR/release/libdrawingbot_project.a" -o "$CARGO_TARGET_DIR/check-project"
"$CARGO_TARGET_DIR/check-project" "$@"
