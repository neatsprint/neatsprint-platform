# Idle Review & Approval Plan (ADR-025)

> **Status**: Approved by Laksiri (2026-12-07) · **Author**: OpenCade (AI) · **Date**: 2026-12-07
> **Related**: `ADR-022` (idle accounting), `DECISIONS.md`, `DEVELOPMENT_PLAN.md`, `SECURITY.md`,
> `API_SPEC.md`, `DATA_MODEL.md`, `UI_UX_DESIGN.md` §8.4/§8.5

---

## 0. Revision history

- **v1** — initial architecture for per-segment idle, user notes, supervisor review, `work:idle:review`,
  and effective time.
- **v2 (this revision)** — incorporates the code review:
  - added **§3 preconditions / known code state**, incl. the **IAM MANAGER permission regression**
    that must be fixed before the IAM PR (`monitor:data:view_team` and `monitor:device:manage`
    were dropped from `MANAGER`);
  - tightened **D-2/D-3** (`max(0, …)`, PENDING/REJECTED excluded) and **resolved open question 1**;
  - added **legacy / totals-only fallback** rules (existing stop code already synthesises one AUTO
    segment for totals-only agents);
  - added **dedupe / idempotency** (sync replay must not duplicate segments);
  - added **schema constraints, indexes and `updated_at`**;
  - added **API bodies, response codes and error semantics**; `SyncEntry.idle_segments` explicitly
    added (it is currently missing in code);
  - review authorization now requires **view permission AND review permission**;
  - named the **Team-scope client** mechanism (fail closed);
  - web/desktop gaps (owner-only note, team-scoped selector, current-user id, refresh, upgrade tests);
  - documentation completeness (`API_SPEC`, `SECURITY`, `SCOPE`, `DECISIONS`, `CHANGELOG`).

---

## 1. Objective

Extend the idle accounting delivered in IMP-T20 so that:

1. **Each idle period is shown separately** in the timesheet (not collapsed into one total):

   ```text
   25m idle · IDLE at 13:10
   11m idle · IDLE at 14:11
   ```

2. **A user can attach a free-text comment to each idle period** (e.g. "Paper work",
   "Discussion with the lead").
3. **A supervisor (Manager / Lead / Owner, plus Admin) can review a subordinate's time booking
   together with its idle periods** and **approve** idle time. Approved idle time is **counted
   toward the user's effective time booking**; pending / rejected idle is **excluded**.
4. **A new permission `work:idle:review`** is added to the Roles & Permissions matrix
   (visible on `/admin/roles`) and granted to Manager, Lead, Owner (and Admin via `ALL`).

---

## 2. Decisions requested

| # | Question | Decision / proposed default |
| :--- | :--- | :--- |
| D-1 | Review granularity | **Per idle segment** (each `IDLE at HH:MM` row individually approvable) |
| D-2 | Effective time formula | `effective_seconds = max(0, duration_seconds − Σ idle_seconds where review_state != 'APPROVED')`. **PENDING and REJECTED both reduce**; only APPROVED counts. |
| D-3 | Default state of a reported idle segment | **PENDING** (not counted until approved) |
| D-4 | Team scoping for a supervisor | Reuse the Team service internal `GET /users/{id}/scope` (reviewer may review users sharing a team; `work:log:view_all` holders may review anyone in the tenant) |
| D-5 | Self-review | **Forbidden** — a user cannot approve their own idle time |
| D-6 | Note editing after approval | **Locked** — an owner may edit the note while the segment is `PENDING` or `REJECTED`; once `APPROVED` the API returns `409 idle_note_locked`. A supervisor resets it to `PENDING` to allow a correction. Review state only changes via the review endpoint |
| D-7 | Effective-time reporting in reports | Out of scope this slice; timesheet + dashboard show effective seconds (follow-up recorded) |
| D-8 | Dedupe / idempotency | Stop retries and offline sync replay must **not** create duplicate segments; natural-key upsert (see §4.3) |
| D-9 | Supervisor correction (undo) | Supervisor may set `APPROVED` / `REJECTED` / `PENDING`; re-review updates `reviewed_by`/`reviewed_at` |

