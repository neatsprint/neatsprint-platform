# NeatSprint — Data Model

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando · **Author**: OpenCade (AI)
> **Supersedes**: `documents/step6-er-diagrams.md`, `documents/step7-neatsprint-database-schemas.md`
> **Related**: `ARCHITECTURE.md` §11, `SECURITY.md` §4, `API_SPEC.md`

---

## 1. Conventions

| Rule | Detail |
| :--- | :--- |
| Engine | PostgreSQL 16 |
| Isolation | One **logical database per service**: `db_iam`, `db_core`, `db_task`, `db_team`, `db_worklog`, `db_monitoring`, `db_reports`, `db_chat`, `db_ai` |
| Primary keys | `uuid` **UUIDv7** named `id` |
| Naming | `snake_case`, singular table names are **not** used — tables are plural (`users`, `backlog_items`) |
| Tenant scope | `tenant_id uuid NOT NULL` on every tenant-owned table, indexed |
| Audit columns | `created_at timestamptz NOT NULL DEFAULT now()`, `updated_at timestamptz NOT NULL`, `created_by uuid`, `updated_by uuid` |
| Soft delete | `deleted_at timestamptz NULL` (user-facing entities only) |
| Cross-service refs | Store the UUID, **no FK**, plus a comment naming the owner service |
| Timestamps | `timestamptz`, always UTC |
| Money | `numeric(14,2)` with currency code; not used in MVP |
| Enums | Native Postgres enums are avoided; use `varchar` + `check` constraint + app enum, so migrations stay simple |
| JSON | `jsonb` for flexible payloads only (settings, metadata, audit diffs) |
| Indexes | Every FK/logical ref used in filters; every tenant-scoped list uses `(tenant_id, <sort>)` |
| Migrations | Alembic, forward-only, one migration per logical change, reviewed |
| Text search | `pg_trgm` for item title search in MVP; `tsvector` optional later |

### 1.1 Standard column block

```sql
id          uuid PRIMARY KEY,
tenant_id   uuid NOT NULL,
-- ... domain columns ...
created_at  timestamptz NOT NULL DEFAULT now(),
created_by  uuid,
updated_at  timestamptz NOT NULL DEFAULT now(),
updated_by  uuid,
deleted_at  timestamptz
```

---

## 2. Identity Service — `db_iam`

### 2.1 Tables

```mermaid
erDiagram
    USERS ||--o| USER_CREDENTIALS : has
    USERS ||--o| USER_MFA : enrols
    USERS ||--o{ SOCIAL_ACCOUNTS : links
    USERS ||--o{ SESSIONS : opens
    USERS ||--o{ USER_ROLES : holds
    USERS ||--o{ PUSH_TOKENS : registers
    ROLES ||--o{ USER_ROLES : granted
    ROLES ||--o{ ROLE_PERMISSIONS : contains
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : in
    USERS ||--o{ INVITATIONS : sends
    USERS ||--o{ API_KEYS : owns
    WEBHOOK_ENDPOINTS ||--o{ WEBHOOK_DELIVERIES : delivers
    USERS ||--o{ AUDIT_LOG : acts
```

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `users` | `tenant_id`, `email citext`, `full_name`, `avatar_url`, `job_title`, `timezone`, `locale`, `status` | **Globally unique `email`** (ADR-012) — one account per tenant; status: `INVITED`, `ACTIVE`, `DISABLED`; `full_name` is canonical and `first_name`/`last_name` are derived for self-service profile edits (first word + remainder) |
| `user_credentials` | `user_id` PK/FK, `password_hash`, `password_updated_at`, `must_change` | Argon2id; 1:1 |
| `user_mfa` | `user_id` PK/FK, `tenant_id`, `secret_ciphertext bytea`, `secret_nonce bytea`, `confirmed_at`, `last_used_step bigint`, `recovery_hashes text[]` | account-level TOTP (FR-IAM-10/`IMP-T22`); AES-256-GCM secret, Argon2 recovery hashes, step replay guard; RLS |
| `social_accounts` | `user_id`, `provider` (`google`, `github`, `microsoft`), `provider_subject`, `email_at_provider` | `UNIQUE (provider, provider_subject)` |
| `sessions` | `user_id`, `device_id`, `refresh_token_hash`, `family_id`, `ip`, `user_agent`, `expires_at`, `revoked_at`, `revoke_reason` | rotation + reuse detection |
| `invitations` | `tenant_id`, `email`, `token_hash`, `invited_by`, `role_ids uuid[]`, `team_ids uuid[]`, `expires_at`, `accepted_at`, `revoked_at` | single-use; resend reuses row with new token |
| `roles` | `tenant_id`, `code`, `name`, `description`, `is_system`, `base_role_code` | system roles: `OWNER/ADMIN/MANAGER/LEAD/MEMBER/VIEWER` |
| `permissions` | `code`, `domain`, `resource`, `action`, `description` | global catalogue, not tenant-scoped |
| `role_permissions` | `role_id`, `permission_code` | PK pair |
| `user_roles` | `user_id`, `role_id`, `assigned_by`, `assigned_at` | PK pair |
| `push_tokens` | `tenant_id`, `user_id`, `token`, `provider` (`FCM`/`APNS`/`WEB`), `platform`, `device_name`, `last_seen_at` | push destinations (`P2-T07`); `UNIQUE (user_id, token)`; the bearer token is never returned |
| `notification_preferences` | `tenant_id`, `user_id`, `type`, `in_app`, `email`, `updated_at`; PK `(user_id, type)` | per-user overrides (`P2-T17`); missing rows use catalogue defaults; RLS |
| `api_keys` | `tenant_id`, `owner_id`, `name`, `key_hash`, `prefix`, `scopes text[]`, `last_used_at`, `expires_at`, `revoked_at` | public API keys (`P2-T14`); SHA-256 hash only, `UNIQUE (key_hash)`, plaintext shown once |
| `webhook_endpoints` | `tenant_id`, `name`, `url`, `description`, `event_types text[]`, `secret_ciphertext bytea`, `secret_nonce bytea`, `active` | outbound webhooks (`P2-T14`); HMAC secret sealed with AES-256-GCM and shown once |
| `webhook_deliveries` | `tenant_id`, `endpoint_id`, `event_id`, `event_type`, `payload jsonb`, `status`, `attempts`, `next_attempt_at`, `response_status`, `last_error`, `delivered_at` | `UNIQUE (endpoint_id, event_id)`; retry log for outbound delivery |
| `audit_log` | `tenant_id`, `actor_id`, `actor_type`, `action`, `target_type`, `target_id`, `before jsonb`, `after jsonb`, `diff_hash`, `ip`, `user_agent`, `request_id` | append-only, partitioned monthly |
| `erasure_requests` | `tenant_id`, `user_id`, `status` (`PENDING`/`RUNNING`/`COMPLETED`/`FAILED`), `requested_at`, `started_at`, `completed_at`, `detail` | self-service GDPR erasure job (`IMP-T10`) |

