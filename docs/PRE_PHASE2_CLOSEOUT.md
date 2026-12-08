# Pre-Phase-2 Closeout

> **Status**: In progress · **Owner**: OpenCade (AI) / Laksiri · **Last updated**: 2026-12-07

The MVP backlog (`M0`–`M5` and `IMP-T01…T21`) is closed. This note tracks the last items that
`docs/SCOPE.md` §14 says must be addressed before Phase 2, plus the documentation backlog that still
carries stale checkboxes.

---

## 1. Gate checklist (SCOPE §14)

| Item | Status | Evidence |
| :--- | :--- | :--- |
| **IMP-SCP-01** — reconcile `FR-PRJ-13` virus scanning/size caps | **Closed 2026-12-07** | `FR-PRJ-13` now records the M5 ClamAV `INSTREAM` delivery (25 MB attachments, 10 MB screenshots) |
| **IMP-SCP-02** — desktop 4-hour offline gate | **Closed 2026-12-07** | `M3_GATE_EVIDENCE.md` §2 PASS (4 h 10 s offline, 33 captures drained, 0 duplicates/lost); rebuilt agent running schema v4 and connected |
| **IMP-SCP-04** — TOTP MFA for `OWNER`/`ADMIN` | **Closed 2026-12-07** | ADR-026 / `IMP-T22`: account-level TOTP, recovery codes, audited admin reset |

The remaining gate is a **product decision on MFA** (scope and timing), not further discovery.

---

## 2. Reconciled on 2026-12-07

These were already delivered by earlier hardening tasks but were still unticked; the checkbox and a
short evidence note are now recorded in the source document.

| Document | Item | Delivered by |
| :--- | :--- | :--- |
| `SECURITY.md` | `IMP-SEC-01` Reports burndown tenant check | `IMP-T01` |
| `SECURITY.md` | `IMP-SEC-02` RLS across Reports/Worklog/Monitoring/IAM | `IMP-T02` |
| `SECURITY.md` | `IMP-SEC-03` Web CSP for Google GIS | `IMP-T04` |
| `ASVS_L2.md` | `IMP-ASVS-01` tenant check + RLS | `IMP-T01`/`IMP-T02` |
| `ASVS_L2.md` | `IMP-ASVS-03` route-registration coverage | `IMP-T08` |
| `ARCHITECTURE.md` | `IMP-ARC-03` gateway RFC 7807 errors | `IMP-T06` |
| `CHAOS_TEST.md` | `IMP-CHS-01` Traefik RFC 7807 errors | `IMP-T06` |
| `DATA_MODEL.md` | `IMP-DM-01` universal RLS | `IMP-T02` |
| `DATABASE_REVIEW.md` | `IMP-DB-01` RLS on reports/worklog/monitoring/IAM | `IMP-T02` |
| `DEVOPS.md` | `IMP-OPS-04` Makefile `migrate`/`seed`/`staging` | `IMP-T09` |
| `MASTER_PLAN.md` | §13 next actions refreshed to the current sequence | — |
| `SCOPE.md` | §14 `IMP-SCP-01`/`IMP-SCP-02` ticked | this pass |

---

## 3. Remaining documentation backlog (56 items)

These are **not** MVP blockers; most are doc hygiene, staging/production operational tasks, or
post-launch hardening. They need a line-by-line audit to either tick (with evidence) or explicitly
carry into Phase 2/3. Grouped by theme:

