---
name: git-notes
description: Compile a project memory wiki from a git repository's PR / commit / issue history. Reads events (PRs, review comments, linked issues) and produces a structured wiki of modules, decisions, features, and concepts that explains *why* the project became what it is, not what each PR did. Use when the user wants to build or update a wiki from git history, generate ADRs from past PRs, produce onboarding documentation derived from project history, or invokes `/git-notes compile` (incremental sync, the rhythmic action) or `/git-notes` (everything else — first-time setup, status, review queue, lint, first-time bootstrap, partial rebuild). Do NOT use for: changelogs, release notes, customer-facing summaries, codebase Q&A, or generic wiki tasks unrelated to git history.
---

# git-notes

A **git project memory compiler**. Compiles events (PRs, commits, issues, reviews) into a structured wiki that captures *why* the project became what it is. The wiki is organized by the project's own concepts (modules, decisions, features, concepts) — never by the event stream that produced it.

This is **not** a PR summary generator. The litmus test: delete the events archive, the wiki must remain readable and useful.

## When to use

- User asks to "build a wiki" / "compile project memory" / "extract decisions" from a git repo's history.
- User invokes `/git-notes compile` or `/git-notes` (no-arg).
- User mentions onboarding, ADR generation, or "why was this designed this way" questions that should be answered from git history rather than inline.

## When NOT to use

- Changelogs, release notes, contributor lists → different products, out of scope.
- "Explain this codebase" → use a code-explanation skill instead. git-notes consults code only as a fallback for grounding facts derived from events.
- Generic note-taking, meeting notes, knowledge base unrelated to git → use the `kb-*` skills.

## Invocations (2 total — load [references/skill-invocations.md](references/skill-invocations.md) for the full contract)

| Invocation | Purpose | LLM cost |
|---|---|---|
| `/git-notes compile` | The rhythmic action. Fetches new events since last sync, parses, reconciles, publishes if the review queue is clean. Suitable for cron / git hook. Auto-initializes scaffolding on first run. | scales with new events; auto-confirms below threshold |
| `/git-notes` (no-arg) | State-aware entry point. Dashboard + routes by intent: first-time setup, first-time bootstrap, review queue walkthrough, lint, status, partial rebuild, re-bootstrap. | depends on routed action; first-time bootstrap requires explicit budget |

That's the entire user-facing surface. Setup, triage, foundational pass, code augmentation, lint, publish are all orchestrated within these 2 — they are not separately invokable.

**First-time setup.** When `git-notes.yaml` does not exist, both invocations detect uninitialized state. `/git-notes` no-arg shows a dashboard offering setup. `/git-notes compile` performs the cheap setup automatically (no LLM) before fetching events, since it's a no-op if scaffolding already exists.

For phase-level pipeline detail, load [references/bootstrap-flow.md](references/bootstrap-flow.md).

## Architecture summary

Three layers; never confuse them:

1. **Events** (input, not output) — PRs, commits, issues, review comments. Cached at `events/cache/<host>/<owner>/<repo>/events.ndjson`. Not committed.
2. **Facts** (IR) — YAML records under `facts/<kind>s/<ref>.yaml`. The source of truth. Committed.
3. **Wiki** (output) — Markdown under `wiki/<kind>s/<slug>.md`. Compiled artifact users consume. Committed.

A fact is the smallest auditable unit of project understanding. One event yields N facts; one fact may be reinforced by N events. Pages are *views* over facts, not free-form prose.

For schema details, load [references/fact-schema.md](references/fact-schema.md). For storage layout, load [references/storage-and-config.md](references/storage-and-config.md).

## Critical constraints

These are easy to violate and break the product. Re-read them whenever in doubt.

### Code access policy (load [references/code-access-policy.md](references/code-access-policy.md) for full table)

| Phase | Reads code? | Notes |
|---|---|---|
| Event fetcher | no | — |
| Parser | yes, bounded | files in the diff + ±50 lines context only |
| Code augmentation | yes, **fallback only** | activated by trigger, not default |
| Reconciler | no | facts only |
| **Compiler synthesis** | **NO** | facts only — never code, never PR text, never events |
| Compiler verify | yes, lookup-only | grep to confirm cited symbols still exist |
| Linter | yes, lookup-only | grep / parse for cited refs |

