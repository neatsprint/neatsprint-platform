#!/usr/bin/env bash
# Verify the IAM audit_log trigger rejects UPDATE and DELETE (IMP-TST-04).
# Runs against the local docker compose PostgreSQL container after migrations.
set -euo pipefail

docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U neatsprint -d db_iam <<'SQL'
INSERT INTO audit_log (id, tenant_id, actor_type, action, created_at)
VALUES (gen_random_uuid(), NULL, 'SYSTEM', 'verify.audit_immutability', now());

DO $$
DECLARE
  target_audit_id uuid;
BEGIN
  SELECT id INTO target_audit_id FROM audit_log
  WHERE action = 'verify.audit_immutability' LIMIT 1;

  BEGIN
    UPDATE audit_log SET action = 'tampered' WHERE id = target_audit_id;
    RAISE EXCEPTION 'audit_log UPDATE was not blocked by trg_audit_no_update';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'audit_log is append-only%' THEN
      RAISE;
    END IF;
  END;

  BEGIN
    DELETE FROM audit_log WHERE id = target_audit_id;
    RAISE EXCEPTION 'audit_log DELETE was not blocked by trg_audit_no_update';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'audit_log is append-only%' THEN
      RAISE;
    END IF;
  END;
END $$;

-- Use the same sanctioned purge bypass to remove the verification row.
SET app.allow_audit_purge = 'on';
DELETE FROM audit_log WHERE action = 'verify.audit_immutability';
RESET app.allow_audit_purge;
SQL

echo "audit_log immutability verified"
