#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"

for script in scripts/*.sh; do
    bash -n "$script"
done
swift build
scripts/check-source-input.sh
scripts/check-preview-fixture.sh
scripts/check-generation.sh

if [[ $# -gt 0 ]]; then
    scripts/check-rust-bridge.sh "$@"
fi
