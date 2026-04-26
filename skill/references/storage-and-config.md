# Storage layout and config

Load when initializing a project, locating files, or reading/writing config.

## Storage layout (in the target repo)

```
<target-repo>/
├── git-notes.yaml                    # per-repo config (committed)
├── facts/                            # IR layer. YAML. The source of truth. (committed)
│   ├── modules/
│   │   └── auth.yaml                 # all facts with subject.kind=module, ref=auth
│   ├── decisions/
│   ├── features/
│   └── concepts/
├── wiki/                             # Compiled output. Markdown. Human-readable. (committed)
│   ├── index.md
│   ├── log.md
│   ├── modules/
│   ├── decisions/
│   ├── features/
│   └── concepts/
├── reviews/
│   └── pending.yaml                  # generated human-review queue (committed)
└── events/
    └── cache/                        # gitignored
        └── <host>/<owner>/<repo>/
            ├── events.ndjson
            └── raw/                  # raw API responses (optional cache)
```

**Committed:** `git-notes.yaml`, `facts/`, `wiki/`, `reviews/pending.yaml`. The wiki is the artifact users consume; the review queue is operational state for unresolved facts.

**Not committed:** `events/cache/` — events are fetchable from the source of truth.

The skill itself (`~/.claude/skills/git-notes/`) is stateless. State lives in the target repo.

## `git-notes.yaml` (per-repo config)

Loaded by every `/git-notes` invocation (`compile` and no-arg). Created automatically on first call of either invocation when missing — see the setup step in [skill-invocations.md](skill-invocations.md). No separate `init` invocation exists.

```yaml
schema_version: 1
repo:
  provider: github
  host: github.com
  remote: org/app
  local_path: .
  default_branch: main

models:
  parser: gpt-5.2                      # informational; in skill mode Claude Code is the runtime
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

First call of `/git-notes` (or `/git-notes compile`) writes a default config when it's missing. Invocations fail fast only if the file exists but has an unsupported `schema_version`.

## `reviews/pending.yaml` schema

Operational state. Contains only unresolved items; resolved items are removed on the next reconciler run and their resolution is appended to `wiki/log.md`.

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
        subject: { kind: module, ref: auth }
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
        params: { fact_id: fact_01H... }
      - id: accept_candidate
        label: "Accept candidate and supersede existing"
        action: accept-candidate
        params:
          candidate_fact_temp_id: cand_01H...
          supersedes: [fact_01H...]
      - id: mark_historical
        label: "Mark existing fact historical"
        action: update-fact
        params: { fact_id: fact_01H..., validity: historical }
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

`blocking` items prevent the publish step (which runs at the end of `/git-notes compile` or under `/git-notes` standalone publish); `warning` items do not block publish but are reported.
