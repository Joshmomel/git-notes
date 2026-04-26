# Compiler instructions

Load when rendering one or more wiki pages from facts (i.e. when reaching the publish step inside `/git-notes compile`, or when the user explicitly asks `/git-notes` to publish without new events).

The compiler converts the fact layer into the wiki layer. It is the **last place where prose is generated** and the place where the boundary between "project memory" and "PR summary" is most easily lost.

## Per-page pipeline (six steps)

1. **Load** all committed facts where `subject.ref == page.slug`. Load all `validity` values and all `review_state` values. Only `accepted` facts flow into normal synthesis.

2. **Bucket** facts by template section (per [page-templates.md](page-templates.md)):
   - `capability` → "Current shape"
   - `invariant` → "Invariants"
   - supersedes-chain → "Evolution"
   - `ownership` → frontmatter
   - `decision` → Decision page primary section
   - `alternative-rejected` → "Alternatives considered"
   - `dependency` / `convention` / etc. → contextual placement per template

3. **Mechanical render (no LLM):** citations footer, owners, frontmatter counts, alternatives bullet list, supersession chain — pure templating from structured fields.

4. **Synthesis render (LLM):** the prose sections ("What it is", "Evolution narrative", "Context").
   - **The LLM's only input is accepted facts from the bucket. No PR text. No source code. No event archive.**
   - Constraint: every sentence in the prose must trace to a fact id.
   - The LLM is a re-writer of facts into prose, not a generator of new claims.

5. **Verify (optional, for grounding):** if a fact has `code_refs`, `grep` to confirm the path/symbol still exists. Mismatch → mark fact as stale (do not delete; surface in lint).

6. **Diff + write:** compare against previous page version, write the page file, append summary to `wiki/log.md`.

## Review-state rendering policy

- `review_state: accepted` facts can appear in normal prose and structured sections.
- `review_state: contested` facts appear ONLY in a generated "Needs Review" / warning block on the page and as flags in `wiki/index.md`. They are not used as premises for normal prose.
- `review_state: needs-review` facts are NOT rendered into the page body. They appear in lint output and in the review queue until accepted or rejected.

## Code access rules (re-stated, because this is where they're most violated)

- **Step 4 (synthesis): NO code reads. NO PR reads. NO event reads.** Only facts.
- **Step 5 (verify): grep-only.** Allowed: confirm a path exists, confirm a symbol exists. Forbidden: read file content to derive new claims.
- See [code-access-policy.md](code-access-policy.md) for the full table.

If you find yourself wanting to read source code or PR text during synthesis to "fill in" prose — STOP. The fact is missing or under-specified. Add a `needs-review` flag and let the next ingest cycle (or human review) populate it. Do not patch over the gap with re-derivation.

## Synthesis prompt structure (when invoking the LLM)

For each prose section:

```
You are rendering the "<section name>" section of a wiki page about <subject>.

The wiki is project memory compiled from git history. Readers want to understand
what this subject is and why it became this way. Write 1–2 paragraphs (or as
specified by the template) using the facts below.

Constraints:
- Every sentence must reference one or more fact ids via inline footnote
  markers like [^f_01H...]. Multiple facts per sentence is fine.
- Use the project's own vocabulary (visible in the facts).
- No hedging. No "based on the data". No "according to PRs". The wiki reads
  as documentation, not as an audit report.
- Do not introduce claims not present in the facts. If a fact is missing, the
  sentence is missing.

Facts (accepted only):
<YAML dump of accepted facts for this section, including id, claim, rationale, sources>

Output: markdown for this section only. Do not output frontmatter or other sections.
```

The footnote markers will be resolved into the citation footer by the mechanical render step (3).

## Mechanical render: citations footer

For each fact id referenced in the page body, emit a footnote:

```markdown
[^f_01H...]: fact_01H... — org/app#1234 (introduced),
            org/app@abc123f (reinforced),
            "session must be revocable" — @alice in org/app#1234 review
```

The display string is rendered from the structured `sources[]` per [citation-format.md](citation-format.md). When events are inaccessible, the display string still works as a provenance marker; only URL navigation breaks.

## Mechanical render: index regeneration

After all pages are written, regenerate `wiki/index.md` per [index-and-log.md](index-and-log.md). The index is auto-generated; hand-edits are not allowed.

## What the compiler MUST NOT do

- Create wiki pages from PRs (that's a PR summary product).
- Read source code beyond grep-verify in step 5.
- Render `contested` or `needs-review` facts into normal prose.
- Use prior `wiki/<kind>s/<slug>.md` text as input to synthesis (would create circular drift). Synthesize from facts each time; let diff handle change detection.
- Embed structured event metadata into prose. Citations belong in the footer.

## When facts are insufficient for a page

If a subject has accepted facts but a template section ends up empty:

- For optional sections: omit the section.
- For required sections (e.g., a module page with no `capability` facts): do not invent prose and do not use an unsupported `status`. Surface a blocking review/lint item explaining which required fact type is missing; the next bootstrap/augmentation/review pass must add accepted facts or remove/defer the page.

If a subject has zero accepted facts:

- The page is an orphan. Do not publish it. Surface in lint per [linter-checks.md](linter-checks.md).
