# Desktop Agent Tamper-Evidence & Integrity Plan (ADR-049)

> **Status**: Approved by Laksiri (2026-12-17) - D-1..D-10 accepted as recommended; `IMP-AGT-01..04` shipped 2026-12-17, `IMP-AGT-06`/`07` shipped 2026-12-20 (07 code/docs/tests; external legal review pending), `IMP-AGT-05`/`05b` deferred by owner (ADR-051)
> **Author**: OpenCade (AI) - **Owner / approver**: Laksiri Fernando
> **Related**: ADR-005 (KMS screenshot encryption), ADR-010 (device key binding), ADR-017
> (monotonic time + server clamp), ADR-020 (desktop toolchain), ADR-049; `SECURITY.md` §2/§3/§9;
> `DEVELOPMENT_PLAN.md` §8.2; `DESKTOP_AGENT_SETUP.md`; `TEST_PLAN.md` §5.8
> **Backlog**: `IMP-AGT-01` ... `IMP-AGT-07` (approved 2026-12-17; ticked as each slice ships)

---

## 0. Summary

NeatSprint is open source, and the desktop agent runs on a machine the employee can usually
control. **No software-only mechanism can make an agent unmodifiable on such a machine.** An
employee with admin/root rights can patch the binary, rebuild the open-source client, block
network traffic, extract local state, or simply never run the agent. Closed source would only make
this slower; it would not prevent it.

The product should therefore stop trying to promise "tamper-proof" and instead guarantee
**tamper-evident, server-authoritative monitoring**:

1. Every tracked capture/time record that matters is either backed by a server-issued
   challenge/lease and a signed receipt, or is clearly marked **unverified**.
2. Deleting a screenshot locally **cannot silently erase an expected capture**: the deletion
   becomes an audited server request/tombstone, and a missing expected capture becomes a visible
   **gap**.
3. The server owns time and trust decisions. A modified agent may produce *less* trusted data,
   never *more* trusted data.
4. Customers who need non-bypassable monitoring are directed to an employer-controlled environment
   (managed devices with MDM/allowlisting, or VDI/thin client). The plan provides an optional
   managed-device trust tier, not a false claim about BYOD.

This document is the design and delivery plan; **implementation starts only after Laksiri reviews
the decisions in §3 and §8**.

---

## 1. Threat model and trust boundaries

| ID | Threat | Example | What stops / detects it |
| :--- | :--- | :--- | :--- |
| A-1 | Modified agent disables capture | Employee patches the open-source client to skip screenshots while the timer runs | Server-issued capture leases define expected slots; missing slots without a deletion tombstone become `CAPTURE_GAP` anomalies |
| A-2 | Silent screenshot deletion | Employee deletes a local pending capture before upload, or wipes the local DB | Local delete becomes a signed deletion intent to the server (tombstone + audit). If the intent is dropped, the slot becomes a gap |
| A-3 | Capture content swapped/replayed | Old or unrelated image uploaded for a slot | Receipt binds slot, lease, device key, ciphertext SHA-256 and previous receipt hash; server rejects duplicates/stale slots |
| A-4 | Forged/inflated tracking data | Edited binary sends fake elapsed time, overlapping entries, or fabricated offline sessions | Server-recorded sessions + heartbeat chain + monotonic elapsed + server clamp; entries without that provenance are `UNVERIFIED`; anomalies flagged |
| A-5 | Old or modified build continues to work | Employee blocks updates or runs an older/patched agent | Tenant/global minimum agent version policy; server returns an upgrade-required result; admin dashboard shows device version/gaps; managed-device allowlist for stronger assurance |
| A-6 | Device key copied/replayed | Replaying requests on another machine | Existing Ed25519 device proof + nonce + timestamp checks reject cross-machine replay; hardware-backed keys remain a future tier |
| A-7 | Documented control does not exist | `SECURITY.md` §9 currently claims a "watchdog process, heartbeat, startup integrity check" that is not in the desktop source | This plan reconciles the claim: implement what is real, remove/relabel the rest (`IMP-AGT-07`) |

**Trust statement to put in customer-facing copy and contracts:**

> On employee-administered devices, NeatSprint is tamper-evident: official clients are signed,
> server-issued capture leases and signed receipts make skipped captures and silent deletions
> visible, and time entries without server-backed provenance are marked unverified. NeatSprint
> cannot prevent a local administrator from modifying or blocking the agent on a machine they
> control. For non-bypassable monitoring, deploy the agent in an employer-managed device or
> controlled remote environment.

