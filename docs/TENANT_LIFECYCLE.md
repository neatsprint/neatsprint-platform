# Tenant Lifecycle: Provision, Backup, Restore, Remove

Status: **Approved and implemented (2026-12-12)** · Owner: Laksiri · Author: OpenCade

This document specifies the backend capability to onboard a tenant, take a tenant-scoped backup to a
single file, remove a tenant, and restore a tenant from that file. It follows the existing
boundaries in `AGENTS.md`: no service reads another service's database, so orchestration is done by
Core calling each service's internal API with the service token, exactly as IAM already does for
per-user erasure (`/internal/users/{id}/erase` on Monitoring).

## 1. What exists today

| Capability | State |
| :--- | :--- |
| Tenant provisioning | **Exists, internal only**: `POST /internal/tenants` (Core), `POST /internal/tenants/{id}/bootstrap` (IAM roles), `POST /internal/users/bootstrap` (IAM owner). `scripts/seed.py` drives it. |
| Tenant backup | **Missing**. `IMP-BKP-01` in `docs/BACKUP_REHEARSAL.md` plans nightly full-database dumps — not tenant-scoped and not restorable per tenant. |
| Tenant removal | **Missing**. No delete or suspend path anywhere; `docs/DEVOPS.md` has no lifecycle procedure. |
| Tenant restore | **Missing**, and impossible from a full-database dump without restoring every tenant. |
| Per-user GDPR export/erasure | **Exists** (`/iam/me/export`, `/iam/me/erasure`), anonymises identity and purges Monitoring data. Good precedent for cross-service calls. |
| Screenshot blobs | Envelope-encrypted in MinIO under `tenant/{tenant_id}/screenshots/*.enc`; ASVS notes screenshots are excluded from backups. |

## 2. Goal

An operator can:

1. **Provision** a tenant with an owner and default settings from one command.
2. **Back up** one tenant to one encrypted file, without touching other tenants.
3. **Remove** a tenant, leaving no tenant-owned rows, blobs, sessions or embeddings behind, and
   keeping an immutable tombstone for audit.
4. **Restore** that file into an empty slot (typically immediately after removal), with data,
   identity and permissions intact.

Non-goals: cross-tenant backup, point-in-time recovery, live migration between regions, restoring
deleted screenshots (see §6).

## 3. Architecture

```text
scripts/tenant.py  ──HTTP──▶  Core  /internal/tenants/{id}/operations
                               │  (job row, state machine, archive assembly)
                               ├─▶ IAM       /internal/tenants/{id}/export|import|purge
                               ├─▶ Team      ...
                               ├─▶ Task      ...
                               ├─▶ Chat      ...
                               ├─▶ Worklog   ...
                               ├─▶ Monitoring (metadata only; blobs purged by prefix)
                               ├─▶ AI        (documents/chunks text; vectors re-derived)
                               └─▶ Reports   (facts/derived; rebuilt after import)
```

- **Core owns the operation**: it creates a `tenant_operations` row (`BACKUP`, `RESTORE`, `PURGE`,
  `PROVISION`), calls services in dependency order, records per-step results, and assembles or
  unpacks the archive.
- **Each service owns its rows**: `GET /internal/tenants/{id}/export` streams NDJSON per table inside
  one `REPEATABLE READ` transaction; `POST /internal/tenants/{id}/import` accepts the same NDJSON and
  inserts idempotently (primary-key conflict → verify equal, else fail); `DELETE
  /internal/tenants/{id}` deletes every tenant-owned row in that service.
- **Auth**: `X-Bootstrap-Token` for operator calls (already how provisioning works). Service-to-service
  calls use `X-Service-Token`. No new public endpoint, no tenant-admin exposure in this phase.
- **Long-running**: endpoints return `202` with an operation id; the CLI polls
  `GET /internal/tenant-operations/{id}`. No request holds the archive in memory.

## 4. Data inventory

