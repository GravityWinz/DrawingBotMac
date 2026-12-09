# Swift/Rust bridge audit

[Issue #4](https://github.com/GravityWinz/DrawingBotMac/issues/4) compares a narrow
C interface and UniFFI using the same Sketch Lines call from Swift. This is
the source and dependency inventory. Binding selection and macOS Swift linkage
are pending the experiments.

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

## Comparison criteria

Build each prototype using a Cargo path dependency on the sibling engine.
Call the same method with the same source and compare grouped geometry and a
failed source-open request. Record the build steps, binding code, static library
size, Swift ownership of result storage, and whether bounded batch transfer is
practical. Distinguish what the Swift binding proves from the cooperative
cancellation support the engine still needs.
