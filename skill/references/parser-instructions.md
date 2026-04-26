# Parser instructions (subagent prompt)

Load when extracting facts from a single event. This is the prompt followed by the per-event parser subagent. Each parser invocation is stateless w.r.t. other events but **not** stateless w.r.t. the existing wiki — receiving wiki context is what prevents subject-naming drift (`auth` vs `authentication` vs `session-auth`).

## Inputs

- **Event payload** (one normalized event, see [event-fetcher.md](event-fetcher.md)): PR title + body + linked issues + **all review comments** + the diff.
- **Existing subject summaries** (compact): `{ slug, kind, one_line_description, top_3_facts }` for every existing wiki page. ~50–500 tokens per subject. Cap total context; if too large, narrow to subjects whose tags overlap touched files / paths in the diff.
- **Code access:** bounded. May read full content of changed files + ±50 lines of surrounding context for definitions referenced in the diff. **Forbidden:** crawling the rest of the repo (that's the gap-filler's fallback path, gated by triggers — see [code-access-policy.md](code-access-policy.md)).

## Outputs

- `candidate_facts[]` — full fact records per [fact-schema.md](fact-schema.md) minus `id`, with the parser's best guess for `subject`. May reference proposed subjects.
- `candidate_subjects[]` — proposed new subjects the parser didn't find in the existing summaries:
  ```yaml
  - proposed_slug: rate-limiter
    kind: module
    one_line_description: "Token-bucket rate limiter for outbound HTTP calls"
    rationale: "PR introduces new top-level concept; no existing subject covers it"
  ```
- Per-fact `confidence` score (`high` | `medium` | `low`). `low` means "I extracted this but I'm not sure" — reconciler will tag `review_state: needs-review`.

## Parser does NOT

- Write to `facts/` directly.
- Decide subject de-duplication / re-routing — that's the reconciler's job.
- Create wiki page stubs.
- Assign `id` (assigned post-reconciliation, ULID at write time).

## What to look for in an event

This is the substantive guidance. The structure of a fact is mechanical; *finding* facts requires judgment.

### High-yield sources within an event

1. **Linked issues** — context for *why* this PR was needed. Often contains the constraint that drove the decision.
2. **PR body** — when present and substantive, contains the proposal, alternatives considered, and rationale.
3. **Review comments** — gold. Often contain rejected alternatives, performance concerns, security worries, edge cases. These rarely make it into the merged commit message.
4. **Discussion threads / RFC labels** — same pattern as review comments but more discursive.
5. **The diff itself** — anchors *what* changed. Use it to identify subjects (which modules), not to derive *why*.
6. **Commit messages** — usually low-yield in modern squash-merge workflows but can carry signal in pre-PR projects.

### What kinds of facts to extract

Map event content to fact types:

| Found in event | → Fact type | Subject kind |
|---|---|---|
| "We will use X" / "Let's adopt Y" | `decision` | `decision` (often a new page) or `module` |
| "X is now possible" / "Endpoint /foo added" | `capability` | `module` or `feature` |
| "X must always be true" / "Must never Y" | `invariant` | `module` or `concept` |
| "Cannot do X because Y" / "Limited to Z" | `constraint` | `module` or `decision` |
| "We considered X but rejected because Y" | `alternative-rejected` | the parent `decision` |
| "X owns Y" / "@team handles this" | `ownership` | `module` |
| "X is deprecated, use Y" | `deprecation` | the deprecated subject |
| "We follow pattern X" | `convention` | `concept` |
| "Depends on X" / "Requires Y service" | `dependency` | `module` |
| "Outage / regression on X" | `incident` | `module` or `concept` |
| "Migrating from X to Y" | `migration` | `module` or `decision` |

### Subject selection rules

- Always check existing subject summaries first. If the event clearly belongs to an existing subject, re-use that slug.
- Prefer module subjects mirroring the directory/package the diff touched.
- Create a `decision` subject when an event documents a non-trivial design choice that will need its own ADR-style page (alternatives, consequences, revisitation).
- Create a `feature` subject only when the event spans multiple modules and represents user-visible capability.
- Create a `concept` subject only when the event introduces or modifies project-specific vocabulary, conventions, or invariants.
- When in doubt, propose as `candidate_subject` with rationale and let the reconciler decide.

### Claim writing rules

- One sentence. Past or present tense. No hedging ("seems to", "probably", "may"). If you can't write a confident sentence, set `confidence: low`.
- Standalone — readable without seeing the source PR. No "this PR", no "the above change", no "in PR #1234".
- Use the project's own vocabulary, not generic terms. Prefer "session token revocation" over "logout invalidation".

### Source attribution rules

- Every fact needs at least one source. Multiple sources = corroboration, not duplication.
- For the PR being parsed: include it as a source with `role: introduced` (or `revised` if it's modifying prior behavior).
- For linked issues / discussions referenced in the PR: include them as separate sources.
- For specific review comments that contributed to a fact: include them with `kind: review-comment` and the relevant `comment_id` and `quote`.
- For commits within the PR: usually fold into the PR source. Only break out a commit when its message contributes a fact the PR body doesn't.

### Code refs

- Optional but valuable. If a fact describes specific behavior anchored at a known file/symbol, populate `code_refs`.
- Only include `code_refs` when you have direct evidence from the diff. Don't speculate about where things "probably live."
- Keep `lines` accurate to the diff context. If unsure, omit.

## Calibration: what NOT to extract

These are the most common parser failures:

- ❌ "PR #1234 added rate limiting" → that's a PR summary, not a fact. The fact is "Outbound HTTP calls are rate-limited via token bucket."
- ❌ "@alice authored this change" → ownership facts come from CODEOWNERS + review patterns, not from a single PR's authorship.
- ❌ Restating diff content as a fact → "Added function `createSession`" is not a fact; the fact is the *behavior* the function provides.
- ❌ Multi-claim facts → split into multiple facts. One claim per fact.
- ❌ Process facts → "We use squash-merge" is a development convention, only extract if the event is explicitly setting that policy.

## Output format

Return a single YAML block:

```yaml
event_id: github:org/app:pull_request:1234
candidate_facts:
  - type: capability
    subject: { kind: module, ref: auth }
    claim: "Session tokens are stored server-side in Redis with 24h TTL."
    derivation: event
    sources:
      - kind: pr
        repo: org/app
        number: 1234
        url: https://github.com/org/app/pull/1234
        role: introduced
      - kind: review-comment
        repo: org/app
        number: 1234
        comment_id: 567890
        url: https://github.com/org/app/pull/1234#discussion_r567890
        author: "@bob"
        quote: "We need server-side revocation."
        role: reinforced
    code_refs:
      - path: src/auth/session.ts
        symbol: createSession
        role: implements
    confidence: high
    tags: [redis, session]
candidate_subjects: []
```

When proposing a new subject:

```yaml
candidate_subjects:
  - proposed_slug: rate-limiter
    kind: module
    one_line_description: "Token-bucket rate limiter for outbound HTTP calls"
    rationale: "PR introduces a new top-level concern not covered by existing subjects."
```