**Resolved from v1 open question 1**: a **REJECTED** segment stays **excluded** from effective time
(rejection means "not counted as productive work"); only **APPROVED** adds idle back. D-2 encodes this.

If any of these defaults are wrong, say "adjust D-x" and I'll revise before implementation.

---

## 3. Preconditions / known code state

These are real conditions in the tree today and must be reconciled before or during implementation.

1. **IAM MANAGER regression (blocker for the IAM PR).**
   `services/neatsprint-iam/src/neatsprint_iam/domain/permissions.py` currently lists
   `work:idle:review` under `MANAGER`, but `MANAGER` no longer contains
   `monitor:data:view_team` or `monitor:device:manage` (both still exist in the catalogue and
   `monitor:data:view_team` remains under `LEAD`). **Restore both before opening the PR** so the
   change is additive only.
2. **`SyncEntry` has no `idle_segments` field.**
   `services/neatsprint-worklog/src/neatsprint_worklog/api/schemas.py` defines `SyncEntry` with
   `idle_seconds`/`idle_note` only; `SessionStop` already has `idle_segments`. The plan adds the
   field to `SyncEntry` (§5.4).
3. **Stop already handles totals-only agents.**
   `router.py` `_idle_summary` + `if idle_seconds == 0 and payload.idle_seconds > 0` synthesises one
   AUTO segment with `IDLE at HH:MM`. The legacy fallback therefore exists for stop; sync must get
   the same treatment (§4.4).
4. **`_target_user` only honours `work:log:view_all`.**
   `router.py:966` must be extended to `work:log:view_team` via the Team service (§5.8).
5. **Team scope endpoint exists.** `services/neatsprint-team/src/neatsprint_team/api/router.py:253`
   exposes internal `GET /users/{user_id}/scope`.
6. **`IdleSegment` today** has `session_id` (NOT NULL), `started_at`, `ended_at`, `idle_seconds`,
   `resolution` (e.g. `AUTO`), `comment`; **no `entry_id`, no review/note fields, no `updated_at`.**

---

## 4. Data model changes (worklog service)

### 4.1 `idle_segments` — new / relaxed columns

| Column | Type | Notes |
| :--- | :--- | :--- |
| `session_id` | `UUID NULL` | **relaxed** from NOT NULL so offline-synced entries (no session) can carry segments |
| `entry_id` | `UUID NULL` FK → `time_entries.id` `ON DELETE CASCADE` | links a segment to its time entry |
| `note` | `VARCHAR(500) NULL` | user-entered justification (owner-edited) |
| `review_state` | `VARCHAR(16) NOT NULL DEFAULT 'PENDING'` | `PENDING` / `APPROVED` / `REJECTED` |
| `reviewed_by` | `UUID NULL` | reviewer user id |
| `reviewed_at` | `TIMESTAMPTZ NULL` | last review decision time |
| `updated_at` | `TIMESTAMPTZ NOT NULL DEFAULT now()` | bumped on note edit / review |
| `comment` | `VARCHAR(500) NULL` (existing) | auto marker `IDLE at HH:MM`, unchanged |
| `resolution` | `VARCHAR(16)` (existing) | `AUTO` / `MANUAL`; unchanged |

### 4.2 Constraints and indexes

- `CHECK (review_state IN ('PENDING','APPROVED','REJECTED'))`.
- `CHECK (idle_seconds > 0)` (idle segments are never zero-length).
- Index `ix_idle_entry` on `(tenant_id, entry_id, started_at)` for timesheet reads.
- Keep `ix_idle_session` on `(session_id, started_at)`.
- **Dedupe (partial unique)**:
  `CREATE UNIQUE INDEX ux_idle_entry_auto ON idle_segments (tenant_id, entry_id, started_at, ended_at) WHERE entry_id IS NOT NULL AND resolution = 'AUTO';`

