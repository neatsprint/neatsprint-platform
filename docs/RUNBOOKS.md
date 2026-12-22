# NeatSprint Runbooks

Operational procedures for the local/staging stack. Production commands assume Kubernetes and
the release image tags from `services/neatsprint-docs/DEVOPS.md`. Every alert in
`infra/observability/alerts.yml` links to a section here.

---

## Environment lifecycle (dev and staging)

Two isolated Compose projects can run side by side:

| Environment | Project | Web | API | Env file | Entry point |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Development | `neatsprint` | `:3000` | `:8000` | `.env` | `./scripts/bootstrap.ps1` |
| Local staging | `neatsprint-staging` | `:3100` | `:8100` | `.env.staging` | `./scripts/staging.ps1` |

Run every command from the repository root.

### Development

```powershell
# first start, or after a clone/volume reset (creates .env, builds, waits, seeds)
./scripts/bootstrap.ps1

# normal up; keeps existing volumes and data
docker compose up -d

# rebuild only what changed, then restart it
docker compose up -d --build neatsprint-task neatsprint-web

# include ClamAV (also set CLAMAV_HOST=clamav in .env so Task/Monitoring use it)
docker compose --profile security up -d --build

# include ClamAV and observability
docker compose --profile "*" up -d --build

# status and logs
docker compose ps
docker compose logs -f --tail=100 <service>

# stop containers but keep them, the network and all volumes
docker compose --profile "*" stop

# resume stopped containers in place (no recreate, no config change)
docker compose --profile "*" start

# remove containers and the network, keep named volumes (data survives)
docker compose --profile "*" down

# DESTRUCTIVE: removes volumes and all local data; re-run bootstrap/seed afterwards
docker compose --profile "*" down -v

# idempotent demo data
python scripts/seed.py
```

Plain `docker compose down` only removes services in active profiles. `clamav` (profile
`security`) and Prometheus/Grafana (profile `observability`) stay up unless you pass
`--profile "*"`. That is why a bare `down` can appear to leave containers behind.

### Local staging

```powershell
# build, start, seed and run the smoke check
./scripts/staging.ps1

# start without rebuilding
./scripts/staging.ps1 -NoBuild

# DESTRUCTIVE: stop the staging project and delete its volumes
./scripts/staging.ps1 -Down

# manual equivalents
docker compose --env-file .env.staging --profile "*" up -d --build  # build + up
docker compose --env-file .env.staging --profile "*" up -d          # up, no rebuild
docker compose --env-file .env.staging --profile "*" start          # resume stopped containers
docker compose --env-file .env.staging --profile "*" stop           # stop, keep containers
docker compose --env-file .env.staging --profile "*" down           # remove containers, keep data
docker compose --env-file .env.staging --profile "*" down -v        # DESTRUCTIVE: delete data too
docker compose --env-file .env.staging ps
```

Staging has its own network (`neatsprint-staging`), volumes and ports, so it does not touch
development data. `.env.staging` is git-ignored; it is created from `.env.staging.example` on the
first run.

### Lifecycle matrix

Same actions for both projects; only the environment file differs. `--profile "*"` includes
`security` (ClamAV) and `observability` (Prometheus/Grafana).

| Action | Development (`--env-file .env`, default) | Local staging (`--env-file .env.staging`) | Data |
| :--- | :--- | :--- | :--- |
| Build + up | `docker compose --profile "*" up -d --build` | `docker compose --env-file .env.staging --profile "*" up -d --build` | kept |
| Up (recreate changed) | `docker compose --profile "*" up -d` | `docker compose --env-file .env.staging --profile "*" up -d` | kept |
| Start (resume stopped) | `docker compose --profile "*" start` | `docker compose --env-file .env.staging --profile "*" start` | kept |
| Restart in place | `docker compose --profile "*" restart` | `docker compose --env-file .env.staging --profile "*" restart` | kept |
| Stop (keep containers) | `docker compose --profile "*" stop` | `docker compose --env-file .env.staging --profile "*" stop` | kept |
| Down (remove containers + network) | `docker compose --profile "*" down` | `docker compose --env-file .env.staging --profile "*" down` | kept |
| Down + volumes | `docker compose --profile "*" down -v` | `docker compose --env-file .env.staging --profile "*" down -v` | **destroyed** |

`stop` + `start` keeps the exact container state and is the fastest way to pause work. `up -d`
reconciles the definition (recreating containers whose image or env changed). `down` removes
containers and the network but leaves named volumes, so PostgreSQL, MinIO and Redis data survive;
only `-v` deletes them. After `down -v`, run `./scripts/bootstrap.ps1` (dev) or
`./scripts/staging.ps1` (staging) to recreate and seed.

