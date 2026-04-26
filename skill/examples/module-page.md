---
slug: auth
kind: module
title: Auth
status: active
last_compiled: 2026-04-26
fact_count: 2
fact_derivation: { event: 2, code: 0, hybrid: 0, human: 0 }
owners: [@alice, @bob]
---

# Auth

## What it is

The auth module stores session tokens server-side in Redis with a 24-hour TTL, and its session model is designed around immediate revocation on logout [^f_01H7JXYZ8C9PQRS6T0VWXYZAB1, ^f_01H7JXYZ8C9PQRS6T0VWXYZAB2].

## Current shape

- Stores session tokens server-side in Redis with a 24-hour TTL [^f_01H7JXYZ8C9PQRS6T0VWXYZAB1].

## Invariants

- Logout must take effect immediately for the affected session [^f_01H7JXYZ8C9PQRS6T0VWXYZAB2].

## Evolution

Redis-backed session storage exists to satisfy the immediate-revocation invariant for logout [^f_01H7JXYZ8C9PQRS6T0VWXYZAB1, ^f_01H7JXYZ8C9PQRS6T0VWXYZAB2].

## Related decisions

- [Decision: session-storage](../decisions/session-storage.md) — why Redis, not JWT.

## Owners

- @alice (primary)
- @bob (review-frequency signal)

## Citations

[^f_01H7JXYZ8C9PQRS6T0VWXYZAB1]: fact_01H7JXYZ8C9PQRS6T0VWXYZAB1 — org/app#1234 (introduced), "We need server-side revocation." — @bob in org/app#1234 review (reinforced)
[^f_01H7JXYZ8C9PQRS6T0VWXYZAB2]: fact_01H7JXYZ8C9PQRS6T0VWXYZAB2 — org/app#42 (introduced), org/app#1234 (reinforced)
