#!/usr/bin/env python3
"""Verify one tenant's backup -> suspend -> purge -> restore round trip (IMP-BKP-02).

Provisions a disposable tenant through Core's operator endpoints, populates it through the public
API as its owner, takes an encrypted backup, suspends and purges it, restores the archive and then
proves that identity, permissions, live API data, per-service row counts and cross-service links
came back. The disposable tenant and its archive are always removed unless ``--keep`` is given.

The verification is HTTP-only: it never reads a service database and never touches another tenant.

Usage:
    python scripts/lifecycle_verify.py
    python scripts/lifecycle_verify.py --report lifecycle-verify.json
    python scripts/lifecycle_verify.py --keep          # leave the tenant/archive for debugging

Exit status: 0 when every check passes and cleanup succeeds, 1 otherwise.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import secrets
import sys
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]

# Services that own tenant rows. Core is included in row-count checks; the other eight are also
# archive parts. Reports is event-driven and may legitimately hold zero rows at backup time.
SERVICES = ("core", "iam", "team", "task", "chat", "worklog", "monitoring", "ai", "reports")
DEFAULT_PORTS = {
    "iam": 8001,
    "core": 8002,
    "task": 8003,
    "team": 8004,
    "worklog": 8005,
    "monitoring": 8006,
    "chat": 8007,
    "reports": 8008,
    "ai": 8009,
}

# Fixtures are deliberately non-empty in every synchronous service, so an import bug in any one
# part fails the run. Reports has no synchronous public write path and stays a count check.
MINIMUM_ROWS = {
    "core": 1,
    "iam": 4,
    "team": 2,
    "task": 5,
    "chat": 2,
    "worklog": 2,
    "monitoring": 1,
    "ai": 2,
    "reports": 0,
    "blobs": 1,
}
# Services whose export must contain the run marker after restore. Core exports settings and
# applications only, so its content is covered by the row count instead.
MARKER_SERVICES = ("iam", "team", "task", "chat", "worklog", "monitoring", "ai")

MANIFEST_MAGIC = b"NSBK1\n"
# Core's own export includes lifecycle bookkeeping (operations/tombstones); the archive manifest
# excludes it, so row counts must skip it to compare like with like. Every service also excludes
# its transactional outbox.
FRAMEWORK_TABLES = {"outbox_events", "tenant_operations", "tenant_tombstones"}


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
TOKEN = ENV.get("BOOTSTRAP_TOKEN") or "dev-bootstrap-token-change-me"
GATEWAY = (
    ENV.get("GATEWAY_URL")
    or f"http://localhost:{ENV.get('GATEWAY_HTTP_PORT', '8000')}"
).rstrip("/")


def _internal_url(name: str) -> str:
    override = ENV.get(f"{name.upper()}_INTERNAL_URL")
    if override:
        return override.rstrip("/")
    port = ENV.get(f"{name.upper()}_PORT") or DEFAULT_PORTS[name]
    return f"http://localhost:{port}"


INTERNAL = {name: _internal_url(name) for name in SERVICES}


class VerificationError(RuntimeError):
    pass


@dataclass
class Check:
    name: str
    ok: bool
    detail: str = ""


class Verification:
    """Ordered checks; the first failure raises and stops the remaining dependent checks."""

    def __init__(self) -> None:
        self.checks: list[Check] = []

    def record(self, name: str, ok: bool, detail: str = "") -> None:
        self.checks.append(Check(name=name, ok=ok, detail=detail))
        stream = sys.stdout if ok else sys.stderr
        suffix = f" — {detail}" if detail else ""
        print(f"{'PASS' if ok else 'FAIL'} {name}{suffix}", file=stream, flush=True)

    def require(self, name: str, condition: object, detail: str = "") -> None:
        ok = bool(condition)
        self.record(name, ok, "" if ok else detail)
        if not ok:
            raise VerificationError(f"{name}: {detail}" if detail else name)


def request(
    method: str,
    url: str,
    *,
    body: Any = None,
    raw: bytes | None = None,
    headers: dict[str, str] | None = None,
    timeout: int = 300,
) -> tuple[int, bytes]:
    merged = {"Accept": "application/json", **(headers or {})}
    data = raw
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        merged["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, method=method, headers=merged)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()
    except urllib.error.URLError as exc:
        raise VerificationError(f"{method} {url}: {exc.reason}") from exc


def problem_text(raw: bytes) -> str:
    try:
        doc = json.loads(raw or b"{}")
    except json.JSONDecodeError:
        return repr(raw[:200])
    if isinstance(doc, dict):
        for key in ("code", "detail", "message"):
            value = doc.get(key)
            if value:
                return str(value)[:300]
    return str(doc)[:300]


def problem_code(raw: bytes) -> str | None:
    try:
        doc = json.loads(raw or b"{}")
    except json.JSONDecodeError:
        return None
    return doc.get("code") if isinstance(doc, dict) else None


def data_of(raw: bytes) -> Any:
    try:
        doc = json.loads(raw or b"{}")
    except json.JSONDecodeError as exc:
        raise VerificationError(f"response is not JSON: {raw[:200]!r}") from exc
    if not isinstance(doc, dict) or "data" not in doc:
        raise VerificationError(f"response has no data envelope: {str(doc)[:200]}")
    return doc["data"]


def expect_ok(v: Verification, name: str, status: int, raw: bytes) -> Any:
    if 200 <= status < 300:
        v.record(name, True)
        return data_of(raw)
    v.require(name, False, f"{status}: {problem_text(raw)}")
    raise AssertionError("unreachable")


def public(
    v: Verification,
    method: str,
    path: str,
    *,
    token: str | None = None,
    body: Any = None,
    name: str | None = None,
) -> Any:
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    status, raw = request(method, f"{GATEWAY}/api/v1{path}", body=body, headers=headers)
    return expect_ok(v, name or f"{method} {path}", status, raw)


def bootstrap(v: Verification, method: str, path: str, *, body: Any = None, name: str) -> Any:
    status, raw = request(
        method,
        f"{INTERNAL['core']}{path}",
        body=body,
        headers={"X-Bootstrap-Token": TOKEN},
    )
    return expect_ok(v, name, status, raw)


def _export(service: str, tenant_id: str) -> tuple[int, bytes]:
    status, raw = request(
        "POST",
        f"{INTERNAL[service]}/internal/tenants/{tenant_id}/export",
        headers={"X-Service-Token": TOKEN},
    )
    if status != 200:
        raise VerificationError(f"export {service} -> {status}: {problem_text(raw)}")
    rows = 0
    for line in raw.splitlines():
        if not line.strip():
            continue
        try:
            table = json.loads(line).get("t")
        except json.JSONDecodeError:
            table = None
        if table in FRAMEWORK_TABLES:
            continue
        rows += 1
    return rows, raw


def export_rows(service: str, tenant_id: str, v: Verification, label: str) -> tuple[int, bytes]:
    try:
        rows, raw = _export(service, tenant_id)
    except VerificationError as exc:
        v.require(f"{label} {service}", False, str(exc))
        raise
    v.record(f"{label} {service}", True)
    return rows, raw


def wait_ready(v: Verification, timeout_seconds: int) -> None:
    minio = ENV.get("S3_PUBLIC_ENDPOINT") or (
        f"http://localhost:{ENV.get('MINIO_API_PORT', '9000')}"
    )
    targets = [
        ("core readiness", f"{INTERNAL['core']}/readyz"),
        ("iam readiness", f"{INTERNAL['iam']}/readyz"),
        ("gateway auth edge", f"{GATEWAY}/api/v1/auth/.well-known/jwks.json"),
        ("object storage", f"{minio.rstrip('/')}/minio/health/ready"),
    ]
    for name, url in targets:
        deadline = time.monotonic() + timeout_seconds
        last = "no response"
        while time.monotonic() < deadline:
            try:
                status, _ = request("GET", url, timeout=10)
                if status == 200:
                    v.record(name, True)
                    break
                last = f"HTTP {status}"
            except VerificationError as exc:
                last = str(exc)
            time.sleep(2)
        else:
            v.require(name, False, f"not ready after {timeout_seconds}s ({last})")


def login(
    v: Verification, email: str, password: str, *, name: str = "owner sign-in"
) -> dict[str, Any]:
    status, raw = request(
        "POST", f"{GATEWAY}/api/v1/auth/login", body={"email": email, "password": password}
    )
    return expect_ok(v, name, status, raw)


def login_refusal(
    v: Verification, email: str, password: str, *, name: str
) -> tuple[int, bytes]:
    status, raw = request(
        "POST", f"{GATEWAY}/api/v1/auth/login", body={"email": email, "password": password}
    )
    v.require(name, status == 403, f"{status}: {problem_text(raw)}")
    v.require(f"{name} code", problem_code(raw) == "tenant_suspended", problem_text(raw))
    return status, raw


@dataclass
class Tenant:
    id: str
    slug: str
    email: str
    password: str


def provision(v: Verification, marker: str, state: State) -> Tenant:
    slug = f"verify-{datetime.now(UTC):%Y%m%dT%H%M%SZ}-{secrets.token_hex(3)}".lower()
    password = f"Verify!{secrets.token_urlsafe(18)}"
    email = f"lifecycle-{marker}@example.com".lower()

    tenant = bootstrap(
        v,
        "POST",
        "/internal/tenants",
        name="provision disposable tenant",
        body={
            "name": f"Lifecycle verification {marker}",
            "slug": slug,
            "plan_code": "TEAM",
            "modules": ["TASK_MGMT", "MONITORING", "REPORTS"],
            "settings": {"timezone": "UTC", "privacy_window_hours": 24},
        },
    )
    tenant_id = str(tenant["id"])
    record = Tenant(id=tenant_id, slug=slug, email=email, password=password)
    # From this point a failure still gets cleaned up.
    state.tenant = record

    status, raw = request(
        "POST",
        f"{INTERNAL['iam']}/internal/tenants/{tenant_id}/bootstrap",
        body={},
        headers={"X-Bootstrap-Token": TOKEN},
    )
    roles = expect_ok(v, "bootstrap tenant roles", status, raw)
    v.require(
        "OWNER role provisioned",
        any(str(role.get("code")) == "OWNER" for role in roles or []),
        "OWNER missing",
    )

    status, raw = request(
        "POST",
        f"{INTERNAL['iam']}/internal/users/bootstrap",
        body={
            "tenant_id": tenant_id,
            "email": email,
            "full_name": f"Lifecycle Owner {marker}",
            "password": password,
            "role_codes": ["OWNER"],
        },
        headers={"X-Bootstrap-Token": TOKEN},
    )
    owner = expect_ok(v, "bootstrap owner", status, raw)
    v.require(
        "owner email",
        str(owner.get("email", "")).lower() == email,
        str(owner.get("email")),
    )
    v.require("owner tenant", str(owner.get("tenant_id")) == tenant_id, str(owner.get("tenant_id")))

    return record


def upload_avatar(v: Verification, token: str, owner_id: str, marker: str) -> bytes:
    """Upload one real avatar object so the archive exercises object storage."""
    avatar = b"\x89PNG\r\n\x1a\n" + marker.encode()
    presign = public(
        v,
        "POST",
        f"/iam/users/{owner_id}/avatar/presign",
        token=token,
        body={"content_type": "image/png"},
        name="presign avatar",
    )
    status, raw = request(
        "PUT",
        str(presign["upload_url"]),
        raw=avatar,
        headers={"Content-Type": "image/png"},
    )
    v.require("upload avatar object", 200 <= status < 300, f"{status}: {problem_text(raw)}")
    public(
        v,
        "POST",
        f"/iam/users/{owner_id}/avatar/confirm",
        token=token,
        body={"object_key": presign["object_key"]},
        name="confirm avatar",
    )
    return avatar


@dataclass
class Fixtures:
    team_id: str
    project_id: str
    item_id: str
    comment_id: str
    sprint_id: str
    channel_id: str
    message_id: str
    entry_id: str
    device_id: str
    avatar: bytes


def populate(
    v: Verification, tenant: Tenant, marker: str
) -> tuple[Fixtures, str, str, datetime]:
    """Populate the tenant; returns fixtures, refresh token, access token and entry start."""
    tokens = login(v, tenant.email, tenant.password, name="populate owner sign-in")
    token = str(tokens["access_token"])
    refresh_token = str(tokens["refresh_token"])

    me = public(v, "GET", "/auth/me", token=token, name="read owner profile")
    owner_id = str(me["id"])
    v.require("profile tenant", str(me.get("tenant_id")) == tenant.id, str(me.get("tenant_id")))
    v.require("profile roles", "OWNER" in (me.get("roles") or []), str(me.get("roles")))

    team = public(
        v,
        "POST",
        "/teams",
        token=token,
        body={"name": f"Lifecycle Squad {marker}", "description": "Restore verification"},
    )
    team_id = str(team["id"])

    project = public(
        v,
        "POST",
        "/tasks/projects",
        token=token,
        body={
            "name": f"Lifecycle Verify {marker}",
            "key": "LVC",
            "description": "Backup and restore fixture",
        },
    )
    project_id = str(project["id"])
    public(
        v,
        "PUT",
        f"/tasks/projects/{project_id}/teams",
        token=token,
        body={"team_ids": [team_id]},
        name="link project to team",
    )

    item = public(
        v,
        "POST",
        "/tasks/backlog",
        token=token,
        body={
            "project_id": project_id,
            "type": "TASK",
            "title": f"Restore round trip {marker}",
            "priority": "HIGH",
            "estimate_points": 3,
        },
    )
    item_id = str(item["id"])

    comment = public(
        v,
        "POST",
        f"/tasks/backlog/{item_id}/comments",
        token=token,
        body={"body": f"Comment marker {marker}"},
    )
    comment_id = str(comment["id"])

    sprint = public(
        v,
        "POST",
        "/tasks/sprints",
        token=token,
        body={"project_id": project_id, "name": f"Verify Sprint {marker}", "goal": "Restore"},
    )
    sprint_id = str(sprint["id"])
    public(
        v,
        "POST",
        f"/tasks/sprints/{sprint_id}/items",
        token=token,
        body={"item_ids": [item_id]},
        name="commit item to sprint",
    )
    public(
        v,
        "POST",
        f"/tasks/sprints/{sprint_id}/start",
        token=token,
        body={},
        name="start sprint",
    )

    channel = public(
        v,
        "POST",
        "/chat/channels",
        token=token,
        body={
            "team_id": team_id,
            "name": f"verify-{marker}",
            "description": "Restore verification",
            "type": "TEAM",
        },
    )
    channel_id = str(channel["id"])
    message = public(
        v,
        "POST",
        f"/chat/channels/{channel_id}/messages",
        token=token,
        body={"body": f"Restore marker {marker}"},
    )
    message_id = str(message["id"])

    started = (datetime.now(UTC) - timedelta(hours=3)).replace(microsecond=0)
    entry = public(
        v,
        "POST",
        "/work/entries",
        token=token,
        body={
            "project_id": project_id,
            "item_id": item_id,
            "started_at": started.isoformat(),
            "ended_at": (started + timedelta(minutes=30)).isoformat(),
            "duration_seconds": 1800,
            "comment": f"Time marker {marker}",
        },
    )
    entry_id = str(entry["id"])

    public_key = (
        "-----BEGIN PUBLIC KEY-----\n"
        + base64.b64encode(secrets.token_bytes(128)).decode()
        + "\n-----END PUBLIC KEY-----\n"
    )
    device = public(
        v,
        "POST",
        "/monitor/devices",
        token=token,
        body={
            "name": f"Verify Device {marker}",
            "platform": "LINUX",
            "public_key": public_key,
        },
    )
    device_id = str(device["id"])

    status, raw = request(
        "POST",
        f"{INTERNAL['ai']}/internal/documents",
        body={
            "tenant_id": tenant.id,
            "source": "task.item",
            "source_id": item_id,
            "title": f"AI marker {marker}",
            "content": (
                f"{marker} lifecycle verification document. "
                "This paragraph must survive a tenant backup and restore."
            ),
            "required_permission": "task:item:view",
            "project_id": project_id,
            "owner_id": owner_id,
        },
        headers={"X-Service-Token": TOKEN},
    )
    document = expect_ok(v, "index AI document", status, raw)
    v.require("AI document chunked", int(document.get("chunks") or 0) >= 1, str(document))

    # One object-storage blob proves the archive now carries avatars/attachments/exports.
    avatar = upload_avatar(v, token, owner_id, marker)

    # Read fixtures back once before the backup: a backup of unreadable data proves nothing.
    public(v, "GET", f"/teams/{team_id}", token=token, name="read team before backup")
    public(v, "GET", f"/tasks/projects/{project_id}", token=token, name="read project before backup")
    public(v, "GET", "/work/entries", token=token, name="read entries before backup")

    fixtures = Fixtures(
        team_id=team_id,
        project_id=project_id,
        item_id=item_id,
        comment_id=comment_id,
        sprint_id=sprint_id,
        channel_id=channel_id,
        message_id=message_id,
        entry_id=entry_id,
        device_id=device_id,
        avatar=avatar,
    )
    return fixtures, refresh_token, token, started


@dataclass
class Archive:
    filename: str
    operation_id: str
    counts: dict[str, int]


def settle_projections(
    v: Verification, tenant: Tenant, token: str, started: datetime, timeout: int = 60
) -> None:
    """Wait until every event-driven projection has caught up before snapshotting/purging.

    Producers publish independently, so a single visible fact proves nothing. First wait for the
    manual time entry's fact, then require the tenant's report row count (facts plus the processed
    event ledger) to stay unchanged for four seconds. That means no producer still has an event in
    flight, so a purge cannot race one and leave derived rows behind.
    """
    day = started.date().isoformat()
    deadline = time.monotonic() + timeout
    last_report = "no fact yet"
    while time.monotonic() < deadline:
        status, raw = request(
            "GET",
            f"{GATEWAY}/api/v1/reports/time?from={day}&to={day}&group_by=day",
            headers={"Authorization": f"Bearer {token}"},
        )
        if status != 200:
            raise VerificationError(f"reports/time -> {status}: {problem_text(raw)}")
        report = data_of(raw)
        tracked = int(report.get("tracked_seconds") or 0)
        effective = int(report.get("total_seconds") or 0)
        last_report = f"tracked={tracked}s effective={effective}s"
        if tracked >= 1800 or effective >= 1800:
            break
        time.sleep(1)
    else:
        v.require("time entry projected", False, f"{last_report} after {timeout}s")
        return

    time.sleep(2)  # let every producer's outbox relay tick once
    last_count: int | None = None
    stable_since: float | None = None
    while time.monotonic() < deadline:
        count, _ = _export("reports", tenant.id)
        now = time.monotonic()
        if count == last_count:
            if stable_since is not None and now - stable_since >= 4:
                v.record("async projections settled", True, f"{count} report rows stable")
                return
        else:
            last_count = count
            stable_since = now
        time.sleep(0.5)
    v.require(
        "async projections settled",
        False,
        f"report rows still changing after {timeout}s",
    )


def take_backup(v: Verification, tenant: Tenant) -> Archive:
    operation = bootstrap(
        v,
        "POST",
        f"/internal/tenants/{tenant.id}/backup",
        body={},
        name="back up tenant",
    )
    v.require(
        "backup succeeded",
        operation.get("status") == "SUCCEEDED" and bool(operation.get("artifact")),
        str(operation.get("status")),
    )
    operation_id = str(operation["operation_id"])
    filename = str(operation["artifact"])
    counts = {str(k): int(n) for k, n in (operation.get("detail") or {}).get("counts", {}).items()}

    for service in (*SERVICES, "blobs"):
        actual = counts.get(service, 0)
        minimum = MINIMUM_ROWS[service]
        v.require(
            f"backup rows {service}",
            actual >= minimum,
            f"{actual} rows (expected at least {minimum})",
        )

    status, blob = request(
        "GET",
        f"{INTERNAL['core']}/internal/tenant-operations/{operation_id}/artifact",
        headers={"X-Bootstrap-Token": TOKEN},
    )
    v.require(
        "archive is encrypted NSBK",
        status == 200 and blob.startswith(MANIFEST_MAGIC) and len(blob) > len(MANIFEST_MAGIC),
        f"{status}, {len(blob)} bytes",
    )
    return Archive(filename=filename, operation_id=operation_id, counts=counts)


def suspend_and_purge(v: Verification, tenant: Tenant, refresh_token: str) -> None:
    result = bootstrap(
        v,
        "POST",
        f"/internal/tenants/{tenant.id}/suspend",
        body={},
        name="suspend tenant",
    )
    v.require("tenant suspended", str(result.get("status")) == "SUSPENDED", str(result))
    login_refusal(v, tenant.email, tenant.password, name="suspended tenant sign-in refused")

    status, raw = request(
        "POST",
        f"{GATEWAY}/api/v1/auth/refresh",
        body={"refresh_token": refresh_token},
    )
    v.require(
        "suspended tenant refresh refused",
        status == 401
        and problem_code(raw) in {"session_revoked", "invalid_refresh_token"},
        f"{status}: {problem_text(raw)}",
    )

    purge = bootstrap(
        v,
        "DELETE",
        f"/internal/tenants/{tenant.id}?confirm={urllib.parse.quote(tenant.slug)}",
        name="purge tenant",
    )
    v.require("purge succeeded", purge.get("status") == "SUCCEEDED", str(purge.get("status")))
    purge_counts = (purge.get("detail") or {}).get("counts", {})
    v.require(
        "purge removed tenant objects",
        int(purge_counts.get("objects") or 0) >= 1,
        f"objects={purge_counts.get('objects')}",
    )

    status, raw = request(
        "GET",
        f"{INTERNAL['core']}/internal/tenants/{tenant.id}",
        headers={"X-Bootstrap-Token": TOKEN},
    )
    v.require("tenant row removed", status == 404, f"{status}: {problem_text(raw)}")

    for service in SERVICES:
        rows, _ = export_rows(service, tenant.id, v, "purge zero rows")
        v.require(f"purge removed rows {service}", rows == 0, f"{rows} rows remain")


def restore(v: Verification, tenant: Tenant, archive: Archive, marker: str) -> dict[str, int]:
    operation = bootstrap(
        v,
        "POST",
        "/internal/tenants/restore",
        body={"filename": archive.filename},
        name="restore tenant",
    )
    v.require(
        "restore succeeded",
        operation.get("status") == "SUCCEEDED",
        f"{operation.get('status')}: {operation.get('error') or ''}",
    )
    v.require(
        "restore reused tenant id",
        str(operation.get("tenant_id")) == tenant.id,
        str(operation.get("tenant_id")),
    )
    counts = {str(k): int(n) for k, n in (operation.get("detail") or {}).get("counts", {}).items()}
    v.require(
        "restore counts match backup",
        counts == archive.counts,
        f"backup {archive.counts} vs restore {counts}",
    )

    tenant_row = bootstrap(
        v, "GET", f"/internal/tenants/{tenant.id}", name="read restored tenant"
    )
    v.require("restored tenant active", str(tenant_row.get("status")) == "ACTIVE", str(tenant_row))
    v.require("restored tenant slug", str(tenant_row.get("slug")) == tenant.slug, str(tenant_row))

    for service in SERVICES:
        rows, raw = export_rows(service, tenant.id, v, "restored row count")
        expected = archive.counts.get(service, 0)
        # Reports is projected from events; a late, idempotent event may add a fact after the
        # snapshot. Everything else must match the manifest exactly.
        matches = rows >= expected if service == "reports" else rows == expected
        v.require(
            f"restored row count {service}",
            matches,
            f"{rows} rows (manifest {expected})",
        )
        if service in MARKER_SERVICES:
            v.require(
                f"restored content marker {service}",
                marker.encode() in raw,
                "fixture marker missing from the export",
            )
    return counts


def verify_live_data(v: Verification, tenant: Tenant, fixtures: Fixtures, marker: str) -> None:
    tokens = login(v, tenant.email, tenant.password, name="sign in after restore")
    token = str(tokens["access_token"])
    me = public(v, "GET", "/auth/me", token=token, name="read restored profile")
    v.require(
        "owner credentials survived",
        str(me.get("email")) == tenant.email,
        str(me.get("email")),
    )
    v.require("owner tenant id survived", str(me.get("tenant_id")) == tenant.id, str(me.get("tenant_id")))
    permissions = set(me.get("permissions") or [])
    v.require(
        "owner permissions survived",
        "OWNER" in (me.get("roles") or []) and "task:item:view" in permissions,
        str(sorted(permissions)[:6]),
    )

    team = public(v, "GET", f"/teams/{fixtures.team_id}", token=token, name="read restored team")
    v.require("team name survived", marker in str(team.get("name")), str(team.get("name")))
    members = public(
        v,
        "GET",
        f"/teams/{fixtures.team_id}/members",
        token=token,
        name="read restored team members",
    )
    v.require(
        "team membership survived",
        any(str(member.get("user_id")) == str(me["id"]) for member in members or []),
        str(len(members or [])),
    )

    project = public(
        v, "GET", f"/tasks/projects/{fixtures.project_id}", token=token, name="read restored project"
    )
    v.require("project key survived", str(project.get("key")) == "LVC", str(project.get("key")))
    linked = public(
        v,
        "GET",
        f"/tasks/projects/{fixtures.project_id}/teams",
        token=token,
        name="read restored project teams",
    )
    v.require(
        "cross-service project-team link survived",
        any(
            str(team_row.get("id")) == fixtures.team_id
            if isinstance(team_row, dict)
            else str(team_row) == fixtures.team_id
            for team_row in linked or []
        ),
        str(linked),
    )

    item = public(
        v, "GET", f"/tasks/backlog/{fixtures.item_id}", token=token, name="read restored item"
    )
    v.require(
        "item-project link survived",
        str(item.get("project_id")) == fixtures.project_id,
        str(item.get("project_id")),
    )
    comments = public(
        v,
        "GET",
        f"/tasks/backlog/{fixtures.item_id}/comments",
        token=token,
        name="read restored comments",
    )
    v.require(
        "item comment survived",
        any(str(comment.get("id")) == fixtures.comment_id for comment in comments or []),
        str(len(comments or [])),
    )

    sprint_items = public(
        v,
        "GET",
        f"/tasks/sprints/{fixtures.sprint_id}/items",
        token=token,
        name="read restored sprint items",
    )
    v.require(
        "sprint-item link survived",
        any(str(sprint_item.get("id")) == fixtures.item_id for sprint_item in sprint_items or []),
        str(len(sprint_items or [])),
    )

    channels = public(v, "GET", "/chat/channels", token=token, name="read restored channels")
    v.require(
        "chat channel survived",
        any(str(channel.get("id")) == fixtures.channel_id for channel in channels or []),
        str(len(channels or [])),
    )
    messages = public(
        v,
        "GET",
        f"/chat/channels/{fixtures.channel_id}/messages",
        token=token,
        name="read restored messages",
    )
    v.require(
        "chat message survived",
        any(str(message.get("id")) == fixtures.message_id for message in messages or []),
        str(len(messages or [])),
    )
    v.require(
        "chat author link survived",
        any(
            str(message.get("id")) == fixtures.message_id
            and str(message.get("author_id")) == str(me["id"])
            for message in messages or []
        ),
        "author_id mismatch",
    )

    entries = public(v, "GET", "/work/entries", token=token, name="read restored time entries")
    entry = next(
        (row for row in entries or [] if str(row.get("id")) == fixtures.entry_id), None
    )
    v.require("time entry survived", entry is not None, f"{len(entries or [])} entries")
    v.require(
        "time entry project link survived",
        str(entry.get("project_id")) == fixtures.project_id,
        str(entry.get("project_id")),
    )
    v.require(
        "time entry item link survived",
        str(entry.get("item_id")) == fixtures.item_id,
        str(entry.get("item_id")),
    )

    devices = public(v, "GET", "/monitor/devices", token=token, name="read restored devices")
    v.require(
        "monitoring device survived",
        any(str(device.get("id")) == fixtures.device_id for device in devices or []),
        str(len(devices or [])),
    )

    status, avatar = request(
        "GET",
        f"{GATEWAY}/api/v1/iam/users/{me['id']}/avatar",
        headers={"Authorization": f"Bearer {token}"},
    )
    v.require(
        "avatar blob survived",
        status == 200 and avatar == fixtures.avatar,
        f"{status}, {len(avatar)} bytes",
    )


def cleanup(v: Verification, tenant: Tenant, archive: Archive | None) -> None:
    status, _ = request(
        "GET",
        f"{INTERNAL['core']}/internal/tenants/{tenant.id}",
        headers={"X-Bootstrap-Token": TOKEN},
    )
    if status == 200:
        bootstrap(
            v,
            "POST",
            f"/internal/tenants/{tenant.id}/suspend",
            body={},
            name="cleanup suspend",
        )
        purge = bootstrap(
            v,
            "DELETE",
            f"/internal/tenants/{tenant.id}?confirm={urllib.parse.quote(tenant.slug)}",
            name="cleanup purge",
        )
        v.require(
            "cleanup purge succeeded",
            purge.get("status") == "SUCCEEDED",
            str(purge.get("status")),
        )
        cleanup_counts = (purge.get("detail") or {}).get("counts", {})
        v.require(
            "cleanup removed tenant objects",
            int(cleanup_counts.get("objects") or 0) >= 1,
            f"objects={cleanup_counts.get('objects')}",
        )
        for service in SERVICES:
            rows, _ = export_rows(service, tenant.id, v, "cleanup zero rows")
            v.require(f"cleanup removed rows {service}", rows == 0, f"{rows} rows remain")
    else:
        v.record("cleanup tenant already absent", status == 404, f"HTTP {status}")

    if archive is not None:
        path = ROOT / "backups" / archive.filename
        if path.exists():
            path.unlink()
            v.record("cleanup archive deleted", True, str(path))
        else:
            v.record("cleanup archive absent", True, str(path))


@dataclass
class State:
    """What cleanup needs, captured as soon as each piece exists."""

    tenant: Tenant | None = None
    archive: Archive | None = None


def run(v: Verification, marker: str, ready_timeout: int, state: State) -> None:
    """Run the round trip, filling ``state`` so cleanup also works after a mid-way failure."""
    v.require(
        "BACKUP_PASSPHRASE configured",
        bool(ENV.get("BACKUP_PASSPHRASE")),
        "set BACKUP_PASSPHRASE in the environment or .env",
    )
    wait_ready(v, ready_timeout)
    tenant = provision(v, marker, state)
    fixtures, refresh_token, token, entry_started = populate(v, tenant, marker)
    settle_projections(v, tenant, token, entry_started)
    archive = take_backup(v, tenant)
    state.archive = archive
    suspend_and_purge(v, tenant, refresh_token)
    restore(v, tenant, archive, marker)
    verify_live_data(v, tenant, fixtures, marker)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify a tenant backup/restore round trip")
    parser.add_argument("--report", type=Path, help="write a JSON report to this path")
    parser.add_argument(
        "--keep",
        action="store_true",
        help="leave the disposable tenant and archive in place for debugging",
    )
    parser.add_argument(
        "--ready-timeout",
        type=int,
        default=300,
        help="seconds to wait for Core, IAM and the gateway (default 300)",
    )
    args = parser.parse_args(argv)

    marker = f"{datetime.now(UTC):%Y%m%dT%H%M%SZ}-{secrets.token_hex(4)}"
    v = Verification()
    started = datetime.now(UTC)
    state = State()
    error: str | None = None

    try:
        run(v, marker, args.ready_timeout, state)
    except VerificationError as exc:
        error = str(exc)
        print(f"FAILED: {error}", file=sys.stderr)
    except Exception as exc:  # noqa: BLE001 - report unexpected failures, then clean up
        error = f"{type(exc).__name__}: {exc}"
        traceback.print_exc()
    finally:
        if state.tenant is not None:
            if args.keep:
                print(
                    f"--keep: left tenant {state.tenant.id} ({state.tenant.slug}) "
                    "and its archive in place",
                    file=sys.stderr,
                )
                v.record("cleanup skipped by --keep", True, state.tenant.slug)
            else:
                try:
                    cleanup(v, state.tenant, state.archive)
                except Exception as exc:  # noqa: BLE001 - cleanup must not mask the first failure
                    traceback.print_exc()
                    error = error or f"cleanup failed: {exc}"
                    v.record("cleanup failed", False, str(exc))
        elif not args.keep:
            v.record("cleanup not needed", True, "tenant was never provisioned")

    failed = [check for check in v.checks if not check.ok]
    report = {
        "format": "neatsprint.lifecycle-verify",
        "version": 1,
        "started_at": started.isoformat(),
        "finished_at": datetime.now(UTC).isoformat(),
        "ok": error is None and not failed,
        "marker": marker,
        "tenant": (
            {"id": state.tenant.id, "slug": state.tenant.slug}
            if state.tenant is not None
            else None
        ),
        "archive": state.archive.filename if state.archive is not None else None,
        "backup_counts": state.archive.counts if state.archive is not None else None,
        "checks": [
            {"name": check.name, "ok": check.ok, "detail": check.detail} for check in v.checks
        ],
        "error": error,
    }
    if args.report is not None:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"report: {args.report}")

    passed = len(v.checks) - len(failed)
    print(
        f"{passed}/{len(v.checks)} checks passed"
        + (f"; first failure: {failed[0].name}" if failed else "")
    )
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
