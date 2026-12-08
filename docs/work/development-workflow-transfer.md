# Development workflow transfer

Status: In Review
Branch: codex/development-workflow

## Scope and acceptance

Transfer V4's issue, branch, commit, progress, review, merge, verification,
documentation, and vault practices into DrawingBotMac. Adapt service-specific
checks to native macOS without changing the accepted project boundary.

## Progress and verification

Compared V4 AGENTS.md and README workflow against Mac guidance. Expanded Mac
AGENTS.md, added DEVELOPMENT_WORKFLOW.md, and linked it from README. Documented
issue states, branch reuse, PR targeting and closing references, draft policy,
explicit acceptance before squash merge, routine gh authorization, and a local-only
fallback while no remote exists. Transferred schema-first, metadata-driven,
behavior-preserving, thin-slice, and vault documentation expectations.

Reviewed source/target coverage, local Markdown links, and `git diff --check`.
Prose-only change; no application build or behavior tests required. No issue/PR
created because the project has no remote. Awaiting user review; not merged.

Follow-up: expanded AGENTS.md into an explicit m-mind checklist covering absolute
vault paths, primary/secondary folders, instruction loading, index-first lookup,
decision records, provenance, project tags, index/log updates, supersession, and
immutable sources. Verified the checklist against V4 and vault instructions.