### Desktop agent toolchain

Windows setup, install commands and verification are in `docs/DESKTOP_AGENT_SETUP.md`.
Check a machine with:

```powershell
./scripts/check-desktop-prereqs.ps1
```

### Stop everything without losing data

```powershell
docker compose --profile "*" stop
docker compose --env-file .env.staging --profile "*" stop
```

Restart everything with the matching `--profile "*" up -d` commands. Never add `-v` to a
stop/down command unless you intend to destroy PostgreSQL, MinIO and Redis data for that
environment.

### Refresh base images

`--build` alone reuses cached base layers. To pick up refreshed bases and rebuild:

```powershell
docker compose --profile "*" build --pull
docker compose --profile "*" up -d
```

For a fully clean rebuild: `docker compose --profile "*" build --no-cache --pull` before `up -d`.

Health after any change: `GET /healthz`, `GET /readyz`, `/metrics` on every service. Dev gateway
`:8000`, dev web `:3000`, Traefik dashboard `:8089`; staging gateway `:8100`, web `:3100`,
Traefik dashboard `:8189`.

### Port already in use

Compose fails before starting a service when a host port is taken, for example
`bind: Only one usage of each socket address ... :9090`. Find the owner and either stop it or
move NeatSprint:

```powershell
Get-NetTCPConnection -LocalPort 9090 -State Listen | Select-Object OwningProcess
Get-Process -Id <pid>
```

If the owner is unrelated software, change the matching variable in `.env` (or `.env.staging`):
`PROMETHEUS_PORT`, `GRAFANA_PORT`, `GATEWAY_HTTP_PORT`, `POSTGRES_PORT`, `WEB_PORT`, and so on.
Then rerun `docker compose up -d`. Do not stop host services you do not own.

## Service down

1. `docker compose ps` and `docker compose logs --tail=100 <service>`.
2. Check dependencies: Postgres (`pg_isready`), Redis (`redis-cli ping`), MinIO health.
3. Restart one service: `docker compose up -d <service>`.
4. If the database is unavailable, restore from backup (below) before restarting writers.
5. Confirm `/readyz` is `200` and the gateway route returns a normal response.

## High error rate

1. Identify the service from the alert labels and check `/metrics` for status classes.
2. Inspect structured logs; `request_id` is present on every problem response.
3. If a deploy caused it, roll back the image tag and re-run the smoke suite.
4. If a dependency is failing, check its health and recent latency before restarting.

## High latency

1. Check Postgres slow queries and connection counts.
2. Check Redis latency and stream consumer lag.
3. Confirm report/export jobs are not saturating CPU or MinIO.
4. Scale the affected service or reduce export concurrency.

## Gateway 5xx

1. Check Traefik logs and `traefik_service_requests_total` by service.
2. Verify ForwardAuth/IAM is reachable; a JWKS outage causes 5xx on protected routes.
3. Confirm upstream health; a 502 usually means the container is down or restarting.

## Database backup and restore

Full-database `pg_dump`/restore is the disaster-recovery rehearsal below. Nightly encrypted dumps
for staging/production are still planned (`IMP-BKP-01` in `services/neatsprint-docs/BACKUP_REHEARSAL.md`); tenant-scoped
archives (ADR-047) are the supported per-customer backup today.

```bash
# backup
docker compose exec -T postgres pg_dump -U neatsprint -Fc db_task > db_task.dump
# restore into a scratch database first
docker compose exec -T postgres createdb -U neatsprint db_task_restore
docker compose exec -T postgres pg_restore -U neatsprint -d db_task_restore < db_task.dump
```

The nightly platform job runs the same dump for all nine databases:
`python scripts/backup_platform.py` (host `pg_dump` and credentials from the environment) or
`python scripts/backup_platform.py --docker` on a Compose workstation. It keeps 14 dated copies and
uploads to `BACKUP_S3_BUCKET` when configured.

RTO target 2 h, RPO 24 h (MVP). Validate row counts and a login before switching traffic.
Screenshot blobs are deliberately excluded from backups.

### Tenant-scoped maintenance (provision, backup, restore, suspend, purge)

Full-database dumps cannot restore one tenant. Use the operator CLI (`scripts/tenant.py`), which
drives Core's internal endpoints (ADR-047, `services/neatsprint-docs/TENANT_LIFECYCLE.md`). See also
`docs/RUNBOOKS.md` for the incident side of suspension and purge.

