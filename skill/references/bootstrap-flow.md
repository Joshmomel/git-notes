# Bootstrap flow (onboarding to a mature repo)

Load when running first-time onboarding to a project with significant git history.

Bootstrapping is the hardest workflow in this product. A 5-year project may have 5 000+ PRs; naively `parse(event)` for each explodes context and floods the wiki with low-signal facts. Worse, with a cold wiki the parser has no existing subjects to anchor to, so the first thousand parses risk inventing duplicate subjects (`auth` vs `authentication` vs `auth-middleware`) that no later cleanup can fully recover.

The flow is staged to:
- (a) pay LLM cost only where signal is high
- (b) avoid synonym pollution during cold start
- (c) surface results for human review before publishing

## Phase 0 — Discovery (no LLM, structural)

Build a *skeleton* of subjects from the current code so phase 2 parsers don't run against an empty wiki.

- Scan repo: top-level packages, prominent directories, `README*`, `CODEOWNERS`, language manifests (`package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`).
- Identify candidate subjects:
  - **Modules** — top-level packages / directories with non-trivial test coverage.
  - **Concepts** — terms repeated across README / dir names / CODEOWNERS.
- Write **stub pages + empty fact files** for each subject. No facts yet.
- This is bootstrap working state, not publishable output. Before phase 6, every zero-fact stub must either receive accepted facts, be merged/deleted, or remain only as an item in `reviews/pending.yaml`. Publish-time lint still treats zero-fact pages as orphan pages.
- Output shown to user for confirmation before phase 1 starts.

## Phase 1 — Event triage (cheap classification, no per-event LLM)

- Pull all PRs / issues / key commits via `gh` and `git`. Normalize per [event-fetcher.md](event-fetcher.md).
- Classify into tiers using heuristics:
  - **Tier 1 — high signal:** PR body longer than `thresholds.tier1_pr_body_chars`, has linked issues, has at least `thresholds.tier1_min_review_comments` review comments, labels like `RFC` / `design` / `breaking`, large or non-trivial diff.
  - **Tier 2 — medium:** non-bot PR, has body, single review pass.
  - **Tier 3 — noise:** bot-authored (renovate, dependabot), pure dependency bumps, sub-20-line typo fixes.
- Output: prioritized queue + tier counts + estimated cost, shown to user before incurring spend.

## Phase 2 — Foundational pass (LLM, high quality)

- **Seed stabilization:** process explicit `RFC` / `design` / `breaking` events, README / architecture-changing PRs, CODEOWNERS-changing PRs, and earliest non-noise merged PRs touching long-lived modules. Use small batches (10–20) with reconciliation between batches. Foundational names and decisions tend to cluster here, but raw PR age alone is not enough signal.
- **Current-state anchor:** process remaining Tier 1 events in reverse chronological order to establish accepted current facts for active subjects. Recent state matters most once the seed subjects exist.
- **Evolution reconstruction:** for subjects with accepted current facts, process older subject-relevant Tier 1 events chronologically to build supersession and evolution chains.
- **Adaptive mini-batching:** default batch size is 25–50 after seed stabilization, but shrink the batch when new-subject rate, near-duplicate rate, or contested-fact rate rises. Each batch runs reconciliation per [reconciler-rules.md](reconciler-rules.md) before the next batch's parsers receive context.
- **Quality gate:** Phase 2 is not complete until core-subject coverage, subject duplication, contested facts, and source diversity are below configured thresholds. If the gate fails, expand Tier 1 selection or ask for human review before Phase 3.

## Phase 3 — Long-tail recall pass (optional, review-gated)

- Tier 2 is an optional recall pass. It exists to reduce missed evidence, not to lower the quality bar for published wiki content.
- A cheaper / smaller model may be used for candidate extraction only. New facts from this phase default to `confidence: medium` at most and are review-gated unless corroborated by accepted facts.
- Phase 3 may automatically reinforce existing accepted facts by adding sources, because this increases provenance without creating new claims.
- New `decision`, `alternative-rejected`, `constraint`, supersession, or subject proposals from Phase 3 require human review or re-processing with the Phase 2 extraction profile before they can enter normal wiki prose.
- Phase 3 must NOT automatically supersede Phase 2 facts or create new subjects.
- Tier 3 is skipped by default. It may only reinforce existing facts or produce a narrow dependency/convention fact when the signal is explicit (e.g. "Renovate owns routine dependency updates"). It must not produce period-summary facts unless they attach to an accepted dependency or convention.