### 2.2 Constraints & indexes

```sql
-- users: email is globally unique so login is unambiguous (ADR-012)
CREATE UNIQUE INDEX ux_users_email ON users (email) WHERE deleted_at IS NULL;
CREATE INDEX ix_users_tenant_status ON users (tenant_id, status);

-- sessions
CREATE UNIQUE INDEX ux_sessions_refresh_hash ON sessions (refresh_token_hash);
CREATE INDEX ix_sessions_user_active ON sessions (user_id) WHERE revoked_at IS NULL;

-- roles
CREATE UNIQUE INDEX ux_roles_tenant_code ON roles (tenant_id, code);

-- invitations
CREATE UNIQUE INDEX ux_invitations_token ON invitations (token_hash);
CREATE INDEX ix_invitations_tenant_pending ON invitations (tenant_id, expires_at)
  WHERE accepted_at IS NULL AND revoked_at IS NULL;

-- audit append-only
CREATE OR REPLACE FUNCTION forbid_audit_mutation() RETURNS trigger AS $$
BEGIN RAISE EXCEPTION 'audit_log is append-only'; END $$ LANGUAGE plpgsql;
CREATE TRIGGER trg_audit_no_update BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION forbid_audit_mutation();
```

`email` uses the `citext` extension (case-insensitive).

---

## 3. Core Platform — `db_core`

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `plans` | `code`, `name`, `max_users`, `max_projects`, `screenshot_retention_days`, `features jsonb` | `FREE`, `TEAM`, `BUSINESS`, `ENTERPRISE` |
| `tenants` | `name`, `slug`, `plan_code`, `status`, `trial_ends_at`, `closed_at` | `UNIQUE (slug)`; status `TRIAL/ACTIVE/SUSPENDED/CLOSED` |
| `tenant_settings` | `tenant_id` PK, `timezone`, `date_format`, `week_start`, `locale`, `screenshot_interval_min`, `screenshot_interval_max`, `privacy_window_hours`, `retention_days`, `aggregation_threshold`, `domain_auto_join`, `allow_time_without_sprint`, `idle_threshold_minutes`, `min_agent_version`, `enforce_agent_version`, `require_managed_devices` | 1:1 with tenant; `min_agent_version` nullable/off by default, `enforce_agent_version` false/log-only by default, `require_managed_devices` false/optional by default (ADR-049, ADR-050) |
| `applications` | `code`, `name`, `description`, `is_global` | `TASK_MGMT`, `MONITORING`, `REPORTS`, `CHAT`, `AI_ASSISTANT` |
| `application_features` | `application_code`, `feature_code`, `name` | catalogue |
| `tenant_applications` | `tenant_id`, `application_code`, `enabled`, `enabled_at`, `disabled_at` | PK `(tenant_id, application_code)` |
| `tenant_operations` | `id`, `tenant_id`, `kind`, `status`, `step`, `detail jsonb`, `error`, `artifact`, `requested_by`, `created_at`, `finished_at` | one row per BACKUP/RESTORE/PURGE run (ADR-047); operator-only, no RLS policy needed |
| `tenant_tombstones` | `id`, `tenant_id`, `slug_hash`, `purged_at`, `counts jsonb`, `artifact`, `requested_by` | immutable record written by purge; `tenant_id` deliberately survives the tenant row |

