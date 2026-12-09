# Development workflow

This carries forward the development practices from DrawingBotV4's AGENTS.md
(Branch and commit workflow, Testing guidance, Documentation guidance, and Shared
knowledge vault) and README.md (Development workflow). Runtime verification is
adapted to the native project. AGENTS.md is the agent-facing entry point.

## Branch model

`main` is the sole long-lived integration branch. Develop changes on short-lived
feature branches created from current `main`, then merge accepted PRs back into
`main`. Do not use a separate `develop` branch or treat `master` as an alternative
integration target. Keep `main` buildable; do not do development directly on it.
Use `codex/issue-<number>-<short-slug>` for issue work and `codex/<short-slug>`
for scoped maintenance that does not need an issue.

## Normal issue-to-merge flow

1. Start from a GitHub issue whenever practical. Read its scope and acceptance
   target before implementation; clarify contradictions before dependent work.
2. Preserve existing local changes. Fetch and update local `main` from
   `origin/main` when available; do not reset or discard unrelated work.
3. Create `codex/issue-<number>-<short-slug>` from current main before editing.
   Reuse a branch already assigned to that issue. If stale, sync with main
   before continuing, preserving its work.
4. Move the issue from Todo to In Progress using existing repository/project
   conventions. Add a concise comment identifying the branch and intended slice.
5. Implement small, reviewable increments and commit working checkpoints. Post
   meaningful milestone comments: important decisions, artifact delivery, checks,
   PR creation, and merge. Routine command logs do not need issue comments.
6. Run checks appropriate to the change and record results and limitations.
7. Open a draft PR targeting `main` after checks pass. An earlier draft requires
   a user request. Prefer an issue reference in the title and `Closes #<number>`
   in the body when resolving it. Include what changed, why, verification, and
   material risks. Use one issue per PR unless combining work is explicitly approved.
8. Move the issue to In Review while awaiting acceptance. A draft PR can be reviewed;
   mark ready when appropriate without treating readiness as merge authorization.
9. Merge only after explicit user acceptance or instruction; prefer squash merge.
   Then mark the issue Done, verify closure, and record merge/completion progress.

Do not do feature work directly on main, bundle unrelated changes, create
multiple branches for the same issue, or defer branch creation until after edits.
Repo-maintenance work may be issue-free when appropriate; document that scope.

## Agent verification loop

Follow the agent execution checklist in AGENTS.md. A task is ready for review
when its final diff satisfies the acceptance criteria and relevant verification
has evidence. Use separate worktrees for concurrent tasks/chats; do not share a
mutable checkout between active tasks or require parallel agents for routine work.

Establish one documented check entry point and macOS PR CI early, then require
applicable checks before merging. Align local and CI commands and add checks as
Swift/Rust integration and persistence arrive. Until those tools and repository
rules are implemented, state the gap explicitly and report available local checks;
do not claim a check command, required status, or CI run exists without evidence.
Documentation-only changes need link, consistency, and whitespace checks rather
than an application rebuild. Runtime changes need the corresponding behavioral
checks from the verification table below.

Review the final diff against scope, architecture, and acceptance criteria, fix
findings, and rerun affected checks. Review automation or a fresh agent pass can
supplement this work; user acceptance still gates merging. Keep issue comments
and PR descriptions focused on useful milestones, outcomes, evidence, and risks.

## Local-only bootstrap

The repository now has an `origin` remote with default branch `main`; use the
normal PR flow above. The following fallback applies only when working without
a remote. Missing infrastructure must not lead to invented issue/PR references:

- Read the user's request and record scope and acceptance in a small work note
  under docs/work/. Use Todo, In Progress, and In Review there as applicable.
- Branch from local `main` as `codex/<short-slug>`; reuse matching branches.
- Make meaningful commits, verify, and report the branch/commit for local review.
- Leave work In Review until explicitly accepted. Squash merge only after acceptance,
  then mark the local work Done. Do not claim GitHub review or issue closure.
- Create/connect a remote only when directed. Once available, create the real issue,
  link the local work note, and continue through the normal PR process. Existing
  bootstrap branches can be reused rather than duplicated solely for naming.

The initial prototype setup and this workflow transfer are local bootstrap work.
No remote, GitHub issue, or PR is implied by this documentation.

## Native verification and acceptance

Use host macOS for SwiftUI/AppKit and Swift/Rust integration. Container-first
verification remains applicable to changes made in V4's containerized services;
it is not the native application's default runtime.

| Change | Relevant verification |
| --- | --- |
| Swift application | `swift build`; focused `swift test` when test targets exist; launch/UI checks for affected behavior |
| Rust crate | Cargo formatting, focused unit/integration tests, and lint checks for the touched crate once present |
| Swift/Rust boundary | Build/link/launch, errors, geometry ownership, progress, cancellation, and representative transfer sizes |
| Project format | Versioned schemas, reviewed migrations, save/reopen round trips, atomic saves, recovery where affected |
| Generator/export behavior | Fixed inputs/settings/seeds, engine unit tests, golden geometry/export comparisons, pen/physical-unit checks |
| Interactive drawing | Representative large geometry, pan/zoom, memory, cancellation latency, and measured hardware/toolchain context |
| Documentation | Link, consistency, and whitespace checks; no application rebuild required for prose-only edits |

Do not claim unavailable test targets or future crate checks have passed. Add
meaningful tests as behavior arrives; avoid tests that merely mirror implementation.
Keep artistic approval separate from engineering checks: matched visual comparisons
and selected physical plots establish preferred output. Metrics help diagnose.

A document-format change needs a version/migration plan and upgrade tests;
Alembic/PostgreSQL rules are specific to V4 and do not govern local project files.
Do not silently regenerate accepted geometry when reopening a project.

## Contracts, documentation, and knowledge

Preserve behavior rather than implementation. Define explicit, versioned project
and engine schemas first, and prefer metadata-driven PFM settings. Keep heavy
plotting/geometry computation in Rust and UI work responsive through background
execution and cancellation. Deliver thin end-to-end slices.

Update the root README for changes to setup or architecture. Document toolchain
requirements, build/run/check commands, configuration, source ownership across
Swift and Rust, persistence compatibility, and engine provenance. Keep implementation
instructions here rather than duplicating them in the vault.

Consult m-mind's AGENTS.md, index, relevant maintained pages, and cited evidence.
Record significant decisions with context, alternatives, decision, rationale,
consequences, status, and supporting evidence. Distinguish proposed from accepted,
link related pages, update the index, append the log, preserve superseded decisions,
and never change immutable sources during normal maintenance.

## Command authorization

Routine non-destructive `gh` issue, label, repository, and PR management is
approved by default, as in V4. This includes inspecting/creating issues and labels,
opening/viewing PRs, and routine repository inspection. Explicit acceptance is
still required before merging. Remote publication and destructive operations
require their own authorization; routine command approval does not provide it.
