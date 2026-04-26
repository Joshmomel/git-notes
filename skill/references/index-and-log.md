# Index and log

Load when generating `wiki/index.md` or appending to `wiki/log.md`.

## `wiki/index.md`

Catalog organized by `kind` then alphabetical. Auto-generated from page frontmatter on every compile.

Includes:

- Counts per kind (modules, decisions, features, concepts).
- Pages with `status: deprecated` segregated at the bottom.
- Pages with unresolved `contested` facts flagged with ⚠.
- Pages with `needs-review` facts flagged separately from contested facts.
- Pages with stale `code_refs`.
- Pages whose code-derived fact ratio exceeds `thresholds.max_code_ratio`.

**Hand-edits are not allowed** — `index.md` is regenerated each compile. If a human wants to add curated cross-references, they go on individual page bodies, not the index.

### Template

```markdown
# Wiki index

Compiled <ISO-8601 timestamp>. <N> subjects total.

## Modules (<count>)

- [auth](modules/auth.md) — Session management, token storage, login flows
- [billing](modules/billing.md) — Subscription and invoicing ⚠ contested
- [rate-limiter](modules/rate-limiter.md) — Outbound HTTP rate limiting

## Decisions (<count>)

- [session-storage](decisions/session-storage.md) — Why Redis, not JWT
- [api-versioning](decisions/api-versioning.md)

## Features (<count>)

- ...

## Concepts (<count>)

- ...

## Health flags

- ⚠ Pages with contested facts: [billing](modules/billing.md)
- 📝 Pages with needs-review facts: [rate-limiter](modules/rate-limiter.md)
- 🔍 Pages with stale code refs: <list>
- 📊 Pages exceeding code-derivation ratio (>40%): <list>

## Deprecated

- [legacy-sso](modules/legacy-sso.md) — replaced by [auth](modules/auth.md)
```

## `wiki/log.md`

Append-only chronological record. One line per ingest / query / lint / publish run. The log is for the agent (so it knows what's been done) and for humans auditing the wiki's history.

### Format

Each line is plain text, sortable by leading ISO-8601 timestamp:

```
2026-04-26T10:00Z  ingest  events=42 facts_added=87 facts_revised=12 contested=2 pages_touched=15
2026-04-26T11:00Z  query   "why not jwt?"  → decisions/session-storage.md  satisfied=true
2026-04-26T12:00Z  lint    stale_refs=3 broken_citations=0 contradictions=2
2026-04-26T13:00Z  publish pages_written=23 pages_unchanged=5 lint=pass
2026-04-26T14:00Z  bootstrap phase=2 batch=3 events=25 facts_added=41 batch_cost_estimate=18
2026-04-26T15:00Z  reconcile subject_resolved=12 stubs_created=3 reroutes=2 deferred=1
2026-04-26T16:00Z  review  resolved=5 deferred=1 queue_remaining=2
2026-04-26T17:00Z  augment subject=auth trigger=min_facts scope=subject facts_produced=2
```

### What to log

- All ingest / publish / lint / bootstrap runs.
- Reconciler decisions that change the subject graph (creates / merges / re-routes / deferrals).
- Code augmentation triggers (which subject, which trigger fired, scope of read, facts produced) — required by [code-access-policy.md](code-access-policy.md).
- Human review resolutions.
- Cost / token usage rolling totals.

### What NOT to log

- Per-fact reads (too noisy; lint covers correctness).
- Internal subagent dispatch details (the batch summary is sufficient).
- LLM prompt/response payloads (use a separate debug trace if needed).

The log is committed; it should remain readable and reasonably compact.
