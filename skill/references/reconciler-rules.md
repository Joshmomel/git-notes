# Reconciler rules

Load when running reconciliation between batches, ingesting a single new event, or resolving review queue items.

The reconciler owns all decisions about subject identity, fact identity, lineage, and conflict resolution. **Parser proposes; reconciler disposes.**

This separation is what makes parallel parser runs safe: parsers can independently propose subjects without coordination because the reconciler is the single serialization point.

## Subject resolution (consumes parser's `candidate_subjects[]`)

For each `candidate_subject`, decide:

- **(a) Re-route** to an existing page when slug/description matches semantically (e.g., parser proposed `auth-middleware` but `auth` already covers it). Update facts that referenced the proposed slug.
- **(b) Create stub page** when genuinely new — write minimal `wiki/<kind>s/<slug>.md` + empty `facts/<kind>s/<slug>.yaml`.
- **(c) Defer** to human review when ambiguous (could be its own subject, could fold into existing) — emit a `subject-ambiguous` item to `reviews/pending.yaml` with both options.

Decisions are logged to `wiki/log.md` so subject-graph evolution is auditable.

### Heuristics for re-route vs create-new

- High slug similarity (e.g. `auth` vs `auth-middleware`, `authentication`, `session-auth`) → likely re-route. Embed both descriptions, compare semantically.
- Different `kind` (e.g. existing `auth` module vs proposed `auth-flow` feature) → can coexist; create new.
- Existing subject already has `decision`-type facts and proposed is `concept` → consider create-new for the concept and link.
- When uncertain → defer.

## Fact reconciliation (consumes parser's `candidate_facts[]`)

For each candidate fact, in order:

1. **Deduplicate.** If candidate is equivalent to an existing fact (same subject, same `type`, claim semantically equivalent):
   - Merge `sources[]` into the existing fact (dedupe by source identity).
   - Bump `extracted_at`.
   - Possibly upgrade `derivation` (existing `event` + candidate `code` → `hybrid`).
   - **Do not create a new fact.** Discard the candidate id.

2. **Supersession.** If candidate contradicts an existing `validity: current` fact on the same subject AND supersession is unambiguous:
   - Indicators of unambiguous supersession: candidate's source is later than existing's source AND candidate's source explicitly says "we no longer X" / "deprecated" / "replaced by Y" / similar.
   - Action: existing fact gets `validity: superseded`, `superseded_by: [new_id]`. Candidate gets `supersedes: [old_id]` and is committed.

3. **Contention.** If candidate contradicts an existing `validity: current` fact but supersession is NOT clear:
   - Both facts get `review_state: contested`.
   - Emit a `fact-contested` item to `reviews/pending.yaml`.

4. **New fact.** If no equivalence and no contradiction:
   - Assign ULID `id` at write time.
   - `review_state: needs-review` if `confidence: low`, else `accepted`.
   - Append to the subject's fact file.

## Conflict resolution between event-derived and code-derived facts

Do **not** auto-resolve by derivation alone. Apply these rules:

- **`decision` and `alternative-rejected` facts (and their `rationale` fields):** event-derived evidence is authoritative about what was decided. A current-code conflict marks the affected behavior fact as `review_state: contested`; it does not automatically supersede the decision fact. Decisions are historical events; you can't change a past decision by changing today's code.
- **`capability`, `invariant`, `constraint` facts (current-behavior facts):** code evidence may supersede or contest event-derived facts ONLY when:
  - `code_refs` actually verify the conflict (you read the code and it disagrees), AND
  - source chronology indicates the current code changed *later* than the event.
  - Otherwise → both `review_state: contested`.
- **Chronology or intent unclear:** both `review_state: contested` until human review.
- **Override:** a `derivation: human` fact wins over both event-derived and code-derived. That's the human-curation escape hatch.

## ID assignment

ULIDs assigned at write time only. This ensures monotonic id order matches creation order, which simplifies log auditing.

Never re-derive id from content (claims rephrase; ids must be stable).

## Review queue output

Emit to `reviews/pending.yaml` (see [storage-and-config.md](storage-and-config.md) for full schema):

- Ambiguous subject resolutions → `type: subject-ambiguous`
- Near-duplicate subjects detected post-batch → `type: subject-duplicate`
- Contested facts → `type: fact-contested`
- `review_state: needs-review` facts → `type: fact-needs-review`
- Stale `code_refs` (file/symbol no longer exists) → `type: stale-code-ref`
- Phase-0 stub pages still empty → `type: zero-fact-subject`

Each item includes:
- Affected subject
- Fact ids or temporary candidate ids
- Reason for review
- Available actions (`keep-fact`, `accept-candidate`, `reject-candidate`, `merge-subject`, `create-subject`, `update-fact`, `delete-stub`, `defer`)
- Reconciler's recommended action

Items in the review queue are NOT rendered into normal wiki prose until accepted.

## Output guarantees (the schema invariants are reconciler's responsibility)

- Every committed fact has a resolved `subject.ref` pointing to an existing wiki page.
- No `validity: current` fact has `superseded_by` populated.
- No `validity: superseded` fact has empty `superseded_by`.
- No fact is committed without `sources[]`.
- Sort order per [fact-schema.md](fact-schema.md) is applied on every write.

## Post-batch consolidation pass

After a batch of parser outputs is reconciled:

1. Compute semantic similarity over all subject `{ slug, one_line_description }` pairs.
2. For pairs above threshold (default: cosine 0.85 over short embeddings), emit `subject-duplicate` items proposing merge.
3. Update the existing-subject summary used by the next batch's parsers.

This is the third defense against synonym pollution (see SKILL.md "Synonym pollution mitigations" in bootstrap-flow).