**Prerequisites**: stack healthy; `BACKUP_PASSPHRASE` set in `.env` (never committed); `./backups`
exists and is writable by the Core container (`scripts/bootstrap.sh` creates it mode 777; on Linux
without the bootstrap script run `mkdir -p backups && chmod 777 backups`). Compose mounts it at
`/var/lib/neatsprint/backups`. The passphrase is required: without it, backup and restore refuse
with `409 backup_not_configured` rather than writing plaintext PII.

```bash
python scripts/tenant.py list
python scripts/tenant.py create --name "Acme" --slug acme --email owner@acme.com --password "..."
python scripts/tenant.py backup  --slug acme      # writes backups/acme-<UTC>.nsbk
python scripts/tenant.py suspend --slug acme      # blocks sign-in, revokes sessions
python scripts/tenant.py resume  --slug acme
python scripts/tenant.py purge   --slug acme --yes   # needs a suspended tenant
python scripts/tenant.py restore --file acme-20261212T101500Z.nsbk [--slug acme-2]
```

**Order matters**: always `backup` before `purge`. `purge` refuses an active tenant and writes an
immutable tombstone (slug hash, counts, archive name). `restore` reuses the archived tenant id and
refuses if that id exists or the slug is taken; it verifies the manifest checksums and per-service
row counts, then purges the whole tenant again on any failure.

**Verify the round trip** after changing lifecycle code, IAM suspension or a service's tenancy
endpoint:

```bash
python scripts/lifecycle_verify.py                  # or: make verify-tenant
python scripts/lifecycle_verify.py --report out.json --keep   # debug: leave tenant + archive
```

It provisions a `verify-*` tenant, populates every synchronous service, backs it up, suspends it,
purges it, restores the archive and asserts the counts, content and every cross-service link. It
removes the tenant and archive when it finishes. CI runs the same script in
`.github/workflows/lifecycle-verify.yml`. Suspension is fail-closed: if IAM refuses to revoke
sessions, `suspend` answers `502 session_revocation_failed` and the tenant stays active.

**Expected errors**

| Response | Meaning |
| :--- | :--- |
| `409 backup_not_configured` | `BACKUP_PASSPHRASE` is unset |
| `409 storage_not_configured` | object storage is missing, so blobs cannot be archived |
| `502 storage_failed` | listing, reading, uploading or deleting a tenant object failed |
| `409 tenant_exists` / `409 slug_taken` | restore target is occupied; purge first or pass `--slug` |
| `409 tenant_active` | suspend before purging |
| `409 confirmation_mismatch` | `?confirm=` must equal the tenant slug |
| `502 session_revocation_failed` | IAM refused the suspension's session revoke; tenant stays active |
| `422 validation_failed` | archive name is not a plain `*.nsbk` name |
| `502 backup_failed` / `restore_failed` / `purge_failed` | a service leg failed; `tenant_operations.error` names it |

**Coverage (v1)**: backup/restore covers all nine tenant-data services: Core, IAM, Team, Task,
Chat, Worklog, Monitoring (metadata), AI (documents and embeddings) and Reports (facts). It also
carries avatars, task attachments and generated exports from object storage; screenshot pixels are
never exported. Purge deletes the whole `tenant/{id}/` object prefix, screenshots included, then
removes the tenant rows and writes a tombstone. AI embeddings travel with the archive, so the
assistant works immediately after restore. Archive access is operator-only; archives contain
password hashes, so treat them as credential material and move them to encrypted storage outside
the repo. The status cache is positive-only, so a restored tenant signs in immediately; a suspension
takes effect on the next request because Core invalidates the cache.

## Nightly tenant backups

The scheduler (`infra/backup/neatsprint-backup.timer`, 18:30 UTC) runs two commands; Kubernetes uses
the same commands in a `CronJob`:

```bash
python scripts/backup_platform.py --report /var/lib/neatsprint/platform-backup.json
python scripts/backup_all.py --report /var/lib/neatsprint/tenant-backup.json
```

`backup_all.py` backs up every `ACTIVE`/`SUSPENDED` tenant with concurrency 2, retries once, and then
calls the retention endpoint. It keeps the newest archive per tenant and deletes older copies past
`BACKUP_RETENTION_DAYS` (default 14) from `BACKUP_DIR` and S3, including archives of purged tenants.
The report lists each tenant, archive name, row counts and duration. `make backup` runs it locally.
NSBK archives are client-side encrypted. Platform dumps rely on the bucket: set
`BACKUP_S3_SSE=AES256` (or `aws:kms`) in managed S3 and keep the bucket private.