**Forbidden mode:** "Read the entire repo and write the wiki." That is a codebase explainer. git-notes is project memory; events are primary, code is fallback for grounding.

### Two-axis status on facts (no single `status` field)

- `validity`: `current` | `historical` | `superseded` — describes whether the fact still applies.
- `review_state`: `accepted` | `contested` | `needs-review` — describes whether the fact is safe to render.

Only `accepted` facts render into normal wiki prose. `contested` appears in warning blocks. `needs-review` does not appear in pages until reviewed.

### Citations are provenance, not links

Wiki readability does not depend on events being accessible. Citations are *receipts* (`org/app#1234`) that prove a claim wasn't fabricated; they are not navigation the reader must follow. Wiki must be readable with the events archive deleted.

### Forbidden page kinds

If you find yourself wanting to create one of these, stop:
- `wiki/prs/<n>.md` — that's a summary, not a wiki entry
- `wiki/commits/<sha>.md` — same
- `wiki/changelog.md`, `wiki/releases/<v>.md` — out of scope
- `wiki/contributors/<name>.md` — ownership belongs in module headers

The existence of any of these is a regression signal — the product has drifted toward "PR summary generator."

## Phase execution: how Claude orchestrates

For any phase that processes more than ~10 events, use **subagent dispatch**:

- Main thread: holds the existing-subject summary, decides batches, runs the reconciler.
- Per-event work: dispatched to a subagent (one per event in a batch) that reads [references/parser-instructions.md](references/parser-instructions.md) and returns `candidate_facts[]` + `candidate_subjects[]`.
- Between batches: main thread runs reconciliation per [references/reconciler-rules.md](references/reconciler-rules.md), updates the existing-subject summary, then dispatches the next batch.

This pattern keeps the main thread's context stable while parsing scales.

For single-event compile (one new PR), no subagent is needed — main thread does it inline.

## Reference index

Load these on demand. Do not pre-load all of them — keep main context lean.

| Reference | Load when |
|---|---|
| [skill-invocations.md](references/skill-invocations.md) | Routing a user request to the right invocation, applying flags, gating cost |
| [fact-schema.md](references/fact-schema.md) | Writing or validating a fact YAML record |
| [page-templates.md](references/page-templates.md) | Compiling a wiki page from facts |
| [parser-instructions.md](references/parser-instructions.md) | Extracting facts from an event (parser subagent dispatch) |
| [reconciler-rules.md](references/reconciler-rules.md) | Resolving subjects, deduplicating, supersession, contention |
| [compiler-instructions.md](references/compiler-instructions.md) | Rendering a wiki page (synthesis vs mechanical) |
| [event-fetcher.md](references/event-fetcher.md) | Fetching events via `gh` / `git` and normalizing to ndjson |
| [bootstrap-flow.md](references/bootstrap-flow.md) | First-time onboarding to a mature repo |
| [code-access-policy.md](references/code-access-policy.md) | Deciding whether to read code in a given step |
| [linter-checks.md](references/linter-checks.md) | Running lint as part of `compile` or via `/git-notes` |
| [citation-format.md](references/citation-format.md) | Rendering footnotes |
| [storage-and-config.md](references/storage-and-config.md) | Layout of `facts/`, `wiki/`, `reviews/`, `git-notes.yaml` |
| [index-and-log.md](references/index-and-log.md) | Generating `wiki/index.md` and appending to `wiki/log.md` |

## Examples

- [examples/fact-from-pr.yaml](examples/fact-from-pr.yaml) — exemplar module facts extracted from a PR
- [examples/fact-from-pr-decision.yaml](examples/fact-from-pr-decision.yaml) — exemplar decision facts extracted from the same PR
- [examples/module-page.md](examples/module-page.md) — exemplar compiled module page

## State lives in the target repo, not in the skill

`git-notes.yaml`, `facts/`, `wiki/`, `reviews/pending.yaml`, and `events/cache/` are all written to the **current working directory** (the repo being analyzed). The skill itself is stateless. Multiple repos can use the same installed skill.
