# NeatSprint — Test Plan

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando (acceptance) · **Executor**: OpenCade (AI, QA)
> **Parent**: `MASTER_PLAN.md` · **Executed by**: `DEVELOPMENT_PLAN.md` tasks · **Requirements**: `SCOPE.md`

---

## 1. Objectives

1. Prove each requirement in `SCOPE.md` behaves as specified, including the negative cases.
2. Prove **tenant isolation** and **permission enforcement** cannot be bypassed.
3. Prove the **privacy promise**: deletion destroys image data and derived embeddings, and
   leaves only an auditable tombstone.
4. Prove **offline durability**: no time, screenshot or state is lost across disconnects.
5. Keep regressions out: every fixed defect ships with a failing-then-passing test.
6. Provide evidence for each milestone gate (G1–G6 in the master plan).

**Non-goals for MVP**: penetration test by a third party (scheduled post-MVP), full ASVS
Level 3, multi-region failover testing, load testing beyond the documented scale.

---

## 2. Test Levels & Ownership

| Level | Scope | Tooling | Runs |
| :--- | :--- | :--- | :--- |
| **Unit** | Pure domain logic, validators, policies, pure functions | pytest / Vitest / cargo test | Every commit (pre-push + CI) |
| **Integration** | Service + real Postgres/Redis/MinIO via containers | pytest + testcontainers | Every PR |
| **Contract** | OpenAPI schema conformance, client/server drift | schemathesis / dredd-style checks | Every PR |
| **Component (UI)** | Screens, components, states | Vitest + Testing Library + axe | Every PR |
| **E2E** | Critical user journeys across gateway and services | Playwright | Merge to `main`, nightly |
| **Desktop** | Agent behaviour, capture, offline, crypto | Rust tests + Playwright-for-Tauri + manual checklist | Nightly + release |
| **Performance** | Latency and throughput at target scale | k6 | Pre-release + nightly (reduced) |
| **Security** | Authz matrix, tenant isolation, injection, uploads | pytest + custom suites + ZAP baseline | Every PR (fast), pre-release (full) |
| **Accessibility** | WCAG 2.1 AA | axe-core + manual keyboard/screen-reader | Every PR (automated) + M4 manual |
| **UAT** | Acceptance criteria | Scripted manual session with Laksiri | Milestone gates |

### 2.1 Browser journeys (Playwright)

The suite lives in `services/neatsprint-web/e2e` and runs against a seeded compose stack:

```bash
docker compose up -d --build
python scripts/seed.py
cd services/neatsprint-web
npm ci
npx playwright install chromium
npm run test:e2e
```

`E2E_BASE_URL` overrides the target (default `http://localhost:3000`). CI runs the same suite in
`.github/workflows/e2e.yml` on pushes touching services, nightly at 03:00 UTC and on demand, and
uploads traces plus screenshots when a journey fails.

---

## 3. Environments & Test Data

| Environment | Purpose | Data |
| :--- | :--- | :--- |
| **local** | Developer loop | Seeded demo tenant; ephemeral DB per test run |
| **ci** | Automated gates | Containers; deterministic factories, no network |
| **staging** | Pre-release verification, UAT | Anonymised seed + synthetic load data |
| **production** | Smoke only | Real data; read-only checks + synthetic tenant |

**Test data rules**

- Factories (not fixtures files) generate entities; every factory sets `tenant_id` explicitly.
- Two tenants always exist in integration tests: `tenant_a` and `tenant_b` — isolation tests use
  both. A helper `assert_cross_tenant_denied()` wraps the common pattern.
- Time is injected (`clock` dependency), never read directly from the system.
- UUIDs are deterministic in unit tests (factory sequence) and random UUIDv7 in integration.
- No real PII, no real screenshots of people; use generated patterns with a visible "TEST" mark.

---

## 4. Test Suites

| ID | Suite | Covers | Gate |
| :--- | :--- | :--- | :--- |
| TS-01 | Identity & session | FR-IAM-01…09, NFR-SEC | M1 |
| TS-02 | Authorisation & isolation | FR-RBAC-01…06, NFR-SEC-02 | M1, every PR |
| TS-03 | Work management | FR-PRJ-01…12, FR-TEM-01…04 | M2 |
| TS-04 | Time tracking | FR-WRK-01…08, NFR-REL-04 | M3 |
| TS-05 | Reports | FR-RPT-01…09 | M4 |
| TS-06 | Monitoring & privacy | FR-MON-01…10, NFR-SEC-06 | M3 |
| TS-07 | Web UI & accessibility | FR-WEB-01…06, NFR-UX-01 | M1–M4 |
| TS-08 | Desktop agent | FR-DSK-01…10, NFR-REL-03 | M3 |
| TS-09 | Chat / mobile / notifications | FR-CHT, FR-MOB, FR-NOT | P2 |
| TS-10 | AI guardrails | FR-AI-01…07 | P3 |
| TS-11 | Performance, resilience, ops | NFR-PERF, NFR-REL, NFR-MNT | M5 |

---

## 5. Key Test Cases

Format: ID · scenario · expected result. Full automation maps to these IDs in test names
(`def test_tc_sec_004_...`).