Useful operator commands:

```bash
python scripts/tenant.py backups --slug acme           # list archives, S3 keys, pruned marks
python scripts/tenant.py prune --yes                    # apply retention now
python scripts/tenant.py delete-backup --operation <id> --yes   # early deletion
```

**Failure handling**:

1. Read the JSON report and the `tenant_operations` row; `detail.counts` shows which service was
   reached and `error` names the leg.
2. Fix the cause (storage, passphrase, service health) and rerun `backup_all.py --tenant <slug>`.
   A failed run never deletes the last good archive.
3. A stale or failed backup raises `TenantBackupFailed` / `TenantBackupStale` in Prometheus. Check
   `neatsprint_tenant_backup_runs_total` and the last-success gauge on `/metrics`.

**Restoring an archive that only lives in S3**: download
`BACKUP_S3_PREFIX/<tenant-id>/<artifact>` into `backups/` (the object name is in
`GET /internal/tenants/{id}/backups` or `tenant.py backups`), then run `tenant.py restore --file`.
The restore path only reads `BACKUP_DIR`.

The weekly restore drill (`infra/backup/neatsprint-restore-drill.timer`) runs
`scripts/lifecycle_verify.py`: it provisions a disposable `verify-*` tenant, backs it up, suspends,
purges, restores and checks counts, blobs, login and cross-service links. It never touches a customer
tenant and leaves no rows or archive behind.


## Screenshot deletion incident

1. Verify the row is `DELETED` and `storage_key IS NULL`.
2. Confirm the object is absent from the bucket and the `deletion_audit` row exists.
3. Check `screenshot_views` for unexpected manager access.
4. If a blob survives, delete it manually, record the incident and open a P1.

## Secret and key rotation

1. JWT signing keys rotate every 90 days with overlapping JWKS (`infra/keys` locally, KMS in
   production).
2. Rotate `MONITORING_ENCRYPTION_KEY` only with a migration plan: existing objects need the old
   key to decrypt. Rewrap data keys before removing the old key.
3. Rotate `BOOTSTRAP_TOKEN` after bootstrap/seed operations and restart services.
4. Rotate Postgres, MinIO and SMTP credentials in the secret manager; never in git.
5. Re-run the cross-tenant probe and smoke suite after rotation.

## Incident and on-call

- Severity: P1 data exposure / privacy breach; P2 outage; P3 degraded feature.
- P1: contain, preserve audit logs, notify the tenant admin within 24 h, post-incident review
  within 5 days.
- P2: acknowledge within 15 min, update every 30 min.
- Every incident gets a timeline, root cause, and a regression test or runbook update.

## Release and rollback

1. Merge to `main`; CI builds and scans images.
2. Tag `vX.Y.Z`; publish release notes and images to GHCR.
3. Deploy to staging, run smoke + cross-tenant probe, then production.
4. Rollback = redeploy the previous image tag; database migrations are forward-only, so never
   roll back a schema without a reviewed down plan.

## Outbox / event lag

1. Check Redis stream length and consumer group pending counts.
2. Confirm the relay task is running in each producing service.
3. If a consumer is stuck, restart it; processed-event and source-event idempotency make replay
   safe.
4. Reports backfill: `python -m neatsprint_reports.backfill --tenant <id>`.

## Upload malware scanning

ClamAV is optional and runs under the `security` profile:

```bash
CLAMAV_HOST=clamav docker compose --profile security up -d clamav
docker compose up -d neatsprint-task neatsprint-monitoring
```

Task and Monitoring call `clamd` INSTREAM on confirm/upload. If the scanner is configured but
unreachable, uploads fail closed with `503 dependency_unavailable`. The first start downloads the
virus database and can take several minutes; wait for the healthcheck.

If the container stays unhealthy right after the first `freshclam` update, restart it:
`docker compose restart clamav`. The database is already on disk, so it comes up in seconds.

Test with the EICAR sample in a scratch file (never commit it): the upload must return
`422 malware_detected` and the blob must be removed. Verified 2026-11-24: EICAR →
`422 malware_detected`; with `clamav` stopped → `503 dependency_unavailable` (fail closed).

## SBOM and vulnerability scan

The release workflow generates an SPDX SBOM per image and runs Trivy at HIGH/CRITICAL with
`ignore-unfixed: true`. Locally, the Docker daemon is not mounted inside the Trivy container, so
save the image and scan the archive:

