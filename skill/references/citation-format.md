# Citation format

Load when rendering footnotes for wiki pages.

## In wiki body

Footnote-style markers: `[^f_<ulid>]`. Multiple markers per sentence is fine: `... revocable sessions [^f_01H, ^f_02K].`

## In wiki footer

Each footnote resolves to fact id + a human-readable source list rendered from the fact's structured `sources[]` (see [fact-schema.md](fact-schema.md)).

```markdown
[^f_01H...]: fact_01H... — org/app#1234 (introduced),
            org/app@abc123f (reinforced),
            "session must be revocable" — @alice in org/app#1234 review
```

## No custom ref grammar

Source identity is encoded in the structured fields of each `source` record. The wiki rendering layer formats them into human-readable strings using GitHub-native conventions:

| Source kind | Display format |
|---|---|
| `pr` | `org/app#1234` |
| `commit` | `org/app@abc123f` (7-char short sha) |
| `issue` | `org/app#42` (GitHub overloads `#`; disambiguate by linking the URL) |
| `review-comment` | `<quote>` — `@author` in `org/app#1234 review` |
| `discussion` | `org/app discussion #N` |
| `code` | `path/to/file.py:42-88` |
| `human` | `@author 2026-04-26` |

Storage is structured, not stringly-typed. This avoids:

- Inventing custom syntax (no `!` for issues, no `?` for discussions) that humans don't recognize.
- Conflating storage with rendering — GitLab MRs, Gitea PRs, etc. can use the same schema with different display formatting.

## Provenance vs. live navigation

When events are inaccessible (archive lost, repo migrated, fork without history), the structured fields and the rendered string both remain. Only the URL link target may break. Provenance is preserved; live navigation is not guaranteed.

This matters for the core promise: wiki readability does not depend on events being accessible. Citations are *receipts* that prove a claim wasn't fabricated, not *links* the reader must follow to understand the wiki.

## What goes inside the footnote

For each fact id, render:

1. The fact id (so the footnote is greppable).
2. A comma-separated list of sources, in the order they appear in `sources[]`.
3. Each source rendered per the table above, optionally with the `role` in parentheses (`(introduced)`, `(reinforced)`, etc.).
4. For sources with a `quote`, the quote in double quotes followed by attribution.

Example with multiple source kinds:

```markdown
[^f_07a]: fact_07a — org/app#1234 (introduced),
            org/app#42 (reinforced),
            org/app@abc123f (revised),
            "We need server-side revocation." — @bob in org/app#1234 review
```
