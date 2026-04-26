# Skill invocations

Load when invoking any `/git-notes` skill, or when deciding which invocation a user request maps to.

The skill exposes only **2 invocations**. Setup, triage, foundational pass, code augmentation, review, publish, lint, and status are all orchestrated within these 2 — they are not separately invokable.

In skill mode, `/git-notes ...` is a Claude Code skill invocation, not proof that a local `git-notes` shell binary exists. Do not run `git-notes ...` in the shell unless a real executable is on `PATH` or the user explicitly points to one. Otherwise execute the requested invocation by following this skill's referenced workflow and writing files directly in the target repo.

## The 2 invocations

```text
/git-notes compile     # incremental sync; the rhythmic action; auto-initializes on first run
/git-notes             # everything else: dashboard, first-time setup, first-time bootstrap, review, lint, status, partial rebuild
```

That's it. There is **no separate `init` invocation** — scaffolding creation is fast, deterministic, no-LLM, and idempotent, so it folds into both entry points: `/git-notes compile` runs setup automatically before fetching events, and `/git-notes` no-arg detects uninitialized state and offers setup as part of its routing.

### `/git-notes compile`

The rhythmic action. Incrementally synchronizes the wiki with new events. Suitable for cron, post-merge git hook, manual periodic sync.

Default flow:

1. **Setup if needed.** If `git-notes.yaml` does not exist, perform the cheap setup pass (write config, create directory skeleton, scan repo structure for stub subjects per [bootstrap-flow.md](bootstrap-flow.md) Phase 0). No LLM. Idempotent on subsequent calls.
2. **Fetch new events** since last compile (or `--since=<ts>`). Per [event-fetcher.md](event-fetcher.md).
3. **Triage** the new events into Tier 1 / 2 / 3.
4. **Dispatch parser subagents** per [parser-instructions.md](parser-instructions.md).
5. **Reconcile** per [reconciler-rules.md](reconciler-rules.md).
6. **If review queue is clean:** run compiler per [compiler-instructions.md](compiler-instructions.md) → publish → lint.
7. **If review queue has blocking items:** stop, report — user runs `/git-notes` to resolve.

Properties:

- LLM cost scales with new event count. Compile shows an estimate and asks before processing when event count exceeds `thresholds.compile_confirm_event_count` (default 50).
- **First-time compile** on a project with significant history will hit the same gate and require explicit budget — at that point compile is doing first-time bootstrap. The user can either authorize a budget for compile or run `/git-notes` no-arg to walk through bootstrap interactively.
- Refuses with `gate-failed` if a previous compile left a non-empty review queue and the user hasn't resolved it.

`/git-notes compile` is the only invocation expected to run unattended.

### `/git-notes` (no args, or natural language)

State-aware entry point. Reads current repo state, displays a dashboard, routes based on user intent or detected state.

Default dashboard:

- **Setup status** — initialized / not initialized.
- **Bootstrap status** — never run / in progress / complete.
- **Last compile** — timestamp, pending events count.
- **Review queue summary** — counts by `type` and `severity`.
- **Lint summary** — warnings / errors.
- **Publish status** — clean / blocked, last publish time.

Routing — Claude reads the user's request alongside repo state and dispatches:

| State or user intent | Action |
|---|---|
| Repo not initialized + user asks anything | Run setup (cheap, no LLM); show "ready — want to bootstrap?" |
| Initialized but no facts yet | Offer first-time bootstrap (cost-confirmed; default budget = 0) |
| Pending review queue + user wants to ship | Walk `reviews/pending.yaml` interactively |
| User asks "is the wiki healthy?" | Run lint, render summary |
| User wants to rebuild a specific subject | Partial rebuild for `--subjects=...` (cost-confirmed) |
| User asks for status | Show dashboard |
| User wants to re-bootstrap from scratch | Treat as first-time bootstrap (cost-confirmed) |

`/git-notes` handles the once-or-never operations: setup, first-time bootstrap, review walkthroughs, partial rebuilds, schema-change re-derivations, health checks.

## Cost gates (load-bearing — do not bypass)

- **First-time bootstrap** (under `/git-notes` no-arg, or first run of `/git-notes compile` against a repo with substantial history): MUST show event count + estimated parser call count. Refuses without explicit confirmation. Default budget = 0; user must authorize.
- **`/git-notes compile`** with > `thresholds.compile_confirm_event_count` new events: shows estimate, asks. Below threshold runs without prompting (the rhythmic case).
- **Re-bootstrap** (full re-derivation under `/git-notes`): always confirms; treated like first-time.
- **Partial rebuild** under `/git-notes`: confirms when affected subject set has > N events to reprocess.
- **Setup** (creating `git-notes.yaml` + directory skeleton): never confirmed; cheap and reversible.