### 5.1 TS-01 Identity & Session

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-IAM-001 | Valid email/password login | 200, access + refresh issued, `last_login_at` updated |
| TC-IAM-002 | Wrong password ×5 | Lockout with generic message, rate limit engaged, audit entries |
| TC-IAM-003 | Login for deactivated user | 401, no token, event `auth.denied` |
| TC-IAM-004 | Refresh rotation | New refresh returned; old refresh rejected 401 |
| TC-IAM-005 | Refresh reuse | Entire session family revoked; audit `refresh_reuse_detected` |
| TC-IAM-006 | Logout then use access token | 401 via revocation check |
| TC-IAM-007 | Invite → accept → login | User in correct tenant, roles/teams applied |
| TC-IAM-008 | Expired invite | 410 with `invitation_expired`; resend works |
| TC-IAM-009 | Duplicate invitation | Single pending invite, second email not sent |
| TC-IAM-010 | Google login, unverified email domain | Rejected unless tenant allows domain auto-join |
| TC-IAM-011 | Password reset token reuse | Second use rejected |
| TC-IAM-012 | JWT signed with wrong key | Rejected by gateway and service |
| TC-IAM-013 | Expired JWT | 401 `token_expired` |
| TC-IAM-014 | JWT from another tenant, header spoofed | Denied; spoofed header stripped |
| TC-IAM-015 | Admin deactivates user mid-session | Next call 401; desktop receives suspend event |
| TC-IAM-016 | 20 users of one tenant log in and work concurrently | Each gets an independent session/token; no cross-user data |
| TC-IAM-017 | Invite an email already active in another tenant | `409 email_unavailable`, neutral copy, no tenant name or existence leak |
| TC-IAM-018 | Deactivate one of many users in a tenant | Only that user is blocked; all other sessions unaffected |
| TC-IAM-019 | Device-link start | 201 with `user_code`, fingerprint, 300 s expiry; no token in the Redis record |
| TC-IAM-020 | Approve → poll | `200` `TokenPair`; record consumed; a second poll returns `410` |
| TC-IAM-021 | Deny → poll | `403 device_link_denied` until TTL; agent stops polling |
| TC-IAM-022 | Wrong verifier / bad proof ×5 | Record destroyed; subsequent poll `410 device_link_expired` |
| TC-IAM-023 | Poll with a replayed nonce | `401 device_replay`; link not consumed |
| TC-IAM-024 | User suspended between approve and poll | `401`; no tokens minted |
| TC-IAM-025 | Re-link a revoked device | `device_revoked`; device stays `REVOKED`, wipe not cleared |
| TC-IAM-026 | Device-link start rate limit | `429` with `Retry-After`; no unbounded pending records |
| TC-IAM-027 | Invitation preview | Valid token returns the invited email + workspace; expired/used report `EXPIRED`/`USED`; unknown token `404`; anonymous access allowed |
| TC-IAM-028 | Web access cookie near expiry on an ordinary page | Middleware rotates the pair before render; the page stays signed in |
| TC-IAM-029 | Two concurrent web requests with the same refresh token | One rotation only; both responses carry the same new pair |
| TC-IAM-030 | IAM returns 5xx during refresh | Redirect to sign-in without deleting the refresh cookie |
| TC-IAM-031 | Profile name update | `PATCH /auth/me` stores `full_name = "<first> <last>"`; `/auth/me` returns derived `first_name`/`last_name`; other services see the new `full_name`; empty first name is rejected `422` |
| TC-IAM-032 | Change password | Wrong current password `403 invalid_password`; weak/reused password `422`; success `204`; old password no longer signs in, new one does; other sessions/refresh tokens revoked, current session still refreshes |
| TC-IAM-033 | Google-only account | `has_password=false`; password change returns `409 password_not_set` |
| TC-IAM-034 | Profile avatar | `avatar_url` is `null` before an avatar is set and the relative `/api/v1/iam/users/{id}/avatar` path after confirm; the avatar bytes are readable only by self or `core:user:read` |

### 5.2 TS-02 Authorisation & Tenant Isolation (must pass on every PR)

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-SEC-001 | `VIEWER` attempts create item | 403 `permission_denied` with required permission |
| TC-SEC-002 | `MEMBER` reads another user's timesheet | 403 unless `work:log:view_team` |
| TC-SEC-003 | Manager grants `ADMIN` role | 403 privilege escalation blocked |
| TC-SEC-004 | Tenant A user requests Tenant B project by ID | 404 (not 403 — no existence leak) |
| TC-SEC-005 | Tenant A token with `X-Tenant-ID` of B | 403 tenant mismatch |
| TC-SEC-006 | List endpoint pagination across tenants | Only own tenant rows returned |
| TC-SEC-007 | Guessed UUID of foreign attachment | 404, no blob stream |
| TC-SEC-008 | Report query forced with foreign `team_id` | Empty/403, never data |
| TC-SEC-009 | Removed team member | Loses team-scoped visibility on next request |
| TC-SEC-010 | Custom role with unknown permission | 422 rejected |
| TC-SEC-011 | SQL injection in filter param | Parameterised; no error leak |
| TC-SEC-012 | Mass assignment of `tenant_id` in body | Ignored; server uses token tenant |
| TC-SEC-013 | Disabled module endpoint | 403 `module_disabled` |
| TC-SEC-014 | Direct DB connection attempt from another service (config test) | Credentials absent / denied |

### 5.3 TS-03 Work Management

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-PRJ-001 | Create project with duplicate key in tenant | 409 |
| TC-PRJ-002 | Same key in another tenant | 201 (keys are tenant-scoped) |
| TC-PRJ-003 | Archive project | Read-only, excluded from default list, still addressable |
| TC-PRJ-004 | Create item under archived project | 422 `project_archived` |
| TC-PRJ-005 | Illegal transition `TODO → DONE` | 422 `invalid_transition` |
| TC-PRJ-006 | Assign second user to item | 422 `single_assignee` |
| TC-PRJ-007 | Assign user not in project teams | 422 `assignee_not_eligible` |
| TC-PRJ-008 | 100 concurrent reorders | Unique ranks, stable order |
| TC-PRJ-009 | Start second active sprint | 409 |
| TC-PRJ-010 | Complete sprint twice | Second call idempotent, no duplicate history |
| TC-PRJ-011 | Carry-over to next sprint | Unfinished items moved, estimates preserved |
| TC-PRJ-012 | Comment edit history | Previous versions retrievable in history |
| TC-PRJ-013 | Delete comment | Soft-deleted; hidden from members, visible tombstone to admin audit |
| TC-PRJ-014 | Attachment 30 MB | 413 rejected |
| TC-PRJ-015 | Attachment wrong MIME disguised | Rejected by content sniffing |
| TC-PRJ-016 | Item key sequence under concurrency | No duplicates, no gaps beyond rolled-back txns |

