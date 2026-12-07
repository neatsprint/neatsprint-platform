# Idle Review & Approval Plan (ADR-025 draft)

> **Status**: Draft for Laksiri approval · **Author**: OpenCade (AI) · **Date**: 2026-12-07
> **Related**: ADR-022 (idle accounting), DECISIONS.md, DEVELOPMENT_PLAN.md, SECURITY.md, API_SPEC.md, DATA_MODEL.md, UI_UX_DESIGN.md 8.4/8.5

---

## 1. Objective

Extend IMP-T20 idle accounting so that:

1. Each idle period is shown separately in the timesheet (not collapsed):
   25m idle · IDLE at 13:10
   11m idle · IDLE at 14:11
2. A user can attach a free-text comment to each idle period ("Paper work", "Discussion with the lead").
3. A supervisor (Manager, Lead, Owner, plus Admin) can review a subordinate time booking with its idle periods and approve idle time. Approved idle time counts toward the user effective time booking; pending/rejected idle is excluded.
4. A new permission "work:idle:review" is added to the Roles & Permissions matrix (/admin/roles) and granted to Manager, Lead, Owner (and Admin via ALL).

## 2. Decisions requested (defaults proposed)

| # | Question | Recommended default |
| :--- | :--- | :--- |
| D-1 | Review granularity | Per idle segment (each IDLE at HH:MM row individually approvable) |
| D-2 | Effective time formula | effective_seconds = duration_seconds - sum of idle_seconds where review_state != APPROVED |
| D-3 | Default state of a reported idle segment | PENDING (not counted until approved) |
| D-4 | Team scoping for a supervisor | Reuse Team service internal /users/{id}/scope (reviewer may review users sharing a team, or anyone with work:log:view_all) |
| D-5 | Self-review | Forbidden - a user cannot approve their own idle time |
| D-6 | Note editing after approval | Owner may edit note anytime; review state only changes via the review endpoint |
| D-7 | Effective-time reporting in reports | Out of scope this slice; timesheet + dashboard show effective seconds |

Reply "approved" (optionally "adjust D-x") and I will implement per section 10.

## 3. Data model changes (worklog service)

### 3.1 idle_segments - new / relaxed columns

| Column | Type | Notes |
| :--- | :--- | :--- |
| session_id | UUID NULL | relaxed from NOT NULL so offline-synced entries (no session) can carry segments |
| entry_id | UUID NULL FK -> time_entries.id ON DELETE CASCADE | links a segment to its time entry |
| note | VARCHAR(500) NULL | user-entered justification |
| review_state | VARCHAR(16) NOT NULL DEFAULT PENDING | PENDING / APPROVED / REJECTED |
| reviewed_by | UUID NULL | reviewer user id |
| reviewed_at | TIMESTAMPTZ NULL | |
| comment | VARCHAR(500) NULL (existing) | auto marker "IDLE at HH:MM", unchanged |

Backfill: UPDATE idle_segments s SET entry_id = e.id FROM time_entries e WHERE e.session_id = s.session_id AND s.entry_id IS NULL.

### 3.2 Migration

wrkreview0001_idle_review.py, Revises: wrkidle0001. ALTER session_id DROP NOT NULL, ADD COLUMN entry_id ... REFERENCES time_entries(id) ON DELETE CASCADE, plus note/review_state/reviewed_by/reviewed_at. Postgres 16 supports this without table rewrites.

### 3.3 time_entries

No new column - effective seconds computed at read time: duration_seconds - sum of idle_seconds where review_state != APPROVED.

## 4. API changes (worklog service)

| Method | Path | Purpose | Permission |
| :--- | :--- | :--- | :--- |
| GET | /work/timesheet | entries now include idle_segments[] and effective_seconds; payload gains total_effective_seconds | work:log:view_own / view_team / view_all |
| GET | /work/entries | ?item_id= exists; ?user_id= now honours view_team (team-scoped) | same |
| POST | /work/stop | creates one AUTO segment per supplied idle segment (entry_id set, review_state PENDING) | work:timer:start |
| POST | /work/sync | SyncEntry.idle_segments carries per-segment data for offline entries | work:log:write |
| PATCH | /work/idle/{segment_id} | update the user note on an idle segment | owner of the entry (or work:log:edit_any) |
| POST | /work/idle/{segment_id}/review | approve / reject an idle segment | work:idle:review (target must be a subordinate) |

