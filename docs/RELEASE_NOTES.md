# Release Notes

## Unreleased - post-v1.0.8 hardening

> Status: merged on `main`; release tag and production code signing deferred by owner (ADR-051,
> 2026-12-20) pending AWS EC2 testing, S3 website and S3 blog. No signed production installer or
> notarised macOS build is claimed. Suggested next tag once released: `v1.0.9` (or `v1.1.0`).

### Added

- Agent integrity and tamper-evidence (ADR-049; `IMP-AGT-01..04`, `06`, `07`): server-issued
  capture leases with deterministic slots and signed receipts/chains, audited deletion
  intents/tombstones and expected-slot gap reconciliation with Prometheus alerts, `VERIFIED` /
  `UNVERIFIED` time entries with reason codes across API/timesheet/reports/CSV, tenant/platform
  agent-version policy (log-only then `426 agent_upgrade_required` enforcement) with the admin
  Devices inventory, administrator-approved `MANAGED` device trust with optional
  `require_managed_devices` enforcement (`403 managed_device_required`), and a best-effort signed
  resource manifest check + watchdog in the desktop agent. Production Authenticode/Developer ID
  signing is deferred by owner decision (ADR-051); docs/copy state **tamper-evident, not
  tamper-proof**.
- Security and supply-chain hardening: BFF same-origin `Origin`/`Referer` validation for
  `/api/session/**` mutations (`403 csrf_failed`) and `__Host-` session cookies behind HTTPS
  (`IMP-SEC-04`); base images pinned to multi-arch digests with monthly Dependabot docker checks
  (`IMP-SBM-01`); `scripts/security/export_sboms.py` for CycloneDX SBOMs of all 10 local images
  (`IMP-SBM-02`); `scripts/security/review_unfixed_advisories.py` + `docs/SBOM_UNFIXED.md` for
  unfixed base-OS advisories (`IMP-SBM-03`); Loki/Promtail/OTel collector added to the
  `observability` Compose profile (`IMP-OPS-05`).
- Testing and contracts: Playwright journeys for team member add/remove, manual timesheet
  add/delete, pending screenshot deletion and report viewing; `audit_log` immutability check;
  Lighthouse CI LCP <= 2.5 s assertion on `/login` (`IMP-TST-03/04`); closed the remaining API
  contract gaps with `GET /tasks/sync?since=` and `GET /reports/exports/{id}`.
- Desktop agent fixes: MFA password sign-in, sync stall recovery, sprint-required start gate,
  signed-out startup/account isolation and About support-tool gating, and local timer rollback on
  `managed_device_required`.
- Web account and monitoring fixes: team leads see only their own and team members' captures
  (tenant owners excluded), server-rendered timestamps and date ranges use the tenant timezone
  (`Asia/Colombo` labelled on-page), and `/me/security` shows **Change password** before revealing
  the password fields.

### Added (earlier in this cycle)

- Profile pictures on `/me`: upload a PNG/JPEG/WebP up to 5 MB, or take a photo when a camera is
  available; the picture replaces the user's initials in the profile card and topbar avatar menu.
  `GET /auth/me` now includes `avatar_url`.
- Self-service profile name editing on `/me` (first/last name backed by canonical `full_name`) and
  in-session password change on `/me/security` with other sessions revoked; `PATCH /auth/me` and
  `POST /auth/me/password` in IAM (ADR-048).
- Idle time accounting (ADR-022) and per-segment idle review/approval with effective time
  (ADR-025): `work:idle:review`, owner notes, approve/reject/reset, tracked-vs-effective totals.
- Account-level TOTP MFA for `OWNER`/`ADMIN` with single-use recovery codes and an audited admin
  reset (ADR-026); two-step web login and `/me/security`.
- Sprint detail editing (name, goal, dates) and comment edit/soft-delete (author or
  `task:item:moderate`).
- Web feedback/flow batches (`IMP-T15`/`IMP-T19`), trust/privacy polish (`IMP-T16`), admin usability
  (`IMP-T17`) and the desktop daily loop (`IMP-T18`).
- Scripted tenant lifecycle verification (`IMP-BKP-02`): a disposable tenant is provisioned,
  populated, backed up, suspended, purged and restored on every lifecycle CI run; the job asserts
  counts, content, owner sign-in and cross-service links, then removes everything.
