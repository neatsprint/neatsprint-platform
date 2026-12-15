# Backup & Restore Rehearsal

Date: 2026-11-24 · Environment: local Docker Compose · Operator: OpenCade

## Procedure executed

```bash
docker compose exec -T postgres pg_dump -U neatsprint -Fc -f /tmp/db_task.dump db_task
docker compose exec -T postgres createdb -U neatsprint db_task_restore
docker compose exec -T postgres pg_restore -U neatsprint -d db_task_restore /tmp/db_task.dump
# same for db_iam
```

## Results

| Database | Restored rows | Result |
| :--- | :--- | :--- |
| `db_task` | 3 projects, 6 backlog items | PASS |
| `db_iam` | 7 users, 51 audit rows | PASS |

- Scratch databases were dropped after verification.
- Wall-clock duration was under 15 seconds for both dumps and restores on the local volume.
- Screenshot blobs are intentionally excluded from backups.

## RTO / RPO

- **RPO**: 24 hours (nightly dumps).
- **RTO**: 2 hours for production (restore, verify, switch traffic). Local rehearsal is not a
  production timing benchmark.

## Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-BKP-01**: Nightly backups are automated in two units (2026-12-15):
  - **Tenant archives**: `scripts/backup_all.py` lists every `ACTIVE`/`SUSPENDED` tenant, takes an
    encrypted `NSBK` archive through Core (concurrency 2, one retry), then prunes archives older
    than the retention window while never deleting the newest archive per tenant. The archive now
    carries avatars, task attachments and generated exports in addition to the nine services' rows;
    screenshot pixels are still excluded. With `BACKUP_S3_BUCKET` set, Core uploads the archive to
    `BACKUP_S3_PREFIX/<tenant-id>/<file>` as well as writing `BACKUP_DIR`.
  - **Platform DR**: `scripts/backup_platform.py` runs `pg_dump -Fc` for all nine logical databases,
    optionally uploads dated dumps to `BACKUP_PLATFORM_S3_PREFIX/YYYYMMDD/`, and prunes local and
    remote copies past retention.
  - Scheduling: `infra/backup/neatsprint-backup.timer` runs both at **18:30 UTC** (00:00
    Asia/Colombo, 24 h RPO, 14-day retention); the same commands run from a Kubernetes `CronJob`.
    Exposed metrics `neatsprint_tenant_backup_runs_total`,
    `neatsprint_tenant_backup_last_success_timestamp_seconds` and two Prometheus alerts cover
    failures and a stale backup. `infra/backup/neatsprint-restore-drill.timer` runs the disposable
    tenant round trip weekly.
  - Verified: `backup_all.py` backed up `acme-labs` (2,727 IAM rows, 7 blobs, 1.3 s); a disposable
    tenant round trip passed **162/162 checks** including the avatar blob; `backup_platform.py
    --docker` produced a valid `db_iam.dump`; script unit tests and Core tests pass.
- [x] **IMP-BKP-02**: Scripted restore verification runs on every push that touches Core, IAM or
  `neatsprint-lib`, nightly, and on demand: `.github/workflows/lifecycle-verify.yml` boots the stack,
  runs `scripts/lifecycle_verify.py`, and uploads the JSON report. It provisions a disposable tenant,
  populates all synchronous services through the public API (team, project, backlog item, comment,
  sprint, chat channel/message, manual time entry, monitoring device, AI document), backs it up,
  suspends it, purges it, restores the archive and then asserts the manifest row counts, restored
  content markers, one owner sign-in with permissions, and every cross-service link. The tenant and
  archive are removed afterwards. It caught two real defects: suspension's session revocation was
  rejected by IAM (Core silently ignored the `403`, so refresh tokens still worked), and Core's
  restore detail reported per-table keys instead of a per-service total. Both are fixed.
- [ ] **IMP-BKP-03**: Rehearse PostgreSQL point-in-time recovery (PITR) on managed Postgres before
  onboarding external production tenants.
## Tenant-scoped rehearsal (2026-12-12)

Full-database dumps above cannot restore one tenant. The tenant lifecycle (ADR-047,
`docs/TENANT_LIFECYCLE.md`) was rehearsed instead, on a disposable tenant (`lifecycle-test`) with a
team, owner, project, backlog item, chat channel and message:

| Step | Result |
| :--- | :--- |
| `POST /internal/tenants/{id}/backup` | archive written, parts: core 4, iam 205, team 2, task 2, chat 2, worklog 0 |
| `suspend` | owner sign-in `403 tenant_suspended`, sessions revoked |
| `DELETE ...?confirm=lifecycle-test` | rows removed in all nine services, object prefix deleted |
| `POST /internal/tenants/restore` | same tenant id, checksums and counts verified |
| Sign-in after restore | `200`, project/backlog/team/channel/message all present |
| Second purge | zero rows, tombstone recorded |

Archive size for this fixture was ~5 KB; screenshot pixels are excluded by design. Restore was
seconds, well inside the RTO. Monitoring, AI and Reports now export and import through the same
snapshot endpoints (second pass), and the archive carries avatars, task attachments and generated
exports from object storage; only screenshot pixels stay out.
