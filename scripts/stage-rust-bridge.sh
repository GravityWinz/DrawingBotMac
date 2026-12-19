#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
reference_path=${DRAWINGBOT_V4_CHECKOUT:-"$root/../DrawingBotV4"}
if [[ ! -f "$reference_path/crates/drawing-engine/Cargo.toml" ]]; then
    echo "V4 engine crate missing. Set DRAWINGBOT_V4_CHECKOUT to the DrawingBotV4 checkout." >&2
    exit 2
fi
reference=$(cd "$reference_path" && pwd -P)
build_dir=${DRAWINGBOT_BRIDGE_BUILD_DIR:-"$root/.build/native-engine"}
if [[ -z ${DRAWINGBOT_BRIDGE_BUILD_DIR:-} ]]; then
    mkdir -p "$root/.build"
fi
stage="$(cd "$(dirname "$build_dir")" && pwd -P)/$(basename "$build_dir")"
case "$stage" in
    "$reference"|"$reference"/*)
        echo "Choose a bridge build directory outside the V4 checkout." >&2
        exit 2
        ;;
esac
if [[ -L "$stage" || -L "$stage/DrawingBotV4" || -L "$stage/DrawingBotV4/crates" ||
      -L "$stage/DrawingBotV4/crates/drawing-engine" || -L "$stage/DrawingBotV4/crates/drawing-engine/src" ||
      -L "$stage/adapter" ]]; then
    echo "Use a fresh native engine build directory without symlinks." >&2
    exit 2
fi

# Copy the crate outside the reference and retain the fingerprints of the original inputs.
crate="$stage/DrawingBotV4/crates/drawing-engine"
adapter="$stage/adapter"
mkdir -p "$crate" "$adapter"
mkdir -p "$crate/src"
# The current reference crate has two source files. Reject symlink destinations.
for file in "$crate/src/lib.rs" "$crate/src/main.rs" "$crate/Cargo.toml" "$crate/Cargo.lock"; do
    if [[ -L "$file" ]]; then
        echo "Use a fresh native engine build directory without symlinked files." >&2
        exit 2
    fi
done
cp "$reference/crates/drawing-engine/src/lib.rs" "$reference/crates/drawing-engine/src/main.rs" "$crate/src/"
cp "$reference/crates/drawing-engine/Cargo.toml" "$reference/crates/drawing-engine/Cargo.lock" "$crate/"
git -C "$reference" rev-parse HEAD > "$stage/reference-commit.txt"
git -C "$reference" status --porcelain=v1 > "$stage/reference-status.txt"
(cd "$reference" && shasum -a 256 crates/drawing-engine/{Cargo.toml,Cargo.lock,src/lib.rs,src/main.rs}) \
    > "$stage/reference-sha256.txt"
swift "$root/scripts/stage-engine.swift" "$crate/src/lib.rs"
reference_commit=$(cat "$stage/reference-commit.txt")
dirty=false
if [[ -s "$stage/reference-status.txt" ]]; then dirty=true; fi
inputs_hash=$(
    {
        cat "$stage/reference-sha256.txt"
        shasum -a 256 "$root/scripts/stage-engine.swift" "$root/Engine/Bridge/src/"*.rs \
            "$root/Engine/Bridge/Cargo.toml" "$root/Engine/Bridge/Cargo.lock" | cut -d' ' -f1
    } | shasum -a 256 | cut -d' ' -f1
)
printf '{"referenceCommit":"%s","dirty":%s,"buildInputsSha256":"%s"}\n' \
    "$reference_commit" "$dirty" "$inputs_hash" > "$stage/provenance.json"

cp "$root/Engine/Bridge/Cargo.toml" "$root/Engine/Bridge/Cargo.lock" "$adapter/"
if [[ ! -e "$adapter/src" ]]; then
    ln -s "$root/Engine/Bridge/src" "$adapter/src"
fi
if [[ ! -L "$adapter/src" || "$(readlink "$adapter/src")" != "$root/Engine/Bridge/src" ]]; then
    echo "Use a fresh native engine build directory for this checkout." >&2
    exit 2
fi
printf '%s\n' "$stage"