- Nightly tenant and platform backups (`IMP-BKP-01`): 14-day retention, optional S3 copies, systemd
  timers or a Kubernetes CronJob, Prometheus alerts, and a weekly restore drill. Tenant archives now
  include avatars, attachments and generated exports; screenshot pixels stay excluded.

### Changed

- **Code signing and release tag deferred (ADR-051, 2026-12-20)**: production Windows
  Authenticode and macOS Developer ID/notarisation are not configured yet; unsigned/development
  desktop artifacts are for testing only and not official signed releases. The `v1.0.9`/`v1.1.0`
  tag waits for AWS EC2 testing, the S3 website and the S3 blog.
- The timesheet **Log time** drawer now defaults a new entry's date to today (local date) instead
  of the start of the viewed week; editing an existing entry keeps its date.
- Reports, Users, Roles & permissions, Tenant settings, Audit log and Profile page headers drop
  their eyebrow lines ("Insights", "Administration", "Admin / Audit", "Account"); the sidebar
  privacy card reads "Your privacy" with a chevron control whose click-to-open tooltip carries the
  screenshot sentence.
- Web polish: timesheet idle notes keep focus during autosave; timesheet CSV exports names and
  human-readable local dates/times (no IDs); page headers drop their eyebrow/breadcrumb lines.
- Approved idle segments lock their owner note until a supervisor resets them to pending.
- The manager idle-review permission and the earlier MANAGER `monitor:*` regression are reconciled.
- The API catalogue and IA route map are reconciled with the implementation.

### Fixed

- Desktop agent: restoring the window from the tray after running hidden and idle no longer shows
  a blank WebView2 surface. Hide-to-tray now syncs WebView2's visibility (`SetIsVisible` false/true
  plus `NotifyParentWindowPositionChanged`) and on Windows minimizes off the taskbar so restoring
  is reliable; the in-app **Hide to tray** button uses the same Rust path.
- Neat AI retrieval now sees a sprint by its project name: sprint documents carry
  `Project: KEY · Name`, Task exposes a tenant reindex endpoint, and existing rows were reindexed.
- Tenant purge now deletes the entire `tenant/{id}/` object-storage prefix, so avatars, attachments,
  exports and screenshot pixels do not outlive the tenant. Tenant archives include the non-screenshot
  blobs.
- Tenant suspension now revokes IAM sessions before it marks the tenant suspended and fails closed
  (`502 session_revocation_failed`) if revocation is refused; suspended tenants can no longer rotate
  refresh tokens.
- Restore reports one `core` row total, so backup and restore counts compare directly.
- Idle time uses effective seconds throughout the time report, including entries recorded before the
  effective-time projection (worklog migration `wrkeff0001`).

### Verification

- IAM 66, Task 38, Worklog 26 and Web 69 tests pass; ruff, mypy, typecheck and the production build
  are green; service CI is green.
- Live: 28 idle-review assertions, 21 MFA assertions and 18 M2-gap assertions; Playwright covers
  login, idle approval/lock, and comment edit/delete.
- This section supersedes the v1.0.0 "desktop deferred" and "72-hour window pending" limitations.

## v1.0.8 - 2026-11-28

> Google sign-in now reports the real reason a sign-in fails.

### Fixed

- The Google redirect route mapped every IAM failure to a single reason, so the login page told
  users to "check the Google OAuth origin/redirect configuration" even when the account simply had
  no invitation. Failures are now classified:
  - `invitation_required` - "This Google account isn't invited to this workspace. Ask an admin to
    invite it."
  - unverifiable token - "Google could not verify this sign-in. Please try again."
  - CSRF mismatch - "Google sign-in could not be verified. Please try again."
  - anything else - "Google sign-in failed. Please try again or use your email and password."

### Verification

- Web: 29 tests pass (7 new for the error mapping), typecheck and production build green.
- Staging: a junk credential yields `?google_error=rejected`, every message was checked in the
  browser, and Google sign-in completed end to end on `:3100` (invitation consumed, user created
  and linked).

## v1.0.7 - 2026-11-27

> Sprint-aware time logging, a sprint column in the timesheet export, and the hydration fix.

### Added

