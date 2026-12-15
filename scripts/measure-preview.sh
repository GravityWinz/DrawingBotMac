#!/bin/bash
set -euo pipefail

if [[ $# != 2 || ! -f "$1" ]]; then
    echo "Usage: $0 /path/to/fixture.geometry.json /path/to/new-output-directory" >&2
    exit 2
fi

root=$(cd "$(dirname "$0")/.." && pwd -P)
fixture="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
mkdir "$2"
output=$(cd "$2" && pwd -P)
swiftc -swift-version 6 -O "$root/Sources/DrawingBotMac/PreviewFixture.swift" \
    "$root/Sources/DrawingBotMac/StrokePreview.swift" "$root/scripts/measure_preview.swift" \
    -o "$output/measure-preview"

caffeinate -d xcrun xctrace record --instrument 'Frame Lifetimes' --instrument 'Core Animation Server' \
    --instrument os_signpost --time-limit 140s \
    --output "$output/navigation.trace" --target-stdout "$output/footprint.log" \
    --env "DRAWINGBOT_TEMPORARY_60HZ=${DRAWINGBOT_TEMPORARY_60HZ:-0}" \
    --launch -- "$output/measure-preview" "$fixture"
if ! grep -q '^run5 footprint_bytes=' "$output/footprint.log"; then
    echo "The preview did not complete five measured runs. See $output/footprint.log." >&2
    exit 1
fi

for item in 'signposts os-signpost' 'swaps display-surface-swap' 'frames coreanimation-lifetime-interval'; do
    read -r name schema <<< "$item"
    xcrun xctrace export --input "$output/navigation.trace" \
        --xpath "/trace-toc/run/data/table[@schema='$schema']" --output "$output/$name.xml"
done