### 4.3 Dedupe / idempotency strategy

- `POST /work/stop` is already idempotent per `client_id` (`_existing_entry` short-circuits and
  segment creation only runs when the entry is new). Preserve that: **never create segments for an
  existing entry**.
- `POST /work/sync` must be idempotent per `client_id`. On upsert of an existing entry, **replace
  its AUTO segment set** with the payload set (delete-then-insert in the same transaction), or
  upsert by the partial unique natural key above. The authoritative payload is the full segment
  list for that entry.
- If a payload supplies duplicate `(started_at, ended_at)` pairs, coalesce them server-side before
  insert (sum or keep the largest; recommend keep the largest and log a warning).

### 4.4 Legacy and totals-only fallback

- Entries with `idle_seconds > 0` but **no linked segments** (created before this change) are
  handled at read time by materialising a **synthetic PENDING segment** (id = deterministic
  `uuid5(entry_id)`, `started_at = ended_at − idle_seconds`, `ended_at = entry.ended_at`,
  `comment = entry.idle_note`). A migration backfill (§4.7) is preferred so note/review actions
  work; the read-time fallback remains as a safety net.
- Old desktop agents / old sync payloads that send **totals only** (`idle_seconds`, `idle_note`,
  no `idle_segments`) get **one synthetic PENDING segment**, matching the stop path:
  `started_at = ended_at − idle_seconds`, `comment = idle_note or "IDLE at HH:MM"`.
- `time_entries.idle_seconds` / `idle_note` stay as denormalised totals for compatibility and fast
  card rendering. **Segments are the source of truth**; totals are recomputed from segments on
  write/sync. Review never changes totals.

### 4.5 `time_entries`

No new column. Effective seconds is computed at read time (§4.6). Keep the existing
`idle_seconds`/`idle_note` columns (§4.4).

### 4.6 Effective time

```text
unapproved_idle(entry) = Σ segment.idle_seconds where segment.review_state != 'APPROVED'
effective_seconds(entry) = max(0, entry.duration_seconds - unapproved_idle(entry))
total_effective_seconds   = Σ effective_seconds(entry)
```

`effective_seconds` is always present and equals `duration_seconds` when there is no unapproved idle.

### 4.7 Migration and backfill

`wrkreview0001_idle_review.py`, `Revises: wrkidle0001`:

1. `ALTER TABLE idle_segments ALTER COLUMN session_id DROP NOT NULL`.
2. `ADD COLUMN entry_id UUID NULL REFERENCES time_entries(id) ON DELETE CASCADE`.
3. `ADD COLUMN note VARCHAR(500)`, `review_state VARCHAR(16) NOT NULL DEFAULT 'PENDING'`,
   `reviewed_by UUID`, `reviewed_at TIMESTAMPTZ`, `updated_at TIMESTAMPTZ NOT NULL DEFAULT now()`.
4. `CHECK` constraints + indexes from §4.2.
5. Backfill link: `UPDATE idle_segments s SET entry_id = e.id FROM time_entries e WHERE e.session_id = s.session_id AND s.entry_id IS NULL`.
6. Backfill legacy totals into a segment where `entry_id IS NULL AND idle_seconds > 0`
   (deterministic id; `comment = idle_note` or `IDLE at HH:MM`).

Forward-only, safe to re-run guarded by `IF NOT EXISTS` where practical.

---

## 5. API changes (worklog service)

### 5.1 Endpoints

