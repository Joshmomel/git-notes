# git-notes — Technical Spec

Companion to [PRODUCT_SPEC.md](PRODUCT_SPEC.md). Defines the IR (fact schema), wiki page templates, citation format, pipeline contracts, and v0.1 executable interfaces.

## 1. The fact (IR atom)

A **fact** is the smallest auditable unit of project understanding. One event yields N facts; one fact may be reinforced by N events. Facts are stored as YAML records under `facts/` (one file per subject, multiple facts inside).

### 1.1 Schema

This is the logical fact shape used by parser candidates and by in-memory reconciler code. The committed file format is normalized per subject in §1.4, so stored fact items inherit `subject` from the file header instead of repeating it.

```yaml
id: fact_<ulid>                       # stable id, never re-derived from content
type: decision | capability | invariant | constraint | ownership |
      deprecation | alternative-rejected | convention | dependency |
      incident | migration
subject:
  kind: module | decision | feature | concept
  ref: auth                            # slug matching wiki/<kind>s/<ref>.md
claim: >
  Single-sentence assertion. Past or present tense. No hedging.
  e.g. "Session tokens are stored server-side in Redis, not as JWT."
rationale: >
  Optional. Why this is true / why it was decided. Multi-sentence ok.

derivation: event | code | hybrid | human
                                       # event  = events only
                                       # code   = reverse-engineered from source (fallback path)
                                       # hybrid = events + code corroborate
                                       # human  = manually authored

# Where this fact came from (provenance / evidence)
sources:                               # >=1 required. Multiple = corroboration.
  - kind: pr | commit | issue | review-comment | discussion | code | human
    repo: owner/repo                   # for git-host sources
    number: 1234                       # PR / issue / discussion number
    sha: abc123...                     # commit sha (when kind=commit)
    comment_id: 567890                 # for review-comment / discussion comment
    path: src/auth/session.ts          # for kind=code (or for review-comment line refs)
    lines: "42-88"                     # optional line range
    author: "@alice"                   # for kind=human; optional otherwise
    at: 2026-04-26T10:00:00Z           # for kind=human; optional otherwise
    url: https://github.com/owner/repo/pull/1234   # canonical link, always populated when derivable
    role: introduced | reinforced | revised | contradicted | inferred
    quote: >                           # optional, short verbatim excerpt

# Where this fact manifests in *current* code (separate from sources!)
# Optional. Used by lint to verify the fact still corresponds to reality,
# and by wiki "How it shows up in code" sections.
code_refs:
  - path: src/auth/session.ts
    symbol: createSession              # optional
    lines: "42-88"                     # optional
    role: implements | configures | tests | documents

# Two orthogonal status axes, formerly conflated
validity: current | historical | superseded
                                       # current     = describes the project as it is now
                                       # historical  = once true, kept as record (no replacement fact)
                                       # superseded  = explicitly replaced by another fact
review_state: accepted | contested | needs-review
                                       # accepted    = passed reconciliation, safe to publish
                                       # contested   = conflicts with another fact, awaiting resolution
                                       # needs-review = low-confidence, awaiting human

supersedes: [fact_<ulid>, ...]         # facts this fact replaces
superseded_by: [fact_<ulid>, ...]      # replacement facts; required when validity=superseded

extracted_at: 2026-04-26T10:00:00Z
extractor_version: v1
confidence: high | medium | low        # low → review_state must be needs-review
tags: [auth, security, redis]
```

**Note on `deprecated`:** the old `status: deprecated` value is gone from facts. Deprecation is a *subject* property, not a fact property — it lives on wiki page frontmatter (`status: deprecated`) for modules/features/concepts. A deprecation event produces a fact of `type: deprecation` with `validity: current` (the deprecation itself is current); the page it points to flips its frontmatter status.

### 1.2 Invariants

- A fact with `validity: current` and `superseded_by` non-empty is illegal — lint fails.
- A fact with `validity: superseded` must have `superseded_by` non-empty.
- A fact with zero `sources` is illegal. Provenance is mandatory.
- A fact's `claim` must be readable standalone (no "this PR", no "the above change").
- **After reconciliation**, every committed fact's `subject.ref` must resolve to a wiki page slug. Parser output may reference *proposed* subjects that don't yet exist — page-stub creation is the reconciler's job, not the parser's. (See §5.3.)
- Conflicting facts (same subject, contradictory claims, both `validity: current`) must have `review_state: contested` until resolved.
- A fact with `confidence: low` must have `review_state: needs-review`. Low-confidence facts are not rendered into wiki prose until reviewed.
- A fact with `derivation: code` has `confidence: medium` cap (no high). When an event-derived fact later corroborates the same claim, derivation upgrades to `hybrid` and the cap lifts.
- When event-derived and code-derived facts on the same subject conflict, the reconciler must not auto-resolve by derivation alone:
  - For `decision` and `alternative-rejected` facts, including their `rationale` fields, event-derived evidence is authoritative about what was decided. A current-code conflict marks the affected behavior fact as `review_state: contested`; it does not automatically supersede the decision fact.
  - For `capability`, `invariant`, and `constraint` facts that describe current behavior, code evidence may supersede or contest event-derived facts only when `code_refs` verify and source chronology indicates the current code changed later.
  - If chronology or intent is unclear, both facts get `review_state: contested` until human review.
- Only facts with `review_state: accepted` may be rendered into normal wiki prose. `contested` facts render only in warning/review sections; `needs-review` facts stay out of wiki body and appear in the review queue / lint report.

### 1.3 Why YAML, not JSON

Human-editable when extraction is wrong. Multi-line claims/rationale read better. Diff-friendly in git.

### 1.4 File format (canonical shape)

One file per subject, at `facts/<kind>s/<ref>.yaml`. **A single YAML document per file**, not multi-document streams (no `---` separators between facts). Multi-document streams have ambiguous tooling support and break with most YAML editors' folding.

Committed fact files are the source of truth. They use this exact shape:

