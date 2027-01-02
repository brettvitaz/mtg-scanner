# AGENTS.md

Project instructions for humans and coding agents working in this repo.

## Project overview

mtg-scanner is an iPhone-first Magic: The Gathering card scanning system. The SwiftUI iOS app captures, crops and recognizes cards on the phone. A separate FastAPI backend performs AI-powered recognition (OpenAI) with MTGJSON validation; the app no longer uses it to recognize cards.

## Repo layout

```
apps/ios/                    SwiftUI app with camera, card detection, cropping, upload
  MTGScanner/                Xcode app shell: entry point, Info.plist, assets, ML model
  MTGScannerKit/             Swift Package: all production source + tests (indexed by SourceKit-LSP)
  MTGScanner.xcworkspace     Workspace referencing both the app and the local package
services/api/                FastAPI backend: recognition, detection, validation, artifacts
packages/schemas/            Versioned JSON schemas and example payloads
docs/                        Plans, workflows, architecture decision records
prompts/                     AI extraction prompt templates
samples/                     Test images and ground-truth fixtures
evals/                       Evaluation harness and results
scripts/                     Bootstrap, run, and test helpers
```

## Principles

- Keep iteration local and explicit.
- Prefer small, reviewable changes — one feature or fix at a time.
- Keep prompts in `prompts/` and contracts in `packages/schemas/`.
- Avoid hiding behavior in generators or complex build tooling.
- Keep filenames and folders obvious for fast navigation.
- Prefer mocked or fixture-backed behavior until a real dependency is justified.

## Decisions

`docs/decisions/README.md` records what has been decided about the app, who decided it, and what is still open.
Read the topics you will touch before changing the app. When a decision is made or changes, update that page in the
same pull request. Never record a proposal as a decision.

## Supporting rules

`AGENTS.md` is the repository's only instruction-file convention. Nested files
under `apps/ios/`, `services/api/`, and `docs/work-efforts/` add guidance for their
subtrees. Read the relevant nested file when working in that subtree.

Shared standards live in `.agents/rules/`; these are supporting documents,
not automatically applied glob rules. Paths below are relative to the repo root.

- Python changes: read `.agents/rules/python-coding-standards.md`.
- Swift changes: read `.agents/rules/swift-coding-standards.md`.
- Tests: read `.agents/rules/testing.md`.
- Detection, recognition, or cropping: read `.agents/rules/detection-recognition.md`.
- Every code review: read `.agents/rules/code-review.md`.

## Mandatory agent workflows

### Worktree requirement

All repository changes, including documentation and instructions, MUST be made
in a task-specific git worktree, never directly on main/master.

1. Run `git fetch origin` before starting. If the fetch fails, report that the base may be stale. A local `main` that is behind `origin/main` is normal after squash merges; report it, but do not update it.
2. Create a worktree from `origin/main` with a short, descriptive name: `git worktree add ../mtg-scanner-worktrees/<task-description> -b <task-description> origin/main` (e.g., `add-binder-detection`, `fix-crop-rotation`).
3. If already in a worktree for this task, proceed there. Do not reuse another task's worktree or modify its work.
4. Set up only the dependencies needed for the task and do all work in the worktree.
5. Leave the worktree, branch, local configuration, and review artifacts available for the user's manual review after completing implementation and verification.

### Repository skill provenance

When the user selects a task worktree, repository-owned skills and their relative
references must come from that worktree. A skill catalog can still point to another
checkout of this repository. Check that path and read the task-worktree copy too;
use the task copy for repository workflow instructions. If that copy is missing,
report the mismatch before dependent work rather than silently using an older copy.
This does not relocate third-party skills or authorize changes in another checkout.
If the supplied root instructions came from another checkout, read the task
worktree's `AGENTS.md` once before relying on its repository workflow.

### Active feature brief maintenance

When the user or current task handoff designates a feature brief, keep it as the
living contract throughout that task, including ordinary follow-up turns without
another skill invocation. Preserve its absolute path in handoffs and compacted state.
Do not choose a brief by searching for the newest file. If no brief is designated,
this rule does not require creating one or guessing which existing brief applies.

- Before work depends on an approved correction, update the authoritative decision
  record and affected brief Behavior/Test map sections with source, status and
  supersession. Keep settled approval; ask only about genuinely unresolved choices.
- Before handoff, record material verified findings, failed acceptance, validation
  scope and remaining uncertainty in the brief or its explicitly linked canonical
  record. Preserve one current decision record; do not leave contradictory effective
  sections or silently replace historical failures with later success.
- Handoffs, ADRs and design tokens provide supporting evidence; updating them alone
  does not synchronize the brief. Open the actual brief even when it is gitignored.