| Method | Path | Purpose | Permission |
| :--- | :--- | :--- | :--- |
| `GET` | `/work/timesheet` | (extended) entries include `idle_segments: IdleSegmentOut[]` and `effective_seconds`; payload gains `total_effective_seconds` | `work:log:view_own` / `view_team` / `view_all` |
| `GET` | `/work/entries` | (extended) same segment/effective fields; `?user_id=` now honours `view_team` | same |
| `POST` | `/work/stop` | (extended) one AUTO segment per supplied idle segment, `entry_id` set, `review_state='PENDING'`; totals-only fallback kept | `work:timer:start` |
| `POST` | `/work/sync` | (extended) `SyncEntry.idle_segments`; totals-only fallback; replace AUTO segments on replay | `work:log:write` |
| `PATCH` | `/work/idle/{segment_id}` | Update the **owner's** note on a segment | entry owner, or `work:log:edit_any` |
| `POST` | `/work/idle/{segment_id}/review` | Approve / reject / reset a segment | `work:idle:review` **and** view permission on the target |

### 5.2 `IdleSegmentOut`

```json
{
  "id": "0193...",
  "entry_id": "0193...",
  "started_at": "2026-12-07T13:10:00Z",
  "ended_at": "2026-12-07T13:35:00Z",
  "idle_seconds": 1500,
  "comment": "IDLE at 13:10",
  "note": "Paper work",
  "resolution": "AUTO",
  "review_state": "PENDING",
  "reviewed_by": null,
  "reviewed_at": null
}
```

Legacy synthetic segments return `id` = deterministic UUID, `resolution: "IMPORT"` is **not** used;
use `resolution: "AUTO"` with `note: null` so the UI treats them like other segments.

### 5.3 `POST /work/stop`

- For each `StopIdleSegment`: create `IdleSegment(entry_id=entry.id, session_id=work_session.id,
  resolution='AUTO', review_state='PENDING', comment=f"IDLE at {started_at:%H:%M}")`.
- Totals-only payload → one synthetic segment (§4.4).
- Existing entry for the same `client_id` → **no** new segments (idempotent).

### 5.4 `POST /work/sync`

Add to `SyncEntry`:

```python
idle_segments: list[StopIdleSegment] = Field(default_factory=list, max_length=20)
```

- Per-segment payload → link to the upserted entry (`entry_id`), `session_id=None`,
  `review_state='PENDING'`.
- Totals-only payload → one synthetic segment (§4.4).
- Replay of an existing `client_id` → replace that entry's AUTO segments with the payload set (§4.3).

### 5.5 `PATCH /work/idle/{segment_id}`

Request: `{ "note": "Paper work" }` (`string | null`, trimmed, `max_length=500`).
Response: the updated `IdleSegmentOut`.

- Allowed for the **entry owner** or `work:log:edit_any`. A supervisor **cannot** edit the note.
- Editing never changes `review_state`; it bumps `updated_at`.
- `null` or empty clears the note (keeps the auto `comment`).
- **Locked once approved**: when `review_state = APPROVED` the endpoint returns
  `409 idle_note_locked` for every caller, including `work:log:edit_any`. A supervisor resets the
  segment to `PENDING` first to allow a correction, then re-approves.

### 5.6 `POST /work/idle/{segment_id}/review`

Request: `{ "state": "APPROVED" | "REJECTED" | "PENDING" }`.
Response: the updated `IdleSegmentOut`.

Rules:
- Requires `work:idle:review` **and** a view permission covering the target (see §5.9).
- Caller must **not** be the entry owner (self-review forbidden).
- If the caller lacks `work:log:view_all`, the target must be in the caller's team scope (§5.8).
- Sets `review_state`, `reviewed_by`, `reviewed_at=now`, bumps `updated_at`.
- Does **not** change `idle_seconds`, `note`, or the entry duration.
- Idempotent: re-review updates the decision and timestamps (D-9).

### 5.7 Timesheet payload

Each entry gains `idle_segments: IdleSegmentOut[]` and `effective_seconds`. The response gains
`total_effective_seconds`. Existing fields (`idle_seconds`, `idle_note`, `duration_seconds`) are
unchanged. This is additive; typed web clients update in lockstep (§8.1).

### 5.8 `_target_user` extension / team scope

