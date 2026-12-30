#!/bin/bash
set -euo pipefail
if [[ $# != 2 || ! -f "$1" ]]; then
    echo "Usage: $0 /path/to/source.jpg /path/to/new-output-directory" >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd -P)
source=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
mkdir "$2"
output=$(cd "$2" && pwd -P)
cd "$root"
# Each build uses the same staged reference and portable core archives as the app.
stage=$(scripts/stage-rust-bridge.sh)
export DRAWINGBOT_ENGINE_PROVENANCE
DRAWINGBOT_ENGINE_PROVENANCE=$(cat "$stage/provenance.json")
CARGO_TARGET_DIR="$stage/target/c" cargo build --manifest-path "$stage/adapter/Cargo.toml" --locked --release --lib
CARGO_TARGET_DIR="$root/.build/svg" cargo build --manifest-path Engine/SVG/Cargo.toml --locked --release
CARGO_TARGET_DIR="$root/.build/project" cargo build --manifest-path Engine/Project/Cargo.toml --locked --release
swiftc -swift-version 6 -O -D DRAWINGBOT_ENGINE -D DRAWINGBOT_SVG -D DRAWINGBOT_PROJECT \
    -I Engine/Bridge/include -I Engine/SVG/include -I Engine/Project/include \
    Sources/DrawingBotMac/{DrawingSource,SketchLinesConfiguration,PreviewFixture,StrokePreview,Generation,NativeGeneration,SVGExport,ProjectDocument}.swift \
    scripts/measure_capability.swift "$stage/target/c/release/libdrawingbot_native_bridge.a" \
    .build/svg/release/libdrawingbot_svg.a .build/project/release/libdrawingbot_project.a -o "$output/measure-capability"
# VM Tracker inspects the scratch process. Sign this benchmark executable
# with the debugger entitlement, scoped to this local artifact.
cat > "$output/trace-entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>
PLIST
codesign --force --sign - --entitlements "$output/trace-entitlements.plist" "$output/measure-capability"
{
    sw_vers
    sysctl -n hw.model hw.memsize machdep.cpu.brand_string
    swift --version
    cargo --version
    rustc --version
    xcrun xctrace version
    shasum -a 256 "$source"
    cat "$stage/provenance.json"
    cat "$stage/reference-status.txt"
} > "$output/environment.txt"
trace_status=0
caffeinate -d xcrun xctrace record --instrument os_signpost --instrument 'VM Tracker' \
    --time-limit 600s --output "$output/capability.trace" --target-stdout "$output/measurements.log" \
    --launch -- "$output/measure-capability" "$source" "$output" || trace_status=$?
printf '%s\n' "$trace_status" > "$output/trace-exit-status.txt"
grep -E '^(summary |incomplete cancellation coverage:)' "$output/measurements.log"
xcrun xctrace export --input "$output/capability.trace" \
    --xpath "/trace-toc/run/data/table[@schema='os-signpost']" --output "$output/signposts.xml"
swift scripts/summarize_capability.swift "$output/signposts.xml" | tee "$output/intervals.txt"
exit "$trace_status"