```yaml
# facts/modules/auth.yaml
schema_version: 1
subject:
  kind: module
  ref: auth
generated_at: 2026-04-26T10:00:00Z     # last reconciler write
facts:
  - id: fact_01H...
    type: capability
    claim: "Session tokens are stored server-side in Redis with 24h TTL."
    derivation: event
    sources:
      - kind: pr
        repo: org/app
        number: 1234
        url: https://github.com/org/app/pull/1234
        role: introduced
    code_refs:
      - path: src/auth/session.ts
        symbol: createSession
        lines: "42-88"
        role: implements
    validity: current
    review_state: accepted
    confidence: high
    extracted_at: 2026-04-26T10:00:00Z
    extractor_version: v1
    tags: [redis, session]
  - id: fact_01H...
    type: invariant
    claim: ...
```

**v0.1 storage rules:**
- `schema_version: 1` is required.
- The file path must match the header: `facts/<kind>s/<ref>.yaml`.
- Stored fact items **must not** repeat `subject`; loaders attach the file-level subject in memory.
- Parser candidates and review candidates **must** include `subject`, because they may not yet have a file.
- Required fact-item keys: `id`, `type`, `claim`, `derivation`, `sources`, `validity`, `review_state`, `confidence`, `extracted_at`, `extractor_version`, `tags`.
- Optional fact-item keys: `rationale`, `code_refs`, `supersedes`, `superseded_by`.
- Empty optional fields are omitted on write, except `superseded_by` is required and non-empty when `validity: superseded`.
- `tags` is always present; use `[]` when there are no tags.
- YAML writer preserves block scalars for multi-sentence `rationale` and long `quote` values.

**Fact-item key order** (required for clean diffs):

1. `id`
2. `type`
3. `claim`
4. `rationale`
5. `derivation`
6. `sources`
7. `code_refs`
8. `validity`
9. `review_state`
10. `supersedes`
11. `superseded_by`
12. `confidence`
13. `extracted_at`
14. `extractor_version`
15. `tags`

**Sort order** (deterministic — required for clean diffs):

1. `validity`: `current` → `historical` → `superseded`
2. `type`: alphabetical
3. `extracted_at`: ascending (oldest first within a type)
4. `id`: ascending (tiebreaker)

The reconciler is responsible for emitting facts in this order on every write. Hand-edits by humans get re-sorted on next reconciler pass — diff churn is acceptable since hand-edits are rare.

**Why subject-level header at top:** lets a human grep one file and immediately know what subject they're in, without having to open the wiki page in parallel. `generated_at` at file level is the freshness marker for the file as a whole; per-fact `extracted_at` is per-fact provenance.

---

## 2. Wiki page templates

All pages share a header. Page bodies aggregate facts — they are *views* over the fact layer, not free-form prose.

### 2.1 Common header

```markdown
---
slug: auth
kind: module                           # module | decision | feature | concept
title: Auth
status: active                         # active | beta | deprecated | archived | removed
last_compiled: 2026-04-26
fact_count: 23
fact_derivation: { event: 18, code: 4, hybrid: 1, human: 0 }
owners: [@alice, @bob]                 # extracted from CODEOWNERS + PR review patterns
---
```

Allowed `status` values for all page kinds:

- `active` — describes a current module, decision, feature, or concept.
- `beta` — current but explicitly unstable or experimental.
- `deprecated` — still present but discouraged; must be backed by a current `type: deprecation` fact.
- `archived` — retained for institutional history, not expected to change.
- `removed` — no longer present in current code/product; page remains as historical record.

### 2.1.1 Visual marker for code-derived sections

Sections whose facts are predominantly `derivation: code` (no event backing) get a small italic preface so readers know the difference between *institutional memory* and *reverse-engineered description*:

```markdown
## Current shape
> *Inferred from source code; no recorded discussion found in events.*

- Stores session tokens in Redis... [^f_07a]
```

Facts of `derivation: hybrid` or `derivation: event` need no marker — they are the default.

### 2.2 Module page (`wiki/modules/<slug>.md`)

```markdown
# {{title}}

## What it is
{{1–2 paragraphs synthesizing facts of type=capability for this subject.}}

## Current shape
{{Aggregation of capability + constraint facts. Bullet list ok.}}
- Stores session tokens in Redis with 24h TTL [^f_01a, ^f_02b]
- Exposes `/auth/login`, `/auth/refresh`, `/auth/logout` [^f_03c]

## Invariants
{{type=invariant facts. These are the load-bearing assumptions. Breaking one needs a decision page.}}

## Evolution
{{Chronological synthesis from supersedes/superseded_by chains. NOT a PR list.
Format: "Originally X. Changed to Y when Z. Now W."}}

## Related decisions
{{Links to decisions/*.md whose subject touches this module.}}

## Owners
{{From CODEOWNERS + review-frequency signals.}}

## Citations
[^f_01a]: fact_01a — PR #123, PR #456 (reinforced)
[^f_02b]: fact_02b — commit abc123
```

### 2.3 Decision page (`wiki/decisions/<slug>.md`) — ADR-flavored

```markdown
# Decision: {{title}}

## Context
{{Synthesized from facts of type=constraint and the issue/discussion sources
that triggered the decision.}}

## Decision
{{The chosen approach. One primary fact of type=decision with validity=current,
plus optional supporting decision/constraint facts.}}

## Alternatives considered
{{Each = one fact of type=alternative-rejected. Format:
- **Option X** — rejected because Y. (^f_xx)
Mining target: closed PRs, review threads, linked issues.}}

## Consequences
{{Downstream facts that flow from this decision: invariants introduced,
constraints accepted, follow-up migrations.}}

## Revisited
{{If superseded: link to the fact that supersedes, and the decision page
that owns the new direction. Decisions are never deleted, only superseded.}}

## Citations
[^...]
```

### 2.4 Feature page (`wiki/features/<slug>.md`)

Cross-cutting capability. Lighter than module page.