### 4.1 IdleSegmentOut

id, entry_id, started_at, ended_at, idle_seconds, comment (auto marker), note, review_state, reviewed_by, reviewed_at.

### 4.2 _target_user extension

Today only work:log:view_all allows viewing another user. Extend to honour work:log:view_team by calling the Team service internal /users/{reviewer}/scope and checking the target is in scope. view_all keeps full-tenant access. Unreachable Team service -> 503 (fail closed).

### 4.3 Effective time

effective_seconds(entry) = entry.duration_seconds - sum of segment.idle_seconds where review_state != APPROVED. total_effective_seconds = sum per entry.

### 4.4 Review endpoint rules

- Requires work:idle:review.
- Caller must not be the entry owner (self-review forbidden).
- If caller lacks work:log:view_all, target must be in caller team scope (same Team internal call) - else 403.
- Sets review_state, reviewed_by, reviewed_at. Does not change idle_seconds or note.
- Idempotent: re-reviewing updates the decision and timestamp.

## 5. IAM changes

### 5.1 New permission

"work:idle:review": "Approve or reject a team member reported idle time" added to PERMISSIONS.

### 5.2 Role matrix

| Role | work:idle:review |
| :--- | :--- |
| OWNER | yes (via ALL) |
| ADMIN | yes (via ALL) |
| MANAGER | yes |
| LEAD | yes |
| MEMBER | no |
| VIEWER | no |

### 5.3 Catalogue rollout

ensure_system_roles already adds missing permissions idempotently. Add a startup sync_system_roles(session) that iterates distinct tenant ids (select(Role.tenant_id).distinct()) and calls ensure_system_roles for each, so existing tenants (e.g. acme-labs) receive the new permission without a manual bootstrap. Guarded by the existing startup try/except.

### 5.4 Roles & Permissions screen

/admin/roles already renders the catalogue from GET /iam/permissions, so the new permission appears automatically in the work domain group. No web change needed for visibility.

## 6. Desktop agent changes

### 6.1 Idle segment tracking (idle.rs)

Today idle.rs stores idle.closed_seconds (total) and idle.markers (start times). Change to store a JSON array idle.segments of {started_at, seconds}. tick appends/updates the open segment seconds as it grows; close finalises it. finalize_for_stop returns the segment list (and derives note from start times). logged_seconds = sum of closed + open-qualifying segments.

### 6.2 Stop payload

stop_work sends idle_segments: [{started_at, ended_at, idle_seconds}] (worklog SessionStop.idle_segments already exists). Keep idle_seconds/idle_note totals for compatibility.

### 6.3 Offline queue (db.rs)

Add segments TEXT (JSON) to pending_worklogs - schema v4 with the v3-style ALTER TABLE ... ADD COLUMN segments TEXT migration and a SCHEMA_VERSION bump to 4. enqueue_worklog_with_idle accepts a segments JSON string. The sync worker maps it into SyncEntry.idle_segments. due_worklogs reads it back.

### 6.4 App (App.tsx)

TimerSnapshot gains idleSegments: {startedAt, idleSeconds}[]. The stop dialog renders one line per segment: 25m idle · IDLE at 13:10 / 11m idle · IDLE at 14:11.

### 6.5 Tests

Update the 4 existing idle unit tests to assert segment lists; add a multi-segment case.

## 7. Web changes

### 7.1 Types

TimesheetEntry.idle_segments: IdleSegment[] where IdleSegment matches IdleSegmentOut (section 4.1).

### 7.2 Timesheet rendering

Replace the single "{X} idle · {note}" line with one line per segment: "25m idle · IDLE at 13:10 - Paper work [Pending · Approve · Reject] [edit note]" and "11m idle · IDLE at 14:11 - Discussion with the lead [Approved]". The user note is editable via a small autosaving input (PATCH /work/idle/{id}). Review buttons appear only when canReviewIdle is true and the entry belongs to another user. State chip: Pending / Approved / Rejected.

### 7.3 Day header & totals

Show tracked and, when idle exists, effective: "15m tracked · 12m effective (3m idle pending)". Week total line likewise.

### 7.4 Supervisor navigation

The timesheet page already accepts ?user=. Add a user selector in the header when the viewer has work:log:view_team or work:log:view_all, populated from /iam/users (paginated). Default to "Me". Pass canReviewIdle to the client.

### 7.5 BFF routes