Backup units are the tenant-scoped tables, plus tenant-prefixed blobs. Global catalogues (`plans`,
`applications`, `permissions`) are not exported.

| Service | Tenant-owned tables | Blobs |
| :--- | :--- | :--- |
| Core | `tenants`, `tenant_settings`, `tenant_applications` | — |
| IAM | `users`, `user_credentials`, `user_mfa`, `user_roles`, `sessions`, `refresh_tokens`, `password_reset_tokens`, `social_accounts`, `api_keys`, `invitations`, `notifications`, `notification_preferences`, `push_tokens`, `webhook_endpoints`, `webhook_deliveries`, `audit_log`, `erasure_requests` | `tenant/{id}/avatars/*` |
| Team | `teams`, `team_members` | — |
| Task | `projects`, `project_teams`, `backlog_items`, `sprint_items`, `sprints`, `item_comments`, `item_history`, `item_links`, `saved_views`, `github_repositories`, `item_attachments` | `tenant/{id}/items/*` |
| Chat | `chat_channels`, `chat_messages`, `chat_reads`, `chat_message_reports` | — |
| Worklog | `work_sessions`, `time_entries`, `time_entry_audit`, `idle_segments` | — |
| Monitoring | `devices`, `monitoring_sessions`, `activity_heartbeats`, `screenshots`, `screenshot_views`, `deletion_audit`, `device_commands` | `tenant/{id}/screenshots/*.enc` — **purged, never exported**; `deletion_audit` is always exported |
| AI | `ai_documents`, `ai_chunks`, `ai_tenant_state`, `ai_usage_daily`, `ai_audit_entries`, `ai_actions` | — (vectors re-derived) |
| Reports | `report_*_facts`, `report_export` files, `report_sprints` snapshots | `tenant/{id}/exports/*` |

Order for restore: Core → IAM → Team → Task → Chat → Worklog → Monitoring → AI → Reports. Reverse
order for purge (children first) so foreign keys never block.

## 5. Archive format (`NSBK` v1)

```text
mytenant-20261212T101500Z.nsbk      # AES-256-GCM, chunked (1 MiB frames)
├── manifest.json                   # written last, sealed by checksum
│   ├── format: "NSBK", version: 1
│   ├── tenant: {id, slug, name, plan_code, status}
│   ├── created_at, created_by (operator label), source_environment
│   ├── options: {screenshots: "excluded", credentials: true, embeddings: "included"}
│   ├── blobs: {count, bytes}       # avatars, attachments, exports
│   └── parts: [{service, file, rows, sha256}]
├── services/core.ndjson.gz
├── services/iam.ndjson.gz
├── ...                             # one file per service, one line per row
└── blobs/index.json + blobs/<sha256>   # avatars, attachments, report exports
```

- **Encryption is not optional**: the archive contains PII. Key = `scrypt(passphrase,
  salt, n=2^15)`; passphrase comes from `BACKUP_PASSPHRASE` (never stored, never in the manifest);
  each chunk is `nonce || ciphertext || tag`, with the frame index bound as AAD so frames cannot be
  reordered. A wrong passphrase fails on the first frame.
- **Object storage is included**: Core lists `tenant/{id}/` and copies every object except
  `screenshots/` into `blobs/`, content-addressed by SHA-256. The index records key, content type,
  size and digest; restore validates the tenant prefix and digest before uploading. A tenant with
  no objects gets an empty index.
- **Manifest last + per-part SHA-256** makes partial or corrupted archives detectable before any
  restore write happens.
- **Restore is all-or-nothing at the tenant level**: Core imports into a scratch state only if the
  target tenant id is absent; on any failure it calls purge across all services, then marks the
  operation `FAILED`.
- **Passwords**: `user_credentials` hashes are included by default so users keep their passwords;
  `--without-credentials` omits them and marks accounts `MUST_RESET`. Credentials are never
  re-hashed.