```markdown
# Feature: {{title}}

## What it does
{{User/system-visible behavior. From capability facts.}}

## Modules involved
{{Links to module pages. Derived from facts whose subject is this feature
but whose source PRs touched files belonging to module X, Y, Z.}}

## Key decisions
{{Links to decision pages.}}

## Status
{{Current frontmatter status plus the facts that justify it. If removed, page stays as historical record.}}

## Citations
```

### 2.5 Concept page (`wiki/concepts/<slug>.md`)

Domain glossary, conventions, project-specific vocabulary.

```markdown
# Concept: {{title}}

## Definition
{{Single sentence. From convention or invariant facts.}}

## How it shows up in the code
{{Optional: pointers to representative files/symbols. Lint verifies these exist.}}

## Related
{{Links.}}

## Citations
```

### 2.6 Forbidden page kinds

If you find yourself wanting to create one of these, stop and ask why:
- `prs/<n>.md` — that's a summary, not a wiki entry
- `commits/<sha>.md` — same
- `changelog.md`, `releases/<v>.md` — out of scope (different product)
- `contributors/<name>.md` — ownership belongs in module headers, not as standalone pages

---

## 3. Index and log

### 3.1 `wiki/index.md`

Catalog organized by `kind` then alphabetical. Auto-generated from page frontmatter. Includes:
- Counts per kind
- Pages with `status: deprecated` segregated at the bottom
- Pages with unresolved `contested` facts flagged with ⚠
- Pages with `needs-review` facts flagged separately from contested facts
- Pages with stale `code_refs`
- Pages whose code-derived fact ratio exceeds `thresholds.max_code_ratio`

Hand-edits not allowed — regenerated each compile.

### 3.2 `wiki/log.md`

Append-only. One line per ingest run:

```
2026-04-26T10:00Z  ingest  events=42 facts_added=87 facts_revised=12 contested=2 pages_touched=15
2026-04-26T11:00Z  query   "why not jwt?"  → decisions/session-storage.md  satisfied=true
2026-04-26T12:00Z  lint    stale_refs=3 broken_citations=0 contradictions=2
```

