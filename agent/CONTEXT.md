# NeatSprint — Compact Working Context

> Handoff snapshot, 2026-12-15. The authoritative detail lives in the private
> `services/neatsprint-docs/` submodule (`neatsprint-docs` repo); this file is the short
> state for a fresh session. Update it when a milestone slice lands.

## Where we are

- MVP (`M0`-`M5`) and all `IMP-T01…T22` hardening are complete. **Phase 2 is 20/23** (`P2-T24`
  mobile Google sign-in was added by ADR-038, scheduled after `P2-T13` and before `P2-T20`).
- Delivered in Phase 2: `P2-T23` admin user maintenance, `P2-T07` notifications, `P2-T08` mobile
  foundation, `P2-T09` mobile writes + offline queue, `P2-T12` GitHub, `P2-T14` public API keys and
  webhooks, `P2-T01…T06` chat + daily scrum, `P2-T15` fan-out load test, `P2-T16` moderation,
  `P2-T17` notification preferences, `P2-T18` guides, `P2-T19` security review, `P2-T10` mobile
  chat/push/deep links, `P2-T11` remote timer stop, `P2-T13` release pipelines (**20/23**).
- Public cloud launch is **blocked on legal** (`services/neatsprint-docs/RELEASE_READINESS_REVIEW.md`): counsel review,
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
- Desktop agent integrity (ADR-049 approved 2026-12-17): **IMP-AGT-01..04 shipped** - capture leases/receipts, deletion intents/tombstones + gaps/metrics/alerts + transparency UI, time `VERIFIED`/`UNVERIFIED` states with reason codes, and tenant/platform `min_agent_version` policy with log-only rollout, `426 agent_upgrade_required` enforcement, audit/outbox events and `/admin/devices` inventory (Core `caf539f`, IAM `2c44942`, Monitoring `40cf7cf`, Worklog `d406fa1`, Desktop `9b53429`, Web `a20bb68`, Contracts `c9376f5`). Next: `IMP-AGT-06` (managed-device tier).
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
| platform | IMP-AGT-04 | Agent version policy + admin device view (IMP-AGT-04); web polish, profile/password, backups |
| mobile | `f805c28` | Expo client: auth, writes + queue, chat, push, deep links, timer card, EAS release, smoke test ids |
| lib | `v0.9.0` | shared runtime; tenant snapshot primitives incl. vectors |
| core | `caf539f` | agent version policy + platform floor (IMP-AGT-04); tenancy/settings/modules; lifecycle/backups/blob archive |
| iam | `2c44942` | internal audit append for agent policy decisions (IMP-AGT-04); API keys/webhooks, notifications, profile/avatar |
| worklog | `d406fa1` | agent policy gate on start/sync (IMP-AGT-04); time verification states/reasons (IMP-AGT-03); idle review; CSV; purge |
| monitoring | `40cf7cf` | agent policy enforcement + admin device inventory (IMP-AGT-04); capture leases/receipts, tombstones, gaps, metrics/alerts; purge |
| team | `457ecb6` | teams + members; AI team documents; tenant export/import/purge|
| task | `3b88df3` | sprint/comment edits, GitHub linking, AI indexing + delete purge; sprint docs name their project; tenant export/import/purge |
| ai | `078e94e` | AI service: grounded ask + SSE, summaries, drafts, scope, audit, PII, quotas, pgvector retrieval; tenant purge|
| reports | `4909dfb` | time report verification breakdown/CSV (IMP-AGT-03); effective time report; tenant snapshots + purge |
| chat | `785ad29` | channels, live WS, reports, presence, scrum, socket limits; tenant export/import/purge|
| desktop | `9b53429` | agent version reporting (IMP-AGT-04); capture lease slots/receipts + SQLCipher v6 deletion intents; idle segments; remote STOP_TIMER; tray fix |
| web | `a20bb68` | agent version settings + admin devices page (IMP-AGT-04); time verification badges/columns; chat/admin/AI UI; transparency gaps/deletions |
| contracts | `c9376f5` | agent policy settings/admin devices/events (IMP-AGT-04); monitoring lease/deletion/gap contract; event verification fields |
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

- Docs are authoritative (`services/neatsprint-docs/DEVELOPMENT_PLAN.md` backlog;
  `services/neatsprint-docs/DECISIONS.md` ADRs).
- One task per slice; update docs/CHANGELOG, tick the task, append an AI message to
  `services/neatsprint-docs/agent/conversation.md` (inside the private `neatsprint-docs` repo:
  `agent/conversation.md`), commit and push the service(s) and docs repo as needed, then bump the
  platform submodule pin(s).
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
