# Fact schema

Load when writing, validating, or reasoning about a fact YAML record.

A **fact** is the smallest auditable unit of project understanding. One event yields N facts; one fact may be reinforced by N events. Facts are the IR layer between events (input) and wiki (output).

## Schema (one fact)

This is the logical fact shape used by parser candidates and in-memory reconciler code. Committed fact files are normalized per subject: stored fact items inherit `subject` from the file header and must not repeat it.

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

**Note on `deprecated`:** there is no `status: deprecated` on facts. Deprecation is a *subject* property, not a fact property — it lives on wiki page frontmatter (`status: deprecated`) for modules / features / concepts. A deprecation event produces a fact of `type: deprecation` with `validity: current`; the page it points to flips its frontmatter status.

## Invariants (lint enforces these)

- A fact with `validity: current` and `superseded_by` non-empty is illegal.
- A fact with `validity: superseded` must have `superseded_by` non-empty.
- A fact with zero `sources` is illegal. Provenance is mandatory.
- A fact's `claim` must be readable standalone (no "this PR", no "the above change").
- After reconciliation, every committed fact's `subject.ref` must resolve to a wiki page slug. Parser output may reference *proposed* subjects that don't yet exist — page-stub creation is the reconciler's job.
- Conflicting facts (same subject, contradictory claims, both `validity: current`) must have `review_state: contested` until resolved.
- A fact with `confidence: low` must have `review_state: needs-review`. Low-confidence facts are not rendered until reviewed.
- A fact with `derivation: code` has `confidence: medium` cap (no high). When an event-derived fact later corroborates the same claim, derivation upgrades to `hybrid` and the cap lifts.
- When event-derived and code-derived facts on the same subject conflict, the reconciler must not auto-resolve by derivation alone:
  - For `decision` and `alternative-rejected` facts (and their `rationale` fields), event-derived evidence is authoritative about what was decided. A current-code conflict marks the affected behavior fact as `review_state: contested`; it does not automatically supersede the decision fact.
  - For `capability`, `invariant`, and `constraint` facts that describe current behavior, code evidence may supersede or contest event-derived facts only when `code_refs` verify *and* source chronology indicates the current code changed later.
  - If chronology or intent is unclear, both facts get `review_state: contested` until human review.
- Only facts with `review_state: accepted` may be rendered into normal wiki prose. `contested` facts render only in warning/review sections; `needs-review` facts stay out of wiki body and appear in the review queue / lint report.

## File format (canonical shape)

One file per subject, at `facts/<kind>s/<ref>.yaml`. **A single YAML document per file**, not multi-document streams (no `---` separators between facts).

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

### v0.1 storage rules

- `schema_version: 1` is required.
- The file path must match the header: `facts/<kind>s/<ref>.yaml`.
- Stored fact items **must not** repeat `subject`; loaders attach the file-level subject in memory.
- Parser candidates and review candidates **must** include `subject`, because they may not yet have a file.
- Required fact-item keys: `id`, `type`, `claim`, `derivation`, `sources`, `validity`, `review_state`, `confidence`, `extracted_at`, `extractor_version`, `tags`.
- Optional fact-item keys: `rationale`, `code_refs`, `supersedes`, `superseded_by`.
- Empty optional fields are omitted on write, except `superseded_by` is required and non-empty when `validity: superseded`.
- `tags` is always present; use `[]` when there are no tags.
- YAML writer preserves block scalars for multi-sentence `rationale` and long `quote` values.

### Fact-item key order (required for clean diffs)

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

### Sort order (deterministic — required for clean diffs)

1. `validity`: `current` → `historical` → `superseded`
2. `type`: alphabetical
3. `extracted_at`: ascending (oldest first within a type)
4. `id`: ascending (tiebreaker)

The reconciler is responsible for emitting facts in this order on every write. Hand-edits by humans get re-sorted on next reconciler pass — diff churn is acceptable since hand-edits are rare.

**Why a subject-level header at top:** lets a human grep one file and immediately know what subject they're in. `generated_at` at file level is the freshness marker for the file as a whole; per-fact `extracted_at` is per-fact provenance.

## Why YAML, not JSON

Human-editable when extraction is wrong. Multi-line claims/rationale read better. Diff-friendly in git.