### 5.4 TS-04 Time Tracking

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-WRK-001 | Start timer | Session open, `GET /work/current` returns it |
| TC-WRK-002 | Start second timer | 409 with current session payload |
| TC-WRK-003 | Stop timer | Duration matches monotonic elapsed (±1 s) |
| TC-WRK-004 | System clock moved back 1 h | No extra time credited |
| TC-WRK-005 | Idle 10 min with threshold 5 | Segment flagged; user accepts → time truncated |
| TC-WRK-006 | Idle segment discarded | Not counted in totals |
| TC-WRK-007 | Offline batch of 500 entries synced | All accepted; replay produces 0 duplicates |
| TC-WRK-008 | Clock skew on batch | Server clamps; anomaly flagged in audit |
| TC-WRK-009 | Manual entry overlapping timer | Warned/allowed per policy; totals correct |
| TC-WRK-010 | Timesheet totals | Sum equals raw entries to the second |
| TC-WRK-011 | Timesheet CSV | Columns are Date, Started, Ended, Tracked, Effective, Source, Project, Item, Sprint, Comment, Timezone; no UUIDs; times use `tz_offset` (browser offset) and names come from Task; durations are `1h 30m` style |
| TC-WRK-011 | CSV export without permission | 403 |
| TC-WRK-012 | Concurrent stop from desktop and mobile | Single closed session, other gets 409 |
| TC-WRK-013 | Idle over the threshold (ADR-022) | A 12-minute idle period at threshold 5 logs 12 minutes on the entry with `IDLE at HH:MM`; a 4-minute period logs none; offline sync keeps the totals |

### 5.5 TS-05 Reports

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-RPT-001 | Time by project reconciles | Matches sum of entries |
| TC-RPT-002 | Time by user restricted | Manager sees team only |
| TC-RPT-003 | Deleted screenshot time | Still counted in active time (policy) |
| TC-RPT-004 | Velocity uses completed scope only | Removed items excluded |
| TC-RPT-005 | Burndown daily points | Remaining = scope − done, monotone to zero |
| TC-RPT-006 | Aggregation mode, 3-person team | Individual rows hidden, totals shown |
| TC-RPT-007 | Report query for foreign tenant ids | Empty/403 |
| TC-RPT-008 | CSV export contents | Header + rows match UI values |
| TC-RPT-009 | PDF job async | `queued → running → done`, signed URL expires |
| TC-RPT-010 | Projector replay from scratch | Same results as incremental |
| TC-RPT-011 | Report latency at scale | < 5 s cached |
| TC-RPT-012 | Time report after an entry with pending idle | `seconds`/`total_seconds` exclude pending idle; `tracked_seconds` still shows duration |
| TC-RPT-013 | Supervisor approves an idle segment | Projector re-reads the entry; effective time rises by the approved idle without a restart |
| TC-RPT-014 | Rejected idle | Stays excluded from effective time; `tracked_seconds` unchanged |
| TC-RPT-015 | Deploy over entries and reviews recorded before the effective projection | `wrkeff0001` re-emits each affected live entry; the report matches the timesheet (33m16s tracked, 22m46s rejected idle → 10m30s effective) |

### 5.6 TS-06 Monitoring & Privacy

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-MON-001 | Timer running, interval 5–10 min | Captures within range, only while active |
| TC-MON-002 | Timer stopped | No further captures |
| TC-MON-003 | User deletes screenshot inside window | 204; blob gone; tombstone; audit row |
| TC-MON-004 | User deletes screenshot after window | 403 `window_closed` |
| TC-MON-005 | Manager requests deleted blob | 404; tombstone metadata only |
| TC-MON-006 | Manager requests pending (in-window) blob | 403 `not_yet_visible` |
| TC-MON-007 | Manager views visible screenshot | 200 + view audit entry |
| TC-MON-008 | Manager gallery listing | Deleted shown as "Deleted by user", no thumbnail |
| TC-MON-009 | Delete twice | Idempotent 204 |
| TC-MON-010 | Retention expiry job | Metadata + blob + embeddings removed |
| TC-MON-011 | Upload from revoked device | 401/403 |
| TC-MON-012 | Upload exceeding quota | 429 `quota_exceeded` |
| TC-MON-013 | Encrypted upload tampered | Decryption fails; rejected, no partial row |
| TC-MON-014 | Cross-tenant screenshot id | 404 |
| TC-MON-015 | Transparency log completeness | Every capture/delete appears for the owner |
| TC-MON-016 | Remote wipe command | Agent clears DB/tokens and exits, server records ack |
| TC-MON-017 | Team lead opens Monitoring gallery | Sees own and team members' visible captures only; tenant OWNER's captures are excluded even if the owner is on the team; direct content access to out-of-scope captures returns 404; scope lookup failure returns 503 |
| TC-MON-018 | Tenant timezone Asia/Colombo with a 14:32 UTC capture | Transparency, Team monitoring, audit, device and user timestamps render in the tenant timezone (e.g. `19 Dec 2026 · 20:02`) and label the zone; `from`/`to` calendar days and default ranges use the tenant timezone; missing/invalid zone falls back to UTC |

