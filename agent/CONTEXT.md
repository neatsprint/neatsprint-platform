# NeatSprint — Compact Working Context

> Handoff snapshot, 2026-12-09. The authoritative detail lives in `docs/`; this file is the short
> state for a fresh session. Update it when a milestone slice lands.

## Where we are

- MVP (`M0`-`M5`) and all `IMP-T01…T22` hardening are complete. **Phase 2 is 17/23** (`P2-T24`
  mobile Google sign-in was added by ADR-038, scheduled after `P2-T13` and before `P2-T20`).
- Delivered in Phase 2: `P2-T23` admin user maintenance, `P2-T07` notifications, `P2-T08` mobile
  foundation, `P2-T09` mobile writes + offline queue, `P2-T12` GitHub, `P2-T14` public API keys and
  webhooks, `P2-T01…T06` chat + daily scrum, `P2-T15` fan-out load test, `P2-T16` moderation,
  `P2-T17` notification preferences, `P2-T18` guides, `P2-T19` security review (**18/23**).
- Public cloud launch is **blocked on legal** (`docs/RELEASE_READINESS_REVIEW.md`): counsel review,
  EULA, entity/region/subprocessor placeholders. Engineering/UAT is green.

## Pinned commits (platform `main`)

| Repo | Commit | Notes |
| :--- | :--- | :--- |
| platform | `0f84111` | P2-T10 mobile chat, push, deep links |
| mobile | `279124d` | Expo client: auth, biometrics, my day, writes + encrypted queue, chat, push, deep links |
| iam | `299b0ce` | API keys/webhooks, chat permissions, notification prefs, FCM push |
| worklog | `167e2da` | idle review + approved-note lock |
| task | `f1d6cc7` | sprint/comment edits, GitHub linking |
| chat | `ede4d2a` | channels, live WS, reports, presence, scrum, socket limits |
| desktop | `47fbba9` | idle segments v4; NS tile icons |
| web | `938aa54` | Chat, prefs, NS tile icon + lockup, scrum UI; GitHub E2E selector |
| contracts | `de22d5d` | Regenerated IAM OpenAPI through Phase 2 |
| apigw | `17afa56` | API key exchange; chat WS route without IP limit |

## Decisions to respect

- ADR-025 idle review: approved note locked until a supervisor resets to PENDING.
- ADR-026 TOTP MFA: `user_mfa`, `/auth/login/mfa`, `/me/security`, `MFA_ENFORCEMENT`.
- ADR-027 notifications stay in IAM (in-app + email + `push_tokens`); physical service deferred.
- ADR-028 GitHub via repository webhooks + HMAC; GitHub App installation deferred.
- ADR-030 chat is team-scoped, membership via Team (fail-closed), ticket WebSocket, Redis fan-out.
- ADR-033 daily scrum posts one prompt per channel per UTC day (conditional-update claim) and
  renders Yesterday/Today/Blockers server-side; system messages have a null author.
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

## Next: continue Phase 2 (18/23 delivered)

Delivered: `P2-T23`, `P2-T07`, `P2-T08` (mobile foundation), `P2-T09` (writes + offline queue),
`P2-T12`, `P2-T14`, `P2-T01…T06` (chat + daily scrum), `P2-T15` (fan-out), `P2-T16` (moderation),
`P2-T17` (preferences), `P2-T18` (guides), `P2-T19` (security review), `P2-T10` (mobile chat/\npush/deep links). Remaining:
- Mobile `P2-T11`: remote timer stop.
- Release pipelines (`P2-T13`), mobile Google sign-in (`P2-T24`, ADR-038) and store submissions
  (`P2-T20`) last; `P2-T24` needs owner-provisioned Google OAuth clients.
- Acceptance (`P2-T21`) and retro (`P2-T22`) close the phase.
- Public-launch operational items (see `RELEASE_READINESS_REVIEW.md` §4).

Public cloud sign-ups remain blocked on the legal track; Phase 2 product work continues in parallel.
