# NeatSprint — Compact Working Context

> Handoff snapshot, 2026-12-08. The authoritative detail lives in `docs/`; this file is the short
> state for a fresh session. Update it when a milestone slice lands.

## Where we are

- MVP (`M0`–`M5`) and all `IMP-T01…T22` hardening are complete. **Phase 2 is in progress: 3/22.**
- Delivered in Phase 2: `P2-T23` admin user maintenance, `P2-T07` notifications, `P2-T12` GitHub,
  `P2-T14` public API keys and webhooks, `P2-T01…T04` chat, `P2-T16` moderation, `P2-T17`
  notification preferences (**10/22**).
- Public cloud launch is **blocked on legal** (`docs/RELEASE_READINESS_REVIEW.md`): counsel review,
  EULA, entity/region/subprocessor placeholders. Engineering/UAT is green.

## Pinned commits (platform `main`)

| Repo | Commit | Notes |
| :--- | :--- | :--- |
| platform | `bc32737` | preferences pointers, docs |
| iam | `d145292` | API keys/webhooks, chat permissions, notification prefs |
| worklog | `167e2da` | idle review + approved-note lock |
| task | `f1d6cc7` | sprint/comment edits, GitHub linking |
| chat | `bbff472` | channels, messages, live WS, reports |
| desktop | `06aa9bd` | idle segments schema v4 |
| web | `c415d06` | Integrations, Chat + moderation, prefs |
| apigw | `6ade2e9` | API key exchange; chat WS route |

## Decisions to respect

- ADR-025 idle review: approved note locked until a supervisor resets to PENDING.
- ADR-026 TOTP MFA: `user_mfa`, `/auth/login/mfa`, `/me/security`, `MFA_ENFORCEMENT`.
- ADR-027 notifications stay in IAM (in-app + email + `push_tokens`); physical service deferred.
- ADR-028 GitHub via repository webhooks + HMAC; GitHub App installation deferred.
- ADR-030 chat is team-scoped, membership via Team (fail-closed), ticket WebSocket, Redis fan-out.
- ADR-029 API keys are hash-only in IAM and exchanged for 15-minute scoped tokens; webhooks are
  signed HMAC deliveries from the IAM event consumer (5 retries, SSRF guard).

## Environment

- Stack: `docker compose` — gateway `:8000`, web `:3000`, Mailpit `:8025`; demo users
  `owner/admin/manager/lead/member/viewer@acme-labs.com`, password `NeatSprint!2026`.
- Test data is cleaned after live checks; owner MFA is disabled. Viewer is `VIEWER`/`ACTIVE`.
- Verify with live scripts + `npm run typecheck|lint|test|build` + `uv run ruff/mypy/pytest`.

## Conventions

- Docs are authoritative (`docs/DEVELOPMENT_PLAN.md` backlog; `docs/DECISIONS.md` ADRs).
- One task per slice; update docs/CHANGELOG, tick the task, append an AI message to
  `agent/conversation.md`, commit and push the service(s), then bump the platform submodule pin.
- Ask before scope/cost/vendor changes (new repos, paid services, credentials).

## Next: continue Phase 2 (10/22 delivered)

Delivered: `P2-T23`, `P2-T07`, `P2-T12`, `P2-T14`, `P2-T01…T04` (chat), `P2-T16` (moderation),
`P2-T17` (notification preferences). Remaining candidates:
- Chat follow-ups: client-type icons (`P2-T05`), daily scrum (`P2-T06`), fan-out load test
  (`P2-T15`).
- Mobile (`P2-T08…T10`): Expo scaffold, assigned work, offline queue, push sends.
- Docs for chat/mobile/integrations (`P2-T18`) and the WebSocket/mobile security review (`P2-T19`).
- Public-launch operational items (see `RELEASE_READINESS_REVIEW.md` §4).

Public cloud sign-ups remain blocked on the legal track; Phase 2 product work continues in parallel.
