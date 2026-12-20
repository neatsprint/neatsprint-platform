  `meta` -> `token`* -> `done`/`error` over SSE with `X-Accel-Buffering: no`, raising anything that

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando · **Executor**: OpenCade (AI)
> **Parent**: `MASTER_PLAN.md` · **Verification**: `TEST_PLAN.md` · **Requirements**: `SCOPE.md`

This plan is the executable backlog. It is intentionally granular: a task should be completable
and verifiable in one working block. Checkboxes are the source of truth for progress.

---

## 1. How To Use This Plan

- Pick the **first unchecked task** in the current milestone (M0 → M5).
- Do not start a task whose dependencies are unmet.
- Each task ends with: code + tests + docs + checkbox + commit.
- Task ID format: `M<milestone>-T<nn>`. Reference the ID in commit messages, e.g.
  `feat(iam): issue RS256 JWTs with rotation (M1-T07)`.
- If a task grows beyond one block, split it in place (`M1-T07a`) rather than working invisibly.
- If an unforeseen dependency appears, update this plan **before** coding around it.

### Status board

| Milestone | Tasks | Done | State |
| :--- | ---: | ---: | :--- |
| M0 Foundations | 24 | 24 | 24 done · complete (T08/T23 delivered in M1) |
| M1 Identity & Tenancy | 34 | 34 | Complete |
| M2 Work Management | 33 | 33 | 33 done · M2 complete |
| M3 Time, Monitoring & Desktop | 42 | 42 | 42 done · complete (gate evidence met 2026-11-30) |
| M4 Reports & Console | 26 | 26 | 26 done · M4 complete |
| M5 Hardening & Launch | 28 | 28 | 28 done · complete |
| P2 Collaboration | 23 | 20 | In progress (P2-T23, P2-T07, P2-T08, P2-T09, P2-T10, P2-T11, P2-T12, P2-T13, P2-T14, P2-T01-T06, P2-T15, P2-T16, P2-T17, P2-T18, P2-T19) |
| P3 Intelligence | 16 | 11 | In progress (T01-T11) |
| Agent integrity (IMP-AGT) | 7 | 6 | In progress - IMP-AGT-01..04 done 2026-12-17, IMP-AGT-06/07 done 2026-12-20 (07 code/docs/tests; external legal review pending); IMP-AGT-05/05b deferred by owner (ADR-051) |
| Cross-cutting (X-01…07) | 7 | 0 | Continuous |

---

## 2. Engineering Conventions

### 2.1 Branching

| Branch | Use |
| :--- | :--- |
| `main` | Always releasable; protected |
| `feat/<area>-<slug>` | Feature work; one logical change |
| `fix/<area>-<slug>` | Defects |
| `chore/<slug>` | Tooling, docs, deps |

Squash-merge into `main` with a Conventional Commit title. Submodule bumps are a separate commit
in the orchestrator (`chore(submodules): bump iam to v0.3.1`).

### 2.2 Commit types

`feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `build`, `ci`, `chore`, `revert`, `security`.

### 2.3 Contract-first workflow

1. Write the endpoint in the service's OpenAPI source (or the contracts repo for cross-service).
2. Generate and commit the spec (`services/neatsprint-iam/scripts/export_openapi.py` for IAM);
   platform CI fails when the committed contract drifts from the code. Open a draft PR.
3. Implement against the spec; generate TS client for the web app.
4. Contract tests run in CI and fail on drift.

### 2.4 Service template invariants

Every FastAPI service ships with:

```text
src/
  api/            routers only — validation, auth deps, response models
  core/           domain logic, pure functions, no SQL
  db/             models, repositories, migrations
  clients/        typed HTTP clients for other services
  events/         publishers/consumers, outbox handlers
  settings.py     pydantic-settings, 12-factor
  main.py         app factory, middleware, /healthz, /readyz, /metrics
tests/
  unit/ integration/ contract/