### 5.7 TS-07 Web UI & Accessibility

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-UI-001 | Keyboard-only sprint board move | Item moves with documented keys; focus preserved |
| TC-UI-002 | Axe scan on every route | 0 serious/critical violations |
| TC-UI-003 | Contrast check on all text tokens | ≥ 4.5:1 normal, ≥ 3:1 large |
| TC-UI-004 | Empty state for each list | Helpful copy + primary action |
| TC-UI-005 | API failure state | Error panel with retry, no white screen |
| TC-UI-006 | Slow network (Fast 3G) board load | Skeleton then content, no layout shift > 0.1 |
| TC-UI-007 | Dark mode field/board visibility | Tokens pass contrast |
| TC-UI-008 | Permission-hidden controls | Not rendered; direct API call still 403 |
| TC-UI-009 | Session expiry during edit | Redirect to login with return path; draft preserved |
| TC-UI-010 | 1280×720 and 1024×768 layouts | No horizontal scroll on primary flows |
| TC-UI-011 | Screen reader announces status changes | Live region for save/toast |
| TC-UI-012 | Reduced motion | Animations disabled |
| TC-UI-013 | `/device` while signed out | Redirect preserves `?code`, returns after Google or password sign-in |
| TC-UI-014 | `next` open redirect | `//evil.example`, absolute URLs and `/\` rejected; only same-origin paths allowed |
| TC-UI-015 | `/device` approve safety | Checkbox required; cross-origin POST rejected; page refuses framing |
| TC-UI-016 | Profile picture upload and camera | `/me` shows initials until a picture is set; a PNG/JPEG/WebP up to 5 MB uploads through presign → PUT → confirm and replaces the initials in the profile card and topbar menu; "Take a photo" appears only when `getUserMedia` exists, and refusing camera access shows an inline message and stops the stream |
| TC-UI-017 | Page headers without eyebrows | `/reports`, `/admin/users`, `/admin/roles`, `/admin/settings`, `/admin/audit` and `/me` render the title as the first line at the top left (no "Insights", "Administration", "Admin / Audit" or "Account" line) |
| TC-UI-018 | Sidebar privacy tooltip | The card shows the shield icon, "Your privacy" and a chevron control; clicking the chevron opens the screenshot sentence in a tooltip pop-up, a second click/Escape/outside click closes it, and hover does not open it |
| TC-UI-019 | Log time default date | Opening "Log time" for a new entry on `/timesheet` pre-fills the Date field with today's local date even when another week is being viewed; editing an entry keeps that entry's date |
| TC-UI-020 | Security tab change password | `/me/security` shows a "Change password" option and no password inputs until chosen; choosing it reveals Current password, New password, Confirm new password, "Update password" and "Cancel"; Cancel hides and clears the fields; success closes the form and toasts; Google-only accounts see only the Google note and no option |

### 5.8 TS-08 Desktop Agent

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-DSK-001 | First run + login | Device registered, key in OS keychain |
| TC-DSK-002 | Start timer from tray | Server session opened within 2 s |
| TC-DSK-003 | 4-hour offline session with screenshots | Queue grows, no loss, bounded disk |
| TC-DSK-004 | Reconnect after 4 h | All entries and screenshots synced, zero duplicates |
| TC-DSK-005 | Network flap during sync | Backoff, resume, no duplication |
| TC-DSK-006 | Kill process during capture | No corrupt DB; resume succeeds |
| TC-DSK-007 | Inspect SQLite file externally | Unreadable (encrypted) |
| TC-DSK-008 | Delete screenshot in review tray | Local file wiped (secure), deletion event queued |
| TC-DSK-009 | Window closes while pending | Screenshot auto-submits as pending (not visible until window ends) |
| TC-DSK-010 | Remote suspend | Capture pauses, indicator shows paused, UI locked |
| TC-DSK-011 | Remote revoke | Tokens cleared, login screen |
| TC-DSK-012 | Remote wipe | Local DB and files destroyed, app exits |
| TC-DSK-013 | Tampered updater payload | Signature rejected, no install |
| TC-DSK-014 | Version downgrade attempt | Rejected (monotonic) |
| TC-DSK-015 | Multi-monitor capture | Selected displays captured; no partial/black frames |
| TC-DSK-016 | Idle detection with no input 10 min | Timer pauses/prompts per policy |
| TC-DSK-017 | Token copied to another machine | Request signature mismatch; denied |
| TC-DSK-018 | 8-hour soak | CPU < 2% avg, RAM < 250 MB, no leak |
| TC-DSK-019 | Device-link sign-in | Browser approval signs the agent in as the approving account; device bound; timer works |
| TC-DSK-020 | Device-link denied / expired | No tokens stored; clear message; retry starts a fresh code |
| TC-DSK-021 | Untrusted verification URL | Agent refuses to open it and offers copy-link only |
| TC-DSK-022 | Agent closed mid-link | Polling stops; restart generates a new code; no stale verifier on disk |
| TC-DSK-023 | Password vs device-link parity | Both end in identical local state (device bound, tokens stored, sync works) |
| TC-DSK-024 | Stop with an optional comment | Comment saved on the time entry; blank comment still stops; offline stop keeps it after sync |
| TC-DSK-025 | Stop and move to the next status | In progress chip moves the task to In review after the entry is saved; off by default; failures keep the entry |
| TC-DSK-026 | Start an In review or Done task | Confirmation names the task and its status; confirming starts the timer and moves it to In progress; Cancel starts nothing |
| TC-DSK-027 | Launch the agent after a previous run signed in | Starts signed out; Start and Resume are disabled until sign-in; queued worklogs and the device registration survive |
| TC-DSK-028 | Launch the agent while it is already running | Single-instance focuses the existing window; its session and timer are untouched |
| TC-DSK-029 | Restore the window from the tray after a hidden idle period | Show NeatSprint restores the same page fully painted (no blank surface); on Windows the window materializes from the tray and is no longer minimized/off-taskbar; repeated hide/show cycles keep the UI rendered |
| TC-DSK-030 | Password sign-in with TOTP MFA enabled | `/auth/login` challenge swaps the agent form to "Confirm it's you"; TOTP or recovery code completes sign-in and binds the device; wrong code shows an error; expired challenge returns to sign-in cleanly |
| TC-DSK-031 | Start tracking without a task when the tenant requires a sprint | `/work/start` returns `sprint_required`; the agent cancels the local timer, shows "Choose a task in a sprint to log time…", queues no worklog and captures no orphaned screenshots |
| TC-DSK-032 | Capture worker with no live monitoring session | No scheduled screenshots are created; manual Capture now returns "Start a timer to capture screenshots."; captures without a session are backed off rather than blocking later uploads |
| TC-DSK-033 | Tenant requires a sprint and no sprint task is selected | Start/Resume are disabled with "Choose a task in a sprint to log time…"; backend rejects the start; no worklog or screenshot is queued |
| TC-DSK-034 | Signed-out desktop tabs and IPC | Track, Capture and Sync tabs are disabled/hidden while signed out; list/status commands return empty/hidden data; sync, capture delete/preview, timer changes and policy calls return "Sign in to use this feature." |
| TC-DSK-035 | Second account signs in on the same desktop | Previous account's queued worklogs, captures, cached tasks and transparency log are wiped before the new account's data loads; the same account signing back in keeps its hidden queue |
| TC-DSK-036 | Discard queued worklog on Sync | Confirming "Discard queued" removes the queued entries and updates the queue count; Cancel keeps them |
| TC-DSK-037 | About tab while signed out | Diagnostics/Test request/Copy, Crash reporting options and Local database details are hidden with a sign-in note; their IPC commands return hidden/empty data or "Sign in to use this feature."; version, updates and privacy copy remain available |

### 5.8b Agent integrity (ADR-049, IMP-AGT)

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-AGT-001 | Skip a capture slot inside an accepted awake, actively tracked lease interval | After lease closure the expected slot has `capture_gap` (`MISSING_CAPTURE`), no receipt, gap counter increments, and manager/employee views show it |
| TC-AGT-002 | Delete a pending capture before upload with intent delivered | Server writes tombstone/audit even with no blob; privacy window rules hold; repeating the slot returns the existing tombstone; slot is not a gap |
| TC-AGT-003 | Delete a local capture and drop/never deliver the intent | Expected slot ends as a visible `capture_gap`, not a quiet deletion; desktop keeps the signed intent queued until accepted or permanently rejected |
| TC-AGT-006 | Time verification matrix | Server timer -> `VERIFIED`; manual -> `UNVERIFIED/MANUAL`; legacy backfill -> `UNVERIFIED/LEGACY`; offline no-lease -> `UNVERIFIED/OFFLINE_NO_LEASE`; excessive skew -> `UNVERIFIED/CLOCK_SKEW`; totals unchanged; API/timesheet/reports/CSV expose state |
| TC-AGT-007 | Agent version policy rollout and admin device view | Policy off keeps existing agents compatible; log-only allows a below-minimum agent with `X-Agent-Policy: LOG_ONLY` and writes IAM audit/outbox; enforced tenant minimum or platform floor returns `426 agent_upgrade_required` on monitoring session start/heartbeat, lease renewal, work start and sync; `/monitor/admin/devices` shows version, last heartbeat, policy state, trust tier and recent gaps/deletions; explicit `null` clears the tenant minimum |
| TC-AGT-008 | Managed-device requirement | With `require_managed_devices` off, STANDARD devices work; with it on, non-managed devices are rejected on monitoring session start/heartbeat/capture lease and worklog timer start/sync with `403 managed_device_required`; an admin approves the registered device key as MANAGED from `/admin/devices` (audited `device.trust_approved` + `device.trust_changed`), after which it works; revoking trust returns it to STANDARD (audited `device.trust_revoked`); revoked devices cannot be approved (`409 device_revoked`); web/no-device monitoring starts are rejected while the requirement is on; `ATTESTED` is reserved only and never issued |
| TC-AGT-004 | Replay/duplicate/out-of-order/wrong-device capture receipt | Rejected with stable codes (`capture_receipt_duplicate`, `capture_receipt_out_of_order`, `capture_receipt_invalid`, `capture_lease_not_found`); chain head unchanged; identical retry returns original capture |
| TC-AGT-005 | Offline valid-lease capture | Queued with receipt metadata, uploaded on reconnect and verified/chained; claimed time or slot beyond lease expiry is rejected/unverified |
| TC-AGT-009 | Production release verification (deferred by ADR-051) | When code signing resumes: Authenticode/notarisation and signed manifest check pass on released artifacts; a tampered artifact is rejected by the updater; release notes do not claim signed production installers while `IMP-AGT-05` is deferred |
| TC-AGT-010 | Trust-model docs, legal copy and integrity-check audit | No tamper-proof promise remains in product/admin/employee/legal copy; `SECURITY.md` controls match implemented code (leases/receipts/gaps, time verification, agent policy, managed devices, deferred production signing, best-effort manifest/watchdog limits); the employee Transparency log shows their own captures, gaps and deletion intents; external legal-counsel review remains a separate launch blocker |
| TC-AGT-011 | Machine sleep/hibernate/power-off/lock with timer running | No expected slots for the off/sleep period; timer reconciles to paused; desktop advances its slot cursor so no late capture; slot inside the accepted pre-sleep active interval still needs a receipt or deletion intent |

`TC-AGT-004/005/011` core checks shipped in `IMP-AGT-01`; `TC-AGT-001..003` and the transparency
portions shipped in `IMP-AGT-02`; `TC-AGT-006` shipped in `IMP-AGT-03`; `TC-AGT-007` shipped in
`IMP-AGT-04`; `TC-AGT-008` shipped in `IMP-AGT-06` (unit routes and service checks). `TC-AGT-009`
(production signing, `IMP-AGT-05`) is deferred by ADR-051. `TC-AGT-010` shipped with `IMP-AGT-07`
for docs/copy/D-9 manifest-check tests; external legal-counsel review remains pending in
`docs/RELEASE_READINESS_REVIEW.md`.

### 5.9 TS-09..TS-10 (deferred suites)

Defined when P2/P3 start. Baseline cases already reserved:

- TC-CHT-001…012 (auth on WebSocket, channel membership, history pagination, presence).
- TC-CHT-013 (daily scrum: three-section template, manager-only config, one prompt per UTC day,
  system messages cannot be edited or reported).
- TC-CHT-014 (fan-out: 200 subscribers on one channel, no upgrade failures, zero sequence gaps,
  p95 fan-out < 1 s locally; see `CHAT_LOAD_TEST.md`).
- TC-CHT-015 (socket security: 30-minute lifetime closes `4401`, 9th socket `4429`, presence
  heartbeat keeps TTL alive, malformed frames answer `invalid_message`; see
  `SECURITY_REVIEW_P2.md`).
- TC-MOB-001…010 (biometrics, offline queue, push deep link, secure storage).
- TC-MOB-011…018 (encrypted offline queue, deep-link authorisation, secure-store-only tokens,
  biometric gate, logout wipe, no tokens/PII in logs; verified at `P2-T08…T10`).
  - `P2-T08` closed TC-MOB-013…016 and 018 at unit/contract level: the session parser rejects partial
    or corrupt storage, the API client shares one refresh between concurrent `401`s, logout wipes
    every key, and `redactFields` drops tokens/passwords/emails/titles. The Android API 36 emulator
    run verified live sign-in, Home, My work, detail, Profile, force-stop → unlock, password
    fallback and sign-out → wipe; biometric enrolment is unavailable there, so the prompt stays on
    the manual checklist and is rerun at `P2-T21`.
  - `P2-T09` closed **TC-MOB-011** (encrypted offline queue): 43 unit tests cover queue persistence
    across instances, index chunking, the 100-entry cap, backoff, batch idempotency and the
    retryable/failed split. Emulator evidence: with the gateway stopped, a status change and a 30 m
    entry queued; the queue survived force-stop and flushed after sign-in, with server rows showing
    `source=MANUAL` and client UUIDv7s.
  - `P2-T10` closed **TC-MOB-010** (push deep link) and the **MOB-04** deep-link gate: 70 unit tests
    cover socket reconnect/re-subscribe, message cache merge/edit/tombstone, link parsing
    (traversal, foreign host, `javascript:`, non-UUID all rejected), device-token mapping and push
    payload routing; `scripts/chat-smoke.mjs` verifies 23 live assertions (ticket, subscribe,
    fan-out, idempotent resend, delete fan-out, ping, push registry, notifications) and a live
    assignment produced a `?item=<uuid>` notification link with `push_delivery_skipped`. On-device
    push delivery is rerun on a dev build at `P2-T13` because Expo Go cannot receive remote pushes.
  - `P2-T11` closed **TC-MOB-004** (remote timer stop): unit tests cover the stop plan (device vs
    server), labels and copy; worklog tests cover device resolution (`409 no_device` for missing or
    malformed ids), the exact Monitoring request (URL, tenant, `STOP_TIMER`, service token, bootstrap
    fallback) and transport failure (`503`); `cargo check` proves the agent branch compiles. Live
    assertions: `202` on a device-owned session with exactly one `PENDING STOP_TIMER` after a double
    tap, the session still `RUNNING` until the agent acts, `409 no_device` for a web timer and `404`
    with nothing running. Applying the command in a signed-in agent is on the `P2-T21` device
    checklist.
  - `P2-T13` added the release gate: `version:check` (marketing version plus the slug, scheme,
    package and bundle id that OAuth clients bind to), parsed EAS profiles (preview APK, production
    AAB), a manual release workflow that fails fast without `EXPO_TOKEN`, store copy/privacy answers
    in `services/neatsprint-mobile/store/`, and `maestro/smoke.yaml` (sign-in → Home → My work →
    Chat → Notifications → sign-out). Signed builds and the on-device Maestro run happen with the
    owner accounts at `P2-T20`/`P2-T21`.
  - `P2-T21` closed the deferred device checks and the automated smoke: the manual checklist on the
    physical phone (biometric unlock, live Home, timer card origin, phone stop acknowledged by a
    real signed-in agent, second desktop refused, deep links, chat socket "Live", queue and
    sign-out wipe) and `maestro/smoke.yaml` on a standalone preview build (19/19 steps). Two flow
    defects were fixed: the IME covered "Sign in", and `text: Home` matched Android's system home
    button, which backgrounded the app. Evidence in `docs/P2_ACCEPTANCE.md`; real FCM push
    delivery, store-signed builds and Google sign-in stay blocked on owner accounts.
- TC-AI-001…015 (permission mirroring, deleted-screenshot exclusion, confirmation before write,
  audit completeness, prompt injection resistance, PII scrubbing).
- TC-AI-016 retrieval by project name: a sprint document includes its project name, ranks inside
  the configured source limit, and the answer cites it; `POST /internal/ai/reindex` rebuilds
  existing project/sprint documents.

### 5.10 TS-11 Performance, Resilience & Operations

| ID | Scenario | Expected |
| :--- | :--- | :--- |
| TC-PERF-001 | Read API mix @ 200 rps for 10 min | p95 < 300 ms, error < 0.1% |
| TC-PERF-002 | Write API mix @ 50 rps | p95 < 500 ms |
| TC-PERF-003 | 20 concurrent screenshot uploads | Accepted < 2 s each |
| TC-PERF-004 | Report for 250 users | < 5 s cached |
| TC-PERF-005 | Web LCP (Lighthouse, mid laptop) | < 2.5 s |
| TC-REL-001 | Kill task service | Gateway 502/503 JSON; auto-recovery; no data loss |
| TC-REL-002 | Redis outage | Auth still works via DB fallback (degraded), documented behaviour |
| TC-REL-003 | Postgres failover (managed) | App reconnects; < 60 s disruption |
| TC-REL-004 | Backup restore into clean env | Data and timestamps match; RTO recorded |
| TC-OPS-001 | Alert fires on induced 5xx | Notification received with runbook link |
| TC-OPS-002 | Log contains trace id | Correlates gateway → service → DB span |
| TC-OPS-003 | Health endpoints | `/healthz` 200 with DB down; `/readyz` 503 |

---

## 6. Security Testing Detail

### 6.1 Authorisation matrix automation

A generated test iterates **every** protected endpoint × every role × resource ownership
(own / same-team / other-team / other-tenant) and asserts the expected allow/deny from the
matrix in `SECURITY.md` §5.3. A new endpoint without a matrix entry fails the test — this is the
main defence against silent authz gaps.

### 6.2 Tenant isolation harness

```python
# tests/isolation/conftest.py (illustrative)
@pytest.mark.parametrize("endpoint", protected_get_endpoints())
def test_cross_tenant_read_is_404(client, tenant_a_auth, tenant_b_object, endpoint):
    response = client.get(endpoint.format(id=tenant_b_object.id), headers=tenant_a_auth)
    assert response.status_code in (403, 404)
    assert tenant_b_object.id not in response.text
