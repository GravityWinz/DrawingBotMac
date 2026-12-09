# DrawingBotMac

Experimental native macOS drawing studio. This is a separate project from
[DrawingBotV4](../DrawingBotV4), which remains the behavioral reference and initial
Rust engine source. Creating this project does not retire V4 or accept the entire
native redesign.

## Current state

The macOS app can open stored Sketch Lines fixture geometry and inspect it with
pan, zoom, and a source overlay. A development bridge probe calls Sketch Lines
from Swift. App generation and cancellation, SVG export, and project saving are
planned.

## Build and run

Requires macOS 14 or later and a Swift 6 compatible macOS toolchain. From this folder:

```sh
swift build
swift run DrawingBotMac
```

The Swift package is a developer launch path, not a signed distributable `.app`.
Signing, packaging, and distribution will be evaluated during native integration.
No Docker, database, or Python runtime is required for the shell.

## Preview a drawing fixture

Generate a fixture directory using the
[native capability benchmark](docs/NATIVE_BENCHMARKS.md). In the app, choose
**Open Drawing** and select a `.geometry.json` file next to its
`measurements.json`. Drag to pan, pinch or use the toolbar to zoom, and choose
**Fit to Page** to reset the view. **Add Source Overlay** opens the corresponding
reference JPEG or PNG and **Show Source** toggles it under the strokes. Use the
source associated with that case in the benchmark output.

The fixture preview uses the current single-pen Sketch Lines cases. This is a
developer input format for the preview, with project opening tracked separately.

## Prototype plan and engine reference

See [the prototype plan](docs/PROTOTYPE_PLAN.md) and
[the recorded engine baseline](docs/engine-reference.json).

The SwiftUI shell builds independently. The development bridge probe builds
the sibling Rust library through a relative Cargo path dependency, and links it
into a standalone Swift executable. It runs locally without an API process.
See [bridge build and comparison](docs/RUST_BRIDGE_AUDIT.md) for prerequisites,
checkout overrides, and limitations.

Refresh the reference record before any comparison (including working-tree hash):

```sh
python3 scripts/record_engine_reference.py
# Or point to a different checkout:
python3 scripts/record_engine_reference.py --checkout /path/to/DrawingBotV4
```

The recorder needs Python only as a development utility, not for running the app.
It records provenance and does not pin or modify the external checkout.

## Development workflow

Follow [AGENTS.md](AGENTS.md) and [the development workflow](docs/DEVELOPMENT_WORKFLOW.md):
issue-driven work, branches from current `main`, reusable `codex/issue-<number>-<slug>`
branches, meaningful commits, progress updates, native verification, and draft PRs
back to `main`. Prefer squash merge and require explicit acceptance before merging.
Until a remote exists, use the documented local work-note and branch process.

## Knowledge and decisions

- [Redesign proposal](../../m-mind/wiki/analyses/drawingbot-native-mac-redesign-proposal.md)
- [Accepted project separation](../../m-mind/wiki/analyses/drawingbot-v4-native-project-separation.md)

The shared knowledge vault is a secondary folder; this project is the primary
folder for native implementation. Keep setup documentation here and design
context in the vault.