Indexes: `ix_tenants_status`, `ux_tenant_apps_pk` (composite PK), `ix_tenant_operations_tenant` (`tenant_id`, `created_at`).

---

## 4. Task Service — `db_task`

```mermaid
erDiagram
    PROJECTS ||--o{ PROJECT_TEAMS : involves
    PROJECTS ||--o{ BACKLOG_ITEMS : contains
    PROJECTS ||--o{ SPRINTS : plans
    SPRINTS ||--o{ SPRINT_ITEMS : commits
    BACKLOG_ITEMS ||--o{ SPRINT_ITEMS : included_in
    BACKLOG_ITEMS ||--o{ ITEM_COMMENTS : has
    BACKLOG_ITEMS ||--o{ ITEM_HISTORY : changed
    BACKLOG_ITEMS ||--o{ ITEM_ATTACHMENTS : has
    BACKLOG_ITEMS ||--o{ ITEM_LINKS : linked
    PROJECTS ||--o{ GITHUB_REPOSITORIES : integrates
```

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `projects` | `tenant_id`, `key`, `name`, `description`, `status`, `start_date`, `end_date`, `created_by` | `UNIQUE (tenant_id, key)`; key `[A-Z][A-Z0-9]{1,9}` |
| `project_teams` | `project_id`, `team_id` | logical ref to Team service |
| `backlog_items` | `tenant_id`, `project_id`, `key`, `sequence int`, `type`, `title`, `description`, `status`, `priority`, `estimate_points numeric(6,2)`, `assignee_id`, `sprint_id`, `rank text`, `due_date`, `reporter_id`, `labels text[]`, `version int`, `completed_at` | `UNIQUE (project_id, sequence)`; `UNIQUE (project_id, key)`; `version` backs `ETag`/`If-Match` |
| `item_comments` | `tenant_id`, `item_id`, `author_id`, `body`, `edited_at`, `mentioned_user_ids uuid[]` | soft delete |
| `item_history` | `item_id`, `actor_id`, `field`, `from_value`, `to_value`, `reason`, `created_at` | append-only by convention |
| `item_attachments` | `tenant_id`, `item_id`, `file_name`, `content_type`, `size_bytes`, `storage_key`, `checksum`, `uploaded_by` | storage in object store |
| `sprints` | `tenant_id`, `project_id`, `name`, `goal`, `state`, `start_date`, `end_date`, `started_at`, `completed_at`, `snapshot_points numeric`, `snapshot_hours numeric` | partial unique: one `ACTIVE` per project |
| `sprint_items` | `sprint_id`, `item_id`, `committed_points`, `added_at`, `removed_at` | history of scope changes |
| `github_repositories` | `tenant_id`, `project_id`, `repository`, `webhook_secret_ciphertext`, `webhook_secret_nonce`, `auto_done_on_merge` | `UNIQUE (tenant_id, repository)`; secret sealed with AES-256-GCM (`P2-T12`) |
| `item_links` | `tenant_id`, `item_id`, `kind` (`COMMIT`/`PR`), `external_id`, `title`, `url`, `state` (`COMMIT`/`OPEN`/`MERGED`/`CLOSED`), `author` | `UNIQUE (item_id, kind, external_id)`; GitHub commits/PRs linked by item key (`P2-T12`) |

### 4.1 Example DDL