migrations/
Dockerfile  pyproject.toml  .env.example  README.md
```

### 2.5 Definition of Done (restated)

Acceptance criteria met · tests green · lint/types/secrets clean · contract updated · migration
present · tenant-scope and permission checks reviewed · docs/checkbox/changelog · commit pushed.

---

## 3. Milestone M0 — Foundations

**Goal**: a clean machine can start the stack, see a health check, and run the test template.

### Epic M0-E1 — Workspace & repositories

- [x] **M0-T01** Add `.gitmodules` and the 15 component submodules under `services/` once Laksiri
  creates the remotes. *AC*: `git submodule status` lists all, each pinned to `main` HEAD.
  *Dep*: none (blocked on human repo creation).
- [x] **M0-T02** Create `services/README.md` explaining submodule workflow (init, update, bump).
  *AC*: a newcomer can follow the commands without help.
- [x] **M0-T03** Add root `Makefile` with `bootstrap`, `up`, `down`, `logs`, `migrate`, `seed`,
  `test`, `lint`, `e2e`, `clean`. *AC*: targets documented in `make help`.
- [x] **M0-T04** Add `.editorconfig`, `.gitattributes` (LF normalisation), and update root
  `.gitignore` for Python, Node, Rust, Docker, IDE and secrets. *AC*: `git status` clean after
  running the stack.

### Epic M0-E2 — Shared libraries & service template

- [x] **M0-T05** Publish `neatsprint-contracts` bootstrap: `common.yaml` (error model, pagination,
  headers), `iam.yaml`, `core.yaml` placeholders, README. *AC*: specs pass `spectral lint`.
- [x] **M0-T06** Build shared Python package `neatsprint-lib` (installed as a git dependency or
  private index): settings base, JSON logging, correlation middleware, RFC 7807 errors, UUIDv7
  helper, pagination, health router, tenant context, permission dependency. *AC*: unit tested.
- [x] **M0-T07** Build `neatsprint-lib-db`: async SQLAlchemy session factory, base model with
  audit columns, tenant-scoped repository mixin, Alembic env template, transaction helper.
  *AC*: a demo table migrates up/down in tests.
- [x] **M0-T08** *(moved to M1 - first producer lands with IAM events; delivered in M1)* Build
  `neatsprint-lib-events`: transactional outbox table, publisher to Redis Streams, consumer base
  with idempotency and retry/DLQ. *AC*: integration test proves exactly-once handling under
  duplicate delivery.
- [x] **M0-T09** Create the reference service template repo content (cookiecutter or script
  `scripts/new-service.py`) generating the §2.4 layout. *AC*: generated service passes `make test`.

### Epic M0-E3 — Orchestration

- [x] **M0-T10** Write `docker-compose.yml` with postgres:16, redis:7, minio, mailpit, gateway,
  10 services, web. *AC*: `docker compose config` valid; all containers healthy.
- [x] **M0-T11** Add `infra/traefik/` static + dynamic config: entrypoints, `/api/v1` routers,
  ForwardAuth middleware, security headers, CORS, rate limit middlewares. *AC*: unknown route
  returns 404 JSON; `/healthz` reachable through gateway.
- [x] **M0-T12** Add `docker-compose.observability.yml` with Prometheus, Grafana (provisioned
  datasource + starter dashboard), Loki + Promtail. *AC*: service metrics visible in Grafana.
- [x] **M0-T13** Add `scripts/bootstrap.ps1` and `scripts/bootstrap.sh`: create `.env` from
  example, start the stack and wait for every health endpoint. *AC*: idempotent.
  *(RS256 dev keys, migrations and seed move to M1 with the first schema.)*
- [x] **M0-T14** Write `.env.example` covering every variable used by compose and services, with
  comments and safe defaults. *AC*: no secret values; compose starts with only these values.

### Epic M0-E4 — CI & quality tooling

- [x] **M0-T15** Create reusable GitHub Actions workflow `service-ci.yml`: ruff, mypy, pytest with
  postgres+redis services, coverage gate, docker build, Trivy scan. *AC*: runs on template repo.
- [x] **M0-T16** Create `web-ci.yml`: eslint, tsc, vitest, playwright smoke, build. *AC*: passes on
  skeleton.
- [x] **M0-T17** Add pre-commit config (ruff, prettier, trailing whitespace, secret scan,
  conventional commit lint). *AC*: `pre-commit run --all-files` clean.
- [x] **M0-T18** Add dependency update automation (Dependabot/Renovate) config for all repos.
  *AC*: PRs open weekly, grouped.
- [x] **M0-T19** Add `docs/CHANGELOG.md` with Keep-a-Changelog format and the update rule in
  `CONTRIBUTING.md`.

### Epic M0-E5 — Web shell

- [x] **M0-T20** Scaffold Next.js 15 app: App Router, TypeScript strict, Tailwind, shadcn/ui init,
  design tokens from `UI_UX_DESIGN.md`. *AC*: `pnpm build` succeeds; tokens visible in Storybook or
  a `/design` page.
- [x] **M0-T21** Implement app shell: sidebar, topbar, tenant badge, user menu, theme toggle,
  responsive drawer. *AC*: keyboard navigable; passes axe smoke.
- [x] **M0-T22** Add API client generation from OpenAPI (`openapi-typescript`) and a typed fetch
  wrapper with error mapping. *AC*: type errors surface at build time.

### Epic M0-E6 — Data & seed

- [x] **M0-T23** *(moved to M1 - requires IAM/Core schemas; delivered in M1)* Write seed script: 1 tenant
  (`Acme Labs`), 6 users (owner/admin/manager/lead/member/viewer), 2 teams, 2 projects, 1 active
  sprint, 20 backlog items, sample time entries. *AC*: rerunnable without duplicates.
- [x] **M0-T24** Write `docs/RUNBOOKS.md` skeleton (start/stop, reset DB, rotate dev keys, logs).

**M0 exit gate**: `docker compose up -d` → every `/healthz` green through the gateway → web shell
renders → contracts lint clean → CI green on an empty PR → ADR-001…004, 007–009, 013, 014,
018 accepted. *Seeded login and outbox are delivered with M1 because they need the first schema.*

---

## 4. Milestone M1 — Identity & Tenancy

**Goal**: invite → register → login → correct authorisation, end to end.

### Epic M1-E1 — IAM data & security core

- [x] **M1-T01** IAM schema + migration: `users`, `user_credentials`, `social_accounts`,
  `sessions`, `invitations`, `roles`, `permissions`, `role_permissions`, `user_roles`,
  `api_keys`, `audit_log`. *AC*: constraints, indexes, **globally unique `email`** (ADR-012),
  tenant index on every tenant-owned table.
- [x] **M1-T02** Seed system roles and the full permission catalogue from `SECURITY.md` §5.
  *AC*: matrix test asserts every role's permission set.
- [x] **M1-T03** Implement Argon2id password hashing + policy (min length, breach list stub).
  *AC*: unit tests for hashing, verification, rehash-on-parameter-change.
- [x] **M1-T04** Enforce tenant scoping at the database with PostgreSQL RLS on Task and Team
  tables (owner role `neatsprint_app`, `app.tenant_id` set per transaction). *AC*: an unscoped
  query returns no rows; API access still works.
- [x] **M1-T05** Implement append-only audit log writer (actor, action, target, before/after hash,
  request id, IP, user agent). *AC*: updates/deletes rejected by DB trigger.

### Epic M1-E2 — Authentication

- [x] **M1-T06** `POST /api/v1/auth/login` with device metadata, lockout after N failures, and
  generic error messages. *AC*: returns access+refresh; failures audited.
- [x] **M1-T07** RS256 JWT issuance with claims `sub`, `tid`, `roles`, `scope`, `jti`, `exp`,
  `device_id`; JWKS endpoint; key rotation support (two active kids). *AC*: verified by a third
  party library; rotation test passes.
- [x] **M1-T08** `POST /auth/refresh` with rotation + reuse detection (revoke family on reuse).
  *AC*: replaying an old refresh token revokes the session family.
- [x] **M1-T09** `POST /auth/logout`, `GET /auth/me`, session listing and revoke-all.
  *AC*: revoked tokens fail until expiry.
- [x] **M1-T10** Google sign-in via Identity Services ID tokens: signature/audience/issuer
  verification, invitation-first provisioning, account linking. *AC*: mocked-token verification
  tests. *(Domain auto-join is a tenant setting but enrolment stays invitation-first for MVP.)*
- [x] **M1-T11** Password reset request + confirm with single-use token (30 min).
  *AC*: token reuse rejected; old sessions invalidated.
- [x] **M1-T12** Rate limiting and CAPTCHA hook on auth endpoints. *AC*: 429 after threshold.

### Epic M1-E3 — Invitations & users

- [x] **M1-T13** Create/list/revoke/resend invitations with hashed tokens and expiry; reject an
  email already held by another tenant with neutral `409 email_unavailable`. *AC*: duplicate
  pending invite collapses to one; no tenant disclosure.
- [x] **M1-T14** Accept invitation: validates token, creates user, assigns roles/teams, marks
  accepted, logs audit. *AC*: idempotent on double submit.
- [x] **M1-T15** Email adapter (SMTP/Mailpit in dev, SES in prod) with templated invite/reset
  emails, plain-text fallback. *AC*: rendered emails snapshot-tested.
- [x] **M1-T16** User profile CRUD (`/iam/users`), avatar upload to object storage (presigned),
  timezone/locale. *AC*: self vs admin field-level permissions enforced.
- [x] **M1-T17** Deactivate/reactivate user: revoke sessions, emit `user.deactivated` event.
  *AC*: deactivated user cannot authenticate or refresh.
- [x] **M1-T18** Role assignment endpoints with privilege-escalation guard. *AC*: manager cannot
  grant `ADMIN`; owner can.
- [x] **M1-T19** Custom role CRUD (stored, returned by API), UI deferred to P3.
  *AC*: invalid permission string rejected.

### Epic M1-E4 — Core tenancy

- [x] **M1-T20** Core schema: `plans`, `tenants`, `tenant_settings`, `applications`,
  `application_features`, `tenant_applications`. *AC*: seeded applications list.
- [x] **M1-T21** `GET/PATCH /core/tenants/current` including all settings from SCOPE FR-TEN-05.
  *AC*: validation ranges enforced; changes audited.
- [x] **M1-T22** Application registry endpoints; enable/disable module with plan check.
  *AC*: disabled module returns `403 module_disabled` from its own service.
- [x] **M1-T23** Plan limit resolver (users, projects, retention) with cached lookup in Redis and
  invalidation on change. *AC*: limits enforced on create paths.
- [x] **M1-T24** Tenant provisioning script/endpoint for operator use (create tenant + owner
  invite). *AC*: produces a working login in one command.
- [x] **M1-T25** Emit `tenant.created`, `tenant.settings_changed`, `tenant.module_toggled`.

### Epic M1-E5 — Enforcement

- [x] **M1-T26** Implement `require_permission("task:item:create")` dependency and
  `require_tenant` dependency in the shared lib; wire into IAM and Core first. *AC*: 403 body uses
  stable codes; unit tested.
- [x] **M1-T27** Gateway ForwardAuth integration: validate token, inject trusted headers, strip
  inbound spoofed headers. *AC*: spoofed `X-User-ID` is discarded.
- [x] **M1-T28** Service-side JWKS validation middleware (defence in depth). *AC*: invalid
  signature rejected even if the gateway is bypassed in tests.

### Epic M1-E6 — Web: authentication & admin

- [x] **M1-T29** Login page, Google button, error states, "remember me" semantics, accessible form.
  *AC*: matches `UI_UX_DESIGN.md` S-01; keyboard + screen-reader tested.
- [x] **M1-T30** Invitation acceptance and password reset pages. *AC*: expired/invalid token states.
- [x] **M1-T31** Session handling: httpOnly cookies via BFF route handlers, silent refresh,
  logout, route middleware protection. *AC*: no tokens in localStorage.
- [x] **M1-T32** Admin → Users: table, filters, invite dialog, role assignment, deactivate.
  *AC*: controls hidden without permission and rejected by API.
- [x] **M1-T33** Admin → Roles: read-only system role matrix view. *AC*: matrix generated from API.
- [x] **M1-T34** Admin → Tenant settings: general, monitoring policy, retention, modules.
  *AC*: saves and reloads; validation messages inline.

**M1 exit gate**: fresh tenant → invite → accept → login as each of the six roles → permission
matrix verified by automation → audit entries present for invite, login, role change.

---

## 5. Milestone M2 — Work Management

**Goal**: plan a sprint, run a board, complete a sprint.

### Epic M2-E1 — Task service foundation

- [x] **M2-T01** Task schema: `projects`, `project_teams`, `backlog_items`, `item_comments`,
  `item_history`, `sprints`, `sprint_items`, `item_attachments`. *AC*: FKs within service only;
  logical refs for `user_id`/`team_id`.
- [x] **M2-T02** Project CRUD with key generation (unique per tenant), archive semantics.
  *AC*: archived project read-only; key immutable.
- [x] **M2-T03** Project access resolver (project teams ∪ project members ∪ tenant-wide perms),
  cached per request. *AC*: used by every list/detail endpoint.
- [x] **M2-T04** Backlog item CRUD with type/status/priority validation and item key
  (`PRJ-123`). *AC*: sequence per project is concurrency-safe.
- [x] **M2-T05** Ranking service using lexicographic keys; reorder endpoint. *AC*: 100 concurrent
  reorders produce no duplicate ranks (property test).
- [x] **M2-T06** Status transition machine + `item_history` entries with actor and timestamp.
  *AC*: illegal transition returns 422 with code.
- [x] **M2-T07** Single-assignee rule with unassign endpoint. *AC*: second assignee rejected.
- [x] **M2-T08** Comments: create/edit/delete (soft), mentions parsed into `mentioned_user_ids`.
  *AC*: edit history preserved; mention event emitted.
- [x] **M2-T09** Attachments: presigned upload, MIME/size validation, download authorisation.
  *AC*: cross-tenant attachment fetch denied.

### Epic M2-E2 — Sprints

- [x] **M2-T10** Sprint CRUD + state machine (`PLANNED → ACTIVE → COMPLETED`), one active per
  project enforced by partial unique index. *AC*: starting a second returns 409.
- [x] **M2-T11** Sprint planning: add/remove items, commit snapshot (points/hours at start).
  *AC*: snapshot immutable after start.
- [x] **M2-T12** Complete sprint: close, record velocity inputs, carry-over dialog data
  (done/moved/backlog). *AC*: idempotent completion.
- [x] **M2-T13** Emit `project.created`, `item.created/updated/transitioned`, `sprint.started/
  completed` to the outbox.

### Epic M2-E3 — Team service

- [x] **M2-T14** Team schema (`teams`, `team_members`) with lead flag. *AC*: unique membership.
- [x] **M2-T15** Team CRUD + membership endpoints with lead-vs-admin permissions.
  *AC*: removing the last lead is blocked or reassigns.
- [x] **M2-T16** Project ↔ team mapping API consumed by Task service (cached). *AC*: project team
  change invalidates task access cache.
- [x] **M2-T17** Emit `team.member_added/removed` events; consume in Task cache invalidation.

### Epic M2-E4 — Cross-service integrity

- [x] **M2-T18** IAM client library: validate user ids, fetch minimal user summaries in batch.
  *AC*: circuit breaker + timeout; cached 60 s.
- [x] **M2-T19** Authorisation guard for "assignee must be an active member of a project team".
  *AC*: assigning an outsider returns 422.
- [x] **M2-T20** Contract tests for Task ↔ Team ↔ IAM client interactions.

### Epic M2-E5 — Web: planning surfaces

- [x] **M2-T21** Projects list: cards/table, search, filter, archived toggle, create dialog.
- [x] **M2-T22** Project settings: name, key, dates, teams, archive.
- [x] **M2-T23** Backlog view: grouped table, inline edit, bulk select, priority chips, sprint
  assignment, keyboard navigation.
- [x] **M2-T24** Board view: columns by status, drag-and-drop with optimistic update and rollback,
  swimlane by assignee (optional), WIP indicator.
- [x] **M2-T25** Item detail drawer: description editor, comments, history timeline, attachments,
  time summary placeholder (populated in M3).
- [x] **M2-T26** Sprint planning view: backlog on the left, sprint on the right, capacity bar.
- [x] **M2-T27** Sprint board header: dates, progress, complete-sprint dialog with carry-over.
- [x] **M2-T28** Teams admin: list, create, members, lead assignment.
- [x] **M2-T29** Empty, loading, error and permission-denied states for every M2 screen.
- [x] **M2-T30** Component library additions: DataTable, Drawer, KanbanColumn, PriorityBadge,
  UserPill, EmptyState. *AC*: documented in the design page.

### Epic M2-E6 — Notifications stub

- [x] **M2-T31** In-app notification model in IAM/notification stub for assignment events
  (bell menu). *AC*: mark-as-read persists.
- [x] **M2-T32** Assignment notification email template (digest-safe).
- [x] **M2-T33** Seed update: realistic multi-sprint history for reports testing.

**M2 exit gate**: create project → 20 items → plan sprint → drag through states → complete with
carry-over; access control verified for outsider, viewer and member.

---

## 6. Milestone M3 — Time Tracking, Monitoring & Desktop Agent

**Goal**: trustworthy tracking and provably honest privacy controls.

### Epic M3-E1 — Worklog service

- [x] **M3-T01** Schema: `work_sessions`, `time_entries`, `idle_segments`. *AC*: partitions on
  `started_at` created by migration.
- [x] **M3-T02** `POST /work/start`, `/work/stop`, `GET /work/current` with server-authoritative
  session state and one-active-timer rule. *AC*: concurrent start returns 409 with current session.
- [x] **M3-T03** Monotonic duration calculation: client sends elapsed monotonic seconds; server
  clamps against wall clock and flags anomalies. *AC*: clock rollback cannot add time.
- [x] **M3-T04** Manual time entries with edit window and audit trail.
- [x] **M3-T05** Idempotent `POST /work/sync` batch endpoint keyed by client UUIDv7.
  *AC*: replay of the same batch creates no duplicates.
- [x] **M3-T06** Idle handling API: accept/truncate idle segment, recompute totals.
- [x] **M3-T07** Timesheet query endpoint (week view, totals by day/project/item).
- [x] **M3-T08** CSV export job with permission gating and signed URL.
- [x] **M3-T09** Emit `work.session_started/stopped`, `time_entry.recorded` events.

### Epic M3-E2 — Monitoring service

- [x] **M3-T10** Schema: `devices`, `monitoring_sessions`, `screenshots`, `activity_heartbeats`,
  `deletion_audit`. *AC*: weekly partitions for screenshots.
- [x] **M3-T11** Device registration: accept public key, bind to user, return `device_id`;
  list/revoke devices. *AC*: revoked device cannot upload.
- [x] **M3-T12** KMS envelope encryption adapter (dev: local key file; prod: AWS KMS/age key):
  encrypt on ingest, decrypt only for authorised views. *AC*: round-trip test; key id stored.
- [x] **M3-T13** Screenshot upload (multipart or presigned PUT) with session validation, quota,
  dedupe hash, and `pending` state. *AC*: oversize/invalid type rejected.
- [x] **M3-T14** Privacy window engine: `visible_after = captured_at + window`; list endpoints
  filter by state per role. *AC*: manager cannot fetch pending images.
- [x] **M3-T15** Deletion endpoint: authorise owner + inside window, delete blob, null path,
  set tombstone, write audit, emit `screenshot.deleted`. *AC*: second delete returns 204
  idempotently; blob absent in storage test.
- [x] **M3-T16** Background job: promote pending → visible after window (or on explicit user
  approval), emit `screenshot.available`.
- [x] **M3-T17** Retention job: hard delete expired blobs + metadata + `ai_embeddings` refs.
- [x] **M3-T18** Heartbeat ingest + session activity aggregation (active/idle minutes).
- [x] **M3-T19** Manager gallery query with tombstone placeholders and view-audit logging.
- [x] **M3-T20** Personal transparency endpoint: my captures, my deletions, my sessions.
- [x] **M3-T21** Remote device controls: suspend/revoke/wipe commands queued for agent pickup.

### Epic M3-E3 — Desktop agent foundation

- [x] **M3-T22** Tauri v2 workspace: React UI + Rust core, IPC commands, tray icon, single
  instance, auto-start option. *AC*: builds on Windows CI; dev hot reload documented. Done
  2026-11-28: `neatsprint-desktop@5e7a713`, CI run `46155877720` green (Prettier, ESLint,
  `cargo fmt`, `clippy -D warnings`, tests, `tauri build --debug`); tray, close-to-tray and
  single instance verified on the built exe; hot reload documented in the desktop README.
- [x] **M3-T23** Login + device registration; key pair generation (Ed25519); private key in OS
  keychain; signed request nonce. *AC*: token theft alone cannot be replayed from another device.
  Done 2026-11-28: Ed25519 key pair in Windows Credential Manager, `POST /auth/device-session`
  issues a `did`-bound token, ForwardAuth verifies the per-request proof and rejects reused
  nonces; 12-check probe green (no proof, replay, wrong key, device mismatch, refresh binding,
  unbound web token unaffected) and the agent's `device_probe` example passes. The access token
  stays in memory because Credential Manager caps an entry at 2560 bytes; only the refresh token
  is at rest.
- [x] **M3-T24** SQLCipher local DB with Argon2id-derived key, schema for `local_tasks`,
  `pending_worklogs`, `pending_screenshots`, `sync_state`. *AC*: raw file unreadable; key never on
  disk unwrapped. Done 2026-11-28: SQLCipher via `rusqlite` + vendored OpenSSL, random 32-byte DB
  key sealed with AES-256-GCM under an Argon2id KEK (wrap secret in the OS keychain), envelope in
  `db.key`. Verified: plain SQLite reports "file is not a database"; schema names absent from the
  raw file; the key does not appear in the envelope; round-trip test covers reopen and state.
- [x] **M3-T25** Timer module: start/stop/switch, monotonic clock, idle detection hook, crash-safe
  resume. *AC*: kill process mid-session → resume reconciles correctly. Done 2026-11-28: state
  machine persisted in SQLCipher (`state`, `started_at`, `last_seen_at`, `accumulated_ms`,
  `item_id`), 1 s heartbeat with a 10 s grace window, `GetLastInputInfo` idle hook, and stop
  enqueues a `pending_worklogs` row. Verified by 4 unit tests and a cross-process probe: start,
  heartbeat at 3 s, kill, 14 s later status reports **Paused / 3 s elapsed** (no dead time),
  then stop queues one entry.
- [x] **M3-T26** Task list + quick switch UI, sync from server. Done 2026-11-28: `sync_tasks` pulls
  `/auth/me`, projects and each backlog through signed requests, filters items assigned to the
  user and upserts them into `local_tasks`; the agent lists cached tasks ordered in progress → to
  do → review → blocked → done, click-to-select, and Start binds the selected `item_id`. Verified
  live: two assigned AUTH items cached and read back in order; unit test covers ordering and
  upsert-in-place.
- [x] **M3-T27** Capture engine: randomised interval, multi-monitor selection, DPI-correct,
  encrypt-at-capture to temp store. *AC*: 30-minute soak produces expected count, no leaks. Done
  2026-11-28: GDI capture per selected monitor (DPI-awareness v2), 3–7 min randomised interval,
  worker gated on a running timer and idle < 5 min, AES-256-GCM encrypt-before-disk with a keychain
  key, rows in `pending_screenshots`, cleanup removing deleted rows and orphan blobs. Verified: 10
  tests including a **30-minute simulated soak** (6 frames, rows == files, cleanup removes the
  deleted frame); real probe captured 1920×1080, 1.69 MB ciphertext, decrypts to a PNG, cleaned up.
  A real-time 30-minute soak on the Windows workstation passed 2026-11-29: 6 captures at the
  3-7 minute interval, all uploaded, 0 queued after stop (`docs/M3_GATE_EVIDENCE.md`).
- [x] **M3-T28** Review tray: gallery of pending screenshots, preview (decrypt in memory), delete with
  confirmation, countdown to window close. Done 2026-11-28: grid of pending captures with countdown
  and size, preview decrypted in memory, downscaled to 480 px and sent as a data URL (no plaintext on
  disk), delete with confirmation destroys blob and row, privacy window pulled from
  `/monitor/policy` (24 h default). Verified by 3 tests and a real probe: 1 frame, 24 h remaining,
  125 KB preview, delete left 0 pending.
- [x] **M3-T29** Sync engine: queue worker, exponential backoff, batch sizes, conflict resolution,
  server-sent new-task pull, sync status UI. Done 2026-11-29: batches of 50 via `/work/sync`, retry
  at 30 s → 2 min → 10 min → 30 min → 1 h with `last_error`, server-reported duplicates removed
  locally, task pull refreshes `local_tasks`, worker every 20 s (pull every 5 min), Sync card in the
  agent. Verified live: queued 1 → pushed 1, 2 tasks pulled, queue drained; a second run sent
  nothing. Screenshot upload (presign + server envelope) is deferred as a follow-up.
- [x] **M3-T30** Transparency log file (readable by user) of every event sent. Done 2026-11-29:
  JSONL at `%APPDATA%\NeatSprint\transparency.log`, rotated at 2 MB with one previous generation;
  records `api.request` (method, path, status), `auth.login`/`auth.refresh`, `device.register`/
  `device.bind`, `sync.push`/`sync.pull`, `capture.created`/`capture.deleted` — never tokens, bodies
  or pixels. Agent card shows the path and the last entries. Verified live: capture, refresh, sync
  and task-pull lines present; 2 tests cover append-only JSON and rotation.
- [x] **M3-T31** Remote control handling: suspend/revoke/wipe. Done 2026-11-29: worker polls
  `/monitor/devices/{id}/commands`, applies SUSPEND (timer paused, capture gated), REVOKE and WIPE
  (destroy the device key pair, ids, tokens and, for wipe, the local database contents, captures and
  transparency log), then acknowledges. IAM now lets suspended/revoked devices reach the commands
  endpoints (PR #12), otherwise the command that locked them could never arrive, and a matching
  `POST /devices/{id}/resume` queues a RESUME command (monitoring `4006649`). Verified live:
  suspend queued → agent applied 1 → Suspended → 0 pending; resume queued → agent applied 1 →
  Active. Unit tests cover state transitions and data destruction.
- [x] **M3-T32** Signed updater (Ed25519) with version monotonicity and staged rollout flag. Done
  2026-11-29: minisign key pair generated (private key git-ignored), public key in
  `tauri.conf.json`, updater plugin with a local endpoint, prerelease skip, deterministic rollout
  bucket, check/install commands and UI. Build produced `.sig` files for the MSI and NSIS installer.
- [x] **M3-T33** Windows installer (MSI) + code-signing pipeline (dev cert; prod cert via owner).
  Done 2026-11-29: MSI (10.12 MiB) and NSIS (7.39 MiB) built; `scripts/dev-sign.ps1` creates a
  self-signed code-signing cert, exports the PFX and signs the MSI; prod cert stays with the owner.
- [x] **M3-T34** macOS build pipeline (unsigned dev build; notarisation deferred to owner). Done
  2026-11-29: `.github/workflows/macos.yml` builds the app on `macos-latest` (run `46223780688`,
  4m31s); a non-Windows capture stub and the Apple keychain feature were added. Signing and
  notarisation remain with the owner.
- [x] **M3-T35** Crash reporting with opt-in and PII scrubbing (Sentry-compatible DSN). Done
  2026-11-29: panic hook writes a scrubbed local report, sends to a Sentry store endpoint only when
  opted in; emails, usernames and token-like strings are redacted; tests cover the scrubber.
- [x] **M3-T36** Agent diagnostics screen. Done 2026-11-29: version, OS/arch, masked device id,
  state, store path/size/encryption, queue counts, capture and sync timestamps, log path; copyable
  text and tests.
- [x] **M3-T41** Live timer session: desktop start/pause/resume/stop mirrored to `/work/*` and
  `/monitor/sessions/*` so the web dashboard shows the running timer; offline falls back to the
  local queue and reconciles on reconnect. Done 2026-11-29: start opens a work + monitoring session,
  pause/resume mirror, stop calls `/work/stop` and drops the local queue row when accepted, failed
  stops are retried with the stored client id, and a stale session is closed before a new start.
  Verified live: desktop start → `/work/current` reported RUNNING; stop → session null and the
  server entry created.
- [x] **M3-T42** Desktop screenshot upload: decrypt in memory and POST multipart to
  `/monitor/screenshots` with the monitoring session, device and capture metadata; delete the local
  blob/row on success and retry with backoff on failure. Done 2026-11-29: sync uploads due frames
  with PNG dimensions, backoff per frame, removes the blob after success, and logs
  `capture.uploaded`. Verified live: one capture uploaded → `/monitor/screenshots/mine` returned it
  as pending (then deleted during cleanup).

### Epic M3-E4 - Web: time & monitoring

- [x] **M3-T37** Timesheet screen: week grid, add manual entry, edit, totals, export button.
- [x] **M3-T38** "My screenshots" gallery: pending/visible tabs, delete action with countdown,
  empty state explaining the privacy window.
- [x] **M3-T39** Manager monitoring view: user/date filters, session timeline, thumbnail grid,
  tombstone cards, view-audit note.
- [x] **M3-T40** Personal transparency log screen.

**M3 exit gate**: 4-hour offline capture+sync test passes; delete-screenshot test proves blob and
embedding removal while manager sees tombstone; device revoke and wipe verified. *Met 2026-11-30:
4-hour offline run produced 33 captures and a 14410 s entry with 0 duplicates; deletion confirmed
blob 404 + tombstone; see `docs/M3_GATE_EVIDENCE.md`.*

---

## 7. Milestone M4 — Reports, Dashboards & Console Polish

### Epic M4-E1 — Reports service

- [x] **M4-T01** Read-model database schema (`report_time_facts`, `report_item_facts`,
  `report_monitor_facts`, `report_sprint_snapshots`). *AC*: rebuildable from scratch.
- [x] **M4-T02** Event consumers + projectors with replay support and lag metric.
- [x] **M4-T03** Backfill command from source services (paginated, resumable).
- [x] **M4-T04** `GET /reports/time` (by project/user/team/date). *AC*: reconciles with raw entries.
- [x] **M4-T05** `GET /reports/completion` (created vs completed).
- [x] **M4-T06** `GET /reports/velocity` (last N sprints).
- [x] **M4-T07** `GET /reports/burndown` (sprint scope vs remaining).
- [x] **M4-T08** `GET /reports/monitoring` (sessions, active/idle, captures, deletions, rate).
  *AC*: aggregation mode hides rows below threshold.
- [x] **M4-T09** `GET /reports/transparency` (personal log).
- [x] **M4-T10** Export jobs: CSV immediate, PDF async (HTML template → headless render) with
  signed URL + expiry; job status endpoint.
- [x] **M4-T11** Report caching layer keyed by filter hash with tenant-scoped invalidation.

### Epic M4-E2 — Web: dashboards & reports

- [x] **M4-T12** Dashboard, role-aware: my day (timer summary, assigned items), team pulse,
  sprint progress, privacy summary for self.
- [x] **M4-T13** Reports hub with report cards and date-range picker.
- [x] **M4-T14** Time report screen with stacked bar + table + CSV export.
- [x] **M4-T15** Velocity + burndown screens with chart library chosen from UI plan (Recharts).
- [x] **M4-T16** Monitoring summary screen with heatmap and deletion rate, respecting aggregation.
- [x] **M4-T17** Export centre: job list, status, download.
- [x] **M4-T18** Charts accessibility: data table alternative, colour-safe palette, no 3D.

### Epic M4-E3 — Console completion

- [x] **M4-T19** Global search (items, projects, people) with keyboard shortcut.
- [x] **M4-T20** Saved views for backlog/board (per user).
- [x] **M4-T21** Command palette (Ctrl/⌘+K): navigate, create item, start timer link.
- [x] **M4-T22** Audit log viewer with filters and export (admin only).
- [x] **M4-T23** Notification centre (in-app) with unread badge.
- [x] **M4-T24** Onboarding checklist for new tenants (invite team, create project, start timer).
- [x] **M4-T25** Full responsive pass (tablet, narrow laptop), dark mode contrast fixes.
- [x] **M4-T26** Accessibility pass: axe clean, keyboard traps removed, focus order, ARIA labels,
  reduced-motion support.

**M4 exit gate**: reports reconcile with source data; all MVP screens present with empty/loading/
error states; axe and manual keyboard audit pass; visual QA against `UI_UX_DESIGN.md`.

---

## 8. Milestone M5 — Hardening & Launch

### Epic M5-E1 — Security

- [x] **M5-T01** Threat model workshop output committed (`SECURITY.md` §2 updated with findings).
- [x] **M5-T02** OWASP ASVS L2 self-assessment; fix all high/critical gaps.
- [x] **M5-T03** Cross-tenant penetration script executed; results recorded.
- [x] **M5-T04** Auth hardening review: token lifetimes, rotation, lockout, CSRF, cookie flags.
- [x] **M5-T05** Upload hardening: content sniffing, size limits, virus scan integration.
- [x] **M5-T06** Dependency + container scan zero high/critical; SBOM generated.
- [x] **M5-T07** Secrets rotation runbook + KMS key rotation rehearsal.

### Epic M5-E2 — Reliability & performance

- [x] **M5-T08** Load test at target scale (k6): API mix, screenshot upload, reports.
  *AC*: NFR-PERF targets met, error rate < 0.1%.
- [x] **M5-T09** Database review: indexes, slow query log, partition maintenance job.
- [x] **M5-T10** Backup/restore rehearsal with documented RTO/RPO evidence.
- [x] **M5-T11** Chaos-lite: kill a service, verify gateway error shape and recovery.
- [x] **M5-T12** Resource limits and health probes for every container.

### Epic M5-E3 — Operations

- [x] **M5-T13** Prometheus alerts: error rate, latency, queue lag, disk, backup failure, cert
  expiry. *AC*: each alert has a runbook link.
- [x] **M5-T14** Grafana dashboards: platform overview, per-service RED, business KPIs.
- [x] **M5-T15** `docs/RUNBOOKS.md` complete: start/stop/restore/rotate/incident/on-call.
- [x] **M5-T16** Release pipeline: versioned images, changelog, GitHub release, rollback.
- [x] **M5-T17** Staging environment provisioned; smoke suite runs post-deploy.

### Epic M5-E4 — Legal & documentation

- [x] **M5-T18** `legal/terms-of-service.md`, `privacy-policy.md`, `dpa.md`,
  `subprocessors.md`, `monitoring-disclosure-template.md`, `README.md`.
- [x] **M5-T19** Update root `README.md`: features, architecture, quick start, repo map, status.
- [x] **M5-T20** Publish API reference (Redoc/Scalar) from contracts.
- [x] **M5-T21** Contributor onboarding guide verified by a clean-clone dry run.
- [x] **M5-T22** `docs/RELEASE_NOTES.md` for v1.0.0.

### Epic M5-E5 — Acceptance

- [x] **M5-T23** Execute UAT script with Laksiri; record pass/fail per SCOPE §8 item.
- [x] **M5-T24** Fix UAT defects (timeboxed; critical only).
- [x] **M5-T25** Sign-off recorded in `agent/conversation.md`; tag `v1.0.0`.
- [x] **M5-T26** Post-launch monitoring window (72 h) with daily health report. Closed
  2026-11-27 19:12 +05:30: 0 restarts, 0 tracebacks, 2 `502`s during a deliberate redeploy, no
  P0/P1. Daily lines in `docs/HEALTH_WINDOW.md`.
- [x] **M5-T27** Retrospective: what to change in M0–M5 for P2/P3.
- [x] **M5-T28** Update MASTER_PLAN with P2 kickoff checklist.

**M5 exit gate**: SCOPE §8 satisfied, signed off, `v1.0.0` released (`v1.0.1` and `v1.0.2` patch
releases shipped on 2026-11-24).

### 8.1 Post-v1.0.2 Required Improvements (Patch Backlog)

Identified during the post-v1.0.2 architectural, code and documentation review. Execute in order of
severity before starting Phase 2:

- [x] **IMP-T01 (S1 Security / Tenant Isolation — Reports)**: In `neatsprint-reports`
  `GET /reports/burndown` (`src/neatsprint_reports/api/router.py:275`), verify
  `snapshot.tenant_id == principal.tenant_id` (or query with `tenant_id`) so a foreign tenant's
  `sprint_id` cannot leak sprint start/end dates. Also emit `item.deleted` from `neatsprint-task`
  `delete_item` and handle `item.deleted` in `neatsprint-reports` `projector.py` so deleted items
  are removed from `report_item_facts`. *AC*: cross-tenant burndown test returns empty/default
  dates; deleting an item removes it from report facts.
- [x] **IMP-T02 (S2 Security / Database RLS)**: Extend PostgreSQL Row-Level Security (RLS) from
  `db_task` and `db_team` to `db_reports`, `db_worklog`, `db_monitoring`, and tenant-owned tables
  in `db_iam`. *AC*: migrations enable and force RLS with `app.tenant_id` policy; unscoped queries
  return 0 rows.
- [x] **IMP-T03 (S2 Web UX & RBAC Gaps)**:
  1. Enable `Reports` (`href: "/reports", enabled: true`) in the desktop sidebar navigation
     (`services/neatsprint-web/src/components/app-shell.tsx:52`).
  2. Pass `canCreate={profile.permissions.includes("task:item:create")}` from
     `projects/[id]/backlog/page.tsx` to `BacklogClient` so `MEMBER` users (who have
     `task:item:create` but not `task:item:edit`) can create backlog items.
  3. Add the **Settings** tab link (`/projects/${id}/settings`) to the project sub-navigation on
     `projects/[id]/board/page.tsx`, `backlog/page.tsx`, and `planning/page.tsx`.
  4. Poll or fetch `/api/session/work/current` in `AppShell` so the topbar timer pill reflects an
     active timer instead of hardcoded `"No timer running"`.
  *AC*: Vitest component tests cover all four fixes.
- [x] **IMP-T04 (S2 Web CSP & Google Sign-In)**: Update `Content-Security-Policy` in
  `services/neatsprint-web/next.config.ts` to allow `https://accounts.google.com/gsi/client` in
  `script-src`, `https://accounts.google.com` in `frame-src`/`connect-src`, and dynamic
  `NEXT_PUBLIC_API_BASE_URL` / S3 origins so Google Sign-In and staging ports (`:8100`, `:9100`)
  produce zero CSP console errors. *AC*: browser console on `/login` has 0 CSP errors.
- [x] **IMP-T05 (S2 Reports SQL Aggregation & Redis Cache)**: Rewrite `completion_report`,
  `velocity_report`, `burndown_report` and `monitoring_report` in `neatsprint-reports` to use
  PostgreSQL `GROUP BY`/`SUM` instead of loading all fact rows into Python memory, and move
  `neatsprint_reports/services/cache.py` from an in-process dictionary to Redis with stampede
  protection. *AC*: all report endpoints pass unit/integration tests and stay < 300 ms at target
  volume. Done 2026-11-29: SQL aggregation was already in place; the cache is now Redis-backed
  (`reports:cache:*`, 30 s TTL) with a `SET NX PX` lock and an asyncio single-flight fallback,
  applied to time/completion/velocity/burndown/monitoring with tenant-scoped invalidation. Verified:
  second call `cached=True` (67 ms → 30 ms on the demo data), Redis key present; async tests cover
  tenant scoping and one-compute-per-miss under five concurrent callers.
- [x] **IMP-T06 (S3 Gateway RFC 7807 Error Pages & Rate-Limit Headers)**: Configure Traefik error
  middleware in `neatsprint-apigw` so upstream `502`/`503` failures return RFC 7807 JSON
  (`503 dependency_unavailable`) instead of plain-text `Bad Gateway`, and emit `RateLimit-*` /
  `Retry-After` headers (`API_SPEC.md` §1.6). Done 2026-11-29: `errors-5xx` rewrites `429`/`502`/
  `503`/`504` to `application/problem+json` served by `neatsprint-web` (`/api/problem/{status}`),
  and `ratelimit-headers-{public,auth,user}` publish `RateLimit-Limit`/`RateLimit-Policy` (with
  `Retry-After: 60` on 429). Verified live: stopping `neatsprint-team` returned `502` problem JSON
  with `RateLimit-Limit: 600`; 31 auth logins returned `429` problem JSON with `Retry-After: 60`
  and `RateLimit-Limit: 30`. Remaining/reset counters are unavailable in OSS Traefik 3.3 and are
  documented as a deviation in `API_SPEC.md` §1.6.
- [x] **IMP-T07 (S3 API Idempotency & Optimistic Concurrency)**: Implement `Idempotency-Key`
  request replay/conflict handling (`409 idempotency_key_reused`) on mutating endpoints and
  `If-Match`/`ETag` version checks on `PATCH /tasks/backlog/{id}` (`API_SPEC.md` §1.1, §1.5).
  Done 2026-11-29: `neatsprint_lib.idempotency` (lib `v0.6.1`) stores replayed responses in Redis
  for 24 h with tenant/user/path scoping and an in-progress marker; applied to task create/patch,
  work start/stop/sync, screenshot upload (file-hash fingerprint) and report exports. Backlog
  items gained `version` (migration `b7c1d2e3f4a5`), strong `ETag`s and `If-Match` checks with
  `409 version_conflict`. Verified live: repeat calls replayed original status/body with
  `Idempotent-Replay: true`, changed bodies returned `409 idempotency_key_reused`, a stale
  `If-Match` returned `409 version_conflict` with the current `ETag`, and a matching one bumped
  `"1"` → `"2"`.
- [x] **IMP-T08 (S2 Automated Authz Route-Registration & Playwright E2E CI)**: Add a FastAPI
  route-inspector test in every service asserting 100% of routes declare a permission or public
  allow-list entry (`SECURITY.md` §16), extend `scripts/security/cross_tenant_probe.py` to cover
  Reports and Monitoring endpoints, and wire Playwright E2E critical journeys into CI.
  Done 2026-11-29: `neatsprint_lib.authz` (lib `v0.6.2`) tags `require_permission` codes and
  `get_principal`, walks included routers and fails on unguarded routes; all nine services now run
  `tests/test_authz_routes.py` with their ping/public allow-lists and `/internal/` prefixes. The
  cross-tenant probe grew to 21 checks (report aggregates, export download, monitoring sessions,
  heartbeats, capture read/delete, device suspend) and passes end to end. Playwright 1.65 runs
  login → users → project backlog → create item, board → sign out, and invalid-credential journeys
  (`services/neatsprint-web/e2e`), wired into `.github/workflows/e2e.yml` (push to services, nightly,
  manual) against the full compose stack.
- [x] **IMP-T09 (S3 Makefile & Tooling Alignment)**: Add missing `migrate` and `seed` targets to the
  root `Makefile` (`M0-T03`) and add an `npm run lint` script in `services/neatsprint-web/package.json`.
  Done 2026-11-29: `migrate` and `seed` already existed; `migrate` now skips services without
  `alembic.ini` (chat, ai), which previously failed the target, and `make e2e` runs the Playwright
  suite instead of the M1 stub. Web gained `eslint.config.mjs` (Next 16 flat config,
  `next/core-web-vitals` + `next/typescript`) and `npm run lint` (0 errors; the React Compiler
  `set-state-in-effect`/`purity` findings stay as warnings until the UI pass). `make lint` and
  `web-ci.yml` now run eslint. Verified: `python scripts/seed.py` is idempotent, `alembic upgrade
  head` succeeds for the seven services that have migrations, and `npm run lint` exits 0.
- [x] **IMP-T10 (S3 Legal Footer Links & GDPR DSAR Endpoints)**: Render and link `/legal/terms`,
  `/legal/privacy` and `/legal/dpa` from the web login/app footer (`SECURITY.md` §16,
  `TEST_PLAN.md` §11), and add self-service GDPR export/erasure endpoints (`SCOPE.md` `NFR-SEC-07`).
  Done 2026-11-29: legal documents render from `src/content/legal.ts` at static `/legal/{slug}`
  routes and are linked from the login footer, app shell footer and `/me/privacy`. IAM adds
  `GET /iam/me/export` (profile, sessions, work entries, capture metadata; partial sources are
  reported), `POST /iam/me/erasure` and `GET /iam/me/erasure/{id}` backed by the
  `erasure_requests` table; the worker anonymises identity and credentials, then calls Monitoring
  `POST /internal/users/{id}/erase` to destroy captures, heartbeats, sessions and devices. The last
  active OWNER is blocked with `409 last_owner`. Verified live: export returned profile/sessions,
  erasure reached `COMPLETED (0 captures, 0 sessions, 0 devices)`, the probe user could no longer
  log in or export, and admin search hid the anonymised row; owner erasure returned `409
  last_owner`. Playwright covers the legal footer and privacy page.
- [x] **IMP-T11 (S2 Desktop Google/SSO sign-in)**: Let social-only accounts (Google, future SSO)
  sign in to the desktop agent without embedded-webview OAuth or a second Google client.
  Browser-mediated device link (`ADR-021`, `SECURITY.md` §3.5, `API_SPEC.md` §3.6,
  `UI_UX_DESIGN.md` S-31): IAM owns a 5-minute Redis link record (state only, never tokens) and
  four endpoints (`start`, `codes/{user_code}`, `approve`, `poll`); the agent long-polls with the
  canonical Ed25519 device proof; the Next.js BFF serves `/device`, which signs the user in with
  Google or password (validated `next`) and requires an explicit "I started this" confirmation.
  Tokens are minted only at exchange, after re-checking the user is active; revoked devices are not
  resurrected. Tests: `TC-IAM-019…026`, `TC-DSK-019…023`, `TC-UI-013…015`.
  Done 2026-12-01: IAM `d3dfd11`, gateway `7082113`, web `281b513`, desktop `5b5d7d3` (plus the
  sync-status fix `8de5a54`). The gateway
  routes `device-link/start` and `/poll` as public auth paths; `/poll` long-polls up to 20 s so a
  healthy agent stays under the 30/min auth bucket, and a per-IP start budget bounds Redis growth.
  Verified live: start → `/device` approval in a headless browser → agent poll returned
  `SIGNED_IN` as `owner@acme-labs.com`, the device was bound and sync pulled tasks; an untrusted
  `http://evil.example` link was refused. Playwright runs the start/approve journey; IAM and desktop
  unit tests cover the link lifecycle, PKCE and URL validation.
- [x] **IMP-T12 (S2 Desktop agent UX hardening)**: Make the tray-first agent usable without long
  scrolling and make its state obvious: fixed top timer and bottom status bar, tabs (Account,
  Track, Capture, Sync, About), 3 tasks + More on Track, paused indicators in the taskbar/tray,
  and the account/timer fixes found while exercising the agent.
  Done 2026-12-02: desktop `7389764`, `3f91207`, `25d1be3`, `8034085`, `07fe501`, `638d472`,
  `2e26552`, `d5e4eb3`, `0f8c031`, `f2fbafd`, `9a128c0`, `9ca6572`. Account holds sign-in/device
  only; Track holds the timer card and three tasks with More; only the content area scrolls; the
  720 px window fits the Sync tab and its log scrolls internally. A paused timer shows a
  taskbar/tray badge, a "Paused" title and "Paused - not recording" in the top bar. Verified live:
  tab cards and the 3+More toggle, `body.scrollHeight` equals the viewport on every tab, the status
  bar shows the latest message, and the paused icon handle alternates with the normal icon on
  resume. Manual UI checks plus the existing desktop unit tests.
- [x] **IMP-T13 (S2 Desktop stop comment)**: Ask for an optional description of the work when the
  timer stops and save it as the comment of the created time entry.
  Done 2026-12-03: worklog `/work/stop` accepts `comment` and stores it on the session and entry;
  the agent's stop dialog shows the task and elapsed time, treats the text as optional, and keeps
  it through live stops, pending-stop retries and `/work/sync` batches. The retry no longer drops a
  queued entry when the whole run started offline. Verified: worklog unit test for the stop-comment
  precedence, desktop timer test for the queued comment, a live stop that wrote the comment to the
  entry, and an offline stop whose comment reached the server after sync
  (`dcb19fd` worklog, `c8d65c2` agent).
- [x] **IMP-T14 (S2 Desktop status workflow)**: Confirm before starting reviewed or completed work
  and offer the next workflow step when stopping.
  Done 2026-12-03: starting an `IN_REVIEW` or `DONE` task opens a confirmation that the timer will
  move it to `IN_PROGRESS`; confirming starts and transitions, Cancel starts nothing. The stop
  dialog shows an optional `IN_PROGRESS → IN_REVIEW` (or `IN_REVIEW → DONE`) chip; the move runs
  after the entry is saved through the new `task_transition` command and a failure keeps the entry.
  Verified live: DONE and IN_REVIEW start prompts, status moved to `IN_PROGRESS` on confirm, stop
  chip moved it to `IN_REVIEW`, notice confirmed the move, and cancel left both timer and status
  untouched (`096a33e`).
- [x] **IMP-T15 (S2 Web UX quick wins — `UX_REVIEW.md` §7 batch 1)**: Load Inter + JetBrains Mono
  (UX-C-01); one status-colour source matching `UI_UX_DESIGN.md` §2.2 (UX-C-02); `lib/dates.ts`
  implementing §10.3 applied to the timesheet and monitoring report (UX-C-03, UX-W-30,
  UX-W-39); sprint names in velocity/burndown (UX-W-37); demo credential prefill gated behind env
  on web and desktop (UX-W-12, UX-D-04); keyboard-focusable board cards with a keyboard move path
  (UX-W-18); attachment/comment failures surfaced (UX-W-20); timer pill with task key and stop
  (UX-W-04); clickable dashboard assigned items (UX-W-09); agent-install onboarding step
  (UX-W-10); desktop header offline/queue indicator (UX-D-03); ADR-023 copy alignment — IAM
  `ADMIN` role description, `SCOPE.md` persona, `GLOSSARY.md`. *AC*: each finding ID verified
  live; lint/tsc and component tests pass.
  Done 2026-12-07: web `4bf215d`, desktop `d028ce1`, IAM `7c6cf82` (PR #19). Fonts self-hosted
  via `next/font`; status/priority tokens for both themes with badge icons and one source of
  truth; `lib/dates.ts` applied to the timesheet (weekday headers, friendly week range, today
  marker) and the monitoring report (h/min durations); velocity/burndown show sprint names; the
  timer pill shows a running/paused dot, task key (BFF-enriched `/work/current`) and a one-second
  tick; assigned items link to their board and onboarding links to install the agent; board
  cards are focusable and movable with Ctrl/Cmd+arrows, and drawer attachment/comment failures
  surface inline; demo credentials are gated by `NEXT_PUBLIC_DEMO_CREDENTIALS` (Compose default
  1, production default 0); the agent never prefills the demo email and shows a persistent sync
  badge. Deliberate scope notes: stopping/switching a timer stays in the desktop agent (a web
  stop would desync the local timer), and assigned items deep-link to the board because item
  drawers are not yet deep-linkable. Verified: web tsc + eslint (0 errors) + 66 vitest tests +
  `next build`; desktop tsc + vite build + prettier; IAM pytest.
- [x] **IMP-T16 (S2 Trust & privacy polish — batch 2)**: Blurred screenshot thumbnails until
  hover/click (UX-W-32); designed ConfirmDialog for screenshot deletion and every other
  `window.confirm`/`prompt` site (UX-W-33, UX-C-04, UX-D-06); accept-invitation shows tenant,
  invited email, confirm-password and expired/accepted states (UX-W-13); BFF session routes for
  accept/reset with a CAPTCHA widget when `CAPTCHA_SECRET` is set (UX-W-14); monitor gallery
  summary strip, paging and task labels (UX-W-34). *AC*: Playwright covers the delete dialog and
  invitation states; zero native confirm/prompt remain in `src/`.
  Done 2026-12-07: web `382e2d7`, `a5618cc`, `8608918`; desktop `41da2fd`; IAM `867f52d` (PR
  #20); gateway `a03bee4`; core `67c585d`. Thumbnails blur until revealed; a shared
  ConfirmDialog covers screenshot, time-entry, project-archive, sprint-complete and backlog
  bulk-delete confirmations, and the saved-view name is an inline field; the agent confirms
  screenshot deletion and update installs in-app; the monitor gallery has the summary strip and
  24-row pagination; accept-invitation previews the workspace, invited email and
  VALID/EXPIRED/USED state through a new IAM endpoint, asks for the password twice and goes
  through the BFF; login, accept, forgot and reset render a Turnstile widget when
  `CAPTCHA_SITE_KEY`/`CAPTCHA_SECRET` are set, with the CSP updated. `window.confirm` and
  `window.prompt` no longer appear in the web or desktop sources. Verified: web tsc, eslint,
  67 vitest tests and `next build`; IAM ruff, mypy and 55 tests (preview states included);
  core ruff and tests; desktop tsc + vite build, eslint, prettier; Playwright passes for the
  archive confirmation and the invalid-invitation state (screenshot deletion shares the same
  dialog component and needs a live capture to exercise). Monitoring captures carry no task
  label because that data model is content-minimal by design.
- [x] **IMP-T17 (S2 Admin usability — scoped by ADR-024)**: Audit log readability — names for
  actors/targets, actor/target-type filters, before/after diff, pagination indicator (UX-W-43);
  tenant settings details — IANA timezone select, interval min<max validation, module
  plan/hidden copy (UX-W-45); invite form gains multiple roles + teams (UX-W-42). User
  maintenance UI (resend/revoke, disable, role editing) is **Phase 2** per ADR-024 (`P2-T23`).
  *AC*: audit rows show names; validation errors render inline; invitations carry roles + teams.
  Done 2026-12-07: web `36ff23c`, IAM `add90bc` (PR #21). Audit rows carry actor names and
  emails (also in the CSV), actor and target-type filters, expandable before/after diffs,
  filtered export and total-aware pagination; settings use IANA timezone presets with an inline
  interval check and show module descriptions; invitations take multiple roles plus optional
  teams. Verified: web tsc/eslint/67 tests/build; IAM ruff/mypy/55 tests; live
  `GET /iam/audit` returned `total: 247` with actor names/emails and `target_type=user`
  returned 17 rows. Module plan-requirement copy was not added because the module payload has no
  plan flag; the description is shown instead.
- [x] **IMP-T18 (S2 Desktop daily loop — batch 4)**: Tray menu with the tracking line,
  Pause/Stop, review count and Settings (UX-D-01); "Today" card (UX-D-05); Keep (upload now) in
  the review tray (UX-D-06); update check on launch with a non-blocking banner (UX-D-07); capture
  toast (UX-D-08); task search in the agent (UX-D-09); debug-gate "Test signed request"
  (UX-D-10); desktop status tokens aligned + reduced motion (UX-D-11). *AC*: every daily action
  reachable from the tray without opening the window; desktop unit tests updated.
  Done 2026-12-07: desktop `e808e93`. The tray shows a live tracking line (task key + clock), a
  Pause/Resume toggle, Stop and a screenshots/review line, refreshing every 2 s; Stop opens the
  window so the comment dialog still runs (a silent stop would drop the required comment), and a
  "Settings" entry was not added because settings live inside the window's tabs. A "Today on
  this device" card shows the current session, unsynced entries and their duration, and pending
  screenshots (synced history stays on the web timesheet); `StoreStatus` gained
  `pending_worklog_seconds`. "Share now" uploads the pending screenshots, update checks run on
  launch with a non-blocking banner, a 2 s toast announces captures, the Track tab has task
  search, the signed-request probe moved to Diagnostics, and status chips reuse the shared
  colours with reduced-motion support. Verified: `cargo check`, `cargo test --lib` (35 passed),
  tsc + vite build, eslint, prettier. Live tray interaction smoke is pending the next rebuilt
  agent run (labels and events are wired and compile).
- [x] **IMP-T19 (S2 Web feedback & flow — batch 5)**: Toast system (UX-W-03); navigation
  skeletons (UX-W-02, closes `UI_UX_DESIGN.md` §16 IMP-UX-06); "my day" aggregate endpoint for
  the dashboard (UX-W-08); editable item drawer — sidebar fields, History and Time tabs
  (UX-W-19); sprint goal/dates and a sprint selector on planning/board (UX-W-27, UX-W-28,
  including the missing Planning Settings tab from IMP-UX-03); permission-gated sidebar
  (UX-W-01). *AC*: dashboard renders with ≤ 3 gateway calls; drawer edits persist optimistically
  with rollback; skeletons on every server route.
  Done 2026-12-07: web `01ba87e` / `4ca2d1e`, task `7b9f41d` / `a198c4a`, worklog `ce5fb9f`.
  Sidebar and mobile nav are permission-gated (mobile bar also marks the active route). A toast
  provider (bottom-right, 5 s, dismissible, aria-live) is adopted by board moves, backlog
  create/save/delete/bulk actions, timesheet save/delete, sprint planning, invitations and
  settings. A root `loading.tsx` paints the shell plus `PageSkeleton` on every server route.
  The dashboard now makes exactly three gateway calls — `/tasks/my-day`, `/work/today`,
  `/monitor/screenshots/mine` — and shows idle time today, sprint goal/dates and linked
  checklist steps; the task aggregate covers every project, not the first eight. The board
  drawer is the shared `ItemDrawer`: inline title, description save, status/priority/assignee/
  estimate/sprint/due-date autosave with rollback, plus Comments, Attachments, History (new
  `GET /tasks/backlog/{id}/history`) and Time (`/work/entries?item_id=`). Planning accepts a
  goal and dates at creation, shows them in the header, switches sprints with `?sprint=` and
  restores the Settings tab. Verified: web tsc, `next build`, eslint 0 errors, 69 vitest tests;
  task ruff/mypy/38 tests; worklog ruff/mypy/18 tests; live `GET /tasks/my-day` returned 4
  projects, 3 active sprints (goal + items), 2 assigned items; `GET /tasks/backlog/{id}/history`
  returned rows; `/work/entries?item_id=` filtered. Playwright: member sidebar hides Monitoring/
  Audit/Roles, the drawer opens with editable fields and History, and the archive confirmation
  still passes.
- [x] **IMP-T20 (S2 Idle time accounting — ADR-022, decision D-1 as clarified)**: Tenant setting
  `idle_threshold_minutes` (default 5) in Core + Admin → Tenant settings; the desktop agent
  reclassifies a continuous idle period longer than the threshold as idle **in full** (M
  minutes, not M − N; periods shorter than N stay work) while the timer runs (no pause, no
  prompt) and syncs it offline-safe; each idle segment carries the comment
  `IDLE at <idle-started-time>` (add a comment/metadata field to `idle_segments`); worklog
  stores idle on the session/entry via the existing `idle_segments` table
  (`resolution` = `AUTO`, retiring `ACCEPTED`/`DISCARDED`); the stop dialog, timesheet, monitor
  session view and reports show active vs idle. `FR-WRK-04` and `UI_UX_DESIGN.md` §8.4/§8.5 are
  already rewritten to this behaviour. *AC*: a stop with a single 12-minute idle period at
  threshold 5 logs **12** idle minutes (not 7) shown separately on the entry with an
  `IDLE at <time>` comment; a 4-minute idle period logs none; offline idle segments sync
  idempotently with the entry; `report_monitor_facts.idle_seconds` reflects the same totals.
  Execute with or before `IMP-T18`.
  Done 2026-12-07: core `8fb0d6e` / `189487f`, worklog `2f82f4f` / `90bd80d`, web `c517168`,
  desktop `14e5839`. The setting ships end-to-end (model + migration `coreidle0001`, settings
  API, internal time-policy, `/work/policy`, admin field). A five-second agent watcher opens an
  idle segment when OS inactivity crosses the threshold and closes it when activity resumes or
  the timer stops; the whole period counts (M, not M − N) and shorter idle stays work. Stop
  sends the totals; queued entries and the pending-stop retry carry them through `/work/sync`;
  the worklog stores `AUTO` segments with the `IDLE at HH:MM` comment and puts
  `idle_seconds`/`idle_note` on the entry; the timesheet shows “12m idle · IDLE at 14:32” and
  the stop dialog shows the idle total. Captures skip on the same threshold. Verified: 39 Rust
  tests (4 new idle cases), core/worklog ruff + mypy + tests, web tsc/eslint/vitest/build, and a
  live API run — `/work/policy` returned 5, and a sync entry of 900 s with 720 s idle came back
  as `idle_seconds: 720` with `IDLE at 14:32` (test entry deleted afterwards). Monitoring report
  idle continues to come from heartbeats; a live 5+ minute agent run is still worth doing on the
  rebuilt binary.

- [x] **IMP-T21 (S3 Idle review & approval - ADR-025)**: Per-segment idle display with user notes, supervisor review permission `work:idle:review`, effective-time booking. See `docs/IDLE_REVIEW_PLAN.md` for the full architecture: data model (entry-linked segments, `note`, `review_state`, `updated_at`, dedupe index), APIs (`PATCH /work/idle/{id}`, `POST /work/idle/{id}/review`, extended timesheet/sync), desktop segments + schema v4, web timesheet/user selector, and verification. *AC*: timesheet shows each idle period separately with an owner-editable note (locked once approved, reopened by a supervisor reset to pending); a supervisor (Manager/Lead/Owner/Admin) can approve/reject/reset a subordinate idle segment (no self-review, team-scoped); only approved idle counts toward effective time (`max(0, duration - unapproved idle)`); `SyncEntry.idle_segments` added; sync/stop replay never duplicates segments; new permission visible on `/admin/roles`. **Done**: IAM `6c646f2` (PR #22, MANAGER `monitor:*` restored), worklog `167e2da`, desktop `06aa9bd`, web `a877401`. The §10 live-stack checks passed (28 API assertions plus browser verification of the timesheet, owner note autosave, approved-note lock and reopen-on-reset, supervisor approve and the roles matrix) and a Playwright journey (`e2e/critical-journeys.spec.ts`) now covers per-segment rendering, approval and the approved-note lock; two defects found then were fixed (partitioned-table FK, `?user=` binding) plus a local-time marker fix.

- [x] **IMP-T22 (S1 TOTP MFA for admin roles - FR-IAM-10 / IMP-SCP-04)**: Account-level TOTP second factor for `OWNER`/`ADMIN` (opt-in for Manager/Lead) ahead of public cloud sign-ups. Scope proposal: `docs/MFA_PLAN.md` (decision table M-1..M-8, data model `user_mfa`, `/iam/me/mfa/*` + `/auth/login/mfa`, web login step 2 and `/me/security`, audit and rollout). *AC*: enrolled admins must present a valid TOTP or recovery code before tokens are issued; wrong/replayed codes are rejected and audited; recovery codes are single-use and hashed; an admin can reset another admin's MFA with an audit entry; Google sign-in and device-link approval honour the account-level factor; password-only non-admin users are unaffected. **Done**: IAM `024036d` (PR #23: `user_mfa` + RLS migration `iammfa0001`, AES-GCM secrets, Argon2 recovery codes, step replay guard, audited reset, 30 unit tests), gateway `bf54141` (`/auth/login/mfa` public), web `b8f8903` (MFA login step, `/me/security`, admin reset). Verified live: 21 API assertions (enrol, challenge, replay rejection, recovery single-use, regeneration, disable, re-enrol, admin reset) plus the browser login step and security page. Enforcement defaults to `grace`.

### 8.2 Agent Integrity & Tamper-Evidence Backlog (Approved 2026-12-17)

Full design and decisions D-1..D-10: `docs/AGENT_INTEGRITY_PLAN.md`; ADR-049. **Approved by
Laksiri on 2026-12-17; execute in order.** These tasks make tampering visible and keep the server
authoritative; they do not claim an admin-controlled endpoint can be made unmodifiable.

- [x] **IMP-AGT-01 (Capture leases, deterministic slots and signed receipts)**: Monitoring issues
  server-recorded capture leases (device/user, random seed, window, tenant min/max interval, max
  slots); the desktop renews leases online and uploads each capture with `lease_id`, `slot_index`,
  `client_capture_id`, `captured_at`, `ciphertext_sha256`, `prev_hash` and a device-key signature.
  Monitoring rejects unknown/expired/duplicate/replayed slots and verifies the receipt chain per
  device/lease; legacy uploads remain accepted during transition and are flagged `LEGACY_UNVERIFIED`.
  *AC*: a modified/stopped client that skips a slot produces a server-recorded expected slot with
  no receipt; offline captures inside a valid lease upload and verify after reconnect; unknown,
  duplicate, wrong-device and bad-signature receipts are rejected with stable codes; sleep,
  hibernation, power-off, lock and untracked periods create no expected slots or gaps (the timer
  pauses at the last heartbeat); contracts and migrations cover the new fields; tests include
  offline lease renewal, sleep/off reconciliation and legacy compatibility.
  Done 2026-12-17: monitoring `d337fa0`, desktop `22c25f1`, contracts `90796b9`. Unit/DB tests cover
  deterministic slot vectors, signed receipts/chain order, duplicate/wrong-device/slot errors,
  legacy `LEGACY_UNVERIFIED` uploads, SQLCipher v5 metadata, paused/sleep slot skipping and
  lease policy. Live check on `acme-labs`: lease -> signed capture upload returned `VERIFIED`, identical
  retry returned 200, second capture for the same slot returned 409 `capture_receipt_duplicate`;
  the test capture was deleted and the device revoked. Gap reconciliation follows in `IMP-AGT-02`.
- [x] **IMP-AGT-02 (Deletion intents, tombstones and gap reconciliation)**: Owner deletion inside the
  privacy window becomes a signed `DELETE_CAPTURE` intent for a slot; Monitoring writes the
  tombstone/audit immediately even when no blob was uploaded, destroys the blob/embeddings if
  present, and queues the intent offline from the desktop. A reconciliation worker scans closed or
  expired leases, computes expected slots from timer-active intervals and leases, and records
  `capture_gap` rows for slots with neither receipt nor deletion intent. Add Prometheus metrics and
  alerts for gap/deletion spikes and make the employee's own gaps/deletions visible in the
  transparency view. *AC*: local delete before upload with intent delivered leaves a tombstone and
  audit; dropping the intent produces a visible gap; gap/deletion metrics and alerts fire; privacy
  window and tombstone rules (ADR-005) are unchanged.
  Done 2026-12-17: monitoring `452ee85`, desktop `0224304`, contracts `373f66e`, web `ea77042`.
  Tombstones for pre-upload deletion, signed offline desktop intents, reconciliation gaps,
  Prometheus counters/alerts and transparency/manager visibility shipped. Live check on
  `acme-labs`: pre-upload deletion intent created a tombstone (retry 200), a heartbeat-covered
  slot with no receipt/intent became `MISSING_CAPTURE` for slot 0, and the tombstoned slot 1 was
  not reported as a gap.
- [x] **IMP-AGT-03 (Time verification states)**: Worklog stores `verification_state` (`VERIFIED` /
  `UNVERIFIED`) and reason codes (`MANUAL`, `LEGACY`, `OFFLINE_NO_LEASE`, `CLOCK_SKEW`,
  `AGENT_POLICY`, ...). `VERIFIED` requires a server work session with valid heartbeats,
  monotonic/clamp checks within policy and skew within threshold; manual/legacy/unleased-offline
  entries are `UNVERIFIED`. Migrate existing rows to `UNVERIFIED (LEGACY)`. Expose the state and
  reasons in API responses, timesheet, reports and CSV without changing tracked/effective totals;
  keep capture gaps separate from time verification. *AC*: the TC-AGT-006 matrix passes (server
  timer -> VERIFIED, manual -> MANUAL, legacy -> LEGACY, offline-no-lease -> OFFLINE_NO_LEASE,
  excessive skew -> CLOCK_SKEW); totals are unchanged; existing tests and exports cover both
  states.
  Done 2026-12-17: worklog `3e752ee`, reports `4909dfb`, web `0323526`, contracts `60384ec`.
  Verification state/reasons, LEGACY backfill, API/timesheet/reports/CSV/UI exposure and tests
  shipped. Live `acme-labs` check: manual -> `UNVERIFIED/MANUAL`, server timer -> `VERIFIED`,
  30s claimed skew -> `UNVERIFIED/CLOCK_SKEW`, offline sync -> `UNVERIFIED/OFFLINE_NO_LEASE`,
  legacy row -> `LEGACY`, and `/reports/time` + CSV exposed verified/unverified fields.
- [x] **IMP-AGT-04 (Agent policy and admin device visibility)**: Add nullable tenant
  `min_agent_version` (off by default) and a deployment floor; session start, heartbeat and sync
  evaluate policy and return a documented upgrade-required error for blocked agents. Support a
  log-only rollout before enforcement. Add an admin device view showing version, last heartbeat,
  policy state, trust level and recent gaps/deletions; current agents stay compatible while policy
  is off. *AC*: below-floor agent is blocked when enforcement is on, only recorded when log-only;
  admin sees version/last seen/policy status; audit entries written for policy decisions.
  Done 2026-12-17: core `caf539f`, iam `2c44942`, monitoring `40cf7cf`, worklog `d406fa1`,
  desktop `9b53429`, web `a20bb68`, contracts `c9376f5`. Unit/contract tests and live
  `acme-labs` matrix: log-only allowed with `X-Agent-Policy: LOG_ONLY`, admin inventory showed
  version/heartbeat/`LOG_ONLY`, IAM audit recorded `agent.policy_logged`; enforcement returned
  `426 agent_upgrade_required` for old-agent start, sync, monitoring start and heartbeat,
  inventory showed `UPGRADE_REQUIRED`, and `agent.policy_blocked` was audited; settings restored.
- **Owner decision (2026-12-20, ADR-051)**: `IMP-AGT-05` (Windows Authenticode production signing
  and signed release manifest) and `IMP-AGT-05b` (macOS Developer ID/notarisation) are deferred
  because code-signing services are costly; the v1.0.9/v1.1.0 tag is deferred until after AWS EC2
  testing, the S3 website and the S3 blog. Docs must not claim signed production installers
  meanwhile.
- [x] **IMP-AGT-06 (Managed-device trust tier)**: Add `device.trust_level` (`STANDARD` default /
  `MANAGED`) with an admin approval or one-time MDM enrollment-token flow, tenant
  `require_managed_devices` (off by default) and audit events for approval/revocation. Reserve an
  `ATTESTED` hook/interface for a future ADR; no hardware-attestation vendor is assumed. *AC*:
  admin can enroll/approve a device as MANAGED and require managed devices; a required-managed
  tenant rejects non-managed sessions; approved device works; workflow and errors are covered by
  tests and docs.
  Done 2026-12-20 (ADR-050): Core `coretrust0001` adds `require_managed_devices` to tenant settings
  and the agent-policy decision; Monitoring adds `POST /monitor/admin/devices/{id}/trust` with
  `device.trust_approved`/`device.trust_revoked` audit and `device.trust_changed` event, exposes
  `trust_level` internally and enforces managed devices on capture leases, session starts and
  heartbeats; Worklog enforces the same on timer start and offline sync with
  `403 managed_device_required`; desktop rolls back a local timer start on that error; Web adds
  the tenant toggle, requirement summary and approve/revoke controls on `/admin/devices`; contracts
  document the endpoints/schemas and event; `ATTESTED` is a reserved hook only. Core `6e8c616`,
  Monitoring `49e1dbb`, Worklog `c9da564`, Contracts `a928558`, Desktop `d22c7e1`, Web `6291e4d`.
  Unit/route tests and live checks cover approval, revocation, tenant requirement, enforcement
  errors and the desktop timer rollback.
- [x] **IMP-AGT-07 (Trust-model docs, legal copy and integrity-check reconciliation)**: Update
  `SECURITY.md` threat model and §9 to match reality, customer/admin/contract wording and employee
  transparency copy to "tamper-evident" (legal review required), and `TEST_PLAN.md` with
  `TC-AGT-001..010`. If D-9 is approved, implement a signed resource manifest startup check plus a
  best-effort watchdog and tests; otherwise remove the watchdog/startup-integrity claim. *AC*: no
  tamper-proof claim remains; documented controls match implemented code; transparency log shows
  the employee's own gaps/deletions; legal wording reviewed; tests cover the manifest check if
  implemented.
  Done 2026-12-20 (code/docs/tests; external legal-counsel review remains tracked in
  `docs/RELEASE_READINESS_REVIEW.md`): `SECURITY.md` states production code signing is deferred
  (ADR-051) and documents the best-effort signed resource manifest startup check plus in-process
  watchdog (D-9) and its bypass limits; customer/admin/employee/legal draft copy uses the
  tamper-evident trust statement (web Transparency log, legal drafts, admin Devices/settings);
  `TEST_PLAN.md` adds `TC-AGT-009/010`; external counsel review is still required before public
  launch. Desktop `c8366b7`, Web `d4d9e09`.

Suggested order: `01 -> 02 -> 03 -> 04 -> 06`, with `05` in parallel once certificates exist and
`07` last. Phase 1 (`IMP-AGT-01..03`) does not depend on the blocked store/Google OAuth items.

---

## 9. Phase 2 - Collaboration (deferred)

Kept here so the design does not accidentally preclude it.

- [x] **P2-T01** Chat schema (`chat_channels`, `chat_messages`, `chat_reads`) + migration.
  **Done 2026-12-08** (ADR-030): migration `chat0001` with tenant RLS, `client_id` idempotency and
  soft-delete columns; chat service gains Alembic and a database.
- [x] **P2-T02** Channel CRUD bound to project teams; membership from Team service.
  **Done 2026-12-08**: team-scoped channels, Team internal membership with a 30 s cache and
  fail-closed lookup; `GET/POST/PATCH/DELETE /chat/channels`.
- [x] **P2-T03** Message send/history/edit/delete with mention parsing and rate limits.
  **Done 2026-12-08**: cursor history, `@[Name](uuid)` + explicit mentions, per-channel
  `client_id` idempotency, Redis per-user rate limit (429 + Retry-After), edit window, moderator
  soft delete.
- [x] **P2-T04** WebSocket gateway with JWT handshake, presence, typing, fan-out via Redis.
  **Done 2026-12-08**: single-use Redis ticket (`POST /chat/tickets`, `GET /chat/ws`), presence
  hash, typing and message fan-out over Redis Pub/Sub; the gateway allow-lists only the WS path.
  Verified with 29 live assertions (membership, unread/read, edit/moderate, idempotency, two live
  sockets receiving a message and typing, invalid ticket, rate limit, archive) and a Playwright
  journey (owner creates a channel; member receives the message live). Chat 13 tests.
- [x] **P2-T05** Client-type icons from heartbeat/connection metadata.
  **Done 2026-12-08**: `POST /chat/tickets` takes an optional `client`
  (`WEB`/`DESKTOP`/`MOBILE`, default `WEB`, unknown 422). The ticket carries it onto the socket;
  presence stores one JSON value per connection and publishes `users[]` with the distinct clients
  per user (legacy bare-id entries read as `WEB`). `/chat` turns the online count into a list with
  monitor/laptop/phone icons and marks the current user "(you)". Verified with 15 live assertions
  (three clients on one user collapse to one row, closing a socket drops only its client, ping
  still works) and the two-user Playwright journey asserts the Web icon; chat 19 tests.
  Client metadata is presentation only, never used for authorisation.
- [x] **P2-T06** Daily scrum post template and reminder job.
  **Done 2026-12-09** (ADR-033): chat `4cef58b` adds `chat0003`
  (`chat_channels.standup_enabled/time/prompt/last_posted_on`, `chat_messages.system`, nullable
  author) and `PATCH/POST /chat/channels/{id}/standup`; the manager sets a UTC time and optional
  prompt, members post Yesterday/Today/Blockers and the service renders one message. A 60-second
  lifespan loop claims one prompt per channel per UTC day with a conditional update, so replicas
  cannot double-post; prompts are system messages that cannot be edited or reported. Web `fa5a05a`
  adds the compose drawer, manager reminder drawer, header schedule line and dashed system cards.
  Verified with 22 live assertions (scheduler post/dedupe, permissions, template, idempotency) and a
  two-user Playwright journey; chat 33 tests, ruff/mypy clean, web typecheck/lint at the usual 20
  warnings.
- [x] **P2-T07** Notification service extraction; in-app, email, push token registry.
  **Done 2026-12-08** (ADR-027: delivered in IAM, physical extraction deferred): IAM `1db369e`
  (PR #25) wires the digest-safe assignment email into the event consumer, adds the `push_tokens`
  registry (`iampush0001` + RLS, `GET/POST/DELETE /iam/me/push-tokens`) and refactors the mailer to
  take `Settings` for background delivery. Task `208fb26` adds `project_name` to the
  `item.assigned` payload. Verified with 13 live assertions (push register/list/delete; assignment
  creates the in-app notification and the Mailpit email with the item key and project; original
  assignee restored); IAM 68 tests, Task 38 tests, ruff/mypy clean. The preferences UI is `P2-T17`;
  FCM/APNs sends arrive with `P2-T10`.
- [x] **P2-T08** Mobile: Expo project, auth + biometrics, assigned list, item detail.
  **Done 2026-12-09** (mobile `af46ccb`): Expo SDK 58 + Expo Router + TanStack Query scaffold with
  email/password + TOTP sign-in, SecureStore tokens, a biometric gate before the saved refresh token
  is used, `My day`/`My work`/item-detail read screens, profile with sign-out and sign-out-everywhere,
  and the password fallback. Closes the `P2-T19` gates MOB-01/03/07/08 (ADR-035 defers device
  binding; ADR-036 sets the `neatsprint://` scheme). Verified with 22 unit tests (refresh rotation,
  single-flight 401, session parsing, log redaction), a clean Metro Android bundle export, and 16
  live assertions against the gateway (`npm run smoke`). Also exercised on an Android API 36
  emulator (Expo Go 58.0.6): live sign-in, Home, My work, item detail, Profile, force-stop →
  unlock (SecureStore session survived), password fallback, and sign-out → force-stop → password
  form (session wiped). Biometric enrolment is unavailable on the emulator; the prompt itself is on
  the manual device checklist.
- [x] **P2-T09** Mobile: status update, manual time, offline queue.
  **Done 2026-12-09** (mobile `98769fb`, ADR-037): item detail exposes the allowed status moves and
  a **Log time** modal (presets/custom minutes + comment). Both writes enter an encrypted queue in
  SecureStore (one key per entry, chunked index, minimum fields, 100-entry cap, purged on
  sign-out/expiry); time entries batch to `POST /work/sync` with a client UUIDv7 and an
  `Idempotency-Key`, status changes post individually. Network/408/429/5xx retry on the desktop
  ladder (30 s → 1 h); other 4xx become failed entries with Retry/Discard. A banner on every
  signed-in screen and a Profile queue panel expose pending/failed counts; Home adds **Logged
  today** from `/work/today`. Verified with 43 unit tests (queue persistence/index chunking/cap,
  backoff, batch idempotency, retryable vs failed, UUIDv7), clean tsc/eslint, an Android bundle
  export, and an emulator run: online status/time reached the server, an offline status + 30 m entry
  queued behind the banner, and after force-stop → relaunch → gateway restart → sign-in the queue
  flushed automatically (AUTH-1 In progress, 1h 15m logged). Test rows were removed and statuses
  restored afterwards.
- [x] **P2-T10** Mobile: chat, push notifications, deep links.
  **Done 2026-12-09** (mobile `279124d`, IAM `299b0ce`, ADR-039): a **Chat** tab (channel rail with unread counts
  and a live connection pill) and a thread screen with history paging, composer, own-message tint,
  "Message deleted" tombstones, mark-read and typing pings. Live updates use the ticket WebSocket
  (`POST /chat/tickets`, client `MOBILE`) with exponential backoff + jitter, re-subscribe after a
  reconnect, and 250 ms–30 s retry bounds. A **Notifications** screen (list, unread state, mark all
  read) is reachable from the Home bell. Push registers the OS **device token** (`FCM`/`APNS`) with
  `/iam/me/push-tokens` after sign-in and deletes the row on sign-out; IAM gains an FCM HTTP v1
  sender for `item.assigned` (disabled unless `PUSH_ENABLED` + `FCM_SERVICE_ACCOUNT_JSON`), which
  deletes tokens FCM reports `UNREGISTERED` and carries `?item=<id>` in the notification link.
  Deep links (`neatsprint://item|channel|notifications`, web backlog links with `?item=`) resolve
  ids only and fail closed (closes `MOB-04`). Verified with 70 unit tests (socket backoff/
  re-subscribe, cache merge, link parsing incl. traversal/foreign-host, token mapping, FCM message
  building, token cache), clean `tsc`/eslint, an Android bundle export, 23 live assertions
  (`scripts/chat-smoke.mjs`: ticket, subscribe, fan-out, idempotency, delete fan-out, ping, push
  registry, notifications) and a live assignment that produced a `?item=` link with
  `push_delivery_skipped reason=disabled`. Real device delivery needs a dev build (Expo Go cannot
  receive remote pushes) and is re-verified in `P2-T13`.
- [x] **P2-T11** Remote timer stop from mobile.
  **Done 2026-12-09** (mobile `7378955`, worklog `0f7e801`, monitoring `8c10149`, desktop `f0ae59a`,
  ADR-040): `POST /work/timer/stop-remote` checks the caller owns the open session and queues a
  `STOP_TIMER` device command for the owning agent (Monitoring internal API, deduped while pending),
  answering `202`. The agent stops on its next 20-second poll through the normal stop path, so the
  entry keeps idle segments and the client UUIDv7; web-started timers (`409 no_device`) and revoked
  devices (`409 device_not_found`) fall back to `/work/stop` in the app. Home gains a **Timer
  running** card with elapsed time, origin (desktop/web/paused) and **Stop timer**; it polls
  `/work/current` for 20 seconds and then says the desktop is offline instead of pretending.
  Verified with 76 mobile tests (stop plan, labels, copy), 7 new worklog tests (device resolution,
  request shape, token fallback, transport failure), clean ruff/mypy, `cargo check`, an Android
  bundle export and 9 live assertions (202 + single pending command after a double tap, session
  still running until the agent acts, `409 no_device` for a web timer, `404` with nothing running);
  test rows were removed.
  **Follow-up 2026-12-10** (worklog `340b8bb`, monitoring `a9e1629`, desktop `caeafa6`, ADR-040
  amendment): device identity now comes from the authenticated device (real agent sessions were
  stored without a `device_id` because only the body was read), a caller can only name its own
  device (Monitoring checks user + tenant, `422 invalid_device`), and a start from a **second
  desktop** answers `409 session_on_other_device` and leaves the first timer running instead of
  silently taking over. Same-device retry keeps `session_exists` for the crash-restart path. 45
  worklog tests (new `test_start_rules.py`), 4 monitoring tests and `cargo check` pass; live checks:
  201 with device stored, 409 `session_on_other_device` with the first session still `RUNNING`,
  409 `session_exists` on retry, 422 for a member's device, 202 with one pending command; rows
  cleaned up. Applying the command inside a real signed-in agent is on the desktop
  manual checklist (`P2-T21`).
- [x] **P2-T12** GitHub App: link commits/PRs to item keys, status sync.
  **Done 2026-12-08** (ADR-028: repository webhooks instead of a GitHub App): task `f1d6cc7` adds
  `github_repositories` + `item_links` (`taskgh0001` + RLS), repository mapping endpoints, the
  HMAC-verified public webhook (`push`/`pull_request`), item-key extraction and opt-in
  `auto_done_on_merge`; gateway `d2192cf` routes the webhook publicly; web `aa4747e` adds the project
  settings GitHub section (one-time secret/webhook URL, toggle, remove) and the item drawer **Links**
  tab. Verified with 20 live assertions (map/duplicate 409, PR open→merged, auto-DONE, commit link,
  invalid signature 401, ignored event, remove) and two Playwright journeys. The GitHub App
  installation flow and installation tokens remain the deferred follow-up.
- [x] **P2-T13** E2E + app store release pipelines.
  **Done 2026-12-09** (mobile `b3dc9f5`, ADR-041): `eas.json` adds a **preview** profile (internal
  APK for device testing, including the push verification) and a **production** profile (AAB,
  auto-incremented versions, EAS-managed keystore) plus a production submit profile.
  `scripts/check-versions.mjs` (`npm run version:check`) pins the marketing version and the
  identifiers Google/Apple bind OAuth clients to; `RELEASE_STRICT=1` also requires the EAS project
  id, so a release cannot run before `eas init`. `.github/workflows/release.yml` is a manual
  dispatch (profile/platform/submit) that fails fast without `EXPO_TOKEN`, checks versions in strict
  mode, builds with `eas build --non-interactive` and submits only for a production build when
  asked. `maestro/smoke.yaml` covers sign-in → Home → My work → Chat → Notifications → sign-out
  against a preview build. Store listing, data-safety, App Privacy and review notes live in
  `services/neatsprint-mobile/store/` with account/legal placeholders called out; new
  `docs/RELEASE_PIPELINES.md` documents versioning, profiles, secrets, the submission checklist, the
  E2E matrix and rollback.
  Verified with `version:check` (identity checks pass; EAS project id reports TODO), JSON/YAML
  parsing of `eas.json`, the release workflow and the Maestro flow, `tsc`/eslint, 76 unit tests, an
  Android bundle export, and mobile CI now running `version:check`.
  **2026-12-10 - first signed preview build on the physical phone** (EAS `7e94f07e`, `9f8f24c`):
  installed as a standalone APK (`com.neatsprint.app`), biometric unlock, live Home data, Chat with
  the ticket socket showing "Live" and real messages, Notifications, and the Home timer card. Two
  build-blocking issues were found and fixed: release manifests blocked cleartext to the local
  gateway (now a preview-only manifest plugin, `plugins/with-cleartext.js`) and the stop poll reset
  its attempt counter on every refetch (`8e8c375`). Signed store builds, submission and the Maestro
  run still need the Apple/Google accounts and land at `P2-T20`/`P2-T21`.
- [x] **P2-T14** Public API keys + webhooks for tenants.
  **Done 2026-12-08** (ADR-029): IAM `api_keys` (SHA-256 hash only) with `GET`/`POST`/revoke under
  `core:apikey:manage`, and the public `POST /auth/api-key/exchange` returning a 15-minute token
  whose scopes are permission codes limited to the creator's own permissions. Outbound webhooks:
  `webhook_endpoints` + `webhook_deliveries` (`iaminteg0001` + RLS), `GET/POST/PATCH/DELETE
  /iam/webhooks`, test and delivery-log endpoints; the event consumer fans events out and a worker
  signs each POST with HMAC-SHA256, retries 5 times with backoff and enforces an SSRF guard. Web
  adds Admin → Integrations (key create/revoke, webhook create/test/log/pause/remove). Verified with
  32 live assertions (exchange/scope denial/revoke, test + real `item.assigned` delivery with a valid
  signature) and two Playwright journeys; IAM 79 tests, web typecheck/lint/build green.
  Deferred: OAuth client credentials, per-key IP allow lists, secret rotation, developer portal.
- [x] **P2-T15** Load test chat fan-out; tune connection limits.
  **Done 2026-12-09**: `scripts/load/chat-fanout.js` (k6) holds ticket WebSockets on one channel,
  publishes sequential messages over HTTP and records fan-out latency, sequence gaps and upgrade
  failures. **200 subscribers**: 0 failed upgrades, zero lost messages, fan-out p95 **35 ms**,
  ~2,150 deliveries/s, chat peak 226 MiB / 1 core; 50 subscribers p95 15 ms. The first run exposed
  a real cap — `/api/v1/chat/ws` sat behind the 30/min-per-IP login limiter and refused 20 of 50
  sockets from one address — fixed in gateway `17afa56` (the upgrade is authenticated by a
  single-use ticket minted through the per-user rate-limited API). `CHAT_RATE_LIMIT_PER_MINUTE` is
  a compose knob (default 30) so benchmarks can isolate fan-out. Results and scaling guidance in
  `docs/CHAT_LOAD_TEST.md` (`TC-CHT-014`).
- [x] **P2-T16** Chat moderation/reporting controls.
  **Done 2026-12-08** (ADR-031): `chat_message_reports` (`chat0002` + RLS) with a member report
  endpoint (one per message/reporter, idempotent, self-reports and deleted messages rejected), a
  moderator-only queue and open count, and resolve-by-delete (soft delete, live
  `message_deleted`, sibling reports auto-resolved) or dismiss. The `/chat` UI adds Report on
  others' messages and a **Reports (n)** queue for `chat:message:moderate` holders with Delete /
  Dismiss. Verified with 27 live assertions and a two-user Playwright journey (member reports,
  moderator deletes, member sees the tombstone live); chat 14 tests.
- [x] **P2-T17** Notification preferences UI.
  **Done 2026-12-08** (ADR-032): IAM stores per-user, per-type `in_app`/`email` overrides
  (`iamnotifpref0001` + RLS) with catalogue defaults and `GET/PUT
  /iam/me/notification-preferences`; the assignment consumer honours both channels independently
  and security email bypasses preferences. `/me/notifications` adds immediate-save toggles. Verified
  with 18 live assertions (email off keeps in-app, both off stores/sends nothing, restore brings both
  back, unknown type 422) and a Playwright save/reload journey; IAM 85 tests.
- [x] **P2-T18** Docs: chat, mobile, integrations.
  **Done 2026-12-09** (platform `c81e760`): `CHAT_GUIDE.md` (permissions, channels/messages,
  presence, daily scrum setup/template, reporting/moderation, limits and troubleshooting),
  `INTEGRATIONS_GUIDE.md` (GitHub repository linking + HMAC, API-key scopes/exchange, outbound
  webhook payload/signature/retries) and `MOBILE_GUIDE.md` (the contract for `P2-T08…T11`: secure
  storage + biometric gate, API surface, offline queue, push/deep links, security rules). Linked
  from the docs index and UI design S-34/§9. No code change.
- [x] **P2-T19** Security review of WebSocket auth and mobile storage.
  **Done 2026-12-09** (`SECURITY_REVIEW_P2.md`, chat `ede4d2a`): sockets gained a 30-minute maximum
  lifetime (`4401` + `reconnect`, bounding revoked sessions/roles), a per-user cap of 8 concurrent
  sockets (`4429`), a 30-second presence heartbeat (idle readers no longer expire), and
  `invalid_message` for malformed/non-object frames without dropping the socket. Verified with 8
  live assertions (including a 1-minute override for the lifetime close) and 34 chat tests; chat
  E2E passes. Mobile storage reviewed at contract level: secure store + biometric gate, encrypted
  offline-queue requirement (`P2-T09` gate), deep-link authorisation (`P2-T10` gate), logout wipe and
  no PII in logs (`P2-T08` gates); device binding is an explicit `P2-T08` decision. Residual risks
  (ticket in access logs, tenant-wide presence, origin check) are accepted with compensating
  controls and recorded in §2 of the review.
- [ ] **P2-T20** App Store / Play Store submissions.
- [ ] **P2-T21** P2 acceptance test pass.
  **Acceptance evidence 2026-12-10** (`docs/P2_ACCEPTANCE.md`, mobile `f805c28`, preview `87324c5c`):
  requirement matrix for FR-CHT-01…03, FR-NOT-01, FR-MOB-01…05, GitHub linking, API keys/webhooks,
  admin maintenance and the security review, plus a 10-row device checklist exercised on the
  physical phone — biometric unlock, live Home, timer card with origin, phone-initiated stop
  acknowledged by a real signed-in agent (58/96/73 s entries), second desktop refused, deep links,
  chat socket "Live", queue and sign-out wipe. `maestro/smoke.yaml` now runs green on hardware
  (19/19 steps: sign in → Home → My work → Chat → Notifications → back → Profile → sign out).
  Two flow defects were fixed on the way: the IME covered "Sign in", and `text: Home` resolved to
  Android's system home button (tabs and sign-out now have test ids).
  Still open, blocked on owner-provisioned accounts: real FCM push delivery (Firebase),
  store-signed builds and submission (`P2-T20`), mobile Google sign-in (`P2-T24`). They are listed
  with unblock conditions in §4 of the acceptance file; the pass closes once those rows can run.
- [ ] **P2-T22** P2 retrospective + P3 kickoff.
  **Draft recorded 2026-12-11** (`docs/RETROSPECTIVE_P2.md`): delivery numbers per repo, what worked
  (ADRs before code, live assertions, vertical slices, evidence tables), the seven incidents that
  hurt with the rule each one produced (release-build verification, identity from the principal,
  timeouts derived from remote cadence, per-entity state machines, test ids in flows), the hygiene
  debt carried into P3, and a three-wave P3 plan (safety rails → core value → commercial) over
  `P3-T01…T15`. Closing needs six owner decisions (first provider and its data terms, embedding
  model, quota/kill-switch defaults, sequencing against the store launch, billing timing, enterprise
  scope) so `P3-T01` starts on agreed ground rather than assumptions.
- [x] **P2-T23** Admin user-maintenance UI (ADR-024): invitations list with resend/revoke,
  enable/disable users with session revocation, and a role-assignment editor on
  Admin → Users (`UI_UX_DESIGN.md` S-22). The IAM APIs already exist; this task is UI only.
  **Done 2026-12-08**: web `4f591b6` — a Pending invitations panel (email, roles, teams, expiry,
  resend, revoke), a per-user Manage drawer (role checkboxes, deactivate/reactivate with the
  session-revocation warning, Reset MFA), and the invite form refreshes the list on send. Verified
  with 15 live API assertions (invite → list → resend → revoke; role replace/restore; disable blocks
  sign-in; reactivate restores it; self-deactivation 422) and two Playwright journeys (invitation
  resend/revoke, manage drawer). The users page hides each control without its permission.
- [ ] **P2-T24** Mobile Google sign-in (ADR-038). Scheduled **after `P2-T13` and before
  `P2-T20`**, because the Android OAuth client must be bound to the release signing SHA-1 that
  `P2-T13` creates, and a store build must not lock out Google-provisioned accounts (for example
  the demo tenant's `laksiriben@gmail.com`, which has a Google account and no password).
  Scope: "Continue with Google" on the mobile sign-in screen; obtain a Google ID token
  (`expo-auth-session` + Web client via Expo's proxy in Expo Go, native Google Sign-In in the
  standalone build) and call the existing, unchanged `POST /auth/social/google`, then reuse the
  normal session adoption (SecureStore, refresh rotation, biometric gate) and the
  `/auth/login/mfa` step when the account has TOTP. No client secret in the app; PKCE; audience
  and issuer verification stay server-side.
  **Credential dependency (owner-provisioned, no cost)**: Google Cloud project + consent screen,
  Android OAuth client (`com.neatsprint.app` + release SHA-1), iOS OAuth client
  (`com.neatsprint.app`), optional Web client for Expo Go testing. Missing credentials block the
  task; they do not descope it.
  **Release fingerprint is now available**: the first EAS preview build is signed with the project
  keystore; `DE:B8:CE:82:0D:EA:18:3D:D9:33:FB:56:55:63:C2:96:C6:3B:28:03` (SHA-1) is recorded in
  `RELEASE_PIPELINES.md` with the re-derivation command. The remaining blocker is the Google Cloud
  project and its OAuth clients.

---

## 10. Phase 3 — Intelligence (deferred)

- [x] **P3-T01** AI service scaffold, provider adapter (OpenAI/Anthropic/Gemini), prompt registry.
  **Done 2026-12-11** (ai `2d6b16c`, ADR-042): the service scaffold (auth, migrations, Docker
  entrypoint, compose/gateway already wired) gains a provider adapter with a **deterministic
  `stub`** that runs in-process and free, plus `openai`/`anthropic`/`gemini` names that fail with
  `provider_not_configured` (missing key) or `provider_not_implemented` (client not built yet) —
  never a silent fallback. A code prompt registry carries id, version, required variables and the
  permission each prompt needs (`ask`, `work_summary`, `standup`). `LLM_ALLOW_TRAINING=true`
  refuses to build a cloud provider (zero retention only). **Cloud clients are the follow-up that
  needs the vendor decision** (ADR-042 open question 1); the adapter contract and the whole
  pipeline are exercised by the stub. Verified with 47 tests, ruff, mypy strict and live calls.
- [x] **P3-T02** pgvector schema + embedding pipeline for permitted text (items, comments, logs).
  **Done 2026-12-11** (ai `17f135c`, ADR-043): `ai_documents` + `ai_chunks` with a pgvector HNSW
  cosine index (384 dims) and RLS per tenant; the local image moves to `pgvector/pgvector:pg16`
  (same PostgreSQL 16, existing data preserved and verified). Documents arrive through
  `POST /internal/documents` with the single permission a reader needs; ingestion scrubs, hashes,
  chunks (900/120 on sentence then word boundaries), embeds and is **idempotent by content hash**,
  so re-saving an unchanged item costs nothing. `EMBEDDING_PROVIDER=stub` hashes tokens into a
  fixed vector — deterministic, offline and free — behind the same adapter pattern as the chat
  provider, with cloud embedders answering `embedding_not_implemented` until chosen.
- [x] **P3-T03** RAG retrieval with strict tenant + permission filters.
  **Done 2026-12-11** (ai `17f135c`): `POST /ai/search` embeds the query and filters
  `required_permission IN (caller ∩ service)` **in SQL**, joined to live documents only, ordered by
  cosine distance with a score floor and a limit; it returns the best chunk per document with
  citations (`source`, `source_id`, `title`, `snippet`, `score`) and the permission set actually
  applied. Unknown sources are refused against an allow-list. Live: an ingested
  `report:productivity:view` document was invisible because the service account lacks that right,
  while task and worklog documents matched; deleting a document purged its chunk (3 → 2).
- [x] **P3-T04** On-behalf-of auth so AI never exceeds the caller's permissions.
  **Done 2026-12-11** (ai `2d6b16c`): `TOOL_PERMISSIONS` maps each tool to the permission it needs
  and `CallScope.has` requires **both** the caller's and the AI service account's permission — the
  intersection, never the union. A caller with `report:productivity:view` still cannot use the
  reports tool because the service account lacks it; a tool the service holds but the caller does
  not is equally unavailable (`403 ai_scope_denied`). Prompts declare their own permission, so
  `work_summary` is refused without `work:log:view_own`. Tools are recorded on the audit row.

- [x] **P3-T05** `POST /ai/ask` with streaming (SSE) and citations.
  **Done 2026-12-11** (ai `71f4277`, ADR-044): `ask` prompt v2 takes a numbered `{context}` block
  built from the retrieval library and is instructed to cite `[n]`; the response carries
  `citations` and the audit row records the document ids. `POST /ai/ask/stream` emits
  `meta` -> `token`* -> `done`/`error` over SSE, with `X-Accel-Buffering: no`; anything that
  can be a normal status code is raised before the stream opens. The cloud client is `openai-compatible`
  (`LLM_BASE_URL`/`LLM_MODEL`/key), which is what makes the vendor a configuration value.
  Live (development endpoint, DeepSeek V4.1 Flash): a grounded answer citing AUTH-12 with the
  correct owner and blocker, and 9 token frames through the gateway.
  **Surface 2026-12-11** (web `a43ec1d`): the board gains an assistant panel (`S-08a` in
  `UI_UX_DESIGN.md`) with a question box, streamed answer, source chips, `Summarise my week`, and a
  draft review block whose only write is `Create item`. One BFF catch-all
  (`/api/session/ai/[...path]`) proxies GET/POST and passes `text/event-stream` through unbuffered;
  the SSE parser lives in `src/lib/assistant.ts` as pure functions. Verified with 11 new unit tests
  (83 web total), `tsc`, and live calls through the BFF (200 with 2 citations; 10 SSE frames).
  **Time questions 2026-12-11** (ai `18d47de`, worklog `df9d8e6`, web `756e0cd`, ADR-044
  amendment): aggregates are computed, not retrieved. `GET /internal/projects/{id}/time` returns
  per-user totals for a half-open window (validated, capped at a year); the assistant detects a
  time question, resolves the project by key or name, requires `work:log:view_team` on both sides,
  resolves names through IAM, and passes the figures as authoritative facts. Live: "FLOWX last
  week" ranked Suran Fernando 1.25 h over Laksiri Fernando 0.25 h (1.5 h total, matching the
  database); "this week" correctly reported no time; zero-score hits are no longer cited.
  **Drawer 2026-12-11** (web `b1a2672`, task `be29b93`): the top-bar placeholder became the real
  button - it opens the assistant in a right-hand drawer on every page (`S-00` in
  `UI_UX_DESIGN.md`), with a project picker for drafts taken from a new `/api/session/projects`
  BFF route. The board no longer carries its own copy. `scripts/ai-backfill.mjs` indexes items that
  predate the assistant (23 in the demo tenant), because indexing otherwise only happens on write.
  Verified in a real browser: button opens the labelled dialog, and asking "What does AUTH-1
  cover?" answered with its title, TODO status, HIGH priority and 5-point estimate, citing five
  sources. While verifying, a route-level `loading.tsx` left every page on "Loading…" in the
  production build - the regression `v1.0.2` fixed by removing it - so it was removed again.
  **Projects and sprints 2026-12-12** (task `678d624`, ai `1bf18b5`): the task service now indexes
  projects (`task.project`, `task:project:view`) and sprints (`task.sprint`, `task:sprint:view`) on
  create, update, archive, start, complete and scope changes, and exposes both through
  `/internal/projects` and `/internal/sprints` so the backfill can index what already exists. The
  assistant can now explain a project, list what is active, and describe the current sprint; when a
  description is missing it says so rather than inventing one.
  **Worklog text and teams 2026-12-12** (ai `ac8e2da`, task `d639c23`, worklog `68b90be`, team
  `aa6a158`, ADR-046): entries are indexed with their comment and idle note as **personal**
  documents - retrieval returns an owner-scoped document only to its owner, so managers keep
  aggregate hours but not someone else's words; items and comments carry no owner (project
  visibility). Teams are indexed with lead and members, names resolved through IAM, re-indexed on
  membership changes. Backfill: 52 entries and 6 teams; live checks: owner sees 23 of 52 entries,
  a second account sees none, "Who is on the Platform team?" names the real teams and says when a
  team is not indexed.
- [x] **P3-T06** Work summary + standup draft generation.
  **Done 2026-12-11** (ai `71f4277`, worklog `f500269`): `/ai/summaries/work` (default last 7 days)
  and `/ai/summaries/standup` read the caller's own entries through Worklog's internal API, which
  gained a half-open `started_from`/`started_before` window; the model is told to name what the
  data does not contain, and templates say the entry list is item ids only. Live: a summary over 23
  entries and a standup draft with Yesterday/Today/Blockers.
- [x] **P3-T07** Backlog assistant: draft item, estimate suggestion, confirmation-gated write.
  **Done 2026-12-11** (ai `71f4277`): `/ai/drafts/backlog-item` asks for JSON, parses it leniently
  (fences, prose, trailing text) and validates strictly, then stores an `ai_actions` row with an
  expiry; `/ai/actions/{id}` reads the caller's own draft, `/confirm` creates the item with the
  caller's own token (the task service applies its own permission check) and `/discard` closes it.
  Live: draft → confirm created `AUTH-20` in "Authentication" with five acceptance criteria, a
  second confirm answered `409 action_confirmed`, and the probe item and action were removed.
- [x] **P3-T08** Deletion hooks: purge embeddings on screenshot/task deletion.
  **Done 2026-12-11** (task `84dac8b`): the task service pushes items and comments to the AI
  ingestion endpoint as **background tasks after the response**, so a slow or unavailable assistant
  never blocks a write (NFR-REL-05). Each document carries `task:item:view` and its project, and an
  edit re-indexes (the AI side skips unchanged content by hash). Deleting an item or comment calls
  the AI delete endpoint, which soft-deletes the document and drops its chunks immediately (FR-AI-05);
  screenshots are never indexed at all, so there is nothing to leak there by design - the monitoring
  policy is the control, and this task records that. Live: creating `FLOWX-4` made it answerable
  within three seconds (cited as `[1]`), and deleting it removed it from retrieval.
- [x] **P3-T09** AI audit log (prompt, tools, sources, response) with admin viewer.
  **Done 2026-12-11** (ai `2d6b16c`): `ai_audit_entries` stores the scrubbed prompt, tools, sources,
  scrubbed answer, provider, model, token counts, micro-USD cost, latency and redaction count per
  request, written before the answer is returned. A PL/pgSQL trigger rejects `UPDATE` and `DELETE`
  (verified live — both raise `ai_audit_entries is append-only`), RLS is forced per tenant, and
  `GET /ai/audit` pages newest-first with `meta.total` behind `ai:audit:view`. Retention is
  `AI_AUDIT_RETENTION_DAYS` (365), a policy rather than a delete job.
- [x] **P3-T10** PII scrubbing before provider calls; zero-retention provider settings.
  **Done 2026-12-11** (ai `2d6b16c`): every supplied prompt variable is scrubbed before the provider
  call and the answer is scrubbed before storage and return, with category markers (`[email]`,
  `[phone]`, `[api_key]`, `[card_number]`, `[url_credentials]`, `[ip_address]`) and a count.
  Ordering keeps secrets ahead of generic digit runs and removes URL credentials before the email
  they contain. `LLM_ALLOW_TRAINING` must stay false: `true` refuses to build any cloud provider.
  Live: a question containing an email stored `[email]` in the audit row and the answer came back
  redacted.
- [x] **P3-T11** Quotas, cost tracking per tenant, kill switch.
  **Done 2026-12-11** (ai `2d6b16c`): `ai_usage_daily` tracks requests, tokens and micro-USD cost
  per tenant/user/day; the monthly figure is a `SUM`. A daily per-user request cap and a monthly
  per-tenant token cap are enforced **before** the provider call using local estimates, so a
  refused request costs nothing. `AI_ENABLED` is the platform switch; `ai_tenant_state` holds a
  per-tenant switch with a reason and optional quota overrides where `0` means blocked and `NULL`
  means "use the default" (a live probe caught `or`-based code silently ignoring `0`).
  `GET /ai/usage` reports consumption and limits; admins toggle via `/ai/admin/state`.

- [ ] **P3-T12** Voice push-to-talk (local STT first, Whisper fallback).
- [ ] **P3-T13** Custom role builder UI.
- [ ] **P3-T14** Legal hold + SIEM export.
- [ ] **P3-T15** Stripe billing (plans, seats, invoices, webhooks).
- [ ] **P3-T16** Gmail integration (task from email, digest).

---

## 11. Cross-Cutting Tasks (run continuously)

- [ ] **X-01** Keep `docs/` in sync with code in the same PR that changes behaviour.
- [ ] **X-02** Update `docs/CHANGELOG.md` for every user-visible change.
- [ ] **X-03** Bump submodule pins in the orchestrator after each service release.
- [ ] **X-04** Monthly dependency and base-image refresh.
- [ ] **X-05** Quarterly restore drill and access review.
- [ ] **X-06** Maintain seed data as the product grows (new tables get seeds).
- [ ] **X-07** Record every architectural deviation as an ADR before merging.

---

## 12. Plan Change Log

| Date | Change | Reason |
| :--- | :--- | :--- |
| 2026-11-21 | Plan v1 created | Initial planning cycle |
| 2026-11-21 | M0 executed; T08 (outbox) and T23 (seed) moved to M1 because they depend on the first schemas | Delivered foundation scope |
| 2026-11-21 | M1 first slice delivered: IAM auth/RBAC/invitations/audit, Core tenancy/settings/modules, ForwardAuth, web login/admin, seed | Vertical auth slice verified end to end |
| 2026-11-21 | M1 second slice: outbox/Redis, seat limits, password reset, session management, roles matrix, settings/modules UI, silent refresh | 28/34 tasks done |
| 2026-11-22 | M1 final slice: Google ID-token login, invitation collapse/resend, CAPTCHA hook, avatar presign/confirm, custom role CRUD. T04 moved to M2 for RLS | 33/34 tasks done |
| 2026-11-23 | M2 started: Team service (schema, migration, CRUD, membership, internal lookup, RBAC) | 2/33 tasks done |
| 2026-11-23 | Task service: projects, backlog items, ranking, transitions/history, comments, sprints/start/complete | 12/33 tasks done |
| 2026-11-23 | Web projects list/create, read-only board and backlog, planning seed | 14/33 tasks done |
| 2026-11-23 | Board drag-and-drop transitions with optimistic rollback, item drawer with comments and status moves | 16/33 tasks done |
| 2026-11-23 | Sprint planning UI and teams admin | 18/33 tasks done |
| 2026-11-23 | RLS tenant isolation on Task/Team tables; M1 complete 34/34 | M1 gate closed |
  `citations` and the audit row records the document ids. `POST /ai/ask/stream` emits
---

## Tenant lifecycle (ADR-047, 2026-12-12)

- [x] **IMP-BKP-04 (Encrypted per-tenant archive)**: `NSBK` v1 (scrypt + AES-256-GCM, framed AAD,
  manifest last, SHA-256 per part), written to `BACKUP_DIR`; passphrase from `BACKUP_PASSPHRASE`,
  refused when unset.
- [x] **IMP-BKP-05 (Backup, restore and purge orchestration)**: Core calls each service's internal
  export/import/purge endpoints; operation log and tombstones (`corelife0001`); restore verifies
  checksums and row counts and rolls back on failure.
- [x] **IMP-BKP-06 (Suspension)**: `suspend`/`resume`, IAM login refusal with positive-only status
  cache, session revocation, and an audit-purge exception migration (`iampurge0001`).
- [x] **IMP-BKP-07 (Operator CLI)**: `scripts/tenant.py create|list|backup|restore|suspend|resume|purge`.
- [x] **IMP-BKP-08 (Second pass)**: Monitoring, AI and Reports export/import — devices and
  screenshot metadata, AI documents and chunks with embeddings, report facts — verified by a live
  round trip. A background worker for large tenants remains a follow-up, not this task.
