#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$root"

for script in scripts/*.sh; do
    bash -n "$script"
done
swift build
scripts/check-source-input.sh

if [[ $# -gt 0 ]]; then
    scripts/check-rust-bridge.sh "$@"
fi