Replace the local `view_all`-only check with:

1. Own user id → allowed.
2. `work:log:view_all` → allowed for any user in the tenant.
3. `work:log:view_team` → call the Team service internal `GET /users/{caller}/scope` with the
   internal service token, **5 s timeout**, and allow if the target is in the returned user set.
4. Team service unreachable/5xx → **503 fail closed** (never widen access).
5. Otherwise → **403**.

Note: `MANAGER` and `LEAD` currently hold `work:log:view_team`; `OWNER`/`ADMIN` get `view_all` via
`ALL`.

### 5.9 Review authorization = view **and** review

A caller may review a segment only if **all** hold:

1. `work:idle:review`;
2. a view permission for the target's worklog (`view_own` for self — but self-review is then
   forbidden; `view_team` for team scope; `view_all` for tenant);
3. target is not the caller;
4. target is in scope per §5.8.

Define the failure codes in §5.10.

### 5.10 Error semantics

| Situation | Code |
| :--- | :--- |
| Unknown `segment_id` (tenant-scoped) | `404 idle_segment_not_found` |
| Invalid `state` | `422` (Pydantic) |
| Missing `work:idle:review` | `403` |
| Self-review | `403 self_review_forbidden` |
| Target out of team scope | `403 review_out_of_scope` |
| Team service unavailable | `503 team_scope_unavailable` |
| Note edit by non-owner without `edit_any` | `403` |
| Note edit on an `APPROVED` segment | `409 idle_note_locked` |

Errors use RFC 7807 problem details with a stable `code`.

### 5.11 Legacy response

Entries with only totals and no segments return one synthetic `IdleSegmentOut` (§4.4), so the
timesheet always has a segment to render, note, and review.

---

## 6. IAM changes

### 6.1 New permission

```python
"work:idle:review": "Approve or reject a team member's reported idle time"
```

added to `PERMISSIONS` in `services/neatsprint-iam/src/neatsprint_iam/domain/permissions.py`.

### 6.2 Role matrix

| Role | `work:idle:review` | View permission |
| :--- | :--- | :--- |
| OWNER | yes (via `ALL`) | `view_all` via `ALL` |
| ADMIN | yes (via `ALL`) | `view_all` via `ALL` |
| MANAGER | yes | `work:log:view_team` |
| LEAD | yes | `work:log:view_team` |
| MEMBER | no | `work:log:view_own` |
| VIEWER | no | `work:log:view_own` |

### 6.3 Precondition: restore dropped MANAGER permissions

Before the PR, ensure `MANAGER` still contains `monitor:data:view_team` and
`monitor:device:manage` (see §3). The change must be **additive**; the permission test should
assert the full MATRIX so future edits cannot silently drop entries.

### 6.4 Catalogue rollout

`ensure_system_roles` already adds *missing* permissions idempotently. Add a startup
`sync_system_roles(session)` that iterates distinct tenant ids
(`select(Role.tenant_id).distinct()`) and calls `ensure_system_roles` for each, so existing tenants
(e.g. `acme-labs`) receive the new permission without a manual bootstrap. Guarded by the existing
startup `try/except`.

### 6.5 Roles & Permissions screen

`/admin/roles` already renders the catalogue from `GET /iam/permissions`, so the new permission
appears automatically in the `work` domain group. No web change needed for visibility; the
MANAGER/LEAD columns show the tick once §6.4 runs.

---

## 7. Desktop agent changes

### 7.1 Idle segment tracking (`idle.rs`)

Today `idle.rs` stores `idle.closed_seconds` (total) and `idle.markers` (start times). Change to
store a JSON array `idle.segments` of `{started_at, seconds}`:

```json
[{"started_at":"2026-12-07T13:10:00Z","seconds":1500},
 {"started_at":"2026-12-07T14:11:00Z","seconds":660}]
```

- `tick` appends/updates the open segment's `seconds` as it grows; `close` finalises it and sets a
  concrete `ended_at`.