```sql
CREATE TABLE backlog_items (
  id               uuid PRIMARY KEY,
  tenant_id        uuid NOT NULL,
  project_id       uuid NOT NULL REFERENCES projects(id),
  key              text NOT NULL,
  sequence         integer NOT NULL,
  type             varchar(16) NOT NULL CHECK (type IN ('TASK','STORY','BUG','SUGGESTION')),
  title            text NOT NULL CHECK (length(title) BETWEEN 1 AND 240),
  description      text,
  status           varchar(16) NOT NULL DEFAULT 'TODO'
                     CHECK (status IN ('TODO','IN_PROGRESS','IN_REVIEW','DONE','BLOCKED')),
  priority         varchar(8)  NOT NULL DEFAULT 'MEDIUM'
                     CHECK (priority IN ('LOW','MEDIUM','HIGH','URGENT')),
  estimate_points  numeric(6,2) CHECK (estimate_points IS NULL OR estimate_points >= 0),
  assignee_id      uuid,            -- logical ref: IAM.users
  sprint_id        uuid REFERENCES sprints(id),
  rank             text NOT NULL,   -- lexicographic ordering key
  due_date         date,
  reporter_id      uuid NOT NULL,
  labels           text[] NOT NULL DEFAULT '{}',
  version          integer NOT NULL DEFAULT 1,  -- optimistic concurrency (ETag)
  completed_at     timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       uuid,
  updated_at       timestamptz NOT NULL DEFAULT now(),
  updated_by       uuid,
  deleted_at       timestamptz,
  CONSTRAINT ux_item_project_sequence UNIQUE (project_id, sequence),
  CONSTRAINT ux_item_project_key UNIQUE (project_id, key)
);

CREATE INDEX ix_items_board ON backlog_items (tenant_id, project_id, sprint_id, status, rank)
  WHERE deleted_at IS NULL;
CREATE INDEX ix_items_assignee ON backlog_items (tenant_id, assignee_id)
  WHERE deleted_at IS NULL AND status <> 'DONE';
CREATE INDEX ix_items_title_trgm ON backlog_items USING gin (title gin_trgm_ops);

CREATE UNIQUE INDEX ux_one_active_sprint ON sprints (project_id)
  WHERE state = 'ACTIVE';
```

**Item key** is generated as `project.key || '-' || sequence`; sequence allocation uses an
`UPDATE projects SET next_item_sequence = next_item_sequence + 1 RETURNING` inside the same
transaction to stay concurrency-safe.

---

## 5. Team Service — `db_team`

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `teams` | `tenant_id`, `name`, `description`, `lead_id`, `is_archived` | `UNIQUE (tenant_id, name)` |
| `team_members` | `team_id`, `user_id`, `role_in_team` (`LEAD`/`MEMBER`), `joined_at` | PK `(team_id, user_id)` |

Project-team mapping is owned by Task (`project_teams`) to avoid a bidirectional dependency; Team
emits membership events which Task uses to invalidate access caches.

```sql
CREATE UNIQUE INDEX ux_team_member ON team_members (team_id, user_id);
CREATE INDEX ix_team_members_user ON team_members (user_id);
```

---

## 6. Worklog Service — `db_worklog`

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `work_sessions` | `tenant_id`, `user_id`, `item_id`, `project_id`, `sprint_id`, `device_id`, `state`, `started_at`, `ended_at`, `last_heartbeat_at`, `monotonic_elapsed_seconds`, `client_clock_skew_ms`, `comment` | one open session per user (partial unique) |
| `time_entries` | `tenant_id`, `session_id`, `user_id`, `item_id`, `project_id`, `sprint_id`, `started_at`, `ended_at`, `duration_seconds`, `source` (`TIMER`/`MANUAL`/`IMPORT`), `comment`, `client_id`, `sync_status`, `verification_state` (`VERIFIED`/`UNVERIFIED`), `verification_reasons` (JSONB codes) | partitioned by month on `started_at`; legacy rows backfilled `UNVERIFIED`/`LEGACY` (ADR-049) |
| `idle_segments` | `tenant_id`, `entry_id`, `session_id`, `started_at`, `ended_at`, `idle_seconds`, `resolution` (`AUTO`), `comment`, `note`, `review_state` (`PENDING`/`APPROVED`/`REJECTED`), `reviewed_by`, `reviewed_at` | one row per idle period; `entry_id` links it to its `time_entries` row (ADR-025) |

```sql
CREATE UNIQUE INDEX ux_open_session_per_user ON work_sessions (tenant_id, user_id)
  WHERE state IN ('RUNNING','PAUSED');
CREATE UNIQUE INDEX ux_time_entry_client ON time_entries (tenant_id, client_id);
-- ADR-025: at most one auto segment per entry/start; legacy session-only rows are exempt.
CREATE UNIQUE INDEX ux_idle_entry_auto ON idle_segments
  (tenant_id, entry_id, started_at, ended_at)
  WHERE entry_id IS NOT NULL AND resolution = 'AUTO';
CREATE INDEX ix_idle_entry ON idle_segments (tenant_id, entry_id, started_at);
-- Entry-linked segments are always positive; legacy session-only rows are left untouched.
ALTER TABLE idle_segments ADD CONSTRAINT ck_idle_review_state
  CHECK (review_state IN ('PENDING','APPROVED','REJECTED'));
ALTER TABLE idle_segments ADD CONSTRAINT ck_idle_positive
  CHECK (entry_id IS NULL OR idle_seconds > 0);
-- No FK on entry_id: time_entries is RANGE-partitioned, so its key is (id, started_at)
-- and a single-column FK target does not exist. The application and ix_idle_entry enforce it.
```

