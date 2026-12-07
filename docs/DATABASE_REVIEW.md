# Database Review & Partition Maintenance

Date: 2026-11-24

## Index review

| Service | Table | Indexes | Purpose |
| :--- | :--- | :--- | :--- |
| Task | `backlog_items` | `(tenant_id, project_id, sprint_id, status, rank)`, `(tenant_id, assignee_id)` | Board/backlog ordering and my-work |
| Task | `item_comments` | `(item_id, created_at)` | Drawer timeline |
| Task | `saved_views` | unique `(tenant_id, user_id, project_id, name)` | Personal views |
| Team | `team_members` | PK `(team_id, user_id)`, tenant index | Membership lookups |
| Worklog | `work_sessions` | `(tenant_id, user_id, started_at)`, partial unique open session | Timer lookup |
| Worklog | `time_entries` | `(tenant_id, user_id, started_at)`, `(tenant_id, project_id, started_at)`, `(tenant_id, client_id)` | Timesheet, reports, sync |
| Monitoring | `screenshots` | owner pending, manager gallery, session | Privacy/gallery queries |
| Monitoring | `activity_heartbeats` | `(session_id, recorded_at)` | Session aggregation |
| Reports | facts | tenant/date, project, user, sprint | Report filters |

Slow-query log should be enabled in staging with `log_min_duration_statement = 500ms`; no slow
queries were observed locally at demo scale.

## Partition maintenance

`scripts/maintenance/partitions.py` pre-creates:

- Worklog monthly partitions for the current month + 3 months.
- Monitoring weekly partitions for the current week + 5 weeks.

Run nightly from cron/CI:

```bash
python scripts/maintenance/partitions.py
```

The script is idempotent (`CREATE TABLE IF NOT EXISTS ... PARTITION OF`). The default partition
catches out-of-range rows until the next run.

## Follow-ups & Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-DB-01**: Enable PostgreSQL Row-Level Security (RLS) on `db_reports`, `db_worklog`,
  `db_monitoring` and tenant-scoped `db_iam` tables to match `db_task` and `db_team` (`IMP-T02`).
  **Done 2026-12-07**: `rptrls0001`, `wrkrls0001`, `monrls0001`, `iamrls0001` (plus `corerls0001`).
- [ ] **IMP-DB-02**: Add an alert if `time_entries_default` (or any default partition) receives rows.
- [ ] **IMP-DB-03**: Schedule `scripts/maintenance/partitions.py` in the staging/production
  maintenance cronjob.
- [ ] **IMP-DB-04**: Convert `screenshots`, `activity_heartbeats` and `audit_log` to declarative
  partitioned tables via expand/contract migration before production data volume grows.