## Failure categories

- `success` — completed.
- `gate-failed` — lint / review / publish gate blocked.
- `invalid-request` — invalid invocation or invalid config.
- `fetch-error` — provider / git error.
- `processing-error` — parser / reconciler error after retries.
- `setup-failed` — could not create scaffolding (permissions, conflicting files, etc.).

Note: there is no `not-initialized` failure anymore. Both invocations handle setup transparently.

## Common flags

`/git-notes compile` accepts structured flags. The no-arg `/git-notes` accepts natural language plus a small set of flags.

- `--since <iso8601|last>` — for `compile`, lower bound on event fetch.
- `--budget <n>` — cap parser calls for this run. Required (non-zero) for first-time bootstrap.
- `--subjects <list>` — for partial rebuild via `/git-notes`.
- `--dry-run` — print planned writes; do not write outside `events/cache/`.
- `--auto` — non-interactive; fail instead of prompting.
- `--json` — machine-readable response output.
- `--force` — for `/git-notes` setup, allow overwriting existing config.

Flags override `git-notes.yaml` values for that invocation only.

## Invocation contracts

| Invocation | Reads | Writes | LLM? | Publish gate |
|---|---|---|---|---|
| `compile` | target repo (for setup if needed), events cache, facts, wiki summaries, current code | `git-notes.yaml` (if missing), dirs and stubs (if missing), events cache, facts, reviews, wiki (if review queue clean), log | yes | yes |
| (no-arg) | varies by routed intent | varies by routed intent | depends | depends |

## `--json` response shape

When `--json` is requested, respond with a single JSON object with at least:

```json
{
  "invocation": "compile",
  "started_at": "2026-04-26T10:00:00Z",
  "finished_at": "2026-04-26T10:12:34Z",
  "writes": ["facts/modules/auth.yaml", "reviews/pending.yaml", "wiki/log.md"],
  "counts": { "events": 42, "facts_added": 87, "facts_revised": 12, "contested": 2 },
  "warnings": [],
  "errors": []
}
```

Tooling keys on `invocation`, `errors`, and `counts`. Free-form prose belongs in human output, not in `--json` output.

## Where each phase lives now

The 6-phase pipeline from [bootstrap-flow.md](bootstrap-flow.md) maps to the new invocation surface:

| Phase | Now lives under |
|---|---|
| 0. Discovery (setup) | auto-run on first call of either invocation; idempotent |
| 1. Triage | inside `compile`; inside first-time bootstrap path under `/git-notes` |
| 2. Foundational | first-time bootstrap path under `/git-notes` |
| 3. Long-tail | first-time bootstrap path under `/git-notes` (optional) |
| 4. Code augmentation | first-time bootstrap path under `/git-notes` (optional, gated) |
| 5. Review | `/git-notes` (state-aware routing) |
| 6. Publish | inside `compile`; or `/git-notes` standalone publish if facts changed but no new events |
| Lint | inside `compile` (publish gate); or `/git-notes` (health check) |
| Status | `/git-notes` default dashboard |

## Where each invocation reads in references

- **`compile`** → setup steps from [bootstrap-flow.md](bootstrap-flow.md) Phase 0 + [storage-and-config.md](storage-and-config.md) on first run; then [event-fetcher.md](event-fetcher.md) (`since=last`) → [parser-instructions.md](parser-instructions.md) → [reconciler-rules.md](reconciler-rules.md) → [compiler-instructions.md](compiler-instructions.md) → [linter-checks.md](linter-checks.md).
- **`/git-notes` first-time setup** → [bootstrap-flow.md](bootstrap-flow.md) Phase 0 + [storage-and-config.md](storage-and-config.md).
- **`/git-notes` first-time bootstrap** → [bootstrap-flow.md](bootstrap-flow.md) Phases 1–4 + same downstream as `compile`.
- **`/git-notes` review** → [reconciler-rules.md](reconciler-rules.md) "Review queue output" + [storage-and-config.md](storage-and-config.md) `reviews/pending.yaml` schema.
- **`/git-notes` lint** → [linter-checks.md](linter-checks.md).
- **`/git-notes` status** → reads everything; writes nothing.