- Final handoff must include **Brief synchronization**: absolute brief/record path,
  updated sections or requirement IDs, and what decisions/findings changed. If no
  update was needed, state why; if no brief was designated, say so.
- In an explicitly read-only review, do not repair requirements. Report stale or
  missing synchronization as a finding, with affected paths and the required fix.

### Approved brief retention

Drafts may live in `tmp/`. Once a designated brief is approved, retain its effective
contract in a tracked repository document before dependent implementation. Use
`docs/plans/<feature>.md`, or the existing task record under `docs/work-efforts/`;
keep one canonical record. Preserve the original request, approval source/version,
effective requirements and supersession, rationale, test map, material findings,
verification scope and remaining limits. Link ADRs and design docs for detail.

For a legacy approved brief in ignored storage, promote it before further dependent
work or completion/PR handoff. Verify the promoted content, then make predecessor
briefs forwarding pointers; preserve local history and evidence. If the user requires
an ignored brief path, keep that path as a pointer to the tracked canonical record.
Private recordings, raw session logs and credentials stay local. Record a sufficient
evidence summary in the repo so approval and conclusions do not depend on those files.
Retention does not authorize publishing private artifacts or deleting local material.

Before completion, verify the canonical record is not ignored and is included in the
commit/PR (`git check-ignore --no-index -- <path>` and `git ls-files --error-unmatch -- <path>`
after staging). Its essential linked records must also be tracked and resolve from
a fresh checkout. Extend **Brief synchronization** with this tracked path, retention
verification and PR/commit reference when available. An ignored-only approved record
is a correctness failure; read-only reviewers report it without promotion or edits.
No designated brief means no new brief is required by this rule.

### Worktree setup

- Documentation/instruction-only changes require no API bootstrap, data downloads, or app build.
- For backend work, run `make api-bootstrap`. Copy `services/api/.env` from the original checkout only when local configuration is needed and the file exists; never print or commit its contents. Tests use mocks and fixtures without API keys.
- Run `make api-import-ck-prices` or `make api-update-mtgjson` only when the task or manual validation needs those datasets. Do not download them for every worktree.
- For iOS-only work, set up the iOS build environment; bootstrap the backend only if integration validation needs it.

### Manual review handoff and cleanup

Implementation and verification complete means **ready for user review**.
Agent self-review, passing tests, a commit, a PR, or a merge does not authorize
worktree cleanup.

- In the final handoff, include the absolute worktree path, branch, commit hash (or uncommitted status), verification results and limitations, and the commands needed to inspect or run the changed behavior.
- Do not remove the worktree, delete its branch, or discard review artifacts unless the user explicitly requests cleanup of that worktree. Approval to merge alone is not approval to clean up.
- When cleanup is explicitly requested, check for uncommitted/untracked work and locally unique commits first. Preserve them or report them for resolution; never force removal to bypass those checks.
- After safe, authorized cleanup, report what was removed. Delete the branch only if branch deletion was also requested.

### Pre-implementation baseline and verification

Run the checks relevant to the changed subsystem before implementation and again
afterward. Setup verification counts as the baseline; do not repeat identical
checks without a change or failure that warrants it.

- Backend: `make api-test` and `make api-lint`.
- iOS: `make ios-build`, `make ios-lint`, and relevant tests via `make ios-test`.
- Cross-stack changes: run both sets (`make lint` covers both lint commands).
- Documentation/instruction-only changes: review the diff, check referenced paths/commands, and run `git diff --check`; no runtime tests or builds are required unless executable behavior changes.

Record existing baseline failures before proceeding. Fix failures introduced by
the task, and report unrelated failures without expanding scope. Do not claim a
check passed if it failed or was not run.

### Code review gate

Review every changed file before handing off work. Use
`.agents/rules/code-review.md` as the canonical checklist rather than maintaining
a duplicate here. Explicitly report pass/fail for each applicable criterion;
mark inapplicable criteria N/A with a reason (e.g., runtime tests for prose-only
changes). Fix failures introduced by the change before handoff.

Lint fixes must address the underlying design issue. Do not suppress or bypass a
lint rule without explicit approval.

### Commit discipline

- One logical change per commit. Do not bundle unrelated changes. Several commits per task are fine; pull requests are squash-merged.
- Commit messages must state what changed and why, not just "fix" or "update."
- Intermediate commits must at least build. Run the full applicable verification above before handoff. Never commit code that fails tests you have already run.

### Scope guard

Do not modify files or add features outside the stated task scope. If you discover something that should be fixed but is unrelated to the current task, note it in your report but do not fix it.

## Development commands

