# DrawingBotMac

Experimental native macOS drawing studio. This is a separate project from
[DrawingBotV4](../DrawingBotV4), which remains the behavioral reference and initial
Rust engine source. Creating this project does not retire V4 or accept the entire
native redesign.

## Current state

The macOS app can open a source image, configure Sketch Lines, and inspect stored
fixture geometry with pan, zoom, and a source overlay. With the sibling engine
available, the app generates Sketch Lines in the background, displays a provisional
preview, and supports cancellation and explicit drawing acceptance. Accepted
drawings can be exported to physically sized SVG, saved to local projects
and reopened without a generator.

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

In the **Source Image** tab, choose **Open Image** and select a single-frame JPEG
or PNG. The importer accepts up to 64 MiB, 32 million pixels, and 8,192 pixels
per side. It displays an upright thumbnail and retains the original encoded bytes
with their SHA-256 and EXIF orientation. A canceled or failed import leaves the
previous source in place.

The inspector validates the versioned Sketch Lines settings, integer seed,
paper and uniform margins in millimetres, and the black pen width. It reports
the estimated working raster for fit-with-padding. The normal-quality profile
uses the pen width for raster density, plotting resolution 1, and a 3072 px
limit on the longest side. The upright image fits inside the margins with its
aspect ratio preserved. The transform maps image edges through that fitted
rectangle to millimetres measured from the top-left of the page.
The engine profile records an import DPI of 150. For engine input, upright
sources retain their encoded bytes. Other orientations use a full-resolution
upright PNG prepared from the original on demand. The completed engine result supplies the authoritative working raster.

Run `scripts/check.sh` for the public-source build and input checks. To
include reference photos in the input check, pass them to
`scripts/check-source-input.sh`.

## Generate a drawing

Install a macOS Rust toolchain with Cargo, rustfmt and Clippy and make the
authorized DrawingBotV4 checkout available. From the repository root, run

```sh
scripts/run-engine.sh
```

For a checkout at another path, set `DRAWINGBOT_V4_CHECKOUT` to its location.
Open a source image, configure Sketch Lines, then choose **Generate** in the
Drawing section. **Restart** replaces a running job after cooperative cleanup.
**Cancel** abandons it. Choose **Accept Drawing** after a completed candidate to
retain it for future export and saving. Subsequent failures or cancellation
preserve the accepted drawing. Switch between the source and drawing using the
preview selector. Generation runs with a snapshot of the submitted settings.

The engine build copies the local reference crate into the ignored build directory
and adds cancellation checkpoints. The source checkout stays intact. See the
[bridge audit](docs/RUST_BRIDGE_AUDIT.md) for build provenance and limitations.

## Export an accepted drawing

Choose **Accept Drawing** after generation, then **Export Accepted SVG** in
the toolbar. The export uses the accepted snapshot even if another generation
is in progress or a completed candidate is visible. Choose a destination in
the native save dialog. The SVG has millimetre width and height, a matching
viewBox, and vector paths grouped by pen with the original segment coordinates
and direction. Discontinuous segments become separate subpaths. The file has a
transparent background, round stroke caps and joins, and no embedded source
image or viewport transforms. The current generator supplies one pen. The
portable writer also verifies multiple pen groups against the project fixture.

The export writes atomically after serialization. Canceling the dialog or a
write error leaves the accepted result available. The exporter enforces the
v1 geometry and identifier limits and a 256 MiB SVG ceiling. Export does not
perform path optimization. Run `scripts/check-svg.sh` with Cargo available
to check the standalone Rust writer and Swift-linked XML/geometry round trip.

## Save and reopen projects

Choose **Save Accepted Project** in the toolbar after accepting a drawing.
The app stores the original encoded source image, resolved input settings,
generator and optional preset versions, seed, physical page, ordered pens,
engine provenance, fitted raster placement and original directed segments in
a single version-1 JSON file. The file includes inline source bytes.

**Open Project** restores that snapshot directly, including drawings made
with unavailable methods. For supported Sketch Lines settings, the inspector
restores editable fields. Other historical settings remain visible. A new
run requires an explicit Generate action. To open and save projects with
the portable project and SVG cores with the Swift interface, use

```sh
scripts/run-project.sh
```

The reader validates the v1 envelope and fields in Rust before allocating
retained geometry and verifies source metadata against the decoded image.
Files exceeding 256 MiB or containing unsupported versions, missing
required data, corrupt geometry or mismatched source bytes are rejected.
Saving writes a private temporary sibling, flushes and closes it, then
atomically renames it over the destination. Failed saves clean the temporary
file where possible. An interrupted process may leave a hidden temporary
file; reopening always uses the selected project file. V1 is the only
supported version. Migration, variants and interrupted-generation recovery
belong to later work.

Run `scripts/check-project.sh` for Rust validation and Swift round-trip checks.
To check representative generated projects, provide the built native engine
archive through `DRAWINGBOT_ENGINE_ARCHIVE` and pass reference JPEG paths.

## Verify the native slice

The [technical evidence](docs/NATIVE_CAPABILITY_EVIDENCE.md) records the
release-app round trip, large-drawing measurements and benchmark outcomes.
Run `scripts/run-engine.sh --build -c release` to build the linked release
executable. With full Xcode selected for Instruments, use
`scripts/measure-capability.sh /path/to/source.jpg /path/to/new-output` for
generation, cancellation, SVG export and project reopening measurements.
The [navigation procedure](docs/NATIVE_BENCHMARKS.md#presented-frame-navigation-measurement)
captures presented frames on a visible 60 Hz display.

## Preview a drawing fixture

Generate a fixture directory using the
[native capability benchmark](docs/NATIVE_BENCHMARKS.md). In the **Drawing
Preview** tab, choose **Open Drawing** and select a `.geometry.json` file next to
its `measurements.json`. Drag to pan, pinch or use the toolbar to zoom, and choose
**Fit to Page** to reset the view. **Add Source Overlay** opens the corresponding
reference JPEG or PNG and **Show Source** toggles it under the strokes. Use the
source associated with that case in the benchmark output.

The fixture preview uses the current single-pen Sketch Lines cases. This is a
developer input format for the preview, with project opening tracked separately.

## Prototype plan and engine reference

See [the prototype plan](docs/PROTOTYPE_PLAN.md) and
[the recorded engine baseline](docs/engine-reference.json).

The SwiftUI shell builds independently. The engine-enabled app and development
bridge probes link the sibling Rust library through a relative Cargo path
dependency. They run locally without an API process.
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