## Phase 4 — Code augmentation for gaps

- Run gap-filler against subjects still under `thresholds.min_facts_per_subject`.
- Triggers (any one fires per subject):
  - Subject has fewer than `thresholds.min_facts_per_subject` event-derived facts.
  - All event-derived facts for this subject are `confidence: low`.
  - A required wiki page section would render empty.
  - Human marks a subject as `needs_augmentation: true`.
- Code-derived facts are marked `derivation: code`, capped at `confidence: medium`, and rendered with the italic preface per [page-templates.md](page-templates.md).
- Anti-regression guard: if wiki-wide `code_derivation_ratio` exceeds `thresholds.max_code_ratio` (default 0.4), lint warns. Beyond that threshold the product has drifted toward codebase-explainer territory.

## Phase 5 — Human review pass

- Reconciler emits `reviews/pending.yaml` with:
  - `review_state: contested` facts
  - `review_state: needs-review` (low-confidence) facts
  - Near-duplicate subjects flagged for merge
  - Stale `code_refs`
  - Zero-fact stub pages
- Walk human through resolutions. Each item has options + reconciler's recommendation.
- Wiki **not published** until queue is below threshold (default: zero blocking-severity items, < 5% needs-review ratio).

## Phase 6 — Compile + publish

- Run compiler per [compiler-instructions.md](compiler-instructions.md) over reviewed (accepted) facts.
- First wiki commit lands in the target repo.
- Subsequent runs are incremental.

## Synonym pollution mitigations (specific to bootstrap)

Cold-start risk: parser invents 5 names for one concept. Three defenses, layered:

1. **Phase 0 skeleton** — parsers always have structural subjects to anchor to from the very first event.
2. **Mid-batch reconciliation** — parser context refreshes every 25–50 events, so duplicates stop accumulating. Each batch's parsers receive the freshest existing-subject summary.
3. **Post-bootstrap consolidation** — reconciler-only pass after phase 4 that computes semantic similarity over slugs + one-line descriptions and proposes merges into the review queue.

## Re-bootstrap and incremental sync

- **Incremental** (`/git-notes compile`, optionally with `--since=<ts>`): the normal path after onboarding. Only new events. Cheap. Same pipeline, triage is cheap and runs each time.
- **Re-bootstrap** (`/git-notes` no-arg, user requests "rebuild from scratch"): full re-derivation. Needed when fact schema changes, when extractor version bumps significantly, or when a human-curated fact set should be regenerated. Expensive — treated as first-time bootstrap, cost-confirmed.
- **Partial rebuild** (`/git-notes` no-arg with `--subjects=auth,billing`): re-derive only specific subjects. Useful when one subject's facts are visibly stale or when a CODEOWNERS shift surfaces missed events. Cost-confirmed if affected event set is large.

## Budget guardrails

- Cost estimate shown before phases 2 / 3 / 4. User confirms before LLM calls fire.
- The first-time bootstrap path under `/git-notes` accepts a budget cap (e.g. `--budget=N`); if exceeded, lower-tier events deferred.
- Per-batch cost rolling logged to `wiki/log.md` so cost overruns are visible mid-run.
- Default budget for first bootstrap: **0** (forced explicit choice). No silent five-figure bills.

## Subagent dispatch (Claude Code skill specifics)

For phases 2 / 3, use Task tool to dispatch one parser subagent per event in a batch. Each subagent:

- Loads [parser-instructions.md](parser-instructions.md)
- Receives one normalized event + the existing-subject summary
- Returns `candidate_facts[]` + `candidate_subjects[]` as YAML

Main thread:

- Holds the existing-subject summary
- Decides batch composition
- Runs reconciliation between batches per [reconciler-rules.md](reconciler-rules.md)
- Refreshes the summary after each batch
- Manages budget and progress reporting

This pattern keeps the main thread's context lean while parsing scales horizontally.