`review_state` defaults to `PENDING`; only `APPROVED` segments count toward `effective_seconds`
(`max(0, duration − Σ idle where state != APPROVED)`). The owner edits `note` while the segment is
`PENDING` or `REJECTED`; once `APPROVED` the note is frozen (`409 idle_note_locked` on edit) until
a supervisor resets it to `PENDING`. A supervisor with `work:idle:review` sets
`review_state`/`reviewed_by`/`reviewed_at`. Entries that predate ADR-025 (only totals) are
materialised as one synthetic PENDING segment at read time.

`client_id` is the client-generated UUIDv7 — the idempotency key for offline sync.
`time_entries` is declaratively partitioned monthly; a maintenance job pre-creates the next three
partitions.

---

## 7. Monitoring Service — `db_monitoring`

| Table | Key columns | Notes |
| :--- | :--- | :--- |
| `devices` | `tenant_id`, `user_id`, `name`, `platform`, `public_key`, `fingerprint_hash`, `status`, `last_seen_at`, `revoked_at`, `wipe_requested_at`, `agent_version`, `last_heartbeat_at`, `policy_state`, `policy_checked_at`, `trust_level` (`STANDARD`/`MANAGED`) | key pair, not hardware serials; version/policy observability and administrative trust tier (ADR-049; MANAGED is admin-approved via IMP-AGT-06/ADR-050, not hardware attestation; `ATTESTED` reserved) |
| `monitoring_sessions` | `tenant_id`, `user_id`, `work_session_id`, `device_id`, `started_at`, `ended_at`, `state` | mirrors the work session |
| `screenshots` | `tenant_id`, `session_id`, `user_id`, `device_id`, `captured_at`, `storage_key`, `kms_key_id`, `content_hash`, `size_bytes`, `width`, `height`, `display_index`, `state`, `visible_after`, `deleted_by_user`, `deleted_at`, `deleted_by`, `retention_expires_at`, `verification_state` (`VERIFIED`/`LEGACY_UNVERIFIED`), `lease_id`, `slot_index`, `client_capture_id` | partitioned weekly on `captured_at`; legacy rows are `LEGACY_UNVERIFIED` |
| `capture_leases` | `tenant_id`, `user_id`, `device_id`, `seed`, `issued_at`, `expires_at`, `min_interval_seconds`, `max_interval_seconds`, `max_slots`, `status`, `closed_at`, `chain_head_hash`, `receipt_count`, `reconciled_at` | one ACTIVE lease per device; schedule derived from `seed`; reconciled once closed/expired (ADR-049) |
| `capture_receipts` | `tenant_id`, `lease_id`, `user_id`, `device_id`, `slot_index`, `client_capture_id`, `screenshot_id`, `captured_at`, `content_hash`, `prev_hash`, `receipt_hash`, `signature` | signed metadata-only chain; one receipt per lease slot and client capture id |
| `capture_deletions` | `tenant_id`, `lease_id`, `user_id`, `device_id`, `slot_index`, `client_id`, `screenshot_id`, `slot_time`, `deleted_at`, `request_source` (`AGENT`/`WEB`), `signature`, `blob_confirmed_deleted`, `embedding_confirmed_deleted` | tombstone written by signed deletion intent or web delete, even before upload; one per lease slot |
| `capture_gaps` | `tenant_id`, `lease_id`, `user_id`, `device_id`, `slot_index`, `slot_time`, `reason` (`MISSING_CAPTURE`) | expected slots with neither receipt nor deletion intent after lease reconciliation; metadata only |
| `activity_heartbeats` | `tenant_id`, `session_id`, `user_id`, `recorded_at`, `active_seconds`, `idle_seconds`, `device_state` | no content, aggregate only |
| `deletion_audit` | `screenshot_id`, `tenant_id`, `user_id`, `deleted_at`, `request_source` (`AGENT`/`WEB`), `blob_confirmed_deleted`, `embedding_confirmed_deleted` | pairs with IAM audit |

```sql
CREATE INDEX ix_shots_owner_pending ON screenshots (tenant_id, user_id, state, captured_at DESC);
CREATE INDEX ix_shots_manager ON screenshots (tenant_id, state, visible_after, captured_at DESC);
CREATE UNIQUE INDEX ux_shots_hash_per_session ON screenshots (session_id, content_hash);

-- Tombstone invariant: a deleted screenshot never has a storage key
ALTER TABLE screenshots ADD CONSTRAINT ck_deleted_has_no_blob
  CHECK (deleted_by_user = false OR storage_key IS NULL);
```