The log is for the agent (so it knows what's been done) and for humans auditing the wiki's history.

---

## 4. Citation format

In wiki body: footnote-style `[^f_<ulid>]`. Footnotes at page bottom resolve to fact id + a human-readable source list rendered from the fact's structured `sources[]`.

**No custom ref grammar.** Source identity is encoded in the structured fields of each `source` record (see §1.1). The wiki rendering layer formats them into human-readable strings using GitHub-native conventions (`org/app#1234`, `org/app@abc123f`, etc.) — but the storage format is structured, not stringly-typed. This avoids both:

- Inventing custom syntax (the old `!` for issues, `?` for discussions) that humans don't recognize.
- Conflating storage with rendering — GitLab MRs, Gitea PRs, etc. can use the same schema with different display formatting.

**Rendering examples** (compiler-generated, not stored):

```markdown
[^f_01H...]: fact_01H... — org/app#1234 (introduced),
            org/app@abc123f (reinforced),
            "session must be revocable" — @alice in org/app#1234 review
```

When events are inaccessible (per [PRODUCT_SPEC.md](PRODUCT_SPEC.md) Auditability section), the structured fields and the rendered string both remain. Only the URL link target may break. Provenance is preserved; live navigation is not guaranteed.

---

## 5. Pipeline contracts

```
events  →  parser  →  facts  →  compiler  →  wiki pages  →  linter
  (5.1)     (5.2)     (5.3)      (5.4)         (5.5)         (5.6)
```

### 5.1 Event fetcher
- Pulls via `gh` CLI / git. Caches under `events/cache/` (gitignored).
- Output: normalized event records (PR, commit, issue, discussion; review comments are nested evidence in v0.1).
- No interpretation here. Just retrieval + normalization.

#### 5.1.1 Normalized event schema (v0.1)

Normalized events are stored as newline-delimited JSON at:

```text
events/cache/<host>/<owner>/<repo>/events.ndjson
```

Each line is one UTF-8 JSON object with `schema_version: 1`. The fetcher may also cache raw API responses under `events/cache/.../raw/`, but downstream stages consume only `events.ndjson`.

**Parse units in v0.1:**
- `pull_request` is the primary event. It nests PR comments, review comments, linked issues, commits, and changed files.
- `commit` is used only for commits not reachable from a normalized PR.
- `issue` and `discussion` are parsed only when they are not linked to a normalized PR or when they carry design/RFC labels.
- Review comments are not top-level parse units in v0.1; they appear in `comments[]` and become fact `sources[].kind: review-comment`.

Canonical PR event:

```json
{
  "schema_version": 1,
  "event_id": "github:org/app:pull_request:1234",
  "kind": "pull_request",
  "repo": "org/app",
  "provider": "github",
  "host": "github.com",
  "number": 1234,
  "url": "https://github.com/org/app/pull/1234",
  "title": "Use Redis-backed sessions",
  "body": "Problem, proposal, alternatives...",
  "state": "merged",
  "author": "@alice",
  "labels": ["design", "auth"],
  "created_at": "2026-04-20T10:00:00Z",
  "updated_at": "2026-04-21T10:00:00Z",
  "closed_at": "2026-04-21T10:00:00Z",
  "merged_at": "2026-04-21T10:00:00Z",
  "base_branch": "main",
  "head_branch": "alice/redis-sessions",
  "merge_commit_sha": "abc123",
  "linked_issues": [
    {
      "repo": "org/app",
      "number": 42,
      "url": "https://github.com/org/app/issues/42",
      "title": "Sessions must be revocable",
      "body": "JWT logout is not immediate.",
      "state": "closed"
    }
  ],
  "comments": [
    {
      "kind": "review-comment",
      "id": "RC_kwDO...",
      "url": "https://github.com/org/app/pull/1234#discussion_r567890",
      "author": "@bob",
      "body": "We need server-side revocation.",
      "created_at": "2026-04-20T12:00:00Z",
      "updated_at": "2026-04-20T12:00:00Z",
      "path": "src/auth/session.ts",
      "lines": "42-48",
      "commit_sha": "def456"
    }
  ],
  "commits": [
    {
      "sha": "def456",
      "url": "https://github.com/org/app/commit/def456",
      "author": "@alice",
      "authored_at": "2026-04-20T11:00:00Z",
      "message": "Store sessions in Redis"
    }
  ],
  "files": [
    {
      "path": "src/auth/session.ts",
      "previous_path": null,
      "status": "modified",
      "additions": 42,
      "deletions": 10,
      "patch": "@@ -1,6 +1,8 @@...",
      "patch_truncated": false
    }
  ],
  "diff_truncated": false,
  "fetched_at": "2026-04-26T10:00:00Z",
  "content_hash": "sha256:..."
}
```

Canonical commit event:

```json
{
  "schema_version": 1,
  "event_id": "github:org/app:commit:abc123",
  "kind": "commit",
  "repo": "org/app",
  "provider": "github",
  "host": "github.com",
  "sha": "abc123",
  "url": "https://github.com/org/app/commit/abc123",
  "author": "@alice",
  "authored_at": "2026-04-20T11:00:00Z",
  "message": "Store sessions in Redis",
  "files": [],
  "fetched_at": "2026-04-26T10:00:00Z",
  "content_hash": "sha256:..."
}
```

Canonical issue/discussion events use the same envelope and include `number`, `title`, `body`, `state`, `author`, `labels`, `comments`, `created_at`, `updated_at`, `closed_at`, `url`, `fetched_at`, and `content_hash`.

**Normalization rules:**
- Timestamps are UTC ISO-8601 strings.
- GitHub users are stored as `"@login"` when known.
- Missing optional scalar values are `null`; missing optional arrays are `[]`.
- `content_hash` is computed from the normalized event with `fetched_at` removed.
- If a patch is too large, set `patch_truncated: true`, keep the first configured bytes, and set `diff_truncated: true` on the event.
- Downstream tools must treat `event_id` as stable identity and `content_hash` as change detection.

### 5.2 Parser (event → fact candidates)

LLM call per event. Stateless w.r.t. other events, but **not** stateless w.r.t. the existing wiki — receiving wiki context is what prevents subject-naming drift (`auth` vs `authentication` vs `session-auth`).

**Inputs:**
- Event payload: PR title + body + linked issues + **all review comments** + the diff.
- **Existing subject summaries** (compact): `{ slug, kind, one_line_description, top_3_facts }` for every existing wiki page. ~50–500 tokens per subject. Cap total context; if too large, narrow to subjects whose tags overlap touched files / paths in the diff.
- **Code access:** bounded. May read full content of changed files + ±50 lines of context for definitions referenced in the diff. **Forbidden:** crawling the rest of the repo (that's §5.2.5's fallback path, gated by triggers).

**Outputs:**
- `candidate_facts[]` — full fact records minus `id`, with parser's best guess for `subject`. May reference proposed subjects.
- `candidate_subjects[]` — proposed new subjects the parser didn't find in the existing summaries: `{ proposed_slug, kind, one_line_description, rationale }`.
- Per-fact `confidence` scores.

**Parser does NOT:**
- Write to `facts/` directly.
- Decide subject de-duplication / re-routing — that's the reconciler's job.
- Create wiki page stubs.
- Assign `id` (assigned post-reconciliation, ULID at write time).

**Why the existing-subject input matters:** without it, two parser runs on different PRs touching the same module will independently invent `auth` and `authentication`, creating synonym pollution that the reconciler can only partially clean up. Feeding the parser existing slugs lets it re-use them on first attempt.

**Cost note:** this makes parser context grow with wiki size. For repos with hundreds of subjects, narrow the context per parse (path overlap, tag overlap, recently-touched). Treat full-wiki context as a v0.1 simplification, not a long-term plan.

### 5.2.5 Code-augmentation pass (gap filler) — fallback only

Runs after the parser, before the reconciler. **Disabled by default per subject; activates only when one of these triggers fires:**

- Subject has fewer than `thresholds.min_facts_per_subject` (default: 3) event-derived facts.
- All event-derived facts for this subject are `confidence: low`.
- A required wiki page section would render empty (e.g., module page has no `capability` facts at all).
- Human marks a subject as `needs_augmentation: true`.

When activated:

- **Scope:** prefer subject-scoped reads (files belonging to this module per CODEOWNERS / path heuristics, plus their tests). Repo-wide reads allowed only if subject scope yields nothing — and only with explicit log entry.
- **Output:** code-derived candidate facts with `derivation: code`, `sources[].kind: code`, `confidence` ≤ medium.
- **Mandatory log entry:** `log.md` records (a) which subject, (b) which trigger fired, (c) scope of read (subject / repo-wide), (d) facts produced. This makes silent regression toward "LLM reads repo and writes wiki" auditable.

**Anti-regression guard:** if `code_derivation_ratio = code_facts / total_facts` exceeds `thresholds.max_code_ratio` (default: 0.4) across the whole wiki, lint raises a warning. The product is project memory; if 40%+ of facts are reverse-engineered from code, you've drifted into codebase-explainer territory and should investigate why event ingestion is failing.

### 5.3 Fact reconciler

Owns all decisions about subject identity, fact identity, lineage, and conflict resolution. Parser proposes; reconciler disposes.

**Subject resolution** (consumes parser's `candidate_subjects[]`):
- For each `candidate_subject`, decide:
  - (a) **Re-route** to an existing page when slug/description matches semantically (`auth-middleware` → existing `auth`). Update facts that referenced the proposed slug.
  - (b) **Create stub page** when genuinely new (write minimal `wiki/<kind>s/<slug>.md` + empty `facts/<kind>s/<slug>.yaml`).
  - (c) **Defer** to human review when ambiguous (could be its own subject, could fold into existing) — log to `wiki/log.md` with both options.
- Decisions are logged so subject-graph evolution is auditable.

**Fact reconciliation** (consumes parser's `candidate_facts[]`):
- **Deduplicate:** candidate fact equivalent to existing → merge `sources[]`, bump `extracted_at`, possibly upgrade `derivation` (event + code → hybrid). Do not create new.
- **Supersession:** new fact contradicts existing `validity: current` fact on same subject and supersession is unambiguous (e.g., new fact's source is later and explicitly says "we no longer X") → old fact gets `validity: superseded`, `superseded_by: [new_id]`; new fact gets `supersedes: [old_id]`.
- **Contention:** contradictory facts without clear supersession → both get `review_state: contested`, surfaced via index.
- **Assign ids:** ULIDs assigned at write time (ensures monotonic id order matches creation order).

**Review queue output:**
- Ambiguous subject resolutions, `review_state: contested` facts, and `review_state: needs-review` facts are emitted to `reviews/pending.yaml`.
- Queue items include the affected subject, fact ids or temporary candidate ids, why review is required, available choices, and the reconciler's recommendation.
- Items in the review queue are not rendered into normal wiki prose until accepted.

#### 5.3.1 Review queue schema (v0.1)

`reviews/pending.yaml` is committed operational state. It contains only unresolved items; resolved items are removed on the next reconciler run and their resolution is appended to `wiki/log.md`.

```yaml
schema_version: 1
generated_at: 2026-04-26T10:00:00Z
items:
  - id: review_01H...
    type: fact-contested
    severity: blocking                  # blocking | warning
    subject:
      kind: module
      ref: auth
    facts:
      - id: fact_01H...
        file: facts/modules/auth.yaml
      - id: fact_01H...
        file: facts/modules/auth.yaml
    candidate_facts:
      - temp_id: cand_01H...
        subject:
          kind: module
          ref: auth
        type: capability
        claim: "Session tokens are stored as JWTs."
        sources:
          - kind: pr
            repo: org/app
            number: 1111
            url: https://github.com/org/app/pull/1111
            role: introduced
    candidate_subjects: []
    reason: "Current accepted facts disagree about whether sessions are Redis-backed or JWT-backed."
    evidence:
      - source:
          kind: pr
          repo: org/app
          number: 1234
          url: https://github.com/org/app/pull/1234
        quote: "We need server-side revocation."
    options:
      - id: keep_existing
        label: "Keep existing fact current"
        action: keep-fact
        params:
          fact_id: fact_01H...
      - id: accept_candidate
        label: "Accept candidate and supersede existing"
        action: accept-candidate
        params:
          candidate_fact_temp_id: cand_01H...
          supersedes: [fact_01H...]
      - id: mark_historical
        label: "Mark existing fact historical"
        action: update-fact
        params:
          fact_id: fact_01H...
          validity: historical
    recommendation: keep_existing
    created_at: 2026-04-26T10:00:00Z
```

Allowed `type` values:

- `subject-ambiguous`
- `subject-duplicate`
- `fact-contested`
- `fact-needs-review`
- `stale-code-ref`
- `zero-fact-subject`

Allowed `action` values:

- `keep-fact`
- `accept-candidate`
- `reject-candidate`
- `merge-subject`
- `create-subject`
- `update-fact`
- `delete-stub`
- `defer`

`blocking` items prevent the publish step inside `/git-notes compile` or the publish route under `/git-notes`; `warning` items do not block publish but are reported.

**Output guarantees** (the §1.2 invariants are reconciler's responsibility, not parser's):
- Every committed fact has a resolved `subject.ref` pointing to an existing wiki page.
- No `validity: current` fact has `superseded_by` populated.
- No fact is committed without `sources[]`.

This separation is what makes parallel parser runs safe: parsers can independently propose subjects without coordination because the reconciler is the single serialization point.

### 5.4 Compiler (facts → page render)

Per page, six steps:

1. **Load** all committed facts where `subject.ref == page.slug`. All `validity` values and all `review_state` values are loaded; only accepted facts flow into normal synthesis.
2. **Bucket** facts by template section (capability → "Current shape", invariant → "Invariants", supersedes-chain → "Evolution", ownership → frontmatter).
3. **Mechanical render** (no LLM): citations footer, owners, frontmatter counts, alternatives bullet list, supersession chain — pure templating.
4. **Synthesis render** (LLM): the prose sections ("What it is", "Evolution narrative"). **The LLM's only input is accepted facts from the bucket. No PR text, no source code, no event archive.** Constraint: every sentence in the prose must trace to a fact id; the LLM is a re-writer of facts into prose, not a generator of new claims.
5. **Verify** (optional, for grounding): if a fact references a specific symbol or file, `grep` to confirm it still exists. Mismatch → mark fact as stale (do not delete; surface in lint).
6. **Diff + write**: compare against previous page version, write file, append summary to `log.md`.

**Review-state rendering policy:**
- `review_state: accepted` facts can appear in normal prose and structured sections.
- `review_state: contested` facts appear only in a generated "Needs Review" / warning block and in `wiki/index.md`; they are not used as premises for normal prose.
- `review_state: needs-review` facts are not rendered into page body. They appear in lint output and the review queue until accepted or rejected.

**Code access:** none in step 4 (synthesis). Read-only `grep`-style lookups in step 5 (verification only). The compiler must never look at PRs or full source files — those are the parser's domain. This boundary is what keeps the wiki a synthesis of project memory, not a re-derivation from code.

### 5.5 Page writer
- Writes to `wiki/<kind>s/<slug>.md`. Diffs against previous version.
- Regenerates `index.md`.
- Appends to `log.md`.

### 5.6 Linter (the code-aware audit)

**Code access:** read-only, verification only. Linter may grep, read files, parse symbols. May *not* generate facts or modify wiki content beyond formatting fixes.

Checks per page:
- Every fact's `sources[]` entries pass schema validation (required fields per `kind`, parseable URL).
- Every fact's `subject.ref` resolves to a page.
- No `validity: current` fact has `superseded_by` populated.
- No `validity: superseded` fact has empty `superseded_by`.
- No `confidence: low` fact lacks `review_state: needs-review`.
- No page has zero facts (orphan page).
- No `code_refs` entry references a path/symbol that no longer exists in the repo (stale fact — surface, do not auto-delete).
- No fact with `review_state: contested` older than `thresholds.stale_review_days` (escalate to human).
- No fact with `review_state: needs-review` older than `thresholds.stale_review_days` (escalate to human).
- Every `contested` / `needs-review` fact is represented in `reviews/pending.yaml`.
- Wiki-wide code-derivation ratio under `thresholds.max_code_ratio` (see §5.2.5).
- Every page reachable from `index.md`.

Lint failures are surfaced; lint does not auto-fix beyond formatting.

---

### 5.7 Code access policy (cross-cutting)

| Stage | Reads code? | What it may read | What it may not read |
|---|---|---|---|
| Event fetcher | no | — | — |
| Parser | yes, bounded | files in the diff + ±50 lines context | rest of the repo |
| Code-augmentation (5.2.5) | yes, **fallback only** | subject-scoped files first; repo-wide if scope empty | activated by trigger only, not by default |
| Reconciler | no | only facts | code, events |
| Compiler — synthesis | **no** | only facts | code, PRs, events |
| Compiler — verify | yes, lookup-only | grep for cited symbols/files | nothing else |
| Linter | yes, lookup-only | grep / parse for cited refs | nothing else |

**Default mode:** events are primary input. Code is consulted only at parser (to interpret a specific change) and at lint (to verify references).

**Fallback mode:** when event coverage is insufficient (sparse history, squash-merged repos, inherited codebases), §5.2.5 may read code at repo scope to fill gaps. Code-derived facts are visually marked in the wiki, capped at medium confidence, and logged for audit.

**Anti-regression guard:** wiki-wide ratio of code-derived facts is monitored. Above `thresholds.max_code_ratio` (default 0.4), lint warns — at that point the product has drifted toward codebase-explainer and event ingestion needs investigation.

**Still forbidden:** the *compiler synthesis* stage may never read code or events directly. All input must flow through the fact layer. This is the boundary that prevents "LLM reads repo, writes prose" from sneaking back in via the rendering step.

---

## 6. Storage layout

```
git-notes/
├── PRODUCT_SPEC.md
├── TECH_SPEC.md
├── git-notes.yaml                    # v0.1 project config
├── facts/                            # IR layer. YAML. The source of truth.
│   ├── modules/
│   │   └── auth.yaml                 # all facts with subject.kind=module, ref=auth
│   ├── decisions/
│   ├── features/
│   └── concepts/
├── wiki/                             # Compiled output. Markdown. Human-readable.
│   ├── index.md
│   ├── log.md
│   ├── modules/
│   ├── decisions/
│   ├── features/
│   └── concepts/
├── reviews/
│   └── pending.yaml                  # generated human-review queue
└── events/
    └── cache/                        # gitignored normalized/raw events
        └── github.com/
            └── org/
                └── app/
                    ├── events.ndjson
                    └── raw/
```

Facts, wiki pages, and pending reviews are committed. The events cache is not. The wiki is the artifact users consume; the review queue is operational state for unresolved facts.

### 6.1 Config file (`git-notes.yaml`)

`git-notes.yaml` is committed and loaded by every `/git-notes` skill invocation. Invocation flags override config values for that invocation only.

```yaml
schema_version: 1
repo:
  provider: github
  host: github.com
  remote: org/app
  local_path: .
  default_branch: main

models:
  parser: gpt-5.2
  compiler: gpt-5.2
  cheap_parser: gpt-5.4-mini

budgets:
  bootstrap_parser_calls: 0            # explicit user override required
  max_tokens_per_event: 60000
  max_patch_bytes_per_file: 20000

thresholds:
  min_facts_per_subject: 3
  max_code_ratio: 0.4
  stale_review_days: 14
  compile_confirm_event_count: 50
  tier1_pr_body_chars: 500
  tier1_min_review_comments: 3
  publish_max_contested: 0
  publish_max_needs_review_ratio: 0.05

parser:
  subject_context_limit: 50
  seed_batch_size: 10
  default_batch_size: 25
  allow_repo_wide_code_augmentation: false

compiler:
  synthesis: llm                       # llm | mechanical
  require_sentence_citations: true
  write_code_inference_preface: true

review:
  interactive: true
  default_action: defer
```

Required top-level keys: `schema_version`, `repo`, `models`, `budgets`, `thresholds`, `parser`, `compiler`, `review`.

Default values are generated by the cheap setup step inside `/git-notes compile` or the setup route under `/git-notes`. Skill invocations fail fast only when an existing config has an unsupported `schema_version`.

---

## 7. Bootstrap (onboarding to a mature repo)

Bootstrapping is the hardest workflow in this product. A 5-year project may have 5 000+ PRs; naively `parse(event)` for each explodes cost and floods the wiki with low-signal facts. Worse, with a cold wiki the parser has no existing subjects to anchor to (§5.2), so the first thousand parses risk inventing duplicate subjects (`auth` vs `authentication` vs `auth-middleware`) that no later cleanup can fully recover.

The flow below is staged to (a) pay LLM cost only where signal is high, (b) avoid synonym pollution during cold start, (c) surface results for human review before publishing.

### 7.1 Phase 0 — Discovery (no LLM, structural)

Build a *skeleton* of subjects from the current code so phase 2 parsers don't run against an empty wiki.

- Scan repo: top-level packages, prominent directories, `README*`, `CODEOWNERS`, language manifests (`package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`).
- Identify candidate subjects:
  - **Modules** — top-level packages / directories with non-trivial test coverage.
  - **Concepts** — terms repeated across README / dir names / CODEOWNERS.
- Write **stub pages + empty fact files** for each subject. No facts yet.
- This is bootstrap working state, not publishable output. Before phase 6, every zero-fact stub must either receive accepted facts, be merged/deleted, or remain only as an item in `reviews/pending.yaml`; publish-time lint still treats zero-fact pages as orphan pages.
- Output shown to user for confirmation before phase 1 starts.

### 7.2 Phase 1 — Event triage (cheap classification, no per-event LLM)

- Pull all PRs / issues / key commits via `gh` and `git`.
- Classify into tiers using heuristics:
  - **Tier 1 — high signal:** PR body longer than `thresholds.tier1_pr_body_chars`, has linked issues, has at least `thresholds.tier1_min_review_comments` review comments, labels like `RFC` / `design` / `breaking`, large or non-trivial diff.
  - **Tier 2 — medium:** non-bot PR, has body, single review pass.
  - **Tier 3 — noise:** bot-authored (renovate, dependabot), pure dependency bumps, sub-20-line typo fixes.
- Output: prioritized queue + tier counts + LLM cost estimate, shown to user before incurring spend.

### 7.3 Phase 2 — Foundational pass (LLM, high-quality)

- **Seed stabilization:** process explicit `RFC` / `design` / `breaking` events, README / architecture-changing PRs, CODEOWNERS-changing PRs, and earliest non-noise merged PRs touching long-lived modules. Use small batches (10–20) with reconciliation between batches. Foundational names and decisions tend to cluster here, but raw PR age alone is not enough signal.
- **Current-state anchor:** process remaining Tier 1 events in reverse chronological order to establish accepted current facts for active subjects. Recent state matters most once the seed subjects exist.
- **Evolution reconstruction:** for subjects with accepted current facts, process older subject-relevant Tier 1 events chronologically to build supersession and evolution chains.
- **Adaptive mini-batching:** default batch size is 25–50 after seed stabilization, but shrink the batch when new-subject rate, near-duplicate rate, or contested-fact rate rises. Each batch runs §5.3 reconciliation before the next batch's parsers receive context.
- **Quality gate:** Phase 2 is not complete until core-subject coverage, subject duplication, contested facts, and source diversity are below configured thresholds. If the gate fails, expand Tier 1 selection or ask for human review before Phase 3.

### 7.4 Phase 3 — Long-tail recall pass (optional, review-gated)

- Tier 2 is an optional recall pass. It exists to reduce missed evidence, not to lower the quality bar for published wiki content.
- A cheaper / smaller model may be used for candidate extraction only. New facts from this phase default to `confidence: medium` at most and are review-gated unless corroborated by accepted facts.
- Phase 3 may automatically reinforce existing accepted facts by adding sources, because this increases provenance without creating new claims.
- New `decision`, `alternative-rejected`, `constraint`, supersession, or subject proposals from Phase 3 require human review or re-processing with the Phase 2 extraction profile before they can enter normal wiki prose.
- Phase 3 must not automatically supersede Phase 2 facts or create new subjects.
- Tier 3 is skipped by default. It may only reinforce existing facts or produce a narrow dependency/convention fact when the signal is explicit (e.g. "Renovate owns routine dependency updates"). It must not produce period-summary facts unless they attach to an accepted dependency or convention.

### 7.5 Phase 4 — Code augmentation for gaps

- Run §5.2.5 gap-filler against subjects still under `thresholds.min_facts_per_subject`.
- Code-derived facts marked accordingly (medium-confidence cap, italic preface in wiki section per §2.1.1).

### 7.6 Phase 5 — Human review pass

- Reconciler emits review queue (`reviews/pending.yaml`):
  - `review_state: contested` facts
  - `review_state: needs-review` (low-confidence) facts
  - Near-duplicate subjects flagged for merge
  - Stale `code_refs`
- The review route under `/git-notes` walks the human through resolutions.
- Wiki **not published** until queue is below threshold (default: zero contested, < 5% needs-review).

### 7.7 Phase 6 — Compile + publish

- Run §5.4 compiler over reviewed facts.
- First wiki commit lands.
- Subsequent runs are incremental (see §7.10).

### 7.8 Skill invocation behavior

v0.1 exposes only two public skill invocations:

```
/git-notes compile     # incremental sync; auto-setup; publish when review/lint gates pass
/git-notes             # state-aware dashboard and routed workflows
```

There is no required shell binary and no separate public `init`, `triage`, `bootstrap`, `review`, `publish`, `ingest`, `lint`, or `status` invocation. Those names describe internal phases or routes selected by the no-arg `/git-notes` entry point.

Common invocation flags:

- `--config <path>` — load config from a non-default path.
- `--repo <owner/repo>` — override `repo.remote`.
- `--since <iso8601|last>` — lower bound for `/git-notes compile`.
- `--subjects <list>` — comma-separated subject refs for partial rebuild or review routing under `/git-notes`.
- `--budget <n>` — maximum parser LLM calls for this run.
- `--dry-run` — print planned writes and costs, write nothing outside `events/cache/`.
- `--auto` — non-interactive mode; fail instead of prompting when confirmation is required.
- `--json` — machine-readable response output.
- `--force` — allow the setup route to overwrite an existing generated config.

Failure categories:

- `success` — completed requested invocation.
- `gate-failed` — lint/review/publish gate failed.
- `invalid-request` — invalid skill invocation or invalid config.
- `fetch-error` — provider/fetch error.
- `processing-error` — LLM/parser/reconciler error after retries.

Invocation contracts:

| Invocation | Reads | Writes | LLM? | Publish gate |
|---|---|---|---|---|
| `/git-notes compile` | config, target repo, provider events since last sync, existing facts/wiki/reviews, bounded code refs | setup files if missing, event cache, facts, `reviews/pending.yaml`, `wiki/log.md`, and wiki pages if gates pass | yes for parsed events; optional compiler LLM | yes |
| `/git-notes` | config if present, target repo, facts/wiki/reviews, event cache | route-dependent: setup files, review resolutions, bootstrap/rebuild facts, lint/status response, optional publish output | route-dependent; bootstrap/rebuild yes | only when routed to publish |

Interactive behavior:

- `/git-notes compile` is the only invocation expected to run unattended. It confirms before processing unusually many new events, unless `--auto` and a sufficient `--budget` are present.
- First-time bootstrap, re-bootstrap, partial rebuild, and any route that can incur meaningful LLM cost must show event count and estimated parser/compiler call count before the first LLM call unless `--auto` and `--budget > 0` are both present.
- The first-time bootstrap route defaults to `--budget=0`; the user must pass a positive budget.
- The publish step fails when blocking review items exist, when contested facts exceed `publish_max_contested`, or when needs-review ratio exceeds `publish_max_needs_review_ratio`.
- `--dry-run` still validates config and may refresh event cache; it must not change facts, wiki pages, or reviews.
- `--json` response includes `invocation`, `started_at`, `finished_at`, `writes`, `counts`, `warnings`, and `errors`.

### 7.9 Synonym pollution mitigations (specific to bootstrap)

Cold-start risk: parser invents 5 names for one concept. Three defenses, layered:

1. **Phase 0 skeleton** (§7.1) — parsers always have structural subjects to anchor to from the very first event.
2. **Mid-batch reconciliation** (§7.3) — parser context refreshes every 25–50 events, so duplicates stop accumulating.
3. **Post-bootstrap consolidation** — reconciler-only pass after phase 4 that computes semantic similarity over slugs + one-line descriptions and proposes merges into the review queue.

### 7.10 Re-bootstrap and incremental sync

- **Incremental** (`/git-notes compile --since=<ts|last>`): the normal path after onboarding. Only new events. Cheap. Same pipeline; triage is an internal cheap step.
- **Re-bootstrap** (`/git-notes`, user asks to rebuild from scratch): full re-derivation. Needed when fact schema changes, when extractor version bumps significantly, or when a human-curated fact set should be regenerated from scratch. Expensive — confirm with user.
- **Partial rebuild** (`/git-notes --subjects=auth,billing`, user asks to rebuild those subjects): re-derive only specific subjects. Useful when one subject's facts are visibly stale or when a CODEOWNERS shift surfaces missed events.

### 7.11 Budget guardrails

- Cost estimate shown before phases 2/3/4. User confirms before LLM calls fire.
- `--budget=N` caps total parser calls; if exceeded, lower-tier events deferred.
- Per-batch cost rolling logged to `wiki/log.md` so cost overruns are visible mid-run.
- Default budget for first bootstrap: **0** (forced explicit choice). No silent five-figure bills.

---

## 8. MVP test matrix

The first implementation is not v0.1-complete until these tests pass. Fixtures should live under `tests/fixtures/` and use tiny synthetic repos/events. CI tests must use fake provider responses and a deterministic parser/compiler stub; they must not call GitHub or an LLM service.

| Area | Test | Fixture | Expected result |
|---|---|---|---|
| Config | Load default config | `config/minimal/git-notes.yaml` | All defaults parse; unsupported `schema_version` fails with `invalid-request` |
| Event normalization | Normalize PR with linked issue, review comment, and diff | `events/pr-auth-redis.json` | Emits one `pull_request` event with stable `event_id` and `content_hash` |
| Event normalization | Truncate oversized patch | `events/pr-large-diff.json` | File has `patch_truncated: true`; event has `diff_truncated: true` |
| Fact storage | Read/write canonical fact file | `facts/modules/auth.yaml` | Round-trip preserves facts, strips item-level `subject`, applies key order |
| Fact storage | Sort facts deterministically | mixed current/historical/superseded facts | Output order follows §1.4 sort order |
| Schema lint | Reject invalid fact invariants | current fact with `superseded_by` | Lint fails with file path and fact id |
| Source lint | Validate source requirements | one PR source missing `repo` or `number` | Lint fails before compile |
| Reconciler | Deduplicate equivalent candidate | existing Redis session fact plus reinforcing PR | Merges source; does not create new fact id |
| Reconciler | Supersede explicit replacement | candidate says "we no longer use JWT" with later source | Old fact becomes `superseded`; new fact has `supersedes` |
| Reconciler | Contest unclear contradiction | Redis fact vs JWT fact without explicit replacement | Both facts or candidate item appear in `reviews/pending.yaml` |
| Review queue | Emit subject ambiguity | candidate `auth-middleware` near existing `auth` | `subject-ambiguous` item with `merge-subject` and `create-subject` options |
| Review route | Accept candidate | pending `fact-needs-review` item | Candidate becomes accepted fact; item removed; log entry written |
| Compiler | Render accepted facts only | page with accepted, contested, and needs-review facts | Accepted in prose; contested in warning block; needs-review absent |
| Citations | Render structured source list | fact with PR, commit, review comment | Footnote uses GitHub-native display strings and fact id |
| Index | Flag health states | stale code ref, contested fact, high code ratio | `wiki/index.md` flags each state |
| Linter | Detect stale code ref | missing file/symbol | Lint reports stale ref; fact is not deleted |
| Skill invocation | `/git-notes` first-time bootstrap with `--budget=0` | initialized project | Fails before LLM call with actionable message |
| Skill invocation | `/git-notes compile --dry-run` write safety | bootstrap fixture | Reports planned writes; facts/wiki/reviews unchanged |
| Integration | Minimal end-to-end publish | one PR event introducing one module fact | Produces canonical fact file, module page, index, log, and clean lint |

Minimum skill-mode validation scenarios:

```text
/git-notes --config tests/fixtures/e2e/git-notes.yaml --json
/git-notes compile --config tests/fixtures/e2e/git-notes.yaml --since=last --dry-run --json
/git-notes --config tests/fixtures/e2e/git-notes.yaml --budget=1 --auto --json
/git-notes compile --config tests/fixtures/e2e/git-notes.yaml --auto --json
```

---

## 9. Open questions deferred to v0.2

- LLM prompt design for the parser (separate doc).
- Multi-language repos: do concept pages need per-language sections?
- Web UI for resolving review queue items.
- Incremental vs. full recompile triggers (when does an edited fact require a full recompile of related pages?).
- Cheaper-model selection for Tier 2 long-tail pass — quality threshold to validate it's not producing junk facts.
- Cost telemetry: per-phase token counts in `log.md` vs. separate `costs.yaml`.