- **AI vectors**: `ai_chunks.content` is exported, `embedding` is not; restore re-embeds in the
  background, so a restored tenant's assistant works as soon as the job finishes (retrieval returns
  nothing for un-embedded documents until then).

## 6. Privacy rules applied

1. **Screenshot pixels are never backed up.** They are envelope-encrypted endpoint data, and a
   backup that outlives the privacy window would defeat deletion. After restore, screenshot rows
   exist as metadata with no content; the UI already renders unavailable captures. Purge deletes
   the whole `tenant/{id}/` prefix, screenshot blobs included, so a removal leaves no pixels.
2. **Deleted screenshots stay deleted.** Restore never recreates a `deletion_audit`-backed blob;
   `deletion_audit` is imported so tombstones survive.
3. **Purge is irreversible and confirmed**: `DELETE /internal/tenants/{id}` requires
   `?confirm=<slug>` and a `SUSPENDED` tenant. It records a tombstone (slug hash, counts, timestamp,
   operator) that survives purge.
4. **Archive access is operator-only** across the whole lifecycle; no tenant user can trigger a
   backup or download one.

## 7. Removal semantics (two-step)

| Step | Endpoint | Effect |
| :--- | :--- | :--- |
| **Suspend** | `POST /internal/tenants/{id}/suspend` | `status='SUSPENDED'`, all sessions revoked, gateway ForwardAuth refuses the tenant. Data untouched, instantly reversible. |
| **Purge** | `DELETE /internal/tenants/{id}?confirm=<slug>` | Requires a `SUSPENDED` tenant and the slug as confirmation. Calls each service's purge, deletes `tenant/{id}/` blobs (screenshots included), removes Core rows, writes tombstone. |

Suspension is the default "remove" for support flows; purge is the destructive one the operator must
name explicitly. Both are audited. A tenant in `SUSPENDED` state can be purged or resumed; a purged
tenant id can be reused only by restoring its archive.

## 8. API surface (all internal)

```text
POST   /internal/tenants                       create tenant (exists)
POST   /internal/tenants/{id}/bootstrap        roles (exists)

POST   /internal/tenants/{id}/backup           → 200 {operation_id, status, artifact, detail}
GET    /internal/tenant-operations/{op_id}     → {status, step, progress, error, artifact}
GET    /internal/tenant-operations/{op_id}/artifact   → encrypted file stream
GET    /internal/tenants/{id}/backups          → archives, counts, S3 key, pruned_at
POST   /internal/backups/prune                 → {deleted, kept, tenants}
DELETE /internal/tenant-operations/{op_id}/artifact   → delete one archive now

POST   /internal/tenants/{id}/suspend          → 200 {status}
POST   /internal/tenants/{id}/resume           → 200 {status}
DELETE /internal/tenants/{id}?confirm=<slug>   → 200 {operation_id, status, detail}

POST   /internal/tenants/restore               → 200 {operation_id, tenant_id, status, detail}
```

Per service: `GET /internal/tenants/{id}/export`, `POST /internal/tenants/{id}/import`,
`DELETE /internal/tenants/{id}`.

CLI: `scripts/tenant.py create|list|backup|backups|restore|suspend|resume|purge|prune|
delete-backup` wrapping the above.

**Archive storage and retention.** The NSBK file is written to `BACKUP_DIR`. When
`BACKUP_S3_BUCKET` is set, Core also uploads it to `BACKUP_S3_PREFIX/<tenant-id>/<artifact>`; the
operation detail records the bucket and key. `POST /internal/backups/prune` keeps the newest archive
per tenant and deletes older ones past `BACKUP_RETENTION_DAYS` (default 14) from both locations,
including tenants that have since been purged. `DELETE /internal/tenant-operations/{id}/artifact`
is the explicit early-delete path. Restore reads from `BACKUP_DIR`; to restore an archive that only
exists in S3, download it there first (the object name is in `GET /internal/tenants/{id}/backups`).

## 9. Failure handling and verification

