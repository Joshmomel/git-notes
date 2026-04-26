# Wiki page templates

Load when compiling a wiki page from facts.

All pages share a header. Page bodies aggregate facts — they are *views* over the fact layer, not free-form prose. Structured sections (citations, alternatives lists) are mechanically generated. Synthesis sections are LLM-rendered from facts only — never from PRs, code, or events directly.

## Common header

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

## Visual marker for code-derived sections

Sections whose facts are predominantly `derivation: code` (no event backing) get an italic preface so readers can tell *institutional memory* apart from *reverse-engineered description*:

```markdown
## Current shape
> *Inferred from source code; no recorded discussion found in events.*

- Stores session tokens in Redis... [^f_07a]
```

Facts with `derivation: hybrid` or `event` need no marker — they are the default.

## Module page (`wiki/modules/<slug>.md`)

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

## Decision page (`wiki/decisions/<slug>.md`) — ADR-flavored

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

## Feature page (`wiki/features/<slug>.md`)

Cross-cutting capability. Lighter than a module page.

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

## Concept page (`wiki/concepts/<slug>.md`)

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

## Forbidden page kinds

If you find yourself wanting to create one of these, stop and ask why:

- `wiki/prs/<n>.md` — that's a summary, not a wiki entry
- `wiki/commits/<sha>.md` — same
- `wiki/changelog.md`, `wiki/releases/<v>.md` — out of scope (different product)
- `wiki/contributors/<name>.md` — ownership belongs in module headers, not as standalone pages

## Synthesis prose constraints

When generating prose for "What it is" / "Evolution" / "Context" sections:

- Every sentence must trace back to one or more accepted facts. The LLM is a re-writer of facts into prose, not a generator of new claims.
- Cite facts inline with footnote markers `[^f_<ulid>]`. Multiple facts per sentence is fine.
- No hedging. If facts are uncertain, use the warning/review block, not prose.
- No references to the act of compilation, no "based on the PRs", no "according to the data". The wiki reads as project documentation, not as an audit trail.
