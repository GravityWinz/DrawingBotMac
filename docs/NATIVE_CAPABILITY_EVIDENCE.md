# First native capability slice — technical evidence

Issue [#10](https://github.com/GravityWinz/DrawingBotMac/issues/10) evaluates the
[predeclared benchmark targets](NATIVE_BENCHMARKS.md). The two local reference
JPEGs use the same large Sketch Lines profile as the earlier measurements.
Artistic acceptance requires the separate user review and physical-plot gate.

## Host and reproducibility

The recorded run used Apple M5 Pro (Mac17,8), 48 GiB RAM, macOS 26.6.2 (25G83),
Swift 6.4.4, Rust 1.100.1 and Instruments 27.3 (27C47). The release replay
links the actual Swift job controller, Rust C bridge, display stroke layer,
SVG writer and project validator. It executes one warm-up and five measured
complete submissions per image in separate processes. Each complete run
accepts, exports, saves, reopens and exports the reopened geometry.

Both images used a 594 × 420 mm sheet, 10 mm margins, one #111111 pen at
0.20 mm, 240,000 segment limit, 5–120 px line lengths, seed 0, parity raster
and normal quality at plotting resolution 1. The working raster was
2970 × 2100 px. The source hashes match the
[reference fixture manifest](fixtures/native-reference-measurements.json).
The sibling V4 base was `4d04aab9dcdbdb14f10d220d49ca2fee092cf735` with
the recorded dirty working tree. The native engine build inputs fingerprint
was `55f5d8f536c92e062f44c64fb9b80be7409addc8ed5a40d57d09d6d1927d082c`.
The staging tool adds cancellation checkpoints to a build-local copy.

From the repository root, set `DRAWINGBOT_V4_CHECKOUT` if needed and run

```sh
scripts/measure-capability.sh ../DrawingBotV4/TestImages/Mountain.jpg /path/to/new-mountain-output
scripts/measure-capability.sh ../DrawingBotV4/TestImages/Parrot.jpg /path/to/new-parrot-output
```

The script leaves the local trace, raw measurements, source/engine
fingerprints, saved project and SVGs in the output directory. The scratch
release replay is signed with a debugger entitlement for VM Tracker.
Instruments records signpost intervals, while the replay samples task physical
footprint every 5 ms. The first unsigned Mountain trace failed VM Tracker
attachment but recorded complete signposts and replay measurements. The signed
repeat completed successfully and is the Mountain result reported below.

## Generation, export and reopening

Times are milliseconds. Generation starts at controller submission and ends
when the complete validated candidate is available. The engine interval
covers the C open call including source decode, preparation, computation and
result assembly. Export time includes the vector write and endpoint hash.
Project time includes atomic save and full reopen through the project reader.
The complete-run interval includes the reopened export.

| Fixture | Run | Engine | Generation | Export + hash | Save + reopen |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mountain | 1 | 5332.0 | 6711.5 | 111.4 | 1651.0 |
| Mountain | 2 | 5516.9 | 6739.1 | 103.2 | 1746.7 |
| Mountain | 3 | 5272.0 | 6637.3 | 109.4 | 1637.4 |
| Mountain | 4 | 5335.0 | 6559.7 | 106.5 | 1754.2 |
| Mountain | 5 | 5198.2 | 6542.5 | 104.9 | 1635.3 |
| Parrot | 1 | 5437.9 | 6759.0 | 107.3 | 1639.4 |
| Parrot | 2 | 5634.5 | 6828.0 | 108.2 | 1735.2 |
| Parrot | 3 | 5338.7 | 6672.8 | 106.8 | 1626.2 |
| Parrot | 4 | 5554.6 | 6735.8 | 106.4 | 1721.3 |
| Parrot | 5 | 5510.4 | 6695.9 | 104.9 | 1635.2 |

| Fixture | Strokes | Segments | Endpoint records | Packed endpoint bytes | C segment bytes | SVG bytes | Project bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Mountain | 2,133 | 240,000 | 480,000 | 7,680,000 | 9,600,000 | 9,549,853 | 18,683,757 |
| Parrot | 2,141 | 240,000 | 480,000 | 7,680,000 | 9,600,000 | 9,597,598 | 19,154,179 |

The 59 nonempty pulls use 40-byte records including indices. UTF-8 path and
group identifiers add 55,458 and 55,666 bytes respectively. On the measured
arm64 ABI, two 16-byte borrowed range descriptors per stroke, the 40-byte
plot metadata and 60 8-byte count slots bring the geometry payload to
9,724,234 bytes (Mountain) and 9,724,698 bytes (Parrot). This counts written
and borrowed payload bytes and excludes call/register overhead.

All six runs including warm-up matched the earlier endpoint/order hashes.
Every saved/reopened file retained the source bytes, run UUID and the SVG
bytes exactly. The separate XML comparison checks physical width/height,
units, pen layers and all directed endpoints.

| Fixture | Endpoint/order SHA-256 |
| --- | --- |
| Mountain | `0769984e9bdd21e78e0c12fd04818a030bf9f3787e0f4ab2e63f3514d0865622` |
| Parrot | `82efdec6d2d276bb417d433f4577e2834bd652ccc4d3959f73247d627cceffce` |

## Cancellation and memory

The replay invokes the actual main-actor cancel action when observing each
target phase. Preparation cancellation is requested 20 ms after submission.
For seed search, the measurement observer samples the raw Rust checkpoint
stage and requests cancellation through the same controller. Parrot's seed
search observations were collected in a separate signed replay from its saved
accepted project. Twenty required observations plus five preview-preparation
observations were successful per image. The p95 is nearest-rank over the
twenty required observations.

| Stage | Mountain (ms) | Parrot (ms) |
| --- | --- | --- |
| Preparation | 82.54, 73.35, 70.67, 71.24, 71.55 | 28.26, 17.19, 18.66, 19.03, 17.41 |
| Seed search | 1.67, 1.59, 2.07, 1.83, 1.15 | 1.51, 2.07, 2.09, 2.06, 2.09 |
| Generation | 1.95, 2.06, 1.12, 2.06, 1.21 | 3.30, 2.05, 2.05, 1.96, 1.72 |
| Result transfer | 45.08, 43.99, 46.41, 45.06, 46.05 | 42.13, 39.20, 41.73, 41.07, 41.90 |
| Preview preparation (additional) | 45.48, 45.99, 42.95, 45.31, 42.97 | 37.90, 38.02, 40.56, 39.21, 39.85 |

| Target | Mountain | Parrot | Outcome |
| --- | ---: | ---: | --- |
| Cancel p95 ≤ 250 ms | 73.35 ms | 41.90 ms | Pass |
| Cancel max ≤ 500 ms | 82.54 ms | 42.13 ms | Pass |
| Sampled peak above idle ≤ 768 MiB | 367.9 MiB | 439.7 MiB | Pass |
| Retained growth ≤ 64 MiB | −105.1 MiB | +51.8 MiB | Pass |

| Fixture | Warm idle | Peak complete runs | Accepted baseline | Peak cancel cycles | Retained after 20 cycles |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mountain | 2.5 MiB | 370.4 MiB | 344.9 MiB | 402.1 MiB | 239.8 MiB |
| Parrot | 2.4 MiB | 442.1 MiB | 391.3 MiB | 449.5 MiB | 443.1 MiB |

The sample peak includes export and save/reopen as well as generation and
stroke-layer construction. It is a separate controller replay process with
the same production code, without the interactive window. The retained
baseline and final measurement follow two seconds of idle. The controller
retained the same accepted UUID through every cancel. The additional seed
search observations followed the retained-footprint sample. These are
sampled physical-footprint observations, and the Instruments traces and
raw logs remain local.