- Every operation row keeps `steps` (JSONB) with status, row counts, duration and error per service,
  so a failure says exactly where it stopped.
- Backup is retried per service (3 attempts, exponential backoff); a failed service fails the whole
  operation, and no partial archive is published (manifest is written last).
- Restore verifies the manifest checksums before writing anything; then imports, restores blobs,
  and finally runs **post-restore verification**: per-table row counts match the manifest, blob
  count matches the index, owner login succeeds, one project and one team are readable, AI re-embed
  job is queued. Mismatch → purge + `FAILED`.
  `scripts/lifecycle_verify.py` (CI: `.github/workflows/lifecycle-verify.yml`) is the independent
  end-to-end check: it compares per-service counts with the backup operation, scans the restored
  exports for fixture markers, signs in as the owner, walks every cross-service reference and reads
  the restored avatar back from object storage.
- **Suspend fails closed**: Core revokes IAM sessions *before* it marks the tenant `SUSPENDED` and
  raises `502 session_revocation_failed` if IAM refuses. Suspended sign-in returns
  `403 tenant_suspended`; refresh tokens are deleted, so an existing session cannot be renewed.
- **Metrics**: `neatsprint_tenant_backup_runs_total{result}`,
  `neatsprint_tenant_backup_duration_seconds` and
  `neatsprint_tenant_backup_last_success_timestamp_seconds`; `infra/observability/alerts.yml`
  warns on a failed run in 26 hours or a success older than 26 hours.

## 10. Tests (added to `docs/TEST_PLAN.md`)

| Case | Assertion |
| :--- | :--- |
| Round trip | create tenant → populate via API → backup → purge → restore → row counts, IDs, logins, permissions, project/backlog/sprint membership, chat history and time entries match |
| Tenant isolation | a second tenant's rows and blobs are untouched by backup, purge and restore |
| Wrong passphrase | restore fails before any write |
| Corrupt part | tampered NDJSON fails checksum; no partial tenant remains |
| Screenshot privacy | backup contains no `.enc` blob; restore leaves no screenshot content; `deletion_audit` intact |
| Purge leaves nothing | zero rows across all nine databases for that tenant, blob prefix absent, sessions invalid |
| Slug conflict | restore refuses with `409 slug_taken` unless `--slug` is given |
| Idempotency | re-running restore of the same archive into an existing identical tenant is a no-op or a clean `409` (no duplicates) |
| Last-owner guard | purge of the only tenant on the platform is refused |

## 11. Delivery plan and effort

| Phase | Content | Est. |
| :--- | :--- | :--- |
| **A** | Archive format + crypto lib in `neatsprint-lib`, Core operation table/migration, CLI skeleton, `create`/`suspend`/`resume` | 1 day |
| **B** | Export/import/purge endpoints + tests for Core, IAM, Team, Task, Chat, Worklog (JSON-only services) | 2–3 days |
| **C** | Backup/restore/purge orchestration in Core, verification pass, CLI `backup`/`restore`/`purge` | 1–2 days |
| **D** | Monitoring (metadata + prefix purge), AI (text + re-embed job), Reports (facts/rebuild), blob export | 1–2 days |
| **E** | Docs (API_SPEC, SECURITY, DEVOPS, DEVELOPMENT_PLAN checkboxes), ADR, round-trip rehearsal on a disposable tenant, `IMP-BKP-01/02` automation | 1 day |

Work is committed per service (PR + platform pin), as usual.

## 12. Decisions taken (2026-12-12)

Approved by Laksiri, all as recommended:

1. **Orchestration owner** — Core orchestrates per-service internal APIs; no operator ever needs
   database credentials.
2. **Screenshot pixels** — never backed up; purge deletes the `tenant/{id}/` prefix from MinIO.
3. **Removal** — two-step: `suspend` (blocks sign-in, revokes sessions) then `purge` (irreversible,
   requires the slug as confirmation and a suspended tenant).