States: `PENDING`, `VISIBLE`, `DELETED`, `EXPIRED`. `DELETED`/`EXPIRED` keep the row as a
tombstone until retention policy removes it (tombstones survive longer than blobs and are the
audit trail).

---

## 8. Reports Service — `db_reports`

Read model only; no source-of-truth tables.

| Table | Key columns | Purpose |
| :--- | :--- | :--- |
| `report_time_facts` | `entry_id` PK, `tenant_id`, `user_id`, `project_id`, `item_id`, `started_at`, `duration_seconds`, `effective_seconds`, `source`, `verification_state`, `verification_reasons`, `updated_at` | one row per entry; `effective_seconds` follows ADR-025 (pending/rejected idle excluded, approved idle counted); verification follows ADR-049 |
| `report_item_facts` | `tenant_id`, `date`, `project_id`, `sprint_id`, `status_from`, `status_to`, `count`, `points` | completion/flow |
| `report_sprint_snapshots` | `tenant_id`, `sprint_id`, `date`, `scope_points`, `remaining_points`, `completed_points`, `scope_items` | burndown/velocity |
| `report_monitor_facts` | `tenant_id`, `date`, `user_id`, `team_id`, `session_count`, `active_seconds`, `idle_seconds`, `captures`, `deletions` | monitoring summary |
| `projection_checkpoints` | `stream`, `consumer`, `last_event_id`, `updated_at` | replay/lag |
| `export_jobs` | `tenant_id`, `type`, `format`, `filters jsonb`, `state`, `storage_key`, `expires_at`, `error` | exports |

Indexes are `(tenant_id, started_at)` plus the primary filter dimension. Enough to serve
dashboards; report queries never touch operational databases. The time report sums
`effective_seconds` and returns `tracked_seconds` (`duration_seconds`) alongside it.

---

## 9. Chat Service - `db_chat` (Phase 2, ADR-030)

| Table | Key columns |
| :--- | :--- |
| `chat_channels` | `tenant_id`, `team_id`, `project_id`, `name`, `description`, `type` (`TEAM`/`PROJECT`), `archived_at`, `standup_enabled`, `standup_time` (UTC `TIME`), `standup_prompt`, `standup_last_posted_on` (date); `UNIQUE (tenant_id, team_id, name)` |
| `chat_messages` | `tenant_id`, `channel_id`, `author_id` (null for system messages), `body`, `mentions uuid[]`, `edited_at`, `deleted_at`, `client_id`, `system`; `UNIQUE (channel_id, client_id)` for idempotency |
| `chat_reads` | `tenant_id`, `channel_id`, `user_id`, `last_read_message_id`, `updated_at`; PK `(channel_id, user_id)` |
| `chat_message_reports` | `tenant_id`, `channel_id`, `message_id`, `reporter_id`, `reason` (`SPAM`/`ABUSE`/`OFF_TOPIC`/`OTHER`), `detail`, `status` (`OPEN`/`RESOLVED`/`DISMISSED`), `resolved_by`, `resolved_at`, `resolution_note`; `UNIQUE (message_id, reporter_id)` |

Membership is not stored here: it is read from the Team service and cached for 30 seconds. Messages
are soft-deleted (tombstone keeps the row for moderation and reads). Reports are moderator-only,
idempotent per reporter, and retained with the tombstone after resolution. `standup_last_posted_on`
is the per-channel daily claim that dedupes the reminder across replicas. Partition
`chat_messages` by hash on `channel_id` once volume warrants. All four tables carry tenant RLS.

---

## 10. AI Service — `db_ai` (Phase 3)

| Table | Key columns |
| :--- | :--- |
| `ai_conversations` | `tenant_id`, `user_id`, `title`, `created_at` |
| `ai_messages` | `conversation_id`, `role` (`USER`/`ASSISTANT`/`TOOL`), `content`, `tool_calls jsonb`, `tokens_in`, `tokens_out` |
| `ai_summaries` | `tenant_id`, `subject_type`, `subject_id`, `period_start`, `period_end`, `summary`, `model`, `created_at` |
| `ai_documents` | `tenant_id`, `source_type`, `source_id`, `content`, `content_hash`, `deleted_at` |
| `ai_embeddings` | `tenant_id`, `document_id`, `embedding vector(1536)`, `model` | `pgvector`; cascade delete with document |
| `ai_audit_log` | `tenant_id`, `user_id`, `prompt`, `tool_calls jsonb`, `source_refs jsonb`, `response`, `model`, `tokens`, `latency_ms`, `created_at` |

Deletion rule: when a source is deleted (screenshot, item, comment), delete `ai_documents` and
`ai_embeddings` rows in the same job that removes the source; the AI must never cite a dead id.

---

## 11. Cross-Service Reference Map

