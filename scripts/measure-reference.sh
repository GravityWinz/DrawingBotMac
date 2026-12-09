#!/bin/bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: $0 /path/to/DrawingBotV4 /path/to/new-output-directory" >&2
    exit 2
fi
if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
    echo "Install a macOS Rust toolchain and put cargo and rustc on PATH." >&2
    exit 2
fi
script_dir=$(cd "$(dirname "$0")" && pwd)
reference=$(cd "$1" && pwd -P)
engine="$reference/crates/drawing-engine"
for required in "$engine/Cargo.toml" "$engine/Cargo.lock" "$engine/src/lib.rs"; do
    if [[ ! -f "$required" ]]; then
        echo "Missing reference file: $required" >&2
        exit 2
    fi
done

# Create a fresh output root. Never write build files into the reference checkout.
output_parent=$(cd "$(dirname "$2")" && pwd -P)
output="$output_parent/$(basename "$2")"
case "$output" in
    "$reference" | "$reference"/*)
        echo "Choose an output directory outside the V4 checkout." >&2
        exit 2
        ;;
esac
mkdir "$output"
mkdir -p "$output/build/examples"
cp "$engine/Cargo.toml" "$engine/Cargo.lock" "$output/build/"
ln -s "$engine/src" "$output/build/src"
cp "$script_dir/measure_reference.rs" "$output/build/examples/native_fixtures.rs"

(
    cd "$reference"
    git rev-parse HEAD > "$output/reference-commit.txt"
    git status --porcelain=v1 > "$output/reference-status.txt"
    git diff HEAD --binary -- crates/drawing-engine > "$output/reference-engine.patch"
    shasum -a 256 crates/drawing-engine/{Cargo.toml,Cargo.lock,src/lib.rs,src/main.rs} \
        TestImages/{Mountain,Parrot}.jpg > "$output/input-sha256.txt"
    sips -g pixelWidth -g pixelHeight -g orientation TestImages/{Mountain,Parrot}.jpg \
        > "$output/source-image-properties.txt"
)
{
    sw_vers
    sysctl -n hw.model machdep.cpu.brand_string hw.memsize
    rustc -Vv
    cargo -V
    swift --version
} > "$output/toolchain.txt" 2>&1

# Run with a fixed safety budget instead of the developer's environment value.
export ENGINE_SEGMENT_SAFETY_BUDGET=500000
export CARGO_TARGET_DIR="$output/target"
cargo run --manifest-path "$output/build/Cargo.toml" --release --locked \
    --example native_fixtures -- "$reference" "$output"
(
    cd "$output"
    shasum -a 256 ./*.geometry.json > geometry-sha256.txt
)