```

Every mutating endpoint additionally asserts no row of tenant B changed.

### 6.3 Privacy verification

Deletion tests must inspect **storage**, not just the API:

1. Upload → confirm object exists in MinIO/S3.
2. Delete via API.
3. Assert `GET` object → 404/NoSuchKey.
4. Assert DB row `storage_path IS NULL`, `deleted_by_user = true`.
5. Assert AI embedding rows (when present) are gone.
6. Assert audit entry, and manager listing shows tombstone only.

### 6.4 Other security tests

- JWT tampering, `alg: none`, kid confusion, expired keys.
- Header injection (`X-Forwarded-For`, `X-Tenant-ID`, CRLF).
- File upload: polyglot files, zip bombs, path traversal in filenames.
- CSRF on cookie-based web routes; SameSite and Origin checks.
- Rate-limit bypass via header rotation.
- Dependency and container CVE scan (Trivy), secret scan (gitleaks).
- ZAP baseline against staging before release.

---

## 7. Entry & Exit Criteria

### Per pull request

- Entry: branch builds locally.
- Exit: lint, types, unit, integration, contract, fast security suite green; coverage not lower
  than target; no new high/critical scan findings.

### Per milestone

- Entry: all tasks in the milestone checked except this gate's evidence tasks.
- Exit: full suite green on `main`; milestone-specific suites (TS-0x) pass; manual checklist for
  that milestone completed; evidence attached to the AI message (test output, screenshots).

### Release (M5)

- Entry: SCOPE §8 items demonstrably pass in staging.
- Exit: load, security, restore and UAT evidence recorded; Laksiri signs acceptance; release notes
  and rollback procedure published.

---

## 8. Defect Management

| Severity | Definition | SLA |
| :--- | :--- | :--- |
| **S1 Critical** | Data loss, cross-tenant leak, auth bypass, privacy breach | Fix before any other work; hotfix release |
| **S2 High** | Core flow broken, no workaround | Fix in current milestone |
| **S3 Medium** | Broken with workaround, UX defect | Next milestone or backlog |
| **S4 Low** | Cosmetic, copy, minor polish | Backlog |

Rules:

- Every S1/S2 fix includes a regression test named after the defect.
- S1 during a milestone pauses feature work until a green regression test exists.
- Cross-tenant leak and privacy breach are **always** S1, regardless of exploitability.

Defect record fields: id, title, severity, environment, steps, expected/actual, affected
requirement IDs, test to add, fix commit.

---

## 9. Metrics & Reporting

| Metric | Target |
| :--- | :--- |
| Unit coverage (domain logic) | ≥ 80% |
| Permission-check coverage | 100% of protected endpoints |
| Flaky test rate | < 1% of runs |
| Defect leakage to UAT | 0 S1/S2 |
| E2E pass rate on `main` | ≥ 99% |
| Mean time to detect regression | Same CI run |

A milestone test report is appended to `agent/conversation.md` with: suites run, pass/fail counts,
coverage, open defects, and evidence links.

---

## 9.5 Tenant lifecycle (ADR-047)

| ID | Case | Expected |
| :--- | :--- | :--- |
| TC-TEN-001 | Round trip: provision → populate → backup → purge → restore | owner signs in, project, backlog item, team, channel and message are present; row counts match the manifest |
| TC-TEN-002 | Backup isolation | a second tenant's rows and blobs are untouched |
| TC-TEN-003 | Wrong passphrase / tampered part | restore fails before any write; no partial tenant remains |
| TC-TEN-004 | Restore into an existing tenant id or taken slug | `409 tenant_exists` / `409 slug_taken`; `--slug` overrides the slug only |
| TC-TEN-005 | Suspend | sign-in answers `403 tenant_suspended`, including within the 30s status cache; sessions revoked |
| TC-TEN-006 | Purge while active, or wrong confirmation | `409 tenant_active` / `409 confirmation_mismatch`; nothing deleted |
| TC-TEN-007 | Purge completeness | zero rows in all nine databases for the tenant, object prefix absent, tombstone written |
| TC-TEN-008 | Screenshot privacy | archive has no `.enc` blob; restore creates no screenshot content; `deletion_audit` survives |
| TC-TEN-009 | Credentials survive restore | the owner's existing password still works (credentials are FK children of users) |
| TC-TEN-010 | Backup without `BACKUP_PASSPHRASE` | `409 backup_not_configured`, no plaintext archive written |
| TC-TEN-011 | Scripted round trip (CI) | provision disposable tenant → populate all synchronous services → backup → suspend → purge → restore → manifest counts, content markers, owner login/permissions and cross-service links verified; tenant and archive removed |
| TC-TEN-012 | Blob round trip and purge | an uploaded avatar (object storage) is present in the archive, restored and readable; purge removes the `tenant/{id}/` prefix, screenshot pixels remain excluded |
| TC-BKP-001 | Nightly tenant job | every `ACTIVE`/`SUSPENDED` tenant is backed up with concurrency 2 and retries; the report lists artifacts and failures; a failed tenant does not stop the others |
| TC-BKP-002 | Retention | oldest archives past 14 days are deleted while the newest per tenant is kept, locally and in S3, including archives of purged tenants |
| TC-BKP-003 | Platform dumps | `pg_dump -Fc` is produced for all nine databases; a failed dump skips upload/prune; dated copies are retained |
| TC-BKP-004 | Alerts | a failed run or a last success older than 26 hours raises the Prometheus alert |

Evidence (2026-12-12): 25-check live round trip against the Compose stack on all nine services (backup
counts `ai 6, reports 4`; restore showed 3 AI documents, 3 chunks with 384-dimension embeddings and
3 report rows), plus
`neatsprint-lib` unit tests for value encoding, table discovery, FK children, chunked NDJSON parsing
and predicate compilation.
Evidence (2026-12-15, `IMP-BKP-02`): `scripts/lifecycle_verify.py` passed **162/162 checks** including
an uploaded avatar blob, and `.github/workflows/lifecycle-verify.yml` runs it on relevant pushes,
nightly and on demand. TC-TEN-001, TC-TEN-005, TC-TEN-007, TC-TEN-009, TC-TEN-011 and TC-TEN-012 are
now enforced automatically; TC-TEN-002/003/004/006/008/010 remain unit or operator cases. The script
found and drove fixes for suspension revocation (IAM rejected Core's service-token call and Core
ignored the `403`) and for the restore operation's per-service count shape.
Evidence (2026-12-15, `IMP-BKP-01`): `backup_all.py` backed up `acme-labs` (2,727 IAM rows, 7 blobs,
1.3 s) and pruned through Core; `backup_platform.py --docker` produced a valid `db_iam.dump`; Core
pytest covers blob key validation, index round trip and retention selection; `scripts/tests` covers
tenant selection and dump retention.
## 10. Traceability

| Requirement group | Suites | Milestone gate |
| :--- | :--- | :--- |
| FR-TEN, FR-IAM, FR-RBAC | TS-01, TS-02 | M1 |
| FR-PRJ, FR-TEM | TS-03 | M2 |
| FR-WRK, FR-DSK, FR-MON | TS-04, TS-06, TS-08 | M3 |
| FR-RPT, FR-WEB | TS-05, TS-07 | M4 |
| NFR-SEC, NFR-REL, NFR-PERF | TS-02, TS-11 | M5 |
| NFR-UX | TS-07 | M4 |
| FR-CHT, FR-MOB, FR-NOT | TS-09 | P2 |
| FR-AI | TS-10 | P3 |
| FR-TEN-07, FR-TEN-08, FR-TEN-09, FR-TEN-10, FR-TEN-11, NFR-MNT-06, NFR-SEC-08 | TS-12 (tenant lifecycle rehearsal, `TC-TEN-*`) | ADR-047 |

---

## 11. Manual Test Checklists

Automation does not cover perception, physical devices or legal wording. These are executed at
gates and recorded with screenshots.

### M3 desktop checklist

- [ ] Install from MSI on a clean Windows 11 VM; tray appears; login succeeds
- [ ] Recording indicator visible and colour changes with state
- [ ] Toast appears at capture; no capture when timer stopped
- [ ] Review tray preview is sharp on a 150% DPI monitor
- [ ] Delete confirmation wording matches `UI_UX_DESIGN.md`
- [ ] Unplug network for 1 h: timer continues, queue grows, UI shows offline
- [ ] Reconnect: sync completes; server timesheet matches local
- [ ] Suspend/revoke/wipe commands take effect within 60 s
- [ ] Uninstall: local encrypted data removed or documented as retained

### M4 UX checklist

- [ ] First-run onboarding completes in < 3 minutes
- [ ] All destructive actions require confirmation with specific copy
- [ ] Every screen has a title, breadcrumb and back path
- [ ] Dark mode and light mode reviewed side by side
- [ ] 1024 px laptop layout reviewed for every primary screen
- [ ] Empty, loading, error and permission states reviewed for every list

### M5 acceptance checklist

- [ ] SCOPE §8 items 1–10 individually demonstrated
- [x] Legal pages reachable from the footer and app menu
- [ ] Monitoring disclosure text reviewed for clarity by a non-technical reader

---

## 12. Test Plan Change Log

| Date | Change | Reason |
| :--- | :--- | :--- |
| 2026-11-21 | Plan v1 created | Initial planning cycle |
| 2026-11-24 | M5 verification executed (`LOAD_TEST.md`, `UAT.md`, `SBOM.md`, `ASVS_L2.md`) | v1.0.0–v1.0.2 release |
| 2026-12-17 | Added `TC-AGT-004/005/011` for capture leases, signed receipts and sleep/off expectations | `IMP-AGT-01` (ADR-049) |
| 2026-12-17 | Added `TC-AGT-001..003` for tombstones, gap reconciliation and dropped intents | `IMP-AGT-02` (ADR-049) |
| 2026-12-17 | Added `TC-AGT-006` for time verification states/reasons across API, reports and CSV | `IMP-AGT-03` (ADR-049) |
| 2026-12-17 | Added `TC-AGT-007` for agent version policy log-only/enforced, audit and admin device view | `IMP-AGT-04` (ADR-049) |

---

## 13. Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-TST-01 (Automated route-registration permission test — §6.1)**: Add a test in every
  FastAPI service that inspects `app.routes` and fails if any non-public endpoint lacks an explicit
  permission dependency (`IMP-T08`). Done 2026-11-29 via `neatsprint_lib.authz`; all nine services
  run `tests/test_authz_routes.py`.
- [x] **IMP-TST-02 (Expand cross-tenant probe to Reports & Monitoring — §6.2)**: Extend
  `scripts/security/cross_tenant_probe.py` to test foreign `sprint_id` on `GET /reports/burndown`
  (regression test for `IMP-T01`), foreign `export_id` on `GET /reports/exports/{id}/download`, and
  foreign `screenshot_id` / `session_id` / `device_id` on Monitoring endpoints (`IMP-T08`). Done
  2026-11-29: 21 checks pass, including report time/velocity/burndown/monitoring aggregates, foreign
  export download, session heartbeat/stop, capture content/delete and device suspend. A sprint with
  no report snapshot returns an empty (zero-point) burndown rather than `404`; that is asserted
  explicitly so the check stays deterministic.
- [x] **IMP-TST-03 (Playwright browser E2E suite in CI — §2)**: Add automated Playwright browser
  tests covering login, project/backlog item creation (`v1.0.1`), team member add/remove (`v1.0.2`),
  board transition, timesheet entry, screenshot deletion and report viewing, and wire `make e2e`
  into `web-ci.yml` (`IMP-T08`). Partially done 2026-11-29: the suite covers login, users, project
  backlog item creation, board navigation and sign-out, and runs in `.github/workflows/e2e.yml`;
  team membership, timesheet, screenshot deletion and report journeys remain.
  Done 2026-12-20: `services/neatsprint-web/e2e/critical-journeys.spec.ts` adds team create/add/remove
  member, manual timesheet entry add/delete, pending screenshot deletion inside the privacy window
  (API fixture) and report hub/time/monitoring viewing; all run in the platform `e2e` workflow
  (`.github/workflows/e2e.yml`) against the compose stack. Web `50ac758`.
- [x] **IMP-TST-04 (Audit log immutability & Lighthouse LCP checks)**: Add an automated test
  verifying the `trg_audit_no_update` PostgreSQL trigger rejects `UPDATE`/`DELETE` on `audit_log`,
  and add a Lighthouse CI check for `NFR-PERF-04` (LCP < 2.5 s, `TC-PERF-005`).
  Done 2026-12-20: `scripts/security/verify_audit_immutability.sh` inserts a probe row, asserts
  `UPDATE` and `DELETE` raise `audit_log is append-only`, then removes the probe using the sanctioned
  purge bypass; the `e2e` workflow runs it after seeding (verified locally: `audit_log immutability
  verified`). `lighthouserc.json` asserts desktop `largest-contentful-paint <= 2500` on `/login`
  and the `e2e` workflow runs `@lhci/cli autorun` after Playwright (verified locally: healthcheck
  passed, all assertions passed).