- `finalize_for_stop` returns the segment list (with `ended_at` computed as
  `started_at + seconds`) and derives the legacy `note` from the first segment start.
- `logged_seconds` = sum of closed + open-qualifying segments.
- An open segment at stop **must** be closed with a concrete `ended_at` before building the payload.

### 7.2 Stop payload

`stop_work` sends `idle_segments: [{started_at, ended_at, idle_seconds}]` (worklog
`SessionStop.idle_segments` already exists). Keep `idle_seconds`/`idle_note` totals for
compatibility.

### 7.3 Offline queue (`db.rs`)

- Add `segments TEXT` (JSON) to `pending_worklogs` — **schema v4** with
  `ALTER TABLE … ADD COLUMN segments TEXT` and `SCHEMA_VERSION = 4`.
- `enqueue_worklog_with_idle` accepts a `segments` JSON string.
- The sync worker maps it into `SyncEntry.idle_segments`.
- `due_worklogs` reads it back; NULL column (legacy rows) falls back to totals.
- **Upgrade test**: open a v3 store containing queued rows, migrate to v4, assert the old rows
  still sync (totals-only path) and new rows carry segments.

### 7.4 App (`App.tsx`)

`TimerSnapshot` gains `idleSegments: {startedAt, idleSeconds}[]`. The stop dialog renders one line
per segment:

```text
25m idle · IDLE at 13:10
11m idle · IDLE at 14:11
```

### 7.5 Call sites and compatibility

`finalize_for_stop`'s signature changes; update all call sites and keep a compatibility struct so
the payload still contains the totals. The desktop UI stays **read-only** for notes/review — those
are web actions.

### 7.6 Tests

Update the 4 existing idle unit tests to assert segment lists; add a multi-segment case, an
open-segment-at-stop case, and the v3→v4 upgrade test.

---

## 8. Web changes

### 8.1 Types

`TimesheetEntry.idle_segments: IdleSegment[]` where `IdleSegment` matches `IdleSegmentOut` (§5.2).
Add `effective_seconds` on the entry and `total_effective_seconds` on the response.

### 8.2 Timesheet rendering

Replace the single `"{X} idle · {note}"` line with one line per segment:

```text
25m idle · IDLE at 13:10 - Paper work   [Pending · Approve · Reject]   [edit note]
11m idle · IDLE at 14:11 - Discussion with the lead   [Approved]
```

State chip: Pending / Approved / Rejected.

### 8.3 Note editing (owner-only)

- Small autosaving input on each segment, visible only for the **entry owner**
  (`entry.user_id === currentUserId`), PATCH `/work/idle/{id}`.
- Debounce; show the save error with the existing toast pattern; disable while saving.
- **Locked after approval**: once the segment is `APPROVED` the owner sees the note as text with a
  "· locked after approval" hint instead of an input. The API is the real guard
  (`409 idle_note_locked`); a supervisor resets to `PENDING` to reopen it.
- Supervisors see the note read-only.

### 8.4 Review controls

- Approve / Reject buttons (and a "Reset pending" when already reviewed) appear only when
  `canReviewIdle` **and** `entry.user_id !== currentUserId`.
- POST `/work/idle/{id}/review`; disable while pending.
- After a decision, re-fetch the timesheet (server refresh) so effective totals update; no
  client-side total math.

### 8.5 Day header and totals

Show tracked and, when idle exists, effective:

```text
15m tracked · 12m effective   (3m idle pending)
```

Week total line likewise. `effective` uses the server `effective_seconds` values.

### 8.6 Supervisor user selector

- Show a user selector only when the viewer has `work:log:view_team` or `work:log:view_all`.
- Populate from a **scope-aware** source: the Team service members for `view_team` (not the
  tenant-wide `/iam/users`, which would exceed the permission intent); `view_all` may use the
  tenant user list.
- Default to "Me"; `?user=` deep-link preserved.

