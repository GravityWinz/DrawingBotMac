# Native prototype plan

## Accepted boundary

Develop the native experiment in DrawingBotMac, with its own Git history and
engineering instructions. Keep DrawingBotV4 available and unchanged. The full
native redesign remains provisional.

## First milestone: native capability

Use one existing Rust method. Establish the Swift/Rust build and launch path,
typed input/output, batched geometry, memory ownership, progress, and cancellation.
Then support opening an image, rendering real strokes, SVG export, and basic
save/reopen. Store source, settings, seed, generator/preset versions, dimensions,
pens, and accepted geometry. See the proposed [native v1 contract](NATIVE_CONTRACT_V1.md)
for the boundary and fixtures. The present shell implements none of these yet.

Measure representative drawing sizes: stroke/point counts, transfer bytes,
generation time, cancellation latency, memory, and pan/zoom responsiveness. Record
the toolchain, hardware, source image/settings, V4 commit, and working-tree state.
Use the predeclared thresholds and fixture procedure in
[the native capability benchmark](NATIVE_BENCHMARKS.md).
Verify save/reopen preserves the accepted geometry without regeneration.

Use SwiftUI for controls and keep the drawing surface replaceable. Evaluate UniFFI
or a narrow C interface experimentally; no binding technology is selected yet.
Before reuse, review the engine's dependencies, license, and library boundaries.
Do not copy the entire V4 application or create a shared-engine repository now.

## Artistic experiment

Compare V3 Classic Sketch, current Rust, Flow, and restrained contour/hatching on
matched inputs and physical constraints. Start with the frozen
[V3 and current Rust baseline](CLASSIC_SKETCH_BASELINE.md). Select results visually and physically
plot a small set.
Technical success does not establish artistic success.

## Subsequent gates

1. Combine one trusted style and one promising new method in a small creative UI.
2. Demonstrate preferred output with satisfying adjustment effort.
3. Add editable masks and directions, initially with non-overlapping regions and
   explicit generation/pen order. Define tonal budgets before overlapping methods.
4. Add full variants, document migrations, recovery, and distribution packaging.
5. Decide explicitly whether to replace V4 and revise its architecture guidance.

Defer direct plotter control, cloud features, model libraries, and GPU acceleration
until demonstrated need. No delivery dates or performance claims are established.
