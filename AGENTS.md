# DrawingBotMac

## Purpose and boundaries

This is an experimental native macOS drawing studio, separate from DrawingBotV4.
Use SwiftUI for app structure and controls, AppKit when useful for the drawing
surface, and Rust for plotting and geometry hot paths. Store projects locally.
Do not introduce an API server, PostgreSQL, Docker runtime, Python installation
requirement, or AI model dependency without a demonstrated product need.
DrawingBotV4 remains a reference implementation; its web architecture instructions
do not govern this repository. Separation is accepted; replacing V4 is not.

## First vertical slice

Open an image, run one existing Rust method off the UI thread, preview actual
stroke geometry, cancel, export SVG, and save/reopen an accepted result. Test
representative large drawings early. Keep artistic acceptance separate from
technical readiness. See docs/PROTOTYPE_PLAN.md.

## Engineering defaults

- Keep generators independent and use explicit typed contracts with physical units,
  pen assignments, generator versions, seeds, and stroke provenance.
- Batch geometry across the Rust/Swift boundary; define ownership, errors,
  progress delivery, and cooperative cancellation before expanding integration.
- Use a replaceable drawing surface; avoid one SwiftUI view per stroke.
- Keep source images and guidance immutable/reversible. Save accepted geometry;
  reopening must not silently regenerate a drawing with a different engine.
- Use atomic document saves, explicit format versions, and focused round-trip tests.
- Begin regional styling with non-overlapping regions and explicit ordering.
- Measure before introducing GPU code. AI assistance remains optional.
- Verify Swift with `swift build` and Rust changes with Cargo on macOS. Run focused
  behavioral tests for integration and persistence as those features arrive.
- Document setup and usage here; no machine-specific source paths in application code.
- Review third-party licenses before copying or distributing source/assets.

## Source reference and Git workflow

Use a sibling DrawingBotV4 checkout for initial Rust reuse via a relative Cargo
path dependency when the bridge is introduced; allow a configurable checkout path
in tooling. Record its commit and working-tree state for comparisons. Never
silently alter the reference checkout or discard its local changes. Do not extract
a separate shared-engine repository until actual reuse warrants it.

This repository currently has no remote. Keep changes on `codex/` feature branches,
make meaningful commits, and run relevant checks. Once a remote exists, prefer
issue-driven work and draft PRs; merge only with explicit user acceptance.
Do not publish a remote repository without user direction.

## Shared knowledge vault

Use `/Users/mlutze/dev/m-mind` as the secondary knowledge folder. Read its
AGENTS.md explicitly before use. Search wiki/index.md and relevant maintained
pages and cited sources before significant design decisions. This prototype uses
project identifier `drawingbot-mac`; its migration context is `drawingbot-v4`.
Record significant accepted/proposed decisions distinctly, link related pages,
update the index, and append the activity log. Never modify immutable sources.
Keep implementation setup here and link it from the vault.