| Theme | Docs (open count) | Examples |
| :--- | :--- | :--- |
| Docs & process hygiene | API_REFERENCE (2), CONTRIBUTING (3), GLOSSARY (2), README (2), SETUP_GUIDE (3), DECISIONS (2), REPOSITORIES (2), ONBOARDING_DRY_RUN (2) | package-manager wording, doc status headers, branch-protection parity |
| Database & data model | DATA_MODEL (4), DATABASE_REVIEW (3), BACKUP_REHEARSAL (3) | document M1–M4 tables; partition `screenshots`/`heartbeats`/`audit_log`; automated backups and PITR rehearsal |
| Operations & reliability | DEVOPS (4), RUNBOOKS (3), SBOM (3), CHAOS_TEST (1) | Loki/Promtail + OTel profile, ClamAV volume, image digest pinning, restore/on-call runbooks, chaos probes |
| Performance | LOAD_TEST (4) | remaining report SQL/Redis endpoints, LCP benchmark, 250-person export benchmark, volume cleanup |
| Tests & quality | TEST_PLAN (2) | finish the Playwright journey set in CI; audit-log immutability + Lighthouse LCP checks |
| API & architecture | API_SPEC (2), ARCHITECTURE (3), ASVS_L2 (1), SECURITY (1) | endpoint-catalogue reconciliation, generated OpenAPI TS types, soft-delete events, Redis caches, dead-letter + consumer-lag metrics, BFF CSRF `Origin` check |
| UX | UI_UX_DESIGN (3) | live topbar timer pill, IA route-path reconciliation, externalised copy (`en.json`) |

Two of these are worth doing before Phase 2 because they are cheap and reduce drift:
`API_SPEC` `IMP-API-01` (endpoint catalogue) and `UI_UX_DESIGN` `IMP-UX-05` (IA route paths). The
rest can be scheduled with Phase 2/3 hardening.

---

## 4. Idle-review follow-ups (from `IDLE_REVIEW_PLAN.md` §13)

Explicitly out of the IMP-T21 slice; none are required for MVP:

1. Reports/dashboard **effective-time projections** (the timesheet already shows effective seconds).
2. Optional **rejection reason** on a rejected idle segment.
3. **Approval notification** to the owner — needs the Phase 2 notification service (`P2-T07`).

---

## 5. Phase 2 entry criteria

Before `P2-T01` starts:

- [x] Decide `IMP-SCP-04`: TOTP MFA is implemented per ADR-026 (`IMP-T22`).
- [x] Confirm the MVP `v1.0` release/UAT evidence: `docs/RELEASE_READINESS_REVIEW.md` — UAT 10/10
  PASS (desktop waiver resolved), 72-hour window closed. Release hygiene action: tag/note the
  post-v1.0.8 hardening.
- [ ] Complete the external legal-counsel review of `legal/` — **blocked on Laksiri + counsel**
  (`RELEASE_READINESS_REVIEW.md` §3: placeholders, subprocessors, EULA, monitoring disclosure).
- [ ] Agree the Phase 2 scope and resourcing (chat, notifications, mobile, GitHub, public API).
- [x] Clear `IMP-API-01` and `IMP-UX-05` (done; the two M2-affecting gaps closed 2026-12-08).

The recommended first Phase 2 slice is **`P2-T23`** (admin user-maintenance UI) because it closes a
known ADR-024 gap and exercises the full stack before the larger chat/mobile work. Phase 2 can start
in parallel with the legal track; public cloud sign-ups stay closed until the legal review lands.
**Phase 2 started 2026-12-08**: `P2-T23` is delivered (`web 4f591b6`) — pending invitations
(resend/revoke), per-user role editing, deactivate/reactivate and Reset MFA.

---

## 6. API contract gaps (from `IMP-API-01`)

The endpoint-catalogue reconciliation (2026-12-07) found these routes in the v1 specification or M2
acceptance text but **not routed** in the services. Sprint editing and comment edit/delete were
implemented on 2026-12-08; the remaining two have working workarounds.

| Gap | Acceptance reference | Status |
| :--- | :--- | :--- |
| `PATCH /tasks/sprints/{id}` (rename, goal, dates) | `M2-T10` sprint CRUD | **Closed 2026-12-08** — task `a3fa699`, web `05a8a3d` |
| `PATCH` / `DELETE /tasks/comments/{id}` | `M2-T08` comment edit/delete | **Closed 2026-12-08** — task `a3fa699`, web `05a8a3d`; edits set `edited_at` |
| `GET /tasks/sync?since=` (task delta) | desktop task cache | Open — the agent pulls `/tasks/projects` and each project backlog |
| `GET /reports/exports/{id}` (single job status) | export centre | Open — clients poll `GET /reports/exports` |

The two closed gaps are verified by 18 live API assertions (author/moderator permissions, edited_at,
soft delete, sprint edit/restore, invalid date range) and a Playwright drawer journey.