- Sprint selection in the **Log time** dialog. Choosing a sprint filters the task list to that
  sprint; choosing none leaves every assigned task available.
- Tenant setting **Allow logging time without a sprint** (`allow_time_without_sprint`, default
  on), enforced server-side in Worklog. With it off, a sprint is required and the API returns
  `sprint_required`.
- `sprint_id` stored on `work_sessions` and `time_entries` (Worklog migration `wrksprint0001`),
  returned in payloads and accepted on start, manual entry, sync and edit.
- `sprint_id` column in the `/work/export` CSV, between `item_id` and `comment`.
- Internal Core endpoint `/internal/tenants/{id}/time-policy` and Worklog `GET /work/policy`.

### Changed

- A task that belongs to a sprint, logged without an explicit sprint, inherits that task's sprint.

### Fixed

- Timesheet hydration warning (#418). Timezone-dependent times now render only after mount, so the
  server HTML and the first client render match; times still display in the viewer's local time.

### Verification

- Core, Task and Worklog: ruff, mypy and pytest green; Web: typecheck, 22 tests and production
  build.
- Live stack: the export header and populated `sprint_id` were checked in a downloaded CSV;
  `/timesheet` reports zero console errors and correct local times (`03:30Z` → `09:00–12:00`).
- 72-hour health window closed (`M5-T26`) with 0 restarts, 0 tracebacks and no P0/P1.

## v1.0.6 - 2026-11-26

> Google sign-in now uses the GSI redirect flow instead of the pop-up flow.

### Fixed

- The Google button uses `ux_mode: "redirect"` with a server login URI
  (`/api/session/login/google/redirect`), avoiding the pop-up/FedCM screen that could go blank after
  account selection.
- The redirect endpoint validates the `g_csrf_token` double-submit cookie, exchanges the ID token
  with IAM, sets the session cookies, and redirects to `/admin/users`. Failures return to
  `/login?google_error=...` with a visible message.
- The login page no longer logs GSI CSP errors.

### Required Google Cloud configuration

For local development, the OAuth **Web application** client must include:

- Authorized JavaScript origins: `http://localhost:3000`, `http://localhost:3100`
- Authorized redirect URIs: `http://localhost:3000/api/session/login/google/redirect`,
  `http://localhost:3100/api/session/login/google/redirect`

The invited Google account must also be a test user while the consent screen is in testing.

## v1.0.5 — 2026-11-26

> Web-only patch for the intermittent sign-in navigation race.

### Fixed

- Sign-in and sign-out now use a hard browser navigation (`window.location.assign`) instead of
  `router.push()` followed immediately by `router.refresh()`. The previous combination could cancel
  the pending App Router navigation, leaving the login form visible until the user refreshed.
- Verified three consecutive sign-out → prefilled sign-in cycles in the browser, each landing on
  `/admin/users` without a manual refresh.
- Google Identity Services stylesheet is now allowed by CSP (`style-src`), removing the last GSI
  CSP console error on the login page.

## v1.0.4 — 2026-11-26

> Build-only patch. Restores a green release gate after a new Debian `libzstd1` advisory.

### Fixed

- Python runtime images now run `apt-get upgrade -y` before installing `git`/`ca-certificates`, so
  `libzstd1` and other refreshed Debian packages are included. The v1.0.3 release workflow failed
  only on `CVE-2026-124851` in `neatsprint-chat`; the rebuilt image rescans clean.

## v1.0.3 — 2026-11-26

> Security and UX patch following the post-v1.0.2 review. No schema-breaking changes.

### Fixed

- **Reports tenant isolation (`IMP-T01`)**: `GET /reports/burndown` now rejects a foreign tenant's
  `sprint_id` with `404` instead of leaking sprint dates. Task now emits `item.deleted` and Reports
  removes the projection so soft-deleted items disappear from completion and velocity figures.
- **Database RLS (`IMP-T02`)**: tenant-bound request sessions and PostgreSQL RLS policies were added
  for Reports, Worklog, Monitoring, Core tenant settings/applications and IAM
  sessions/roles/invitations/audit/notifications. Auth-critical tables keep their global-email
  lookup path.
- **Web navigation & permissions (`IMP-T03`)**: the Reports sidebar link is enabled; `MEMBER` users
  can create backlog items (`task:item:create`); Board/Backlog/Planning expose the Settings tab; the
  topbar timer reflects a running session.
- **CSP (`IMP-T04`)**: Google Identity Services script/style and the local staging ports are now
  allowed, removing the login-page CSP errors.
- **Reports SQL (`IMP-T05`, SQL part)**: completion, velocity, burndown and monitoring reports now
  aggregate in PostgreSQL instead of loading every fact into Python.

### Verified

- IAM/Core/Task/Reports/Worklog/Monitoring: ruff, mypy and pytest green.
- Web: typecheck, 22 tests and production build pass.
- Live smoke: login `200`; projects, teams, reports, timesheet, monitoring, IAM users and tenant
  settings `200`; 1 MiB screenshot upload 47 ms warm.

## v1.0.2 — 2026-11-24

> Patch release. Team membership UI and a page-rendering fix.

### Fixed

- **Team members**: the Teams page now lists members and lets users with `team:member:manage`
  add an active user as Member or Lead, or remove a member. New BFF routes proxy the Team API.
- **Header identity**: the app shell shows the signed-in user's name/initials and a **Sign out**
  action; it no longer shows a misleading “Sign in” link while authenticated.
- **Stuck “Loading…” pages**: removed the route-level `loading.tsx` skeletons that left Projects,
  Teams, Timesheet, Reports, Monitoring and the project pages on their fallback under the
  Next 16 production streaming path. Content now renders directly.
- Verified end to end: team add `201`, page shows the member, remove `204`; 22 web tests,
  typecheck and production build pass.

## v1.0.1 — 2026-11-24

> Patch release. Adds the missing backlog create flow.

### Fixed

- **Backlog create UI**: the web backlog now has a **New item** drawer (title, type, priority,
  estimate, description) and a BFF `POST /api/session/projects/{id}/backlog` route. Permission is
  enforced by the API; viewers still receive `403`.
- Verified end to end: owner create `201`, item visible in the backlog, delete `204`; viewer
  create `403 permission_denied`; 21 web tests, typecheck and production build pass.

## v1.0.0 — 2026-11-24

> Status: **released 2026-11-24** — UAT signed off with a desktop waiver under ADR-019.
> Date: 2026-11-24.

### Highlights

- Multi-tenant identity, RBAC, invitations, sessions and tenant settings.
- Projects, backlog, board, sprint planning, teams and project access enforcement.
- Timer, manual time, offline sync, timesheets and CSV/PDF exports.
- Encrypted screenshots with a privacy window, deletion tombstones, audit and transparency log.
- Assignment notifications and a digest-safe email template.
- Reports, dashboards, saved views, global search, command palette and admin audit viewer.
- Hardening: cross-tenant probe, security headers, resource limits, alerts, runbooks and legal
  drafts.

### Known limitations

- **Desktop agent (Tauri/Rust) is deferred** under ADR-019: offline capture, SQLCipher, signed
  updater and installer evidence are not available in this release candidate. UAT item 4 is
  blocked and needs an explicit waiver or a follow-up milestone.
- PDF exports render directly with ReportLab rather than an HTML-to-PDF headless render.
- Legal counsel review and the 72-hour post-launch window are still pending.
- Base images use mutable tags; rebuild and re-run the Trivy gate at each release.

### Upgrade notes

- New migrations: IAM notifications/audit, Task saved views, Worklog/Monitoring initial schemas,
  Reports read models/exports.
- Set `MONITORING_ENCRYPTION_KEY` before first monitoring use; changing it requires rewrapping
  existing data keys.
- Run `python scripts/seed.py` after a volume reset.

### Verification

- Cross-tenant probe: 8/8 PASS on local staging.
- Unit/integration: IAM 27, Task 31, Worklog 10, Monitoring 10, Reports 9, Web 20; all services
  and Lib green.
- Load: 100 tenants / 5,157 users / 1M entries; 0% errors, read p95 267 ms, write p95 77 ms.
- Screenshot upload: 1 MiB accepted in 38 ms warm; EICAR rejected with `422 malware_detected`.
- Supply chain: Trivy 0 high/critical across 10 images; gitleaks clean across 70 commits.
- Staging smoke and clean-clone bootstrap: pass.
- Builds: all services, web production build.
