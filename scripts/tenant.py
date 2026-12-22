#!/usr/bin/env python3
"""Tenant lifecycle CLI: provision, back up, restore, suspend and purge one tenant.

Wraps the operator-only Core endpoints described in services/neatsprint-docs/TENANT_LIFECYCLE.md. Archives are written
to ./backups, which is mounted into the Core container, and are encrypted with BACKUP_PASSPHRASE.

Usage:
    python scripts/tenant.py create --name "Acme" --slug acme --email owner@acme.com --password ...
    python scripts/tenant.py list
    python scripts/tenant.py backup --slug acme
    python scripts/tenant.py restore --file acme-20261212T101500Z.nsbk [--slug acme-2]
    python scripts/tenant.py suspend --slug acme
    python scripts/tenant.py resume --slug acme
    python scripts/tenant.py purge --slug acme --yes
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_env() -> dict[str, str]:
    values = dict(os.environ)
    env_file = ROOT / ".env"
    if env_file.exists():
        for line in env_file.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or "=" not in stripped:
                continue
            key, _, value = stripped.partition("=")
            values.setdefault(key.strip(), value.strip().strip('"'))
    return values


ENV = load_env()
CORE = ENV.get("CORE_INTERNAL_URL", "http://localhost:8002")
IAM = ENV.get("IAM_INTERNAL_URL", "http://localhost:8001")
TOKEN = ENV.get("BOOTSTRAP_TOKEN") or "dev-bootstrap-token-change-me"


def call(
    method: str, url: str, payload: dict | None = None, bootstrap: bool = True
) -> tuple[int, dict]:
    headers = {"Accept": "application/json"}
    body = None
    if payload is not None:
        body = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    if bootstrap:
        headers["X-Bootstrap-Token"] = TOKEN
    request = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            text = response.read()
            return response.status, json.loads(text) if text else {}
    except urllib.error.HTTPError as exc:
        text = exc.read()
        try:
            return exc.code, json.loads(text or b"{}")
        except json.JSONDecodeError:
            return exc.code, {"raw": text.decode(errors="replace")}


def fail(message: str, body: object | None = None) -> int:
    print(f"error: {message}", file=sys.stderr)
    if body:
        print(json.dumps(body, indent=2)[:800], file=sys.stderr)
    return 1


def tenant_id(slug: str) -> str | None:
    status, body = call("GET", f"{CORE}/internal/tenants/by-slug/{slug}")
    if status == 200:
        return str(body["data"]["id"])
    return None


def cmd_create(args: argparse.Namespace) -> int:
    status, body = call(
        "POST",
        f"{CORE}/internal/tenants",
        {
            "name": args.name,
            "slug": args.slug,
            "plan_code": args.plan,
            "modules": ["TASK_MGMT", "MONITORING", "REPORTS"],
            "settings": {"timezone": args.timezone, "privacy_window_hours": 24},
        },
    )
    if status >= 300:
        return fail(f"tenant provisioning failed ({status})", body)
    tenant = body["data"]
    print(f"tenant: {tenant['id']}  slug={tenant['slug']}  plan={tenant['plan_code']}")

    status, body = call("POST", f"{IAM}/internal/tenants/{tenant['id']}/bootstrap", {})
    if status >= 300:
        return fail(f"role bootstrap failed ({status})", body)

    status, body = call(
        "POST",
        f"{IAM}/internal/users/bootstrap",
        {
            "tenant_id": tenant["id"],
            "email": args.email,
            "full_name": args.full_name,
            "password": args.password,
            "role_codes": ["OWNER"],
        },
    )
    if status >= 300:
        return fail(f"owner bootstrap failed ({status})", body)
    print(f"owner: {args.email}")
    return 0


def cmd_list(_: argparse.Namespace) -> int:
    status, body = call("GET", f"{CORE}/internal/tenants")

    if status >= 300:
        return fail(f"listing failed ({status})", body)
    for tenant in body.get("data", []):
        print(f"{tenant['slug']:24} {tenant['name']:32} {tenant['plan_code']:6} {tenant['status']}")
    return 0


def cmd_backup(args: argparse.Namespace) -> int:
    identifier = tenant_id(args.slug)
    if not identifier:
        return fail(f"unknown tenant slug: {args.slug}")
    status, body = call("POST", f"{CORE}/internal/tenants/{identifier}/backup", {})
    if status >= 300:
        return fail(f"backup failed ({status})", body)
    artifact = body["data"]["artifact"]
    print(f"archive: backups/{artifact}")
    print(json.dumps(body["data"]["detail"].get("counts", {}), indent=2))
    return 0


def cmd_restore(args: argparse.Namespace) -> int:
    payload = {"filename": args.file}
    if args.slug:
        payload["slug"] = args.slug
    status, body = call("POST", f"{CORE}/internal/tenants/restore", payload)
    if status >= 300:
        return fail(f"restore failed ({status})", body)
    operation = body["data"]
    print(f"restored tenant {operation['tenant_id']} ({operation['status']})")
    print(json.dumps(operation["detail"].get("counts", {}), indent=2))
    return 0


def cmd_backups(args: argparse.Namespace) -> int:
    identifier = tenant_id(args.slug)
    if not identifier:
        return fail(f"unknown tenant slug: {args.slug}")
    status, body = call("GET", f"{CORE}/internal/tenants/{identifier}/backups")
    if status >= 300:
        return fail(f"listing backups failed ({status})", body)
    for row in body.get("data", []):
        artifact = row.get("artifact") or "(pruned)"
        remote = (row.get("s3") or {}).get("key") or ""
        print(f"{row.get('created_at')}  {artifact:48}  {remote}")
    return 0


def cmd_prune(args: argparse.Namespace) -> int:
    if not args.yes:
        print(
            "Refusing to prune archives without --yes. This keeps the newest archive per tenant "
            "and deletes older ones past the retention window."
        )
        return 1
    payload = {} if args.days is None else {"retention_days": args.days}
    status, body = call("POST", f"{CORE}/internal/backups/prune", payload)
    if status >= 300:
        return fail(f"prune failed ({status})", body)
    print(json.dumps(body.get("data", {}), indent=2))
    return 0


def cmd_delete_backup(args: argparse.Namespace) -> int:
    if not args.yes:
        print("Refusing to delete an archive without --yes.")
        return 1
    status, body = call(
        "DELETE", f"{CORE}/internal/tenant-operations/{args.operation}/artifact"
    )
    if status >= 300:
        return fail(f"delete archive failed ({status})", body)
    print(json.dumps(body.get("data", {}), indent=2))
    return 0


def cmd_suspend(args: argparse.Namespace) -> int:
    identifier = tenant_id(args.slug)
    if not identifier:
        return fail(f"unknown tenant slug: {args.slug}")
    status, body = call("POST", f"{CORE}/internal/tenants/{identifier}/suspend", {})
    if status >= 300:
        return fail(f"suspend failed ({status})", body)
    print(f"{args.slug}: {body['data']['status']}")
    return 0


def cmd_resume(args: argparse.Namespace) -> int:
    identifier = tenant_id(args.slug)
    if not identifier:
        return fail(f"unknown tenant slug: {args.slug}")
    status, body = call("POST", f"{CORE}/internal/tenants/{identifier}/resume", {})
    if status >= 300:
        return fail(f"resume failed ({status})", body)
    print(f"{args.slug}: {body['data']['status']}")
    return 0


def cmd_purge(args: argparse.Namespace) -> int:
    identifier = tenant_id(args.slug)
    if not identifier:
        return fail(f"unknown tenant slug: {args.slug}")
    if not args.yes:
        print(
            f"Refusing to purge {args.slug} without --yes. Take a backup first: "
            f"python scripts/tenant.py backup --slug {args.slug}"
        )
        return 1
    status, body = call("POST", f"{CORE}/internal/tenants/{identifier}/suspend", {})
    if status >= 300:
        return fail(f"suspend before purge failed ({status})", body)
    status, body = call(
        "DELETE", f"{CORE}/internal/tenants/{identifier}?confirm={args.slug}"
    )
    if status >= 300:
        return fail(f"purge failed ({status})", body)
    print("purged", args.slug)
    print(json.dumps(body["data"]["detail"].get("counts", {}), indent=2))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="NeatSprint tenant lifecycle")
    sub = parser.add_subparsers(dest="command", required=True)

    create = sub.add_parser("create", help="provision a tenant and its owner")
    create.add_argument("--name", required=True)
    create.add_argument("--slug", required=True)
    create.add_argument("--email", required=True)
    create.add_argument("--password", required=True)
    create.add_argument("--full-name", default="Owner")
    create.add_argument("--plan", default="TEAM")
    create.add_argument("--timezone", default="UTC")
    create.set_defaults(func=cmd_create)

    listing = sub.add_parser("list", help="list tenants (operator)")
    listing.set_defaults(func=cmd_list)

    backup = sub.add_parser("backup", help="write an encrypted archive")
    backup.add_argument("--slug", required=True)
    backup.set_defaults(func=cmd_backup)

    restore = sub.add_parser("restore", help="restore an archive into an empty slot")
    restore.add_argument("--file", required=True)
    restore.add_argument("--slug")
    restore.set_defaults(func=cmd_restore)

    suspend = sub.add_parser("suspend", help="block sign-in, keep data")
    suspend.add_argument("--slug", required=True)
    suspend.set_defaults(func=cmd_suspend)

    resume = sub.add_parser("resume", help="undo a suspension")
    resume.add_argument("--slug", required=True)
    resume.set_defaults(func=cmd_resume)

    purge = sub.add_parser("purge", help="delete a suspended tenant")
    purge.add_argument("--slug", required=True)
    purge.add_argument("--yes", action="store_true")
    purge.set_defaults(func=cmd_purge)

    backups = sub.add_parser("backups", help="list a tenant's archives")
    backups.add_argument("--slug", required=True)
    backups.set_defaults(func=cmd_backups)

    prune = sub.add_parser("prune", help="delete archives past retention")
    prune.add_argument("--days", type=int, help="override the Core retention setting")
    prune.add_argument("--yes", action="store_true")
    prune.set_defaults(func=cmd_prune)

    delete_backup = sub.add_parser("delete-backup", help="delete one archive now")
    delete_backup.add_argument("--operation", required=True, help="backup operation id")
    delete_backup.add_argument("--yes", action="store_true")
    delete_backup.set_defaults(func=cmd_delete_backup)

    args = parser.parse_args()
    return int(args.func(args))


if __name__ == "__main__":
    raise SystemExit(main())