- src/app/api/session/work/idle/[id]/route.ts - PATCH proxy to /work/idle/{id}.
- src/app/api/session/work/idle/[id]/review/route.ts - POST proxy to /work/idle/{id}/review.

### 7.6 Dashboard / reports

Out of scope this slice (D-7). Dashboard "today" continues to show tracked seconds; effective seconds can be added later.

## 8. API_SPEC / SECURITY / UI_UX_DESIGN updates

- API_SPEC.md: add the two new /work/idle rows and the extended timesheet payload.
- SECURITY.md section 4.3 matrix: add the work:idle:review row and the MANAGER/LEAD ticks.
- UI_UX_DESIGN.md section 8.5 idle section: per-segment display + note + review states.
- SCOPE.md: add FR-WRK-05 "Idle review & approval" with the effective-time rule.

## 9. Verification plan

**Unit**
- IAM: test_catalogue_and_role_matrix_are_consistent (auto); add test_idle_review_granted_to_supervisors (MANAGER/LEAD/OWNER/ADMIN have it; MEMBER/VIEWER do not).
- Worklog: test_effective_seconds_excludes_unapproved_idle, test_review_forbidden_for_self, test_review_requires_team_scope; plus segment payload test.
- Desktop: 4 existing + multi-segment + upgrade-from-v3 test.

**Integration (live API)**
1. Login as member@acme-labs.com; sync an entry with two idle segments (720 s and 660 s, notes "Paper work" / "Discussion with the lead").
2. GET /work/timesheet?user=member as owner -> two per-segment rows, effective_seconds = duration - 1380.
3. POST /work/idle/{seg}/review as owner with APPROVED on the first -> effective becomes duration - 660.
4. PATCH /work/idle/{seg} note edit -> note persists and shows "- Paper work (edited)".
5. Self-review attempt -> 403.
6. Team-scope: a MANAGER who does not share a team with the target -> 403.

**E2E (Playwright)**
- Timesheet shows two idle lines.
- Supervisor approves; effective time updates (server refresh).
- Note autosave.

**Regression**
- cargo test --lib (41+ tests), uv run pytest per service, web tsc + next build + 69+ tests.

## 10. Implementation order (when approved)

1. IAM: permission + matrix + startup sync (branch + PR, same pattern as #20/#21).
2. Worklog: migration + model + endpoints + tests (direct push).
3. Desktop: idle segments + sync + tests (direct push, rebuild binary).
4. Web: types, rendering, user selector, BFF routes (direct push).
5. Docs: ADR-025, API_SPEC, SECURITY, UI_UX_DESIGN, SCOPE, DEVELOPMENT_PLAN task entry, CHANGELOG.
6. Rebuild all containers; run the section 9 live checks.

## 11. ADR-025 (draft)

**Title**: Idle review & approval with effective time
**Status**: Proposed
**Context**: IMP-T20 logs idle in full with the IDLE at HH:MM marker, but it is never reconciled. Managers have no way to decide whether idle time should count as work.
**Decision**:
- Idle is reported as discrete segments (per-segment start + duration), each with an optional user note.
- A new permission work:idle:review lets supervisors (Manager/Lead/Owner/Admin) approve or reject individual segments.
- Review is team-scoped: holders of work:log:view_team may only review users who share a team; work:log:view_all holders review anyone in the tenant; self-review is forbidden.
- effective_seconds = duration - sum of unapproved idle. Only approved idle counts toward effective time booking.
- Default review state is PENDING, so reported idle is not counted until approved.
**Consequences**:
- Backward compat: entries without segments (legacy) have idle_seconds but no segments; their idle is treated as a single synthetic PENDING segment for effective-time purposes.
- Reports gain an effective_seconds dimension later (out of scope this slice).
- Desktop agents now send per-segment data; old agents sending totals still work (totals-only fallback creates one synthetic segment).

## 12. Open questions

1. Should a rejected segment idle still be excluded from effective time, or should rejection mean "counts as work" (i.e. the user was actually working)? Recommended: rejected => excluded (treat as unproductive), approved => counted.
2. Should approving idle also bump the entry duration? No - duration is the wall clock; effective is derived.
3. Should the supervisor be able to edit the user note? No - only review state; note stays owner-edited.

---

Awaiting Laksiri approval. Reply "approved" (optionally with "adjust D-x" notes) and I will implement in the order of section 10.

