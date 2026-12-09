# Native capability benchmark

These are prototype targets for [issue #3](https://github.com/GravityWinz/DrawingBotMac/issues/3).
Use the original Parrot and Mountain JPEGs from the sibling DrawingBotV4 checkout.
Generate a small control and a large case for each image with Sketch Lines.
Keep the reference images and their generated geometry local pending a reuse
review. The reproducible fixture manifest records inputs and output fingerprints.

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