### 8.7 Current user

The page already fetches the session; pass `currentUserId` to the client so review actions and
note editing can be hidden correctly.

### 8.8 Legacy rendering

Entries with a synthetic segment render one line (`25m idle · IDLE at 13:10`) with `note: null`,
read-only note if the owner, reviewable by a supervisor.

### 8.9 BFF routes

- `src/app/api/session/work/idle/[id]/route.ts` — `PATCH` proxy to `/work/idle/{id}`.
- `src/app/api/session/work/idle/[id]/review/route.ts` — `POST` proxy to `/work/idle/{id}/review`.

### 8.10 Dashboard / reports

Out of scope this slice (D-7). Dashboard "today" keeps tracked seconds; the follow-up is to expose
effective seconds (and a tracked/effective split) in dashboard and reports.

---

## 9. Documentation updates

- `API_SPEC.md`: add the two `/work/idle` rows **with request/response examples**, the extended
  timesheet payload (`idle_segments`, `effective_seconds`, `total_effective_seconds`) and the error
  codes (§5.10).
- `DATA_MODEL.md`: `idle_segments` columns/constraints/indexes and the `entry_id` relationship.
- `SECURITY.md` §4.3: add the `work:idle:review` row, MANAGER/LEAD ticks, and the
  "no self-review, team-scoped, view+review" rule.
- `UI_UX_DESIGN.md` §8.5: per-segment display, note editing, review states/chips, effective totals.
- `SCOPE.md`: add `FR-WRK-10` "Idle review & approval" with the acceptance criteria from §10
  (the v2 draft said `FR-WRK-05`, which is already the manual-time requirement).
- `DECISIONS.md`: record ADR-025 (Proposed now, Accepted on approval).
- `DEVELOPMENT_PLAN.md`: keep IMP-T21 aligned with this plan.
- `CHANGELOG.md`: entry when implemented.

---

## 10. Verification plan

**Unit**
- IAM: `test_catalogue_and_role_matrix_are_consistent`; add
  `test_idle_review_granted_to_supervisors` (MANAGER/LEAD/OWNER/ADMIN yes; MEMBER/VIEWER no) and a
  full-MATRIX assertion that prevents dropping `monitor:*` from MANAGER.
- Worklog: `test_effective_seconds_excludes_unapproved_idle`, `test_effective_seconds_clamped_at_zero`,
  `test_review_forbidden_for_self`, `test_review_requires_team_scope` (view+review),
  `test_rejected_idle_excluded`, `test_review_undo`, `test_sync_replay_does_not_duplicate_segments`,
  `test_totals_only_sync_creates_synthetic_segment`, `test_legacy_entry_materialises_segment`.
- Desktop: 4 existing + multi-segment + open-segment-at-stop + v3→v4 upgrade.

**Integration (live API)**
1. Login as `member@acme-labs.com`; sync an entry with two idle segments (720 s and 660 s, notes
   "Paper work" / "Discussion with the lead").
2. `GET /work/timesheet?user=member` as owner → two per-segment rows, `effective_seconds` =
   duration − 1380.
3. `POST /work/idle/{seg}/review` as a Manager/Lead with `APPROVED` on the first → effective becomes
   duration − 660.
4. `PATCH /work/idle/{seg}` note edit → note persists.
5. Self-review attempt → 403.
6. Team-scope: a MANAGER who does not share a team with the target → 403.
7. Replay the same sync `client_id` → segment count unchanged.
8. Totals-only sync → one synthetic PENDING segment.
9. `PATCH /work/idle/{seg}` on the now-`APPROVED` first segment → `409 idle_note_locked`; reset it
   to `PENDING` → the note edit succeeds again.

**E2E (Playwright)**
- Timesheet shows two idle lines (rendered from segments).
- Supervisor approves; effective time updates after refresh.
- Note autosave (owner) and read-only note (supervisor).