| From (table.column) | To (service.table) | Validated by |
| :--- | :--- | :--- |
| Task `backlog_items.assignee_id` | IAM `users.id` | IAM users API (batch) + team eligibility via Team API |
| Task `project_teams.team_id` | Team `teams.id` | Team API |
| Team `team_members.user_id` | IAM `users.id` | IAM users API |
| Worklog `time_entries.item_id` | Task `backlog_items.id` | Task API (existence + project) |
| Monitoring `screenshots.session_id` | Monitoring `monitoring_sessions.id` | local FK |
| Monitoring `monitoring_sessions.work_session_id` | Worklog `work_sessions.id` | Worklog API |
| Reports facts `user_id`/`item_id` | IAM / Task | event payload validation |
| Chat `chat_channels.team_id` | Team `teams.id` | Team API |

Validation is **eventual** for historical rows and **immediate** for new writes where a user is
acting.

---

## 12. Migration Policy

1. One migration per logical change; descriptive name (`0007_add_screenshot_state`).
2. Forward-only. A bad migration is fixed by a new migration, never edited in place after merge.
3. Destructive changes are two-phase: add new column → backfill → switch reads → drop in a later
   release.
4. Every migration must be safe to run while the previous app version is live (expand/contract).
5. Seed data lives in code (`scripts/seed.py`), never in migrations.
6. Large backfills run as jobs, not inside migrations.
7. CI runs migrations from scratch and against a snapshot of staging schema.

---

## 13. Backup & Retention Summary

| Data | Retention | Backup |
| :--- | :--- | :--- |
| Screenshots (blobs) | tenant setting, default 30 days | not backed up (derived evidence, privacy-first) |
| Screenshot tombstones | 1 year (audit) | in DB backup |
| Time entries | 7 years (configurable) | DB backup + monthly archive |
| Audit log | 1 year hot, 7 years archive (enterprise) | monthly cold archive |
| Project/task data | life of tenant + 30 days after closure | DB backup |
| Deleted entities (`deleted_at`) | purged 30 days after soft delete | DB backup |
| AI conversations | 90 days default | DB backup |
| Tenant archive (`NSBK`) | newest kept per tenant, older copies expire after 14 days (`BACKUP_RETENTION_DAYS`); local and S3 copies | tenant-scoped export of all nine services plus avatars, attachments and exports (AI embeddings included); screenshot pixels excluded; restore keeps the tenant id |

Screenshot blobs are deliberately excluded from backups: restoring a deleted image would violate
the privacy promise. This is recorded as a product decision (ADR-006).

Tenant purge (ADR-047) removes rows in every service, the `tenant/{id}/` object prefix and the
tenant row itself, then writes a tombstone; `audit_log` rows are removed through the sanctioned
`app.allow_audit_purge` exception rather than by weakening the append-only trigger.

---

## 14. Data Quality & Invariants

Enforced in code **and** protected by constraints where possible:

- `deleted_by_user = true ⇒ storage_key IS NULL`.
- `state = 'VISIBLE' ⇒ visible_after <= now()` (checked at transition time).
- Exactly one `ACTIVE` sprint per project.
- At most one open work session per user.
- `backlog_items.sprint_id` belongs to the same `project_id`.
- `time_entries.duration_seconds > 0`.
- `users.email` globally unique and case-insensitive (one account belongs to one tenant).
- `screenshots.captured_at <= now()` and within the session window.
- No `tenant_id` mismatch between a child row and its parent (composite FK where both live in the
  same DB).

---

## 15. Data Volume Assumptions (MVP)

| Table | Rows/year (est.) | Strategy |
| :--- | ---: | :--- |
| `time_entries` | 3–5 M | monthly partitions, aggregate into reports |
| `screenshots` | 2–4 M metadata rows | weekly partitions, blobs in object storage |
| `activity_heartbeats` | 20–40 M | monthly partitions, downsample after 90 days |
| `audit_log` | 5–10 M | monthly partitions, archive after 12 months |
| `backlog_items` | 200 K | standard B-tree |
| `report_*` | aggregates | rebuildable, small |

---

## 16. Desktop Local Store (client-side)

The agent keeps its offline queue in SQLCipher (AES-256) under
`%APPDATA%\NeatSprint\agent.db`; `db.key` holds only a sealed envelope.

**Key hierarchy** (`M3-T24`):

1. On first run the agent generates a random 32-byte database key.
2. A 32-byte wrapping secret is created in the OS keychain (Windows Credential Manager).
3. Argon2id (m=64 MiB, t=3, p=4, 16-byte salt) derives a KEK from that secret.
4. AES-256-GCM seals the database key; `{version, salt, nonce, wrapped}` is written to
   `db.key`. The database key is never stored unwrapped, and the access token stays in memory
   only (Credential Manager caps an entry at 2560 bytes).

