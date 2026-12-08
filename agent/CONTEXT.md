# NeatSprint — Compact Working Context

> Handoff snapshot, 2026-12-08. The authoritative detail lives in `docs/`; this file is the short
> state for a fresh session. Update it when a milestone slice lands.

## Where we are

- MVP (`M0`–`M5`) and all `IMP-T01…T22` hardening are complete. **Phase 2 is in progress: 3/22.**
- Delivered in Phase 2: `P2-T23` admin user maintenance, `P2-T07` notifications, `P2-T12` GitHub.
- Public cloud launch is **blocked on legal** (`docs/RELEASE_READINESS_REVIEW.md`): counsel review,
  EULA, entity/region/subprocessor placeholders. Engineering/UAT is green.

## Pinned commits (platform `main`)

| Repo | Commit | Notes |
| :--- | :--- | :--- |
| platform | `d06bd6c` | pointers + compose/env |
| iam | `1db369e` | notifications email + push tokens (PR #25) |
| worklog | `167e2da` | idle review + approved-note lock |
| task | `f1d6cc7` | sprint/comment edits, GitHub linking |
| desktop | `06aa9bd` | idle segments schema v4 |
| web | `aa4747e` | admin UI, MFA, GitHub Links |
| apigw | `d2192cf` | public GitHub webhook route |

## Decisions to respect

- ADR-025 idle review: approved note locked until a supervisor resets to PENDING.
- ADR-026 TOTP MFA: `user_mfa`, `/auth/login/mfa`, `/me/security`, `MFA_ENFORCEMENT`.
- ADR-027 notifications stay in IAM (in-app + email + `push_tokens`); physical service deferred.
- ADR-028 GitHub via repository webhooks + HMAC; GitHub App installation deferred.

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

## Next: P2-T14 — public API keys + outbound webhooks

Plan sketch (to refine on start):
- Task/IAM-owned tenant API keys: `api_keys` table (hash, prefix, scopes, last_used, revoke),
  create/list/revoke endpoints (owner/admin), gateway/service auth accepts `X-API-Key`.
- Outbound webhooks: `webhook_endpoints` + `webhook_deliveries` (HMAC-SHA256 signature, retry with
  backoff, per-event subscriptions), fed from the existing outbox/event stream; admin UI to manage.
- Docs: ADR, API_SPEC, DATA_MODEL, SECURITY, UI/UX, DEVELOPMENT_PLAN/CHANGELOG.