4. **Restore target** — reuses the tenant id from the archive; refuses when it exists or the slug is
   taken (`--slug` overrides the slug only).
5. **First build scope** — Core, IAM, Team, Task, Chat, Worklog for backup/restore; Monitoring, AI
   and Reports joined the same snapshot endpoints in the second pass (`IMP-BKP-08`).

## 13. What was built

| Piece | Where |
| :--- | :--- |
| `NSBK` v1 archive (AES-256-GCM, scrypt, framed, manifest last) | `services/neatsprint-core/.../tenant_archive.py` |
| Object-storage blobs in the archive | `services/neatsprint-core/.../blob_store.py` (`blobs/index.json`) |
| Orchestration, operation log, tombstones | `services/neatsprint-core/.../services/lifecycle.py`, migration `corelife0001` |
| Export/import/purge endpoints | `api/tenancy_api.py` in Core, IAM, Team, Task, Chat, Worklog |
| Purge (rows) and prefix deletion | Each service purges its rows; Core deletes `tenant/{id}/` objects |
| Suspension enforcement | IAM login checks tenant status (positive-only cache, 30s) and Core revokes sessions |
| Audit purge exception | IAM migration `iampurge0001`: DELETE allowed only with `app.allow_audit_purge` |
| Operator CLI | `scripts/tenant.py` (`create`, `list`, `backup`, `backups`, `restore`, `suspend`, `resume`, `purge`, `prune`, `delete-backup`) |
| Scheduled backups | `scripts/backup_all.py`, `scripts/backup_platform.py`, `infra/backup/*.timer` |
| Scripted round-trip verification | `scripts/lifecycle_verify.py`, CI workflow `lifecycle-verify.yml` |
| Shared primitives | `neatsprint-lib` v0.8.1 (`neatsprint_lib.tenancy`) |

### Deliberate v1 limitations

- Lifecycle calls run synchronously in the request; the operation row records counts, error and
  artifact. Moving to a background worker changes the API shape, not the archive.
- Backup is tenant-consistent per service, not transactionally global; writes made during a backup
  may land after the corresponding part. The manifest records per-service row counts so a restore
  can verify.
- The archive contains credentials and object blobs; treat it as credential material. Archive
  retention is a file/object deletion, not a rewrite of the operation log.
- Restore reads from `BACKUP_DIR`; an archive that exists only in S3 must be downloaded first.
- Purge deletes the rows that exist when it runs. An event still in flight in a producer's outbox can
  be projected after the purge and re-create derived (Reports) rows. Suspend first - it stops user
  activity and revokes sessions - and let in-flight background work finish. The verification script
  waits for the tenant's report row count to stop changing before it snapshots or purges.

### Evidence

- 25-check live round trip: provision → populate → backup → suspend (`403 tenant_suspended` despite
  cache) → purge → restore → login + project/backlog/team/channel/message present → purge. Archive
  `counts` (core 4, iam 205, team 2, task 2, chat 2, worklog 0) matched import counts exactly.
- Wrong passphrase, missing part, purged-tenant backup and tenant-exists paths were exercised during
  development and fail closed.
- Automated round trip: `scripts/lifecycle_verify.py` passed **162/162 checks**, including per-service
  manifest counts, restored content markers, owner login and permissions, team/project/item/sprint/
  comment/chat/time-entry/device links, and an uploaded avatar blob read back after restore. It also
  proved that a suspended tenant cannot refresh, that purge removes the tenant's objects, and that
  cleanup leaves no rows or archive behind.
- Scheduled job: `scripts/backup_all.py` backed up `acme-labs` (2,727 IAM rows, 7 blobs, 1.3 s) and
  pruned through the retention endpoint; `scripts/backup_platform.py --docker` produced a valid
  `db_iam.dump`.
- Library: 8 tests; all nine services: `ruff`, `mypy` strict, existing suites green; Core `pytest`
  covers blob validation/index round trip and retention pruning.

