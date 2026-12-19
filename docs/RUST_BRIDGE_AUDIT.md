# Swift/Rust bridge audit

[Issue #4](https://github.com/GravityWinz/DrawingBotMac/issues/4) compares a narrow
C interface and UniFFI using the same Sketch Lines call from Swift. Both passed
the local macOS linkage check. Use the narrow C interface for the first slice.

## Sibling reference

The [reference fixture run](fixtures/native-reference-measurements.json) used
DrawingBotV4 commit `4d04aab9dcdbdb14f10d220d49ca2fee092cf735` with a dirty working
tree. The only local change in `crates/drawing-engine/src` was the deletion of
one G-code test assertion. The manifest records SHA-256 fingerprints of the
build inputs. Preserve that checkout and use a fresh fingerprint for each
bridge comparison.

The public library call is `drawing_engine::plot(&PlotRequest)`. It dispatches
to Sketch Lines for PFM ID `sketch-lines`. The request contains a source filesystem
path and versioned JSON settings. The result has both a flat segment list and
grouped paths. Use the grouped paths as specified in the
[v1 contract](NATIVE_CONTRACT_V1.md). The call is synchronous, with no progress
or cancellation callback. Axum routes and the Tokio runtime are in the sibling
crate's binary entry point. The reference example already calls the Rust
library on macOS without starting that binary or an API server. Axum and Tokio
still participate in Cargo dependency resolution because the crate declares
them as unconditional dependencies.

## Declared licenses

The reference engine's Cargo manifest declares neither a license expression
nor a license file. The tracked license found in the reference repository is
inside the separate `DrawingBotV3/` directory. Before distributing V4 engine
code or binaries, establish the engine's licensing and review its provenance
and applicable notices. Establish permissions for any redistributed photo
assets independently. The local experiments reference the existing checkout.

Cargo metadata for the locked Apple Silicon reference dependency graph includes
69 packages, including the engine and test dependencies. These are crate
metadata declarations.

| Direct dependency | Locked version | Declared license | Reference role |
| --- | --- | --- | --- |
| axum | 0.7.9 | MIT | HTTP server binary |
| image | 0.24.9 | MIT OR Apache-2.0 | JPEG, PNG and WebP decoding and raster work |
| serde | 1.0.228 | MIT OR Apache-2.0 | Request and result types |
| serde_json | 1.0.149 | MIT OR Apache-2.0 | JSON settings |
| tokio | 1.50.0 | MIT | HTTP server binary |
| tower | 0.5.3 | MIT | Development dependency |

The rest of the resolved metadata includes MIT, Apache-2.0, Unlicense, 0BSD,
Zlib, BSD-3-Clause, BSL-1.0 and Unicode-3.0 in single or compound declarations.
This is a development inventory. For any distribution, identify the actual
linked packages, select permitted license alternatives and collect required
notices.

The inventory can be reproduced using the isolated build directory created by
`scripts/measure-reference.sh`.

```sh
cargo metadata --locked --format-version 1 \
  --filter-platform aarch64-apple-darwin \
  --manifest-path /path/to/reference-fixtures/build/Cargo.toml
```

## Reproduce the bridge comparison

Use macOS, Swift 6, and Rust with `cargo`, `rustfmt`, and `clippy` on PATH.
The probe uses the local Mountain JPEG because the large profile stresses
multi-batch transfer. From the project root, run the default C check or append
`--compare` to also build and run UniFFI 0.33.0.

```sh
scripts/check.sh ../DrawingBotV4/TestImages/Mountain.jpg
scripts/check.sh ../DrawingBotV4/TestImages/Mountain.jpg --compare
```

For an isolated native worktree or a reference checkout in another directory,
set `DRAWINGBOT_V4_CHECKOUT` to that checkout. The script stages a relative Cargo
path dependency under `.build/native-engine` and keeps build products and a
reference fingerprint there. To verify a clean build or switch references, set
`DRAWINGBOT_BRIDGE_BUILD_DIR` to a fresh path whose parent exists. The script reads the reference into a build-local copy. It exits with an actionable error for a missing
checkout or a build directory inside V4.

The C executable links the Rust static library using the checked-in header
and Clang module map. The comparison build uses UniFFI proc macros and generates
the Swift and C bindings from the static library before Swift compilation.
Generated bindings stay in the build directory. [UniFFI Swift generator guide](https://mozilla.github.io/uniffi-rs/next/swift/uniffi-bindgen-swift.html)

## Results and choice

On Apple M5 Pro, macOS 26.6.2, Swift 6.4 and Rust 1.100.1, both debug adapter
tests and release Swift probes passed. Each probe verified the missing-source
and invalid-line-limit errors and ran Sketch Lines twice. Both bindings
returned 2,133 grouped strokes and 240,000 segments in 59 data batches.
A SHA-256 over binary64 endpoints, stroke indices, and segment offsets matched
between bindings and against a separately serialized Rust fixture. The
comparison is an endpoint/order check, with no image or export equivalence
claim.

| Release artifact | C | UniFFI 0.33.0 |
| --- | ---: | ---: |
| Rust static archive | 23,566,824 bytes | 53,416,504 bytes |
| Linked Swift executable | 4,169,576 bytes | 4,401,344 bytes |

The narrow C bridge uses a Rust-owned handle and one reusable 4,096-record
buffer allocated by Swift. Rust writes directly into the buffer. One record
is 40 bytes, including two indices. The largest fill writes 163,840 bytes.
The Mountain run copied 9,600,000 bytes of records, plus call outputs. Swift
releases the handle at stream teardown, including when a read throws. Capacity
errors clear the reported count and leave the cursor in place. The focused
Rust tests exercise invalid open outputs, invalid capacity, group boundaries,
partial final batches and repeated end-of-stream calls.

UniFFI provides generated ownership and typed error lifting. Its tested
sequence API builds a Rust vector, serializes the batch, then lifts it into
a Swift array. The C option fits this geometry transfer and removes a binding
generation step from the normal path. Keep the optional UniFFI experiment for
reproduction. Reconsider if the bridge expands into many richer types.

The original probe fixes the paper, single pen and settings profile and
exercises the synchronous path-based call on developer fixtures.

## App generation and cancellation

Issue #7 adds an engine-enabled build through `scripts/run-engine.sh`. The
stage script copies the authorized local reference crate into
`.build/native-engine` and records original hashes, commit and dirty status.
A Swift staging utility inserts a checkpoint-aware Sketch Lines entry point
and preparation checkpoints into that build copy. It checks each source
anchor and fails when an anchor has changed. The original plot entry point
uses the same implementation with a no-op checkpoint. This permits testing
cooperative cancellation without changing the sibling checkout. The original
license/distribution question remains open, and copied sources and binaries
stay in the ignored build directory.

The C callback is synchronous and serial on the worker thread. A cancellation
request causes the next checkpoint to return a typed cancellation error.
Checkpoints bracket preparation operations and occur before each seed and
candidate search and before finalization. A single image decode, rescale,
candidate search, or result conversion may complete before the next checkpoint.
The current engine still retains a complete result before the pull stream.
The app displays progress while generating and a whole-stroke provisional
preview from the first 4,096-record batch during transfer. It validates counts,
IDs, coordinates and offsets before offering the full candidate.

Run the public lifecycle check with `scripts/check-generation.sh`. For a
linked check, first build the app with `scripts/run-engine.sh --build` and set
`DRAWINGBOT_ENGINE_ARCHIVE` to the archive in
`.build/native-engine/target/c/release/libdrawingbot_native_bridge.a`. Pass
both representative JPEGs to the check script. The job controller supplies one
coalesced update slot and one active worker per window. Only explicit acceptance
replaces an accepted drawing. Export and persistence remain follow-on issues.
