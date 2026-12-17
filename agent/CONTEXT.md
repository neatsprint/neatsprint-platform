# NeatSprint — Compact Working Context

> Handoff snapshot, 2026-12-15. The authoritative detail lives in `docs/`; this file is the short
> state for a fresh session. Update it when a milestone slice lands.

## Where we are

- MVP (`M0`-`M5`) and all `IMP-T01…T22` hardening are complete. **Phase 2 is 20/23** (`P2-T24`
  mobile Google sign-in was added by ADR-038, scheduled after `P2-T13` and before `P2-T20`).
- Delivered in Phase 2: `P2-T23` admin user maintenance, `P2-T07` notifications, `P2-T08` mobile
  foundation, `P2-T09` mobile writes + offline queue, `P2-T12` GitHub, `P2-T14` public API keys and
  webhooks, `P2-T01…T06` chat + daily scrum, `P2-T15` fan-out load test, `P2-T16` moderation,
  `P2-T17` notification preferences, `P2-T18` guides, `P2-T19` security review, `P2-T10` mobile
  chat/push/deep links, `P2-T11` remote timer stop, `P2-T13` release pipelines (**20/23**).
- Public cloud launch is **blocked on legal** (`docs/RELEASE_READINESS_REVIEW.md`): counsel review,
  EULA, entity/region/subprocessor placeholders. Engineering/UAT is green.
- Tenant lifecycle is verified end to end (`IMP-BKP-02`): `scripts/lifecycle_verify.py` plus
  `.github/workflows/lifecycle-verify.yml` provision a disposable tenant, populate every
  synchronous service, back up, suspend, purge, restore and assert counts/content/links (161 run
  checks, including an object-storage avatar). It caught and fixed suspension not revoking sessions.
- Nightly backups are automated (`IMP-BKP-01`): `scripts/backup_all.py` per tenant (rows + avatars,
  attachments and exports; 14-day retention, newest kept) and `scripts/backup_platform.py` for the
  nine logical databases; optional S3 copies, systemd timers or a Kubernetes CronJob, Prometheus
  alerts, and a weekly restore drill. `IMP-BKP-03` (PITR) remains.
- The timesheet Log time drawer defaults a new entry's Date to the current local date rather than the viewed week's start (editing keeps the entry date).
- Desktop agent integrity (ADR-049 approved 2026-12-17): **IMP-AGT-01 shipped** - Monitoring issues 24 h capture leases with deterministic slots and verifies signed receipt chains (`POST /monitor/devices/{id}/capture-leases`; upload fields; legacy `LEGACY_UNVERIFIED`), the desktop renews leases, records SQLCipher v5 receipt metadata and signs receipts, and paused/sleeping slots are skipped (no expectations). Monitoring `d337fa0`, desktop `22c25f1`, contracts `90796b9`. Next: `IMP-AGT-02` (deletion intents, tombstones, gap reconciliation, alerts).
- Desktop agent: hide-to-tray now syncs WebView2 `IsVisible` and on Windows minimizes off the taskbar (shared `hide_to_tray` Rust path) so restoring from the tray after idle does not paint blank.
- Users can edit their first/last name on `/me` (`PATCH /auth/me`, canonical `full_name`) and change
  their password on `/me/security` (`POST /auth/me/password`, other sessions revoked; ADR-048).
- Neat AI sprint documents now include the project name; `POST /internal/ai/reindex?tenant_id=`
  rebuilds existing project/sprint documents (the `neatsprint` and `acme-labs` tenants were
  reindexed).
- The web profile page supports a profile picture (file upload up to 5 MB, or camera capture when
  `getUserMedia` is available); the image replaces initials in the profile card and topbar menu.
  Reports, Users, Roles, Tenant settings, Audit log and Profile headers no longer show eyebrow lines, and the
  the sidebar privacy card reads "Your privacy" with a click-to-open chevron tooltip (`GET /auth/me` returns `avatar_url`).
  Verified live on `acme-labs` with 9 Playwright checks (the demo owner now has an avatar).

## Pinned commits (platform `main`)

| Repo | Commit | Notes |
| :--- | :--- | :--- |
| platform | IMP-AGT-01 | Agent capture leases/receipts (IMP-AGT-01); web polish batch, profile/password, backups |
| mobile | `f805c28` | Expo client: auth, writes + queue, chat, push, deep links, timer card, EAS release, smoke test ids |
| lib | `v0.9.0` | shared runtime; tenant snapshot primitives incl. vectors |
| core | `a17f07d` | tenancy, settings, modules; lifecycle orchestration; blob archive, S3 copies, retention, backup metrics |
| iam | `afd4132` | API keys/webhooks, chat permissions, notification prefs, FCM push; tenant snapshots; profile name + password change; `avatar_url` on `/auth/me` |
| worklog | `7a8ac85` | idle review; effective time events + backfill; human-readable timesheet CSV; tenant export/import/purge |
| monitoring | `d337fa0` | devices, captures, privacy; capture leases, deterministic slots, signed receipt chain, `VERIFIED`/`LEGACY_UNVERIFIED`; tenant purge with objects |
| team | `457ecb6` | teams + members; AI team documents; tenant export/import/purge|
| task | `3b88df3` | sprint/comment edits, GitHub linking, AI indexing + delete purge; sprint docs name their project; tenant export/import/purge |
| ai | `078e94e` | AI service: grounded ask + SSE, summaries, drafts, scope, audit, PII, quotas, pgvector retrieval; tenant purge|
| reports | `b4d235b` | agile/monitoring reports; effective time report (ADR-025); tenant snapshots + purge |
| chat | `785ad29` | channels, live WS, reports, presence, scrum, socket limits; tenant export/import/purge|
| desktop | `22c25f1` | capture lease renewal, deterministic slot scheduling, signed receipts, SQLCipher v5; idle segments; remote STOP_TIMER; signed-out launch; tray hide/show fix |
| web | `f1b337d` | Chat, prefs, scrum UI, admin console, assistant panel; profile name + password UI; profile picture upload/camera; header cleanup; privacy tooltip |
| contracts | `90796b9` | `openapi/monitoring.yaml` capture lease/receipt contract; regenerated IAM OpenAPI |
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
- ADR-049 desktop monitoring is tamper-evident and server-authoritative, not tamper-proof; capture
  leases/receipts, deletion intents/gaps, time verification, min version and managed tier land in order.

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

## Next: continue Phase 2 (20/23 delivered)

Delivered: `P2-T23`, `P2-T07`, `P2-T08` (mobile foundation), `P2-T09` (writes + offline queue),
`P2-T12`, `P2-T14`, `P2-T01…T06` (chat + daily scrum), `P2-T15` (fan-out), `P2-T16` (moderation),
`P2-T17` (preferences), `P2-T18` (guides), `P2-T19` (security review), `P2-T10` (mobile chat,
push, deep links), `P2-T11` (remote timer stop), `P2-T13` (release pipelines). Remaining:
- `P2-T24` mobile Google sign-in: after release signing; blocked on Google OAuth clients.
- `P2-T20` store submissions, then acceptance (`P2-T21`) and retro (`P2-T22`).
- Public-launch operational items (see `RELEASE_READINESS_REVIEW.md` §4).

Public cloud sign-ups remain blocked on the legal track; Phase 2 product work continues in parallel.