**Regression**
- `cargo test --lib` (41+ tests), `uv run pytest` per service, web `tsc` + `next build` + 69+ tests.

**Result (2026-12-07, local stack)**: all nine API checks passed (two segments, PENDING default,
note edit, manager approve + effective recalculation, reset pending, self-review
`403 self_review_forbidden`, out-of-team `403 review_out_of_scope`, replay with no duplicates,
totals-only synthetic segment, and post-approval note lock `409 idle_note_locked` with the note
reopened after a supervisor reset to `PENDING`). Browser checks passed: the timesheet renders one
line per segment, the owner note editor autosaves and survives reload, a supervisor approval moves
7 h 22 m effective to 7 h 34 m, the approved note becomes read-only with no editor, and
`/admin/roles` shows `work:idle:review` for OWNER/ADMIN/MANAGER/LEAD only. Two
live defects were fixed on the way: the FK to the partitioned `time_entries` table, and the
`?user=`/`?user_id=` query binding; the idle marker now renders in local time.

---

## 11. Implementation order (when approved)

0. **Fix the IAM MANAGER regression** (§3/§6.3) — restore the two `monitor:*` permissions.
1. IAM: permission + full matrix + startup sync (branch + PR, same pattern as #20/#21).
2. Worklog: migration + models + endpoints + team-scope client + tests (direct push).
3. Desktop: idle segments + sync + schema v4 + tests (direct push, rebuild binary).
4. Web: types, rendering, note/review, user selector, BFF routes (direct push).
5. Docs: ADR-025, API_SPEC, DATA_MODEL, SECURITY, UI_UX_DESIGN, SCOPE, DEVELOPMENT_PLAN, CHANGELOG.
6. Rebuild all containers; run the §10 live checks.

---

## 12. ADR-025 (accepted)

**Title**: Idle review & approval with effective time
**Status**: Accepted (2026-12-07)
**Context**: IMP-T20 logs idle in full with the `IDLE at HH:MM` marker, but it is never reconciled.
Managers have no way to decide whether idle time should count as work.
**Decision**:
- Idle is reported as discrete segments (per-segment start + duration), each with an optional user
  note.
- A new permission `work:idle:review` lets supervisors (Manager/Lead/Owner/Admin) approve, reject,
  or reset individual segments.
- Review requires both the review permission and a view permission covering the target; review is
  team-scoped (`work:log:view_team`) unless the caller holds `work:log:view_all`; self-review is
  forbidden.
- `effective_seconds = max(0, duration − Σ unapproved idle)`; only approved idle counts toward
  effective time booking. PENDING and REJECTED are excluded.
- Default review state is `PENDING`, so reported idle is not counted until approved.
- An `APPROVED` segment's note is immutable (`409 idle_note_locked`); a supervisor resets it to
  `PENDING` to allow a correction.
- Stop/sync are idempotent per `client_id` and segment dedupe uses a partial unique index.
**Consequences**:
- Backward compat: legacy totals-only entries and old agents are materialised as one synthetic
  PENDING segment; totals columns remain for compatibility.
- Reports gain an `effective_seconds` dimension later (out of scope this slice).
- The desktop agent now sends per-segment data; old agents keep working via the totals fallback.
- Review actions are auditable via `reviewed_by`/`reviewed_at` (and optionally
  `TimeEntryAudit`).

---

## 13. Remaining questions (minor)

1. Should a REJECTED segment also be hidden or annotated with a reason? Recommended: keep it
   visible with the state chip; a free-text rejection reason is a later enhancement.
2. Should the supervisor's review also be recorded in `time_entry_audit`? Recommended: yes when
   the entry-level audit is cheap; otherwise the segment `reviewed_by`/`reviewed_at` is sufficient
   for MVP.
3. Should approving idle notify the owner? Out of scope this slice (no notification service yet).

---

*Awaiting Laksiri's approval. Reply "approved" (optionally with "adjust D-x" notes) and I'll
implement in the order of §11.*