### Trust tiers

| Tier | How a tenant gets it | Assurance | Status |
| :--- | :--- | :--- | :--- |
| **Standard** | Any registered device (today's BYOD/default) | Tamper-evident: leases, gap detection, delete tombstones, unverified labels, audit | This plan |
| **Managed** | Tenant admin approves/enrolls the device fingerprint (e.g. via MDM-issued enrollment token); tenant can require managed devices | Access and agent policy controlled by employer; device not self-enrolled | `IMP-AGT-06` |
| **Attested** (future) | Hardware-backed key + OS/device attestation (TPM/Secure Enclave/Play Integrity/etc.) | Proves device/key state; still not proof against runtime patching by a local admin | Interface only; separate ADR if a customer/vendor requires it |
| **Controlled environment** | Company VDI/thin client, network DLP, or in-office hardware | The employee cannot alter the monitoring boundary | Deployment guidance; no code change |

No tier makes an admin-owned endpoint unmodifiable; the honest ceiling is detection and
controlled environments.

---

## 2. What exists today (verified in the tree)

Already implemented and worth preserving:

- **Device identity**: Ed25519 key pair in the OS keychain; device registration/binding; each
  signed API request carries `X-Device-ID` and a proof over method, path, body hash, nonce and
  timestamp (`desktop/src-tauri/src/device.rs`, `api.rs`). Device revocation and remote
  stop/wipe commands exist.
- **Local protection**: SQLCipher local store with an OS-keychain-wrapped key; captures are
  AES-256-GCM encrypted before touching disk; the server stores screenshots with KMS envelope
  encryption.
- **Server-side time checks**: monotonic elapsed seconds, server clamp and recorded clock skew
  (`ADR-017`); server work sessions and heartbeats; timer/session mirroring.
- **Screenshot privacy lifecycle**: pending screenshots are held for the privacy window before
  managers can see them; owner deletion is allowed inside the window; server-side deletion
  writes an audited tombstone and destroys blob/embeddings.
- **Updates**: signed Ed25519 updater with monotonic version checks; rollbacks rejected.
- **Audit**: append-only audit log plus the user-readable transparency log.

Gaps / risks in the current state:

1. **Capture timing is chosen entirely by the desktop agent** (random interval). A modified client
   can skip captures indefinitely without any server-side expectation to compare against.
2. **No server-issued capture lease/challenge and no signed capture chain.** A capture that never
   reaches the server leaves no record, including deliberate local deletion before upload.
3. **No server-side agent version/build policy.** The updater protects the update channel; it does
   not stop an old binary from continuing to talk to the API or a patched binary from claiming any
   version.
4. **No explicit verification state on time entries/sessions.** Manual and offline entries exist,
   but API/UI/reports do not consistently distinguish server-attested time from self-reported
   time.
5. **Documentation overstates tamper detection**: `SECURITY.md` §9 lists a watchdog/startup
   integrity check that is not present in the current desktop Rust source. Self-reported
   executable hashes are advisory, not cryptographic proof.
6. **Production signing is still owner-supplied** (dev signing exists in the desktop repository;
   Authenticode/notarisation certificates for releases are not a code deliverable).

---

## 3. Decisions (approved 2026-12-17)

| # | Question | Proposed default |
| :--- | :--- | :--- |
| D-1 | Positioning | Adopt **tamper-evident, server-authoritative** as the documented guarantee; never claim tamper-proof on employee-controlled machines. Put the trust statement in docs, contracts and admin UI; legal review tracks the wording. |
| D-2 | Capture expectation model | Monitoring issues short-lived **capture leases** to an authenticated device (`lease_id`, random seed, window, min/max interval from the tenant capture policy, max slots). Slot times are derived deterministically from the seed (`slot_index` -> time), so the server can compute expected slots for timer-active intervals and the agent cannot silently choose a long interval. Default offline lease validity **24 h**, renewable online via heartbeat. **Expected slots exist only during awake, actively tracked intervals** (timer running, not paused, not idle-skipped, covered by a live heartbeat or a valid offline lease); power-off, sleep, hibernation, lock, paused and untracked periods produce **no expected slots and are ignored, not treated as untrusted**. Claimed active time without lease/heartbeat coverage is `UNVERIFIED` rather than trusted. Confirm the 24 h default and this sleep/off rule. |
| D-3 | Deletion semantics | Keep the privacy promise: an owner can delete a pending screenshot inside the window. Deletion is a **server action** (signed intent `DELETE_CAPTURE` for a slot). The server writes a tombstone/audit immediately, even if the blob was never uploaded. Local deletion queues the same signed intent offline. Missing expected slot + no deletion intent = `CAPTURE_GAP`. |
| D-4 | Receipt chain | Each capture receipt signs `{tenant, device, user, lease_id, slot_index, client_id, captured_at, ciphertext_sha256, prev_hash}` with the device key. Server enforces one capture per slot, verifies the chain per device/lease, rejects unknown/expired slots and replays. Server keeps the chain head and stores receipts with metadata only (no extra content retention). |
| D-5 | Time verification states | `VERIFIED` only when the entry is backed by a server work session with its heartbeat/monotonic/clamp checks within policy (and clock skew within threshold). `UNVERIFIED` for manual entries, legacy entries, unleased offline time, policy violations, and any entry with unresolved anomalies. Reasons are carried as codes (`MANUAL`, `LEGACY`, `OFFLINE_NO_LEASE`, `CLOCK_SKEW`, `AGENT_POLICY`, ...). Totals are not silently changed; UI, API and CSV expose the state. Default: label only, no automatic rejection; a tenant-level "require verified for approval" policy is a later decision. |
| D-6 | Agent policy | Add a tenant setting `min_agent_version` (nullable, off by default) plus a global platform floor. Heartbeats/session start carry agent version/platform and policy status; the server evaluates on requests and returns a documented upgrade-required error for blocked agents. Because version is self-reported, this is paired with signed releases and managed-device tier; do not sell it as proof. Admin UI shows version, last heartbeat, gaps and policy state. |
| D-7 | Managed-device tier | Add `device.trust_level` (`STANDARD` default / `MANAGED`) and a tenant setting to require managed devices. `MANAGED` is an admin-approved enrollment (for example a one-time MDM-issued enrollment token or admin fingerprint approval); it is not hardware attestation. Include an `ATTESTED` hook only as an interface/future ADR, no vendor selected. |
| D-8 | Release integrity | Require production code signing (Authenticode + Apple Developer ID/notarisation), signed release manifests with SHA-256, SBOM and reproducible-build instructions/verification, and release verification docs. Owner provides certificates (Apple already budgeted; Windows certificate is an owner cost decision). No secret in the agent; release pipeline keys stay in CI secret store/HSM. |
| D-9 | Watchdog/integrity documentation | In `IMP-AGT-07`, either implement a lightweight signed resource manifest check + optional watchdog/heartbeat as defense-in-depth, or remove those claims from `SECURITY.md`. Proposed: implement the manifest/startup check plus a best-effort watchdog, and explicitly document that an admin can bypass both. |
| D-10 | Vendor/cost scope | No new vendor or paid attestation service in Phase 1. Production code-signing certificates are the only expected owner cost; managed-device enrollment uses existing IAM/tenant features. Revisit hardware attestation vendor only if a customer requires it. |

All proposed defaults above were accepted by Laksiri on 2026-12-17. Any later change is recorded as
an ADR-049 amendment.

---

## 4. Target architecture

### 4.1 Capture lease and expected slots (Monitoring + desktop)

1. While the device is online (at sign-in and on heartbeat), Monitoring issues a **capture
   lease** for that device/user: `lease_id`, random `seed`, `issued_at`, `expires_at` (default
   24 h), min/max interval from the tenant capture policy, and `max_slots`. The lease is stored
   in Monitoring (tenant-scoped, RLS) and returned through the authenticated device API.
2. The agent stores active leases encrypted in its local store. While a timer is running (not
   paused, not idle beyond the existing skip rule), the agent computes slot times from the lease
   seed. A slot is sent as: `lease_id`, `slot_index`, `client_capture_id` (UUIDv7),
   `captured_at`, `ciphertext_sha256`, `prev_hash`, and device signature (D-4).
3. On reconnect/receipt, Monitoring verifies the lease belongs to the device/user/tenant, the slot
   belongs to the lease schedule, the slot time falls in a timer-active interval for that device,
   and no other capture/deletion already owns the slot.
4. Expected slots are computed from server-side timer intervals (work sessions/synced entries for
   the device) intersected with the lease window. When a lease closes/expires, reconciliation
   records a `capture_gap` for every expected slot without a capture receipt or deletion intent.
   Gaps are metadata only (slot time, lease id, device, reason) - never screenshot content.
5. **Sleep, power-off, lock and untracked periods are ignored, not untrusted.** Expected slots are
   never derived from raw lease wall-clock. When a machine is off, hibernating, sleeping or locked,
   there is no timer heartbeat; the existing reconciliation pauses the timer at the last heartbeat
   (10 s grace) and the off/sleep period is not tracked, so it has no expected slots and produces
   no gaps. On wake the timer remains paused until the user resumes, starting a new active interval.
   If an agent claims active time without heartbeat/lease coverage, that *time* is `UNVERIFIED`
   (`OFFLINE_NO_LEASE` / `HEARTBEAT_GAP`), but the unknown period is not turned into capture gaps;
   a slot is expected only inside an accepted awake, actively tracked interval. A modified agent
   can of course report "off" or "idle"; the server treats that claim as earning no verified time
   or capture receipts, not as proof of tampering. If the timer was genuinely active and the agent
   disappears, the session is reconciled/clamped at the last confirmed heartbeat (minus tolerance)
   and any expected slot inside the accepted pre-loss interval with neither capture nor deletion
   intent is still a gap.
6. Captures uploaded by legacy agents without a lease remain accepted for compatibility during
   the transition but are marked `LEGACY_UNVERIFIED`; tenants enable strict lease enforcement per
   policy (D-6 / rollout in §6).

### 4.2 Deletion and tombstones (Monitoring + desktop + web)

- Owner-initiated delete of a pending capture becomes a signed `DELETE_CAPTURE` intent for the
  slot (online directly; offline queued and signed). Monitoring records a tombstone/audit entry
  (`type=capture_deletion_intent`) and destroys the blob/embeddings if present, within the normal
  privacy-window rules.
- Deleting the local file in the agent only queues that intent; it never erases the server's
  record of the expected slot. If the agent dies or is modified before the intent is delivered,
  the expected slot ends as a `CAPTURE_GAP`, not a quiet deletion.
- A pattern of bulk deletions, gaps, or repeated offline windows produces an anomaly event for
  tenant admins (not a hidden accusation; visible in the employee transparency log as well).

### 4.3 Receipts, signing and chain (desktop + monitoring + contracts)

- Device key signs each capture/deletion receipt over canonical JSON including
  `prev_hash = sha256(previous_receipt)`; Monitoring stores the device/lease chain head and
  rejects a receipt whose `prev_hash` does not match the last accepted sequence, duplicate slot,
  or signature failure.
- The receipt is a metadata contract (new OpenAPI/event schema in `neatsprint-contracts` and
  generated types). Upload image bytes remain the existing encrypted payload; no change to KMS
  envelope encryption or the privacy deletion rule (ADR-005).
- Privacy: receipts contain no screenshot pixels, no OCR/text, no PII beyond existing tenant/user/
  device ids. Gap and deletion metadata follows the audit retention policy; employees can see their
  own gaps/deletions in the transparency view.

### 4.4 Time verification (Worklog + reports + web)

- Worklog computes `verification_state` and `verification_reasons` when an entry is created or
  synced:
  - timer entries backed by a server session with valid heartbeats, monotonic duration within
    clamp, and clock skew within threshold -> `VERIFIED`;
  - manual entries (`source=MANUAL`) -> `UNVERIFIED` (`MANUAL`);
  - offline/legacy/suspicious entries -> `UNVERIFIED` with specific reason(s).
- Existing entries are backfilled as `UNVERIFIED` (`LEGACY`) by migration; no historical record is
  silently promoted.
- API, timesheet, reports and CSV expose the state and reasons. Effective/tracked totals keep
  their current definitions (ADR-025); only provenance is added. A later tenant policy may make
  unverified time require approval, but that is not in this slice (D-5).
- Monitoring gap state stays separate from Worklog time verification: a screenshot gap does not
  automatically invalidate time, and a verified timer session does not assert screenshots exist.
  Both are visible to admins and in the employee's transparency log.

### 4.5 Agent policy and device trust (Core/IAM + Monitoring + web)

- Tenant settings (Core, surfaced in admin UI): `min_agent_version` (nullable/off by default),
  `capture_lease_required` rollout flag, `require_managed_devices` (future/off by default).
- Platform floor from deployment config; tenant value cannot lower it.
- Monitoring/Worklog evaluate policy on session start, heartbeat and sync; blocked agents receive a
  documented upgrade-required error and are listed on the admin device page with last seen,
  version, last gap/deletion anomaly and trust level.
- `device.trust_level` (`STANDARD`/`MANAGED`) with an admin enrollment flow (one-time enrollment
  token or admin approval of the key fingerprint). Managed is an administrative trust tier, not
  hardware attestation; the `ATTESTED` enum/interface is reserved for a future ADR.

### 4.6 Release integrity (desktop + CI + docs)

- Production code signing: Windows Authenticode for the installer and executable; macOS Developer
  ID + notarisation. Development signing stays separate and is never accepted as official.
- Signed update manifest already uses Ed25519 and monotonic version; add release hashes/SBOM and
  reproducible-build verification instructions in `RELEASE_PIPELINES.md` / desktop README.
- CI publishes provenance and fails if the signed artifact's hash differs from the built manifest.
- Document that a modified local build can still claim any self-reported version; enforcement
  relies on signatures/allowlisting/MDM for strong assurance and on behavioral gap detection for
  all devices.

---

## 5. Backlog (approved `IMP-AGT-*`, ticked as each slice ships)

| Task | Scope | Acceptance criteria (summary) | Depends |
| :--- | :--- | :--- | :--- |
| **IMP-AGT-01 (Done 2026-12-17)** | Capture leases, deterministic slots, receipt signing/chain, migrations, contracts, desktop lease/renewal + upload metadata, legacy compatibility | Tampered client skipping a slot produces a server gap when the lease closes; unknown/replayed/tampered slots rejected; offline captures inside a valid lease upload and verify after reconnect; legacy uploads flagged | ADR-049 approved |
| **IMP-AGT-02 (Done 2026-12-17)** | Deletion intents/tombstones, lease reconciliation worker, `capture_gap` records, anomaly metrics/alerts, employee transparency visibility | Local delete queues signed intent; server tombstone/audit written even if no blob; deleting before upload + dropping intent yields a visible gap; Prometheus alert for gap/deletion spikes | IMP-AGT-01 |
| **IMP-AGT-03 (Done 2026-12-17)** | Worklog verification state/reasons, migration/backfill, API/reports/CSV, timesheet/profile/admin badges, unit/integration tests | Manual/legacy/offline-unleased entries show UNVERIFIED with reasons; server-backed timer entries show VERIFIED; totals unchanged; existing tests cover both paths | Contract + Worklog |
| **IMP-AGT-04 (Done 2026-12-17)** | Tenant/platform `min_agent_version` policy, kernel policy checks on session/heartbeat/sync, admin device view (version/last seen/policy state/gaps), rollout flag | Below-floor agent is blocked with documented error, admin sees devices state, rollout can start in log-only then enforce; current agents remain compatible when off | IMP-AGT-01/03 |
| **IMP-AGT-05 (Deferred 2026-12-20, ADR-051)** | Production Authenticode + Developer ID/notarisation pipeline, signed release manifest with SHA-256/SBOM, reproducible-build docs/CI check | Release artifacts verify with OS tools; updater rejects wrong/missing signatures; verification instructions reproduce hashes; owner-provided certs documented | Owner certificates / budget |
| **IMP-AGT-06 (Done 2026-12-20)** | `device.trust_level`, admin approval/MDM one-time enrollment token, tenant `require_managed_devices`, UI; reserved `ATTESTED` hook | Admin can mark/enroll a device as MANAGED and require it; non-managed sessions blocked when setting on; no vendor assumed; audit events written | IMP-AGT-04 + ADR-050 (Core `6e8c616`, Monitoring `49e1dbb`, Worklog `c9da564`, Contracts `a928558`, Desktop `d22c7e1`, Web `6291e4d`) |
| **IMP-AGT-07 (Done 2026-12-20, code/docs/tests; legal review pending)** | Trust-model docs/legal/customer/admin copy, `SECURITY.md` reconciliation, signed-manifest startup check + best-effort watchdog (D-9), test plan `TC-AGT-*` | No "tamper-proof" claim remains; docs list real implemented controls and limitations; watchdog/check implemented with tests and documented as bypassable; legal copy uses tamper-evident wording (external counsel review remains a separate launch blocker) | Desktop `c8366b7`, Web `d4d9e09`; platform docs |

Implementation notes for `IMP-AGT-01` (monitoring `d337fa0`, desktop `22c25f1`, contracts `90796b9`):

- Slot delay for index `i`: `min + first_u64_be(SHA256("neatsprint-capture-slot-v1" || seed || i_be_u64)) % (max - min + 1)`.
- Receipt canonical JSON is sorted-key compact JSON over `{captured_at, ciphertext_sha256,
  client_id, device_id, lease_id, prev_hash, slot_index, tenant_id, user_id}` with UTC
  millisecond timestamps; `receipt_hash = SHA-256(canonical)` is the next `prev_hash`.
- `POST /monitor/devices/{id}/capture-leases` returns the active lease or closes it in the last
  hour and issues a new one. The desktop renews it on sign-in/session start and every sync tick.
- Scheduled slots capture the primary selected monitor (one receipt per slot); manual captures
  still cover every selected monitor and remain `LEGACY_UNVERIFIED`. Uploads without all receipt
  fields remain accepted as legacy and are labelled `LEGACY_UNVERIFIED`.
- Expected slots intersect the lease schedule with heartbeat-covered active intervals; paused,
  sleeping, locked, idle or untracked time produces no expectations. The desktop advances its
  slot cursor past paused/sleeping slots so they are never captured late. Gap rows and the
  reconciliation worker ship in `IMP-AGT-02`.

Implementation notes for `IMP-AGT-02` (monitoring `452ee85`, desktop `0224304`, contracts `373f66e`, web `ea77042`):

- `POST /monitor/capture-deletions` accepts a device-signed `DELETE_CAPTURE` intent over sorted-key
  compact JSON `{action, client_id, device_id, lease_id, slot_index, slot_time, tenant_id, user_id}`
  with UTC millisecond `slot_time` matching the deterministic lease slot. The server writes a
  snapshot of the expected slot into `capture_deletions` and destroys an uploaded blob/audit when
  present inside the privacy window; repeats return the existing tombstone.
- Web `DELETE /monitor/screenshots/{id}` for a leased capture also writes a `WEB` tombstone and
  clears any gap for that slot. The desktop queue `pending_capture_deletions` (SQLCipher v6)
  stores signed intents offline; `review::delete` queues one before removing a leased local frame.
- The reconciliation worker processes closed/expired leases, intersects the schedule with
  heartbeat-covered awake intervals, skips slots with a receipt or deletion intent, inserts
  `capture_gaps` with `reason=MISSING_CAPTURE` (on-conflict idempotent), emits
  `capture.gaps_recorded` and increments `neatsprint_capture_gaps_total`; accepted intents
  increment `neatsprint_capture_deletions_total`. Alerts `CaptureGapSpike` and
  `CaptureDeletionSpike` fire above 10/hour.
- `GET /monitor/capture-gaps` exposes tenant/team-scoped gaps to managers, and
  `GET /monitor/transparency` adds `capture_gaps` and `capture_deletions`; the web
  transparency page renders both.

Implementation notes for `IMP-AGT-03` (worklog `3e752ee`, reports `4909dfb`, web `0323526`, contracts `60384ec`):

- `time_entries` and `report_time_facts` carry `verification_state` (`VERIFIED`/`UNVERIFIED`) and
  JSON `verification_reasons`. Migration backfills every existing row as `UNVERIFIED` +
  `["LEGACY"]`; totals/effective-time definitions are unchanged.
- `/work/stop` produces `VERIFIED` only for a server work session with a heartbeat marker and
  `abs(client_clock_skew_ms) <= 5000`; otherwise `NO_HEARTBEAT` or `CLOCK_SKEW`. Manual entries
  are `MANUAL`; offline `/work/sync` entries are `OFFLINE_NO_LEASE` (or `MANUAL`/`IMPORT`);
  time edits to a verified entry make it `UNVERIFIED` + `EDITED`.
- Entry APIs, timesheet rows, `time_entry.*` events/contracts and report facts expose both
  fields. `/reports/time` adds `verified_seconds`/`unverified_seconds` per row and totals;
  both CSV exports add `verification_state`/`verification_reasons` or a Verification column.
  The web timesheet shows Verified/Unverified badges with reasons and the time report shows
  verified/unverified columns.

Implementation notes for `IMP-AGT-04` (core `caf539f`, iam `2c44942`, monitoring `40cf7cf`, worklog `d406fa1`, desktop `9b53429`, web `a20bb68`, contracts `c9376f5`):

- Core `tenant_settings` gains nullable `min_agent_version` (semver `x.y.z`) and
  `enforce_agent_version` (default false/log-only). Deployment `PLATFORM_MIN_AGENT_VERSION`
  is the platform floor; the effective minimum is the higher of tenant and platform. The
  platform floor is always enforced, while a tenant minimum is log-only until enforcement is on.
- `GET /internal/tenants/{id}/agent-policy?agent_version=` returns `tenant_min_version`,
  `platform_min_version`, `effective_min_version`, `enforce_tenant_version`,
  `status` (`NOT_CONFIGURED`, `COMPLIANT`, `LOG_ONLY`, `UPGRADE_REQUIRED`),
  `enforced` and `allowed`. Unknown/missing versions count as below a configured policy.
- Monitoring (capture lease, session start, heartbeat) and Worklog (`/work/start`,
  `/work/sync`) evaluate the policy for device-backed requests. Blocked agents receive
  `426 agent_upgrade_required`; log-only allows the request with `X-Agent-Policy: LOG_ONLY`.
  Notable decisions/transitions enqueue `agent.policy_logged`/`agent.policy_blocked`/
  `agent.policy_compliant` and append IAM audit records through
  `POST /internal/tenants/{id}/audit`.
- Monitoring `devices` gains `agent_version`, `last_heartbeat_at`, `policy_state`,
  `policy_checked_at` and `trust_level` (default `STANDARD`; enrollment workflow remains
  `IMP-AGT-06`) via `monagt0003`. `GET /monitor/admin/devices` (`monitor:device:manage`)
  returns the policy summary plus each device's version, heartbeat, policy state, trust tier and
  recent gaps/deletions. Desktop reports its build version on registration, timer start,
  monitoring start/heartbeat and sync.
- Web admin settings edit `min_agent_version` (clearable) and `enforce_agent_version`; the
  new `/admin/devices` page shows rollout mode, policy summary and the device inventory. Old
  agents remain accepted while policy is off.

Suggested order: `01 -> 02 -> 03 -> 04 -> 06`, with `05` in parallel once certificates exist and
`07` last (plus docs updates in each slice). Each task follows the normal DoD: service PR, tests,
contracts, docs, changelog, platform pin.

---

## 6. Rollout and compatibility

1. **Design/approval**: Laksiri resolves D-1..D-10; ADR-049 becomes Accepted.
2. **Detect first (log-only)**: ship leases/receipts/deletion intents with
   `capture_lease_required=false`; existing agents keep working. New agents obtain leases; admins
   see gap counts without alerts blocking work.
3. **Raise minimum version**: release signed desktop builds, set tenant/platform minimum versions;
   old clients get the upgrade-required response; monitor adoption before enforcing.
4. **Enforce**: turn on lease-required and managed-device policies per tenant; alerts enabled.
5. **Verify**: run `TC-AGT-*` (below), update `TEST_PLAN.md`, `API_SPEC.md`, `DATA_MODEL.md`,
   `SECURITY.md`, release notes and customer/legal wording.

Compatibility note: all new API fields are additive; legacy clients omit lease metadata and are
marked `LEGACY_UNVERIFIED` until policy enforcement. No screenshot or time data is deleted by the
migration.

---

## 7. Planned verification (`TEST_PLAN.md` additions at implementation)

- **TC-AGT-001** Skip a capture slot inside an accepted awake, actively tracked lease interval
  with a patched agent -> after lease closure the expected slot has `capture_gap`, no capture
  receipt, admin/employee views show the gap, alert metric increments.
- **TC-AGT-002** Delete a pending local capture before upload with intent delivered -> server
  tombstone + audit; no blob; slot is not a silent gap; privacy window rules still hold.
- **TC-AGT-003** Delete local capture and drop the intent (offline/simulated tamper) -> slot ends as
  `capture_gap`, not a quiet deletion.
- **TC-AGT-004** Replay/duplicate/out-of-order/wrong-device capture receipt -> rejected with stable
  error codes; chain head unchanged; audit records the rejection.
- **TC-AGT-005** Offline valid-lease capture -> queued, uploaded on reconnect, verifies and chains;
  claimed active time beyond lease expiry is `UNVERIFIED` (not trusted) and its captures stay
  unverified, not expected-gap.
- **TC-AGT-006** Time verification matrix: server timer -> VERIFIED; manual -> UNVERIFIED/MANUAL;
  legacy backfill -> UNVERIFIED/LEGACY; offline-no-lease -> UNVERIFIED/OFFLINE_NO_LEASE; excessive
  skew -> UNVERIFIED/CLOCK_SKEW; totals unchanged.
- **TC-AGT-007** Agent policy: below `min_agent_version` gets upgrade-required response; log-only
  mode records without blocking; admin device view shows version/status.
- **TC-AGT-008** Managed-device policy: required-managed tenant rejects unapproved device; approved
  device works; audit entry for approval/revocation.
- **TC-AGT-009** Release verification: Authenticode/notarisation and signed manifest check pass on
  released artifacts; tampered artifact rejected by updater.
- **TC-AGT-010** Docs/legal audit: no tamper-proof promise; `SECURITY.md` controls match the
  implemented code; transparency log shows employee's own gaps/deletions.
- **TC-AGT-011** Machine sleep/hibernate/power-off with the timer running or stopped -> no expected
  slots and no `capture_gap`/unverified label for the off/sleep period; timer reconciles to paused
  at the last heartbeat (within grace) and resumes a fresh active interval on wake; a slot expected
  inside the accepted pre-sleep active interval still needs a capture or deletion tombstone.

---

## 8. Open questions for Laksiri (resolved 2026-12-17: all defaults accepted as recommended)

1. **D-1 positioning**: approve "tamper-evident, server-authoritative" for docs, admin UI and
   customer/legal wording? Legal review of contracts/privacy notice is still required.
2. **D-2 lease defaults**: 24 h offline lease, renewable via heartbeat; slot interval derived from
   existing capture min/max policy; expected slots only in awake, actively tracked intervals, so
   sleep/power-off/lock/untracked periods are ignored (not untrusted). Are those defaults and the
   sleep/off rule acceptable?
3. **D-3 deletion**: approve server-audited deletion intents so deleting before upload leaves a
   tombstone, and missing slots without a tombstone become gaps?
4. **D-5 time states**: approve `VERIFIED`/`UNVERIFIED` labels without changing totals/payroll by
   default? Should a tenant be able to block approval of unverified time in a later slice?
5. **D-6 policy**: approve nullable tenant `min_agent_version` (off by default) plus a platform
   floor, with log-only rollout before enforcement?
6. **D-7 managed tier**: approve admin-approved/MDM enrollment (`MANAGED`) without selecting a
   hardware-attestation vendor now?
7. **D-8 signing**: who provides/owns the Windows Authenticode certificate (and confirms Apple
   Developer ID/notarisation)? Budget/certificate procurement is an owner action.
8. **D-9 docs/watchdog**: implement the signed resource manifest + best-effort watchdog, or remove
   the existing `SECURITY.md` watchdog/integrity-check claim? (Proposed: implement the manifest
   check, document the watchdog as best-effort and removable by an admin.)
9. **Scope**: should this start after the currently blocked P2 items, or as the next unblocked
   slice? Phase 1 (`IMP-AGT-01..03`) is independent of the store/Google OAuth blockers.

---

## 9. Out of scope / limitations to state plainly

- Kernel drivers, anti-debugging DRM, or secret obfuscation in the desktop binary.
- Preventing `Alt-Tab`/VM/remote-desktop content spoofing, or preventing a user photographing their
  own screen with a phone.
- Making unmanaged employee devices unbypassable; that requires employer-controlled VDI/devices.
- Hardware attestation vendor integration; only a future hook is reserved.
- Real-time blocking of a modified client's first skipped slot: gaps are detected by lease
  reconciliation after the fact (online heartbeat can shorten detection time).
- Automatic payroll/billing rejection based on verification state; default is truthful labelling,
  with tenant policy left as a later decision.
