# Code access policy

Load whenever about to read source code as part of any phase. This is the most easily violated constraint and the boundary that keeps git-notes a project memory product instead of a codebase explainer.

## The table

| Stage | Reads code? | What it may read | What it may not read |
|---|---|---|---|
| Event fetcher | no | — | — |
| Parser | yes, bounded | files in the diff + ±50 lines context for definitions referenced in the diff | rest of the repo |
| Code-augmentation (gap-filler) | yes, **fallback only** | subject-scoped files first (per CODEOWNERS / path heuristics); repo-wide if scope is empty | activated by trigger only, not by default |
| Reconciler | no | only facts | code, events |
| **Compiler — synthesis** | **NO** | only facts | code, PRs, events |
| Compiler — verify | yes, lookup-only | grep for cited symbols / files | nothing else |
| Linter | yes, lookup-only | grep / parse for cited refs | nothing else |

## Default mode

Events are primary input. Code is consulted only at:

- **Parser** — to interpret a specific change being introduced by an event.
- **Lint** — to verify cited references still exist.

## Fallback mode

When event coverage is insufficient (sparse history, squash-merged repos, inherited codebases), the gap-filler may read code at repo scope to fill gaps. Code-derived facts:

- Are visually marked in the wiki via the italic preface (see [page-templates.md](page-templates.md)).
- Are capped at `confidence: medium`.
- Are logged with the trigger that activated them (which subject, which trigger fired, scope of read, facts produced).

## Anti-regression guard

Wiki-wide ratio of code-derived facts is monitored. Above `thresholds.max_code_ratio` (default 0.4), lint warns. Beyond that threshold the product has drifted toward codebase-explainer territory and event ingestion needs investigation.

## Forbidden mode

> "LLM reads the entire repo and writes the wiki."

That is a codebase explainer — a different and weaker product. It loses the *why*, since code only encodes *what*. Events are the primary input to git-notes; code is consulted only for grounding and verification.

## Still forbidden, especially

The **compiler synthesis** stage may NEVER read code or events directly. All input must flow through the fact layer. This is the boundary that prevents "LLM reads repo, writes prose" from sneaking back in via the rendering step.

If you find yourself wanting to read code or PR text during synthesis to "fill in" prose — STOP. The fact is missing or under-specified. Add a `needs-review` flag and let the next ingest cycle (or human review) populate it. Do not patch over the gap with re-derivation.

## Self-check before reading code

Before any tool call that reads source code, ask:

1. **Which stage am I in?** Parser, gap-filler, verify, lint — or somewhere else?
2. **Is this stage allowed to read code?** Check the table above.
3. **Is what I'm about to read in scope?** (For parser: in the diff. For gap-filler: subject-scoped first. For verify/lint: cited paths only.)
4. **If it's the gap-filler:** has a trigger fired? Is the activation logged?
5. **If I'm about to read more than the table allows:** stop and reconsider. Probably the fact layer needs to grow, not the code reads.