| Table | Columns | Purpose |
| :--- | :--- | :--- |
| `local_tasks` | `id`, `project_id`, `sprint_id`, `key`, `title`, `status`, `updated_at` | Offline task cache |
| `pending_worklogs` | `client_id`, `item_id`, `sprint_id`, `started_at`, `ended_at`, `duration_seconds`, `idle_seconds`, `idle_note`, `segments` (JSON per-period list), `comment`, `created_at`, `attempts`, `next_attempt_at`, `last_error` | Queued time entries (UUIDv7 client ids) |
| `pending_screenshots` | `id`, `captured_at`, `blob_path`, `state`, `session_id`, `lease_id`, `slot_index`, `prev_hash`, `receipt_signature`, `lease_json`, `slot_time`, `attempts`, `next_attempt_at`, `last_error` | Encrypted captures awaiting upload; leased rows keep a lease snapshot and scheduled slot time |
| `pending_capture_deletions` | `client_id`, `lease_id`, `slot_index`, `slot_time`, `tenant_id`, `user_id`, `device_id`, `signature`, `attempts`, `next_attempt_at`, `last_error`, `created_at` | Offline-signed `DELETE_CAPTURE` intents awaiting submission |
| `sync_state` | `key`, `value`, `updated_at` | Cursors, settings and the timer anchors (`timer.state`, `timer.started_at`, `timer.last_seen_at`, `timer.accumulated_ms`, `timer.item_id`) |

Schema version lives in `PRAGMA user_version` (currently `6`; v2 added
`pending_screenshots.session_id`, v3 added the idle columns, v4 added the per-segment `segments`
JSON used by ADR-025, v5 added capture-lease receipt columns and encrypted lease/slot-chain state
keys in `sync_state` for ADR-049, v6 added the lease snapshot/slot time and the offline signed
deletion-intent queue for IMP-AGT-02).

`%APPDATA%\NeatSprint\transparency.log` is a plain-text JSONL companion: one line per outbound
request, auth/device event, sync push/pull and capture create/delete. It rotates at 2 MB
(`transparency.log.1`) and never stores tokens, bodies or image data (`M3-T30`).

---

## 17. Required Improvements (Post-v1.0.2 Review)

The following schema and documentation discrepancies between `DATA_MODEL.md` and the live Alembic
migrations must be reconciled:

- [x] **IMP-DM-01 (Universal PostgreSQL Row-Level Security)**: Only `db_task` and `db_team`
  currently enforce PostgreSQL RLS policies (`app.tenant_id`). Add RLS migrations and
  `get_tenant_session` enforcement to `db_reports`, `db_worklog`, `db_monitoring` and tenant-scoped
  tables in `db_iam` (`IMP-T02`). **Done 2026-12-07**: `rptrls0001`, `wrkrls0001`, `monrls0001`,
  `iamrls0001` and `corerls0001` enable and force tenant policies.
- [ ] **IMP-DM-02 (Document additional implemented tables)**: Add the tables created during M1–M4
  that are missing from §2–§8:
  - `db_iam`: `notifications`, `password_reset_tokens`, `api_keys`, `webhook_endpoints`,
  `webhook_deliveries`
  - `db_task`: `saved_views`
  - `db_worklog`: `time_entry_audit`
  - `db_monitoring`: `screenshot_views`, `device_commands`
  - `db_reports`: `report_session_facts`, `report_processed_events`, `report_exports`
- [ ] **IMP-DM-03 (Reconcile Reports fact schemas in §8)**: Update §8 to match the implemented
  entity-level projection tables (`report_time_facts` keyed by `entry_id`, `report_item_facts`
  keyed by `item_id`, `report_sprint_snapshots` keyed by `sprint_id`, `report_monitor_facts` keyed
  by `screenshot_id`) rather than pre-aggregated daily rollup columns.
- [ ] **IMP-DM-04 (Composite PK & declarative partitioning alignment)**:
  - In `db_worklog`, `time_entries` is partitioned by `RANGE (started_at)` with DB primary key
    `(id, started_at)`. Update the SQLAlchemy `TimeEntry` model primary key definition and lookup
    queries (`select(TimeEntry).where(TimeEntry.id == entry_id, TimeEntry.tenant_id == ...)`) so
    ORM identity-map lookups do not rely on a single-column `session.get(TimeEntry, entry_id)`.
  - In `db_monitoring` and `db_iam`, convert `screenshots`, `activity_heartbeats`, and `audit_log`
    to declarative partitioned tables in Alembic migrations (currently only `time_entries` is
    declaratively partitioned in its initial migration).
- [ ] **IMP-DM-05 (Backlog item `labels` column)**: `backlog_items` in §4.1 specifies
  `labels text[] NOT NULL DEFAULT '{}'`, which is not yet present in the `db_task` migration. Add
  the column when label filtering lands.

---

**End of Data Model**
