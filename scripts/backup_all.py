#!/usr/bin/env python3
"""Nightly tenant backup runner (IMP-BKP-01).

Backs up every active or suspended tenant through Core's operator API, then applies the archive
retention policy. The job is deliberately small and stateless: scheduling, credentials and
destination live in the deployment, not in this script.

Usage:
    python scripts/backup_all.py
    python scripts/backup_all.py --tenant acme-labs --tenant neatsprint
    python scripts/backup_all.py --dry-run --report /var/lib/neatsprint/backup-report.json
    python scripts/backup_all.py --active-only --retention-days 14

Exit status: 0 when every tenant succeeded and pruning worked, 1 otherwise.
"""

from __future__ import annotations

import argparse
import json
import os
import socket
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
BACKUP_STATUSES = {"ACTIVE", "SUSPENDED"}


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
CORE = ENV.get("CORE_INTERNAL_URL", "http://localhost:8002").rstrip("/")
TOKEN = ENV.get("BOOTSTRAP_TOKEN") or "dev-bootstrap-token-change-me"


def request(
    method: str, url: str, *, body: Any = None, timeout: int = 600
) -> tuple[int, bytes]:
    headers = {"Accept": "application/json", "X-Bootstrap-Token": TOKEN}
    data = None
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()
    except urllib.error.URLError as exc:
        raise ConnectionError(f"{method} {url}: {exc.reason}") from exc


def problem(raw: bytes) -> str:
    try:
        doc = json.loads(raw or b"{}")
    except json.JSONDecodeError:
        return repr(raw[:300])
    if isinstance(doc, dict):
        for key in ("code", "detail", "message"):
            if doc.get(key):
                return str(doc[key])[:300]
    return str(doc)[:300]


def data_of(raw: bytes) -> Any:
    doc = json.loads(raw or b"{}")
    if not isinstance(doc, dict) or "data" not in doc:
        raise ValueError(f"unexpected response: {str(doc)[:200]}")
    return doc["data"]


def select_tenants(
    tenants: list[dict[str, Any]],
    *,
    slugs: list[str] | None = None,
    active_only: bool = False,
) -> list[dict[str, Any]]:
    allowed = {"ACTIVE"} if active_only else BACKUP_STATUSES
    wanted = {value.lower() for value in (slugs or [])}
    selected = []
    for tenant in tenants:
        status = str(tenant.get("status") or "").upper()
        slug = str(tenant.get("slug") or "")
        identifier = str(tenant.get("id") or "")
        if status not in allowed:
            continue
        if wanted and slug.lower() not in wanted and identifier.lower() not in wanted:
            continue
        selected.append(tenant)
    return sorted(selected, key=lambda item: str(item.get("slug") or ""))


def backup_one(tenant: dict[str, Any], retries: int) -> dict[str, Any]:
    tenant_id = str(tenant["id"])
    result: dict[str, Any] = {
        "id": tenant_id,
        "slug": tenant.get("slug"),
        "status": tenant.get("status"),
        "ok": False,
        "artifact": None,
        "counts": {},
        "duration_seconds": 0.0,
        "error": None,
    }
    started = time.perf_counter()
    for attempt in range(retries + 1):
        try:
            status, raw = request(
                "POST", f"{CORE}/internal/tenants/{tenant_id}/backup", body={}
            )
            if 200 <= status < 300:
                operation = data_of(raw)
                if operation.get("status") != "SUCCEEDED":
                    raise RuntimeError(f"operation {operation.get('status')}: {problem(raw)}")
                result.update(
                    {
                        "ok": True,
                        "artifact": operation.get("artifact"),
                        "counts": (operation.get("detail") or {}).get("counts", {}),
                    }
                )
                break
            if status >= 500 and attempt < retries:
                time.sleep(2 * (attempt + 1))
                continue
            result["error"] = f"{status}: {problem(raw)}"
            break
        except (ConnectionError, ValueError, RuntimeError) as exc:
            if attempt < retries:
                time.sleep(2 * (attempt + 1))
                continue
            result["error"] = str(exc)
    result["duration_seconds"] = round(time.perf_counter() - started, 2)
    return result


def prune(retention_days: int | None) -> dict[str, Any]:
    body = {} if retention_days is None else {"retention_days": retention_days}
    status, raw = request("POST", f"{CORE}/internal/backups/prune", body=body)
    if not 200 <= status < 300:
        raise RuntimeError(f"prune failed ({status}): {problem(raw)}")
    return data_of(raw)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Back up every tenant and prune archives")
    parser.add_argument("--tenant", action="append", dest="tenants", help="slug or id (repeatable)")
    parser.add_argument("--active-only", action="store_true", help="skip suspended tenants")
    parser.add_argument("--retention-days", type=int, help="override the Core retention setting")
    parser.add_argument("--concurrency", type=int, default=2, help="parallel backups (default 2)")
    parser.add_argument("--retries", type=int, default=1, help="retries per tenant (default 1)")
    parser.add_argument("--skip-prune", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--report", type=Path, help="write a JSON report to this path")
    args = parser.parse_args(argv)

    started_at = datetime.now(UTC)
    status, raw = request("GET", f"{CORE}/internal/tenants")
    if not 200 <= status < 300:
        print(f"cannot list tenants ({status}): {problem(raw)}", file=sys.stderr)
        return 1
    tenants = select_tenants(
        list(data_of(raw) or []),
        slugs=args.tenants,
        active_only=args.active_only,
    )
    if not tenants:
        print("no tenants matched", file=sys.stderr)
        return 1

    print(f"tenant backups: {len(tenants)} tenant(s) on {socket.gethostname()}")
    for tenant in tenants:
        print(f"  {tenant['slug']:24} {tenant['status']}")
    if args.dry_run:
        return 0

    results: list[dict[str, Any]] = []
    with ThreadPoolExecutor(max_workers=max(1, args.concurrency)) as pool:
        futures = {pool.submit(backup_one, tenant, args.retries): tenant for tenant in tenants}
        for future in as_completed(futures):
            result = future.result()
            results.append(result)
            state = "ok" if result["ok"] else "FAILED"
            detail = result["artifact"] if result["ok"] else result["error"]
            print(f"  {state:6} {result['slug']:24} {result['duration_seconds']:6.1f}s  {detail}")

    prune_result: dict[str, Any] | None = None
    prune_error: str | None = None
    if not args.skip_prune:
        try:
            prune_result = prune(args.retention_days)
            print(
                "pruned: "
                f"{prune_result.get('deleted', 0)} archive(s), "
                f"{prune_result.get('kept', 0)} kept"
            )
        except (ConnectionError, RuntimeError) as exc:
            prune_error = str(exc)
            print(f"prune failed: {prune_error}", file=sys.stderr)

    results.sort(key=lambda item: str(item.get("slug") or ""))
    failed = [item for item in results if not item["ok"]]
    report = {
        "format": "neatsprint.backup-all",
        "version": 1,
        "started_at": started_at.isoformat(),
        "finished_at": datetime.now(UTC).isoformat(),
        "ok": not failed and prune_error is None,
        "retention_days": args.retention_days,
        "tenants": results,
        "prune": prune_result,
        "prune_error": prune_error,
        "summary": {
            "total": len(results),
            "succeeded": len(results) - len(failed),
            "failed": len(failed),
        },
    }
    if args.report is not None:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"report: {args.report}")

    print(
        f"{report['summary']['succeeded']}/{report['summary']['total']} tenants backed up"
        + (f"; {len(failed)} failed" if failed else "")
    )
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
