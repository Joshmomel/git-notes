# Event fetcher

Load when fetching events from a git host or normalizing them for the parser.

The fetcher pulls events via `gh` CLI / `git` and normalizes them into a stable on-disk format. **No interpretation here.** Just retrieval and normalization. The parser is the only stage that interprets event content.

## Storage

Normalized events are stored as newline-delimited JSON at:

```text
events/cache/<host>/<owner>/<repo>/events.ndjson
```

Each line is one UTF-8 JSON object with `schema_version: 1`. The fetcher may also cache raw API responses under `events/cache/.../raw/`, but downstream stages consume only `events.ndjson`.

`events/cache/` is gitignored — events are fetchable from the source of truth (GitHub) and don't need to be committed.

## Parse units in v0.1

- `pull_request` is the primary event. It nests PR comments, review comments, linked issues, commits, and changed files.
- `commit` is used only for commits not reachable from a normalized PR.
- `issue` and `discussion` are parsed only when they are not linked to a normalized PR or when they carry design / RFC labels.
- Review comments are NOT top-level parse units in v0.1; they appear in `comments[]` and become fact `sources[].kind: review-comment`.

## Canonical PR event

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

## Canonical commit event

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

## Issue / discussion events

Use the same envelope as PR events with these fields:

- `number`, `title`, `body`, `state`, `author`, `labels`
- `comments[]` (top-level comments only; no review-comment subtype since these aren't tied to a diff)
- `created_at`, `updated_at`, `closed_at`
- `url`, `fetched_at`, `content_hash`

## Normalization rules

- Timestamps are UTC ISO-8601 strings.
- GitHub users are stored as `"@login"` when known.
- Missing optional scalar values are `null`; missing optional arrays are `[]`.
- `content_hash` is computed from the normalized event with `fetched_at` removed (so re-fetches don't change the hash if content is identical).
- If a patch is too large (configured via `budgets.max_patch_bytes_per_file`), set `patch_truncated: true`, keep the first configured bytes, and set `diff_truncated: true` on the event.
- Downstream tools must treat `event_id` as stable identity and `content_hash` as change detection.

## Fetch commands (Bash via `gh`)

For a PR with all sub-resources:

```bash
gh api \
  "repos/<owner>/<repo>/pulls/<number>" \
  --jq '.'

gh api \
  "repos/<owner>/<repo>/pulls/<number>/comments" \
  --paginate

gh api \
  "repos/<owner>/<repo>/pulls/<number>/files" \
  --paginate

gh api \
  "repos/<owner>/<repo>/pulls/<number>/commits" \
  --paginate
```

For listing PRs in a date range:

```bash
gh pr list \
  --repo <owner>/<repo> \
  --state all \
  --search "merged:>=2024-01-01" \
  --json number,title,labels,createdAt,mergedAt,author \
  --limit 1000
```

For linked issues, parse the PR body and `closingIssuesReferences` (GraphQL).

## Idempotency

Re-fetching an event must produce the same `event_id` and (modulo `fetched_at`) the same `content_hash`. Downstream stages key on `event_id`; they detect changes via `content_hash`.

A re-parse should only be triggered when `content_hash` changes — the parser is otherwise expensive to re-run for no reason.