```bash
# Backend (requires uv: brew install uv)
make api-bootstrap          # create venv and install deps via uv
make api-import-ck-prices   # fetch and process product price list from card kingdom
make api-update-mtgjson     # fetch and process mtgjson data for all printings
make api-run                # start FastAPI dev server
make api-test               # run pytest suite
make api-lint               # run mypy type checking

# iOS (open workspace, not xcodeproj, to include the local package)
open apps/ios/MTGScanner.xcworkspace
make ios-build              # build the app via xcodebuild (uses workspace)
make ios-test               # run tests via xcodebuild
make ios-lint               # run SwiftLint
make ios-snapshot ROUTE=settings  # capture a PNG of a named UI route (see apps/ios/AGENTS.md)
make ios-snapshot-all       # capture all known routes

# Static analysis
make lint                   # run all static analysis (mypy + SwiftLint)

# Evaluation
PYTHONPATH=services/api python evals/run_eval.py
```

## Coding standards

### General

- Write the simplest code that satisfies the requirements.
- Prefer flat control flow over deep nesting. Functions should be < 30 lines where practical.
- Prefer names that make what code does obvious. Use comments for why, and for behavior a name cannot express.
- No speculative code — do not add parameters, protocols, or abstractions "for future use."
- No dead code, commented-out code, or TODO placeholders in committed work.
- Type annotations are expected in both Python and Swift.

### Python (services/api)

- Python 3.14+. Use `str | None` union syntax, not `Optional[str]`.
- Pydantic models for all request/response shapes.
- `pydantic_settings.BaseSettings` for configuration with `.env` file support.
- Recognition routes are sync `def`; LLM providers use sync `httpx.Client`. Do not use `async def` with sync HTTP calls — it blocks the event loop. See `.agents/rules/python-coding-standards.md` for details.
- Custom exceptions inherit from a base in `services/api/app/services/errors.py`.
- Imports: stdlib → third-party → local, separated by blank lines.

### Swift (apps/ios)

- Swift 6.0+, SwiftUI, minimum iOS 18.0 (supports iOS 18 and iOS 26).
- MVVM architecture: Views, ViewModels (`@Observable` classes held via `@State` or passed via `@Environment`), Services.
- `final class` by default for view models and services.
- `@MainActor` for UI-bound classes. Use `Task { @MainActor in }` to dispatch from background threads.
- No force unwraps (`!`) in production code. Use `guard let` or `if let`. Use `XCTUnwrap` in tests; SwiftLint also checks test files.
- `[weak self]` in closures that capture `self` on long-lived objects.
- Camera/Vision work runs on dedicated serial `DispatchQueue`s, never the main thread.

## Testing

`.agents/rules/testing.md` is the canonical testing standard; read it before writing
or reviewing tests. The core rule: every behavior change needs a test that fails if
that behavior breaks.

## Contract-first changes

- Update versioned schemas under `packages/schemas/v1/` first.
- Add or update matching examples under `packages/schemas/examples/v1/`.
- Keep API mocks aligned with contract examples.
- Preserve the existing response contract unless the task explicitly changes it.

## Recognition and detection work

When touching detection, recognition, or cropping:

- Test against real sample images in `samples/test/` when possible.
- Inspect artifacts under `services/.artifacts/recognitions/`.
- Check crop quality, not just card count.
- Run `make api-test` to confirm regression tests still pass.
- Verify both mock and real provider paths if the change touches provider logic.

## Provider strategy

1. `mock` — default for tests and local dev (no network, no API keys).
2. `openai` — real hosted evaluation via OpenAI API.
3. OpenAI-compatible — local models (Ollama, LM Studio) via `OPENAI_BASE_URL` + response mode.

Do not add provider-specific integrations unless the OpenAI-compatible path proves insufficient.

## Documentation

- `README.md` — project overview, quick start, provider config.
- `docs/plan.md` — strategic roadmap and phase status.
- `docs/project-brief.md` — product goals and current state.
- `docs/development-workflow.md` — local dev procedures.
- `docs/feature-workflow.md` — lean feature template for agent threads.
- `docs/decisions/README.md` — all app decisions in plain language; the ADRs beside it hold longer technical reasoning.
- `docs/plans/` — active feature plans.

Update docs alongside code when behavior or configuration changes. Record decisions in `docs/decisions/README.md`, and add an ADR beside it when the technical reasoning is long.

## Context compaction rules

When the user asks to compact context, first write the current state to
`tmp/agent-state.md` (gitignored).

The compacted context must preserve:

- Current goal
- Current task
- Relevant files and symbols
- Architectural decisions
- Constraints and do-not-change rules
- Known failures, test results, and commands already run
- Next concrete steps

Prefer decisions and verified facts over discussion history.
Drop abandoned approaches unless they explain why not to repeat them.
Do not preserve unrelated implementation details.
