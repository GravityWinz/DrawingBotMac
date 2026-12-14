# DrawingBotMac

Experimental native macOS drawing studio. This is a separate project from
[DrawingBotV4](../DrawingBotV4), which remains the behavioral reference and initial
Rust engine source. Creating this project does not retire V4 or accept the entire
native redesign.

## Current state

The macOS app can open an image and configure the first Sketch Lines generator.
The standalone Swift bridge probe exercises Rust generation. App generation,
cancellation, SVG export, and project saving are planned.

## Build and run

Requires macOS 14 or later and a Swift 6 compatible macOS toolchain. From this folder:

```sh
swift build
swift run DrawingBotMac
```

The Swift package is a developer launch path, not a signed distributable `.app`.
Signing, packaging, and distribution will be evaluated during native integration.
No Docker, database, or Python runtime is required for the shell.

## Open a source image

Choose **Open Image** and select a single-frame JPEG or PNG. The importer reads
up to 64 MiB and checks dimensions before decoding. It displays an upright
thumbnail and retains the original encoded bytes with their SHA-256 and EXIF
orientation. A canceled or failed import leaves the previous source in place.

The inspector validates the versioned Sketch Lines settings, integer seed,
paper and uniform margins in millimetres, and the black pen width. It reports
the estimated working raster for fit-with-padding. The normal-quality profile
uses the pen width for raster density, plotting resolution 1, and a 3072 px
limit on the longest side. The engine profile records an import DPI of 150. For engine input, upright
sources retain their encoded bytes. Other orientations use a full-resolution
upright PNG prepared from the original on demand. The engine result will supply
the authoritative raster once app generation is connected.

Run `scripts/check.sh` for the public-source build and input checks. To
include reference photos in the input check, pass them to
`scripts/check-source-input.sh`.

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