```bash
docker save neatsprint-neatsprint-web:latest -o /tmp/web.tar
docker run --rm -v /tmp:/work -v trivy-cache:/root/.cache/trivy \
  aquasec/trivy:0.69.3 image --input /work/web.tar \
  --severity HIGH,CRITICAL --ignore-unfixed --scanners vuln
```

Use Trivy **0.69.3 or earlier**; v0.69.4 was compromised upstream. Pin `trivy-action` to `0.35.0`
or a safe SHA. Latest result and SBOM artefacts: `docs/SBOM.md` and `docs/sbom/`.

## Cloud staging deploy and smoke

The cloud/VPS staging environment is a single host running the Compose stack (or a single-node
k8s cluster once Helm lands), with managed PostgreSQL/Redis/S3 and no production data. For the
local staging profile beside dev, use the lifecycle section above instead.

1. Pin the release: checkout the platform tag and `git submodule update --init --recursive`.
2. Create the host env file (for example `.env.staging`) from `.env.staging.example` and set
   production secrets, `COMPOSE_PROJECT_NAME`, `NEXT_PUBLIC_API_BASE_URL`, and TLS/domain values.
   Never commit it.
3. `docker compose --env-file .env.staging pull && docker compose --env-file .env.staging up -d`
   (images come from GHCR; do not build on the VM).
4. Wait for `/ping` and every `/healthz`, then run:

```bash
BASE_URL=https://staging.example/api/v1 \
WEB_URL=https://staging.example \
SMOKE_EMAIL=smoke@example.com SMOKE_PASSWORD=... \
python scripts/smoke/staging_smoke.py
```

5. Run the Playwright critical journeys and record the result in `services/neatsprint-docs/UAT.md`.
6. Roll back by redeploying the previous image tag; migrations are expand/contract.

## Certificate expiry

The local stack is HTTP. Production terminates TLS at the ingress/ACME; alert on
`probe_ssl_earliest_cert_expiry` and renew 30 days before expiry.

## Neat AI is missing a project, sprint or item

1. Confirm the record still exists and is indexed:
   `select source, source_id, title from ai_documents where tenant_id='<id>' order by updated_at desc;`
2. Rebuild the task-side documents for that tenant:
   ```bash
   curl -X POST "$TASK_INTERNAL_URL/internal/ai/reindex?tenant_id=<tenant-id>" \
     -H "X-Service-Token: $BOOTSTRAP_TOKEN"
   ```
   The endpoint re-pushes every project and sprint; unchanged documents are skipped by content
   hash. Sprint documents include the project name since 2026-12-15, which is what lets
   "the sprint in <project>" retrieve the sprint itself; existing rows need this one-shot reindex.
3. Ask again and check the **sources** in the answer. The active sprint should now be in the top
   citations. If it is not, run `/api/v1/ai/search` with the same question to see the ranking; a
   very low score means the question and the indexed text use different names.

The assistant only sends the top `AI_SEARCH_LIMIT` sources (default 8; the local `.env` uses 5) to
the model, so a record ranked below that never reaches it even though it is indexed.

## Desktop agent window is blank after Show NeatSprint

1. Update/rebuild the agent. Since 2026-12-16 hide-to-tray calls WebView2
   `SetIsVisible(false)` and restores with `SetIsVisible(true)` plus
   `NotifyParentWindowPositionChanged`; on Windows the window is minimized off the taskbar instead
   of hidden so `unminimize` restores it reliably. The in-app **Hide to tray** button now calls the
   same Rust `hide_to_tray` command as the tray and close button.
2. Check the transparency log (`%APPDATA%\NeatSprint\transparency.log`) for a restart or crash; the
   window should keep its page state across hide/show.
3. If the window still paints blank, confirm `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` is not setting
   unusual browser flags, and capture the WebView2 version plus whether the timer was idle.

## Required Improvements (Post-v1.0.2 Review)

- [ ] **IMP-RNB-01**: Add a named Docker volume for `/var/lib/clamav` so ClamAV signature databases
  persist across container recreation and avoid the multi-minute first-boot `freshclam` download.
- [ ] **IMP-RNB-02**: Document the automated KMS data-key re-wrap script (`neatsprint_monitoring`
  key rotation CLI) referenced in **Secret and key rotation** step 2.
- [ ] **IMP-RNB-03**: Populate the concrete on-call contact tree and escalation channels in
  **Incident and on-call** before onboarding external tenants (`SECURITY.md` §16).
