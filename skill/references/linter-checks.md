# Linter checks

Load when running lint (under `/git-notes`, or as the auto-gate at the end of `/git-notes compile`) or evaluating publish-time gates.

The linter is the audit layer. It is **read-only** for content: it may grep, read files, and parse symbols, but it must not generate facts or modify wiki content beyond formatting fixes (`--fix-format`).

## Per-fact / per-page checks

Run whenever lint is invoked; failures are reported but do not auto-fix.

### Schema checks

- Every fact's `sources[]` entries pass schema validation (required fields per `kind`, parseable URL).
- Every fact's `subject.ref` resolves to a wiki page.
- No `validity: current` fact has `superseded_by` populated.
- No `validity: superseded` fact has empty `superseded_by`.
- No `confidence: low` fact lacks `review_state: needs-review`.
- Fact files are sorted per [fact-schema.md](fact-schema.md) sort order.

### Coverage checks

- No page has zero facts (orphan page) — except for stub pages explicitly tracked in `reviews/pending.yaml`.
- Every page reachable from `wiki/index.md`.

### Code-ref freshness

- No `code_refs` entry references a path/symbol that no longer exists in the repo.
- Stale refs are surfaced; the fact is **not** auto-deleted (a stale ref might mean the fact needs revision, not deletion).
- Each stale ref produces an item in `reviews/pending.yaml` with `type: stale-code-ref`.

### Review queue consistency

- Every fact with `review_state: contested` is represented in `reviews/pending.yaml`.
- Every fact with `review_state: needs-review` is represented in `reviews/pending.yaml`.
- No fact with `review_state: contested` older than `thresholds.stale_review_days` (escalate to human).
- No fact with `review_state: needs-review` older than `thresholds.stale_review_days`.

### Anti-regression

- Wiki-wide `code_derivation_ratio = code_facts / total_facts` under `thresholds.max_code_ratio` (default 0.4). If exceeded, lint warns — at that point the product has drifted toward codebase-explainer territory.
- No forbidden page kinds present (see [page-templates.md](page-templates.md)): no `wiki/prs/`, no `wiki/commits/`, no `wiki/changelog.md`, no `wiki/contributors/`.

## Publish gate

The publish step (inside `/git-notes compile`, or the standalone publish path under `/git-notes`) runs lint and refuses to publish when:

- Any blocking-severity item exists in `reviews/pending.yaml`.
- Contested fact count exceeds `thresholds.publish_max_contested` (default 0).
- Needs-review ratio exceeds `thresholds.publish_max_needs_review_ratio` (default 0.05).

Warning-severity items are reported but do not block publish.

## What lint does NOT do

- Does not modify facts.
- Does not modify wiki body content (only `--fix-format` adjusts whitespace / sort order).
- Does not delete stale-ref facts (only flags).
- Does not auto-merge subjects (only proposes via review queue).

## When lint surfaces a failure

For each failure, output:

- File path and line/fact id.
- Failed check name.
- Suggested resolution (e.g. "Move to `validity: superseded` and set `superseded_by`", "Remove from forbidden directory", "Add `code_refs` to validate the claim").
- Whether the failure is blocking (publish gate) or warning.

Failures are sorted: blocking first, then warning, then informational.
