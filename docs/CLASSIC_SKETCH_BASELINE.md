# Classic Sketch comparison baseline

This baseline for [issue #23](https://github.com/GravityWinz/DrawingBotMac/issues/23)
preserves a fresh V3 Free and current Rust comparison on Parrot and Mountain.
The [fixture manifest](fixtures/classic-sketch-baseline.json) records source
and SVG fingerprints, build inputs, supported settings and output metrics.
Source photos, SVGs, review images, and the reference engine patch stay in the
local experiment archive.

## Matched setup

The legacy lane uses the vendored V3 Free 1.6.25 Sketch Lines implementation
with its **Single Pen Style V1** preset. Despite the preset name, the historical
comparison runs the stock Copic Neutral Gray drawing set with six 0.35 mm pens
and even-weighted distribution. Both runs use seed 0, original-sizing geometry,
no margins, and a one-pixel pen on the working raster. Pen layers paint from
N2 through N10 to 100 Black. The Rust comparison uses the same settings
from the sibling checkout's existing comparison harness. The original-sizing
page dimensions are wider than the A2 pages of the native technical benchmark.

The Rust lane calls the current engine directly and reuses V4's pen assignment
and SVG writer. It includes the local engine changes on top of the recorded V4
commit. This lane uses the multi-pen parity fixture. The macOS capability app
uses a single pen and the different fit-with-padding profile documented in
[the technical evidence](NATIVE_CAPABILITY_EVIDENCE.md).

The review uses resvg-js 2.6.2 to render both exported SVGs at source
resolution over white. It replaces the Rust preview's cream paper with white
in the render input only. The local archive contains both original SVGs.
V3 SVGs express the page in pixels. One V3 pixel corresponds to 0.35 mm in
the Rust page. Use that conversion before comparing physical V3 plots. The raw V3 SVGs retain their exporter metadata and units.

## Results

| Source | Matched paper (mm) | V3 paths / SVG line commands | Rust paths / SVG line commands | V3 / Rust mean luminance |
| --- | --- | --- | --- | --- |
| Parrot | 1025.85 × 683.9 | 3,828 / 171,257 | 3,809 / 169,796 | 217.82 / 214.44 |
| Mountain | 672 × 378 | 3,343 / 186,788 | 3,385 / 183,584 | 170.65 / 172.66 |

Both Rust exports were byte-identical on a second run. V3 exports matched
after normalizing the date line in the SVG comment. Both fixtures used the
expected page sizes and six pen layers in order. Both Rust runs finished
within the existing 500,000-segment safety budget and reported no warnings.

At thumbnail size, both Parrot drawings retain the eye, dark beak and bright
crown. The Rust background and the shadows around the face are slightly denser.
Both Mountain drawings retain the summit, plume, and foreground trees. Rust
renders the overall page slightly lighter. The linework differs between the
methods. These observations come from screen renders. The user still needs to
judge what to preserve in Classic Sketch and select drawings for physical plots.

## Reproduce the local comparison

The research uses a separate scratch directory and the authorized sibling
checkout. V3 is GPLv3 and is run externally from the reference source. These
research tools do not change the native app build or runtime.

Use the recorded commit, check the input hashes in the manifest, and choose a
new scratch directory. The V3 archive requires the two ignored
`JFXShape*ActionTarget.java` files from the same local checkout. Verify their
hashes against the manifest. Use an isolated JDK 19, Rust toolchain, and the
existing V4 Python dependencies. The commands below assume that `JAVA_HOME`
points at the isolated JDK and that `ref` and `baseline` are absolute paths.

```sh
set -eu
repo="$PWD"
mkdir -p "$baseline"/reference "$baseline"/v3 "$baseline"/rust
git -C "$ref" archive 4d04aab9dcdbdb14f10d220d49ca2fee092cf735 DrawingBotV3 \
  | tar -x -C "$baseline/reference"
shape_dir=DrawingBotV3/src/main/java/drawingbot/render/shapes/actions/target
mkdir -p "$baseline/reference/$shape_dir"
cp "$ref/$shape_dir/JFXShapeActionTarget.java" \
   "$ref/$shape_dir/JFXShapeListActionTarget.java" "$baseline/reference/$shape_dir/"
for fixture in Parrot Mountain; do
  (
    cd "$baseline/reference/DrawingBotV3"
    GRADLE_USER_HOME="$baseline/gradle" JAVA_TOOL_OPTIONS="-Duser.home=\"$baseline/java-home\"" \
      bash ./gradlew --no-daemon -PjavaFX_version=19.0.2.1 \
      "-Dcomparison.pfm=sketch-lines" "-Dcomparison.preset=Single Pen Style V1" \
      "-Dcomparison.image=$ref/TestImages/$fixture.jpg" \
      "-Dcomparison.outputDir=$baseline/v3" "-Dcomparison.slug=$fixture" \
      testAll --tests drawingbot.pfm.PFMComparisonExportTest
  )
done

cp "$ref/crates/drawing-engine/Cargo.toml" "$ref/crates/drawing-engine/Cargo.lock" "$baseline/rust/"
cp -R "$ref/crates/drawing-engine/src" "$baseline/rust/src"
mkdir -p "$baseline/rust/examples"
cp "$repo/scripts/research/classic_baseline.rs" "$baseline/rust/examples/"
cargo build --manifest-path "$baseline/rust/Cargo.toml" --locked --release --example classic_baseline

python3 -m venv "$baseline/venv"
"$baseline/venv/bin/python" -m pip install -r "$ref/apps/api-python/requirements.txt" pillow==13.0.0
npm install --prefix "$baseline/renderer" --ignore-scripts @resvg/resvg-js@2.6.2
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$ref/apps/api-python" ENGINE_SEGMENT_SAFETY_BUDGET=500000 \
  "$baseline/venv/bin/python" "$repo/scripts/research/export_classic_rust.py" \
  "$ref" "$baseline/v4" "$baseline/rust/target/release/examples/classic_baseline"
NODE_PATH="$baseline/renderer/node_modules" \
  "$baseline/venv/bin/python" "$repo/scripts/research/review_classic_baseline.py" "$baseline" "$ref"
```

Match the captured dirty engine source hash before comparing new outputs. If
the checkout has since changed, apply the archived engine patch in a separate
scratch checkout. The Python exporter loads V4's existing pure pen assignment
and SVG functions locally. The command starts no service or database.
