# Native capability benchmark

These are prototype targets for [issue #3](https://github.com/GravityWinz/DrawingBotMac/issues/3).
Use the original Parrot and Mountain JPEGs from the sibling DrawingBotV4 checkout.
Generate a small control and a large case for each image with Sketch Lines.
Keep the reference images and their generated geometry local pending a reuse
review. The reproducible fixture manifest records inputs and output fingerprints.

The [full-slice evidence](NATIVE_CAPABILITY_EVIDENCE.md) records the issue #10
end-to-end repeat and its results against these thresholds.

## Acceptance thresholds

Apply these on the Apple Silicon reference Mac with a release build, a 1440 × 900
point window, and a 60 Hz display (select 60 Hz on a high-refresh panel). Load the
full drawing, fit the page, then perform the same navigation sequence on each
large fixture. A qualifying large fixture has at least 100,000 line segments.
A failure to reach that workload is a fixture gap and requires another input or
case before claiming that the canvas passed.

| Measurement | Target | Rationale |
| --- | --- | --- |
| Cancel request to terminal state and cleanup | At most 250 ms at p95 and 500 ms worst case across 20 attempts per large fixture | Keeps retrying settings responsive and exposes long uninterruptible work. |
| Peak process physical footprint during generation, preview, and export | At most 768 MiB above warmed idle per large fixture | Allows headroom for decode, engine allocations and the accepted snapshot without requiring a high-memory Mac. |
| Retained physical footprint after 20 run/cancel cycles with one accepted drawing | At most 64 MiB above the warmed accepted-drawing baseline | Flags growth from stale jobs, cached previews and unreleased buffers. |
| Inter-present intervals during sustained pan/zoom | At most 33.3 ms at p95, with no interval above 100 ms | Keeps navigation near 30 effective FPS or faster and catches visible stalls. |

Use one warm-up and five recorded full runs per fixture and mode. Count exact
segments, path IDs and emitted geometry points, counting two endpoint records per
segment for the v1 segment representation. Report the packed endpoint byte count
(32 bytes per segment) separately from actual transfer bytes, which include
headers and metadata and require the bridge. Record any differences in output
fingerprints between repetitions.

## Measurement procedure

1. Record macOS build, hardware model, chip and memory, Swift and Rust versions,
   reference commit and dirty state, fixture hashes, settings and build profile.
   Collect the native generation wall time from submission through receipt and
   validation of the complete result. Also record engine-only time for comparison.
   Exclude toolchain compilation, source selection and user interaction from
   generation timing.
2. Use signposted job lifecycle boundaries and Instruments' Points of Interest
   together with the memory instruments to sample physical footprint throughout
   the run. Capture warmed idle before opening a drawing. Capture a second
   warmed baseline with the large drawing accepted before repeated cancel cycles.
   Compare post-cycle footprint after terminal cleanup and two seconds of idle.
3. For each large case, make 20 cancel attempts. Target five in each of decode,
   seed search, segment generation and result transfer using stage signposts.
   Record the actual stages and count attempts where the job completed first
   separately. Report nearest-rank p95 and maximum successful cancel latency.
   Measure from the UI cancel event until the worker releases its job resources
   and the app observes terminal state. Continue until each stage has five
   measured cancellations, or record the missing stage and reason.
4. In each navigation run, pan across the drawing for five seconds at fit scale,
   zoom from fit to 4× over five seconds, pan for five seconds at 4×, and zoom back
   to fit over five seconds. Keep the page and input replay the same across
   runs. Measure frame intervals over the active gestures with Instruments,
   including dropped frames. Report per-run and worst-run p95/max intervals.
5. Export and reopen the accepted result. Record exported SVG byte size and
   geometry comparisons. Report results beside the targets and identify work
   that the current runtime cannot exercise.

These targets measure technical capability. Artistic review and physical plots
have their own acceptance gate.

## Reproduce the reference fixtures

Run on macOS with Git, Swift, and a Rust toolchain on PATH. Use the reference
inputs listed in the [fixture manifest](fixtures/native-reference-measurements.json)
to reproduce the baseline. Pass an output directory that does not yet exist.

```sh
scripts/measure-reference.sh /path/to/DrawingBotV4 /path/to/new-output-directory
```

The script builds a release Cargo example using the reference crate's manifest
and lockfile in the output directory. It calls `drawing_engine::plot` directly.
The reference checkout is read in place and the build cache is local to the
output directory. The app and its runtime dependencies are unaffected.

For each case, retain the first timed run's grouped V4 paths in
`<image>-<profile>.geometry.json`. Empty placeholder paths are omitted; path
order and coordinates are preserved. Each of the four subsequent timed runs
must produce byte-identical grouped geometry. These local files are input
for the preview issue. Apply the single black pen from the fixture settings
when reading the grouped geometry. The underlying V4 result's timing ends
when `plot` returns. It includes decode, raster preparation, generation and V4
result assembly. It excludes geometry serialization, fixture comparison,
Cargo build and app work.

The output directory includes source image metadata, source and engine
fingerprints, host/toolchain details, reference Git status, and the reference
engine diff. Keep the reference photos and generated geometry local. The
repository stores hashes, settings, and metrics. Reproductions on another
host should report new timings and investigate any hash difference before
substituting the geometry as a fixture.

## Baseline coverage

Both large cases reached 240,000 segments, or 480,000 endpoint records and
7,680,000 bytes of packed coordinates per result. The two controls reached
1,200 segments each. See the manifest for exact path counts, recorded timings,
dataset hashes and JSON sizes. Packed coordinate sizes are calculated from
measured segment counts. The JSON sizes are measured on disk. Neither is an
actual Swift/Rust transfer measurement.

The sibling checkout also tracks `TestImages/Moon.jpg`, used in its
`docs/SKETCH_LINES_PARITY_FIXTURES.md` for larger-paper behavior. It is available
for a later lunar case. A portrait and a dedicated fine-texture or
delicate-highlight source from the redesign proposal are still unselected.
No rights to redistribute these photographs were established here.

The reference measurements validate the size and repeatability of the fixture
workload. Full native cancellation, transfer, SVG and persistence checks are
pending their corresponding integration issues.

## Initial native preview evidence

[Issue #5](https://github.com/GravityWinz/DrawingBotMac/issues/5) uses a single
SwiftUI Canvas. The app loads and validates fixture paths off the main thread
and renders them in fixture order into a transparent, display-only stroke layer
with a 4096-pixel maximum side. It applies the measured pen width and color and
preserves path boundaries and the physical drawing model. Pan and zoom
transform the layer without re-stroking the paths. The optional source overlay
uses the effective V4 fit. Zoom beyond the cache resolution magnifies pixels.

Swift 6.4 debug and release builds passed on the Apple M5 Pro, macOS 26.6.2.
The running app opened and rendered Mountain and Parrot, each with 240,000
segments. A native interaction check verified Mountain zoom, drag, fit-to-page,
and alignment of the source overlay. The fixture reader checks also cover an
empty drawing, out-of-paper coordinates, and inconsistent or excessive counts.

A release Mountain preview smoke check recorded the process's physical footprint
with `vmmap -summary <pid>` before opening and after loading the drawing. The
process was at 24.5 MiB warmed idle and 253.4 MiB after loading, with a recorded
peak of 430.9 MiB, approximately 406.4 MiB above idle. This is one preview-only
observation with the default window size. The 768 MiB target covers the full
generation, preview, and export workload under the prescribed repetitions.

## Presented-frame navigation measurement

Use full Xcode for Instruments. The release harness opens a visible 1440 × 900
viewport on a 60 Hz display, loads one fixture, and applies the same pan and
zoom transforms as the app. The AppKit display link samples the 20-second
path at display refresh boundaries. It replays the sequence six times. The
first replay is a warm-up. The harness reports physical footprint and peak from
the kernel's task accounting. The source overlay is off for these runs.

```sh
scripts/measure-preview.sh /path/to/fixture-output/mountain-large.geometry.json /path/to/new-trace-output
swift scripts/summarize_preview.swift /path/to/new-trace-output
```

On a Mac with only a high-refresh built-in display, prepend
`DRAWINGBOT_TEMPORARY_60HZ=1` to the replay command. This selects a 60 Hz mode
at the current resolution for the lifetime of the replay app. Core Graphics
restores the previous mode when that process exits. The replay verifies its
window size and reported refresh rate before sampling.
The capture holds a temporary display-awake assertion. Keep the Mac unlocked.
For replacement runs after an interruption, set `DRAWINGBOT_PREVIEW_RUNS` to
the number of measured repeats to replace. Each capture includes one warm-up.

The summary isolates the app-targeted Core Animation frame lifetimes on the
active display and joins them to display swaps by swap ID. It excludes
system-only rows, checks the timestamps agree, and includes both ends of each
signposted interval in the gap calculation. The reported p95 uses nearest
rank. Captures and source geometry stay local. The benchmark measures
viewport-state replay. The native interaction checks exercise the actual
gestures and toolbar controls.

### Results on the reference Mac

The December 14 release replay ran on an Apple M5 Pro with macOS 26.6.2
(25G83), Swift 6.4.2, and Instruments 27.2 (27B52). Each fixture used a visible
1440 × 900 point window on the built-in Retina display at 60 Hz. After each
capture, the display returned to 120 Hz. The regenerated Mountain and Parrot
geometry hashes match the fixture manifest and the V4 reference commit remains
`4d04aab9dcdbdb14f10d220d49ca2fee092cf735`. The reference engine working-tree
fingerprint matches the manifest.

| Fixture | Strokes | Segments | Warm idle | Peak preview | Peak above idle |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mountain | 2,133 | 240,000 | 17.3 MiB | 484.1 MiB | 466.8 MiB |
| Parrot | 2,141 | 240,000 | 16.6 MiB | 437.7 MiB | 421.1 MiB |

Both preview-only footprints were within the 768 MiB headroom target.
Generation and export memory, plus repeated cancellation, are part of the
full-slice validation.

| Measured run | Mountain p95 / max (ms) | Parrot p95 / max (ms) |
| --- | ---: | ---: |
| 1 | 16.67 / 33.33 | 16.67 / 33.33 |
| 2 | 16.67 / 50.00 | 16.67 / 33.33 |
| 3 | 16.67 / 50.00 | 16.67 / 50.00 |
| 4 | 16.67 / 33.33 | 16.67 / 50.00 |
| 5 | 16.67 / 33.33 | 16.67 / 50.00 |

Both fixtures met the 33.3 ms p95 and 100 ms maximum presented-frame targets.

The first Mountain capture lost display presentation during runs 2 and 3.
The power log recorded the display turning off at 20:01:08 and back on at
20:01:21. Two replacement runs used the same window and profile, with a fresh
warm-up and the display-awake assertion. The footprint table uses the larger
of the two Mountain captures. Earlier external-display traces only exported
swaps labeled Built-In Display and were excluded from this comparison.

The preview uses a CPU-rendered stroke layer after the initial vector redraw
showed complex render-server work. Run-time navigation changes the layer
transform. The authoritative geometry stays at its original precision.

### Display-paced navigation repeat

Issue [#20](https://github.com/GravityWinz/DrawingBotMac/issues/20) uses the
AppKit display link to sample the same continuous gesture path once per
display refresh. The timer-driven replay used relative 16 ms waits, leaving
its update cadence dependent on scheduler timing. The frame calculation
still uses app frame lifetimes and presented display swaps. The drawing
surface, geometry and thresholds are the same as the full-slice baseline.

The December 30 comparison ran both drivers with one warm-up and one measured
Mountain repeat. The timer driver presented 1,200 frames and the display link
presented 1,199. Both measured 16.67 ms at p95 and 33.33 ms maximum. The
December 22 miss did not reproduce in the short timer-driven control, so its
cause remains undetermined. Display-driven updates make the benchmark cadence
explicit.

The release app's accepted Parrot drawing panned on drag. The same surface
in the fixture tab zoomed and restored the fitted page with the toolbar,
using the 240,000-segment fixture.

The full December 30 repeats used Apple M5 Pro, macOS 26.6.2 (25G83),
Swift 6.4.4 and Instruments 27.3 (27C47). The built-in Retina display ran at
60 Hz with the visible 1440 × 900 point viewport and source overlay off.
Each run replayed the 20-second gesture sequence over 240,000 segments.
Run 0 was the warm-up.

| Run | Mountain frames | Mountain p95 / max (ms) | Parrot frames | Parrot p95 / max (ms) |
| --- | ---: | ---: | ---: | ---: |
| 0 | 1201 | 16.67 / 16.67 | 1201 | 16.67 / 16.67 |
| 1 | 1199 | 16.67 / 33.33 | 1200 | 16.67 / 33.33 |
| 2 | 1193 | 16.67 / 33.33 | 1200 | 16.67 / 33.33 |
| 3 | 1192 | 16.67 / 50.00 | 1191 | 16.67 / 50.00 |
| 4 | 1201 | 16.67 / 16.67 | 1194 | 16.67 / 33.33 |
| 5 | 1195 | 16.67 / 33.33 | 1196 | 16.67 / 33.33 |

Both fixtures met the declared 33.3 ms p95 and 100 ms maximum on every
measured run. See [the full-slice evidence PR](https://github.com/GravityWinz/DrawingBotMac/pull/21)
for the earlier results. These timings describe controlled presentation
during replay. The native app checks cover the interactive controls separately.
