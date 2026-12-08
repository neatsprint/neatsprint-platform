# Release Readiness Review — v1.0 UAT & Legal

> **Status**: Review complete 2026-12-08 · **Owner**: OpenCade (AI) / Laksiri Fernando
> **Scope**: confirm the MVP acceptance (UAT) and legal evidence before opening Phase 2 and any
> public cloud sign-ups. No product code changed.

---

## 1. UAT gate (SCOPE §8) — PASS

`docs/UAT.md` records all ten MVP acceptance items. Item 4 was waived at v1.0.0 under ADR-019 and
then **passed on 2026-11-30**; the waiver no longer applies.

| # | Acceptance item | Result | Evidence |
| :-: | :--- | :--- | :--- |
| 1 | Tenant provisioning + invite | PASS | Invite 201, accept 201, login 200 |
| 2 | Permission matrix | PASS | All roles probed allowed/denied |
| 3 | Tenant isolation | PASS | Cross-tenant probe 8/8 |
| 4 | 4-hour offline desktop | **PASS 2026-11-30** | `M3_GATE_EVIDENCE.md` §2 (33 captures, 14410 s, 0 duplicates) |
| 5 | Screenshot deletion | PASS | Blob gone, tombstone visible, manager content 404 |
| 6 | Report reconciliation | PASS | API = worklog = report facts |
| 7 | Backup restore | PASS | `BACKUP_REHEARSAL.md` |
| 8 | Load test | PASS | `LOAD_TEST.md` (0% errors, p95 267 ms) |
| 9 | ASVS L2 | PASS | `ASVS_L2.md`; only desktop verification remained, now delivered |
| 10 | Clean-machine quick start | PASS | `ONBOARDING_DRY_RUN.md` |

Sign-off: Laksiri Fernando (product owner) and OpenCade (engineering), 2026-11-24. The 72-hour
post-launch window also closed cleanly (`HEALTH_WINDOW.md`, `M5-T26`).

**Conclusion: the engineering/UAT gate is met.** Internal/beta onboarding is defensible.

---

## 2. Release state — unreleased hardening since v1.0.8

- Latest tag: **`v1.0.8` (2026-11-28)**. `docs/RELEASE_NOTES.md` stops there.
- Since then, `IMP-T15…IMP-T22` and the idle-review slice shipped on `main` but are **not tagged or
  in a release note**: web feedback/flow, admin usability, desktop daily loop, idle accounting,
  ADR-023/024 decisions, idle review/approval, account-level TOTP MFA, and the M2 gap closures.
- Extra topology decisions landed too: worklog per-segment review, IAM MFA (`user_mfa`), gateway
  MFA route, web two-step login and `/me/security`.
- **Action**: cut a `v1.0.9` (or `v1.1.0`) release note covering the hardening work before any
  public announcement; the [Unreleased] CHANGELOG is the source list.

---

## 3. Legal readiness — NOT READY for public cloud sign-ups

All documents under `legal/` are explicitly marked as drafts requiring counsel review, and the web
publishes a duplicated set from `services/neatsprint-web/src/content/legal.ts` (Terms, Privacy, DPA
only). `legal.test.ts` guards the web copy, but the two sets must be kept in sync.

| Document | State | Blocker |
| :--- | :--- | :--- |
| `legal/terms-of-service.md` | Draft | Counsel review; `[legal entity]` and governing-law placeholders |
| `legal/privacy-policy.md` | Draft | Counsel review; controller/processor wording and regions |
| `legal/dpa.md` | Draft | Counsel review; SCCs and controller instructions |
| `legal/subprocessors.md` | Draft | Providers unnamed; `[region]` placeholders; DPAs/SCCs unverified |
| `legal/monitoring-disclosure-template.md` | Draft | Must be adapted to local employment law and works-council rules |
| **EULA** | **Missing** | `AGENTS.md` lists it in `legal/`; no EULA document or web page exists |
| Web legal pages | Draft | Terms/Privacy/DPA marked “counsel review required”; no EULA page |

**Conclusion: do not open public cloud sign-ups** until counsel review is recorded and the
placeholders, subprocessor contracts/regions and EULA are resolved. This is an external action
(Laksiri + counsel), not an engineering task.

---

## 4. Operational and security items still open for a public launch

From the documentation audit — none block internal/beta, but they matter for public:

| Area | Open item | Reference |
| :--- | :--- | :--- |
| Supply chain | Base images use mutable tags; pin digests and keep Trivy green | `SBOM.md` `IMP-SBM-01` |
| Backups | Automate nightly encrypted dumps and a restore-verification job; rehearse PITR | `BACKUP_REHEARSAL.md` `IMP-BKP-01/02/03` |
| Web security | BFF CSRF `Origin` validation and `__Host-` cookie prefix | `SECURITY.md` `IMP-SEC-04` |
| Tests | Audit-log immutability test and Lighthouse LCP check | `TEST_PLAN.md` `IMP-TST-04` |
| Observability | Loki/Promtail + OTel profile, dead-letter stream and consumer-lag metrics | `DEVOPS.md` `IMP-OPS-05`, `ARCHITECTURE.md` `IMP-ARC-04` |
| Restore drill | Quarterly restore drill and access review | `DEVELOPMENT_PLAN.md` `X-05` |

The full list lives in `PRE_PHASE2_CLOSEOUT.md` §3.

---

## 5. Verdict

- **MVP engineering/UAT: PASS.** v1.0.0 shipped, the desktop waiver is resolved, and the 72-hour
  window closed cleanly.
- **Release hygiene: one action.** Tag and note the post-v1.0.8 hardening (`v1.0.9`/`v1.1.0`).
- **Public cloud launch: BLOCKED on legal.** Counsel review, EULA, placeholders, subprocessor
  contracts/regions and the monitoring-disclosure adaptation must be complete first.
- **Phase 2: can start in parallel** (it is product work, not a launch gate), but public sign-ups
  should remain closed until the legal track is signed off.

## 6. Actions

| # | Action | Owner | Priority |
| :-: | :--- | :--- | :--- |
| 1 | Send `legal/*.md` (plus a new EULA draft) for counsel review; record the outcome | Laksiri + counsel | **Blocker for public launch** |
| 2 | Fill the legal-entity, region and subprocessor placeholders; confirm DPAs/SCCs | Laksiri | **Blocker** |
| 3 | Add an EULA document and web page; keep `legal/` and `web/src/content/legal.ts` in sync | OpenCade | High |
| 4 | Cut `v1.0.9`/`v1.1.0` release notes for `IMP-T15…T22` | OpenCade | High |
| 5 | Work the public-launch operational items (§4) | OpenCade | Medium |
| 6 | Phase 2 kickoff (`P2-T23` first) once scope/resourcing is approved | Laksiri + OpenCade | Next |

## 7. Evidence index

- `docs/UAT.md`, `docs/M3_GATE_EVIDENCE.md`, `docs/HEALTH_WINDOW.md`
- `docs/RELEASE_NOTES.md`, `docs/CHANGELOG.md`
- `legal/*.md`, `services/neatsprint-web/src/content/legal.ts`
- `docs/PRE_PHASE2_CLOSEOUT.md`, `docs/ASVS_L2.md`, `docs/SBOM.md`, `docs/BACKUP_REHEARSAL.md`
