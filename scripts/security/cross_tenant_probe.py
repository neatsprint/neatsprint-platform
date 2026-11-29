#!/usr/bin/env python3
"""Cross-tenant isolation probe.

Creates (idempotently) a second tenant and checks that tenant A cannot read tenant B's
projects, items, teams, people, report aggregates or monitoring data through the public API.
Intended for local/staging use.

Usage: python scripts/security/cross_tenant_probe.py
"""

from __future__ import annotations

import base64
import json
import os
import sys
import urllib.error
import urllib.request
import uuid
from datetime import UTC, datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GATEWAY = os.environ.get("GATEWAY_URL", "http://localhost:8000")
CORE = os.environ.get("CORE_INTERNAL_URL", "http://localhost:8002")
IAM = os.environ.get("IAM_INTERNAL_URL", "http://localhost:8001")
TOKEN = os.environ.get("BOOTSTRAP_TOKEN", "dev-bootstrap-token-change-me")
PASSWORD = "NeatSprint!2026"
PROBE_PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
)
BETA = {
    "name": "Beta Labs",
    "slug": "beta-labs",
    "email": "owner@beta-labs.com",
}


def call(method: str, url: str, body: dict | None = None, token: str | None = None,
         bootstrap: bool = False) -> tuple[int, dict]:
    headers = {"Accept": "application/json"}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if bootstrap:
        headers["X-Bootstrap-Token"] = TOKEN
    request = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raw = exc.read()
        try:
            return exc.code, json.loads(raw or b"{}")
        except json.JSONDecodeError:
            return exc.code, {"raw": raw.decode(errors="replace")}


def call_raw(
    method: str, url: str, body: bytes, content_type: str, token: str
) -> tuple[int, dict]:
    request = urllib.request.Request(
        url,
        data=body,
        method=method,
        headers={
            "Accept": "application/json",
            "Content-Type": content_type,
            "Authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raw = exc.read()
        try:
            return exc.code, json.loads(raw or b"{}")
        except json.JSONDecodeError:
            return exc.code, {"raw": raw.decode(errors="replace")}


def multipart(fields: dict[str, object], content: bytes) -> tuple[bytes, str]:
    boundary = "----neatsprint" + uuid.uuid4().hex
    chunks: list[bytes] = []
    for name, value in fields.items():
        chunks.append(f"--{boundary}\r\n".encode())
        chunks.append(f'Content-Disposition: form-data; name="{name}"\r\n\r\n'.encode())
        chunks.append(str(value).encode())
        chunks.append(b"\r\n")
    chunks.append(f"--{boundary}\r\n".encode())
    chunks.append(
        b'Content-Disposition: form-data; name="file"; filename="probe.png"\r\n'
    )
    chunks.append(b"Content-Type: image/png\r\n\r\n")
    chunks.append(content)
    chunks.append(b"\r\n")
    chunks.append(f"--{boundary}--\r\n".encode())
    return b"".join(chunks), f"multipart/form-data; boundary={boundary}"


def login(email: str) -> tuple[str, str]:
    status, body = call(
        "POST", f"{GATEWAY}/api/v1/auth/login", {"email": email, "password": PASSWORD}
    )
    if status != 200:
        raise SystemExit(f"login failed for {email}: {status} {body}")
    return body["data"]["access_token"], body["data"]["user"]["tenant_id"]


def provision_beta() -> tuple[str, str]:
    status, body = call(
        "GET", f"{CORE}/internal/tenants/by-slug/{BETA['slug']}", bootstrap=True
    )
    if status == 200:
        tenant_id = body["data"]["id"]
    else:
        status, body = call(
            "POST",
            f"{CORE}/internal/tenants",
            {
                "name": BETA["name"],
                "slug": BETA["slug"],
                "plan_code": "TEAM",
                "modules": ["TASK_MGMT", "MONITORING", "REPORTS"],
                "settings": {"timezone": "UTC", "week_start": "MONDAY"},
            },
            bootstrap=True,
        )
        if status not in (200, 201):
            raise SystemExit(f"tenant provision failed: {status} {body}")
        tenant_id = body["data"]["id"]
    call("POST", f"{IAM}/internal/tenants/{tenant_id}/bootstrap", bootstrap=True)
    call(
        "POST",
        f"{IAM}/internal/users/bootstrap",
        {
            "tenant_id": tenant_id,
            "email": BETA["email"],
            "full_name": "Beta Owner",
            "password": PASSWORD,
            "role_codes": ["OWNER"],
        },
        bootstrap=True,
    )
    return tenant_id, login(BETA["email"])[0]


def ensure_beta_data(token: str) -> dict[str, str]:
    _, projects = call("GET", f"{GATEWAY}/api/v1/tasks/projects", token=token)
    project = next(
        (item for item in projects.get("data", []) if item["key"] == "BETA"), None
    )
    if project is None:
        status, body = call(
            "POST",
            f"{GATEWAY}/api/v1/tasks/projects",
            {"name": "Beta Project", "key": "BETA", "description": "Isolation probe"},
            token,
        )
        if status not in (200, 201):
            raise SystemExit(f"project create failed: {status} {body}")
        project = body["data"]
    _, backlog = call(
        "GET", f"{GATEWAY}/api/v1/tasks/projects/{project['id']}/backlog", token=token
    )
    if backlog.get("data"):
        item = backlog["data"][0]
    else:
        status, body = call(
            "POST",
            f"{GATEWAY}/api/v1/tasks/backlog",
            {"project_id": project["id"], "type": "TASK", "title": "Beta secret"},
            token,
        )
        item = body["data"]
    _, teams = call("GET", f"{GATEWAY}/api/v1/teams", token=token)
    team = next((row for row in teams.get("data", []) if row["name"] == "Beta Team"), None)
    if team is None:
        status, body = call(
            "POST",
            f"{GATEWAY}/api/v1/teams",
            {"name": "Beta Team", "description": "Isolation probe"},
            token,
        )
        team = body["data"]
    _, sprints = call(
        "GET", f"{GATEWAY}/api/v1/tasks/sprints?project_id={project['id']}", token=token
    )
    sprint = next(
        (row for row in sprints.get("data", []) if row["name"] == "Beta Sprint"), None
    )
    if sprint is None:
        status, body = call(
            "POST",
            f"{GATEWAY}/api/v1/tasks/sprints",
            {
                "project_id": project["id"],
                "name": "Beta Sprint",
                "start_date": "2026-11-01",
                "end_date": "2026-11-30",
            },
            token,
        )
        if status not in (200, 201):
            raise SystemExit(f"sprint create failed: {status} {body}")
        sprint = body["data"]
    _, devices = call("GET", f"{GATEWAY}/api/v1/monitor/devices", token=token)
    device = next(
        (row for row in devices.get("data", []) if row["name"] == "Beta Probe Device"),
        None,
    )
    if device is None:
        status, body = call(
            "POST",
            f"{GATEWAY}/api/v1/monitor/devices",
            {
                "name": "Beta Probe Device",
                "platform": "LINUX",
                "public_key": "probe-public-key-0123456789abcdef0123456789",
            },
            token,
        )
        if status not in (200, 201):
            raise SystemExit(f"device register failed: {status} {body}")
        device = body["data"]
    return {
        "project": project["id"],
        "item": item["id"],
        "team": team["id"],
        "sprint": sprint["id"],
        "device": device["id"],
        "email": BETA["email"],
    }


def main() -> int:
    beta_tenant, beta_token = provision_beta()
    beta = ensure_beta_data(beta_token)
    project_id = beta["project"]
    item_id = beta["item"]
    team_id = beta["team"]
    sprint_id = beta["sprint"]
    device_id = beta["device"]
    beta_email = beta["email"]
    alpha_token, alpha_tenant = login("owner@acme-labs.com")
    _, alpha_projects = call(
        "GET", f"{GATEWAY}/api/v1/tasks/projects", token=alpha_token
    )
    alpha_project = next(
        row for row in alpha_projects["data"] if row["key"] == "AUTH"
    )
    _, beta_users = call(
        "GET", f"{GATEWAY}/api/v1/iam/users", token=beta_token
    )
    beta_user = next(
        row["id"] for row in beta_users["data"] if row["email"] == beta_email
    )

    # Beta-owned monitoring and report artifacts for foreign-id checks.
    _, beta_export = call(
        "POST",
        f"{GATEWAY}/api/v1/reports/exports",
        {
            "report": "time",
            "format": "csv",
            "from_date": "2026-11-01",
            "to_date": "2026-11-30",
        },
        beta_token,
    )
    beta_export_id = beta_export["data"]["id"]
    _, beta_work = call(
        "POST", f"{GATEWAY}/api/v1/work/start", {"comment": "isolation probe"}, beta_token
    )
    beta_work_id = beta_work["data"]["id"]
    _, beta_monitor = call(
        "POST",
        f"{GATEWAY}/api/v1/monitor/sessions/start",
        {"work_session_id": beta_work_id, "device_id": device_id},
        beta_token,
    )
    beta_session_id = beta_monitor["data"]["id"]
    form, content_type = multipart(
        {
            "session_id": beta_session_id,
            "device_id": device_id,
            "captured_at": datetime.now(UTC).isoformat(),
            "width": 1,
            "height": 1,
            "display_index": 0,
        },
        PROBE_PNG,
    )
    upload_status, upload = call_raw(
        "POST", f"{GATEWAY}/api/v1/monitor/screenshots", form, content_type, beta_token
    )
    if upload_status not in (200, 201):
        raise SystemExit(f"screenshot upload failed: {upload_status} {upload}")
    beta_shot_id = upload["data"]["id"]

    checks = [
        ("project read", "GET", f"{GATEWAY}/api/v1/tasks/projects/{project_id}", alpha_token, 404, None),
        (
            "project backlog",
            "GET",
            f"{GATEWAY}/api/v1/tasks/projects/{project_id}/backlog",
            alpha_token,
            404,
            None,
        ),
        ("item read", "GET", f"{GATEWAY}/api/v1/tasks/backlog/{item_id}", alpha_token, 404, None),
        ("team read", "GET", f"{GATEWAY}/api/v1/teams/{team_id}", alpha_token, 404, None),
        ("team members", "GET", f"{GATEWAY}/api/v1/teams/{team_id}/members", alpha_token, 404, None),
        ("user read", "GET", f"{GATEWAY}/api/v1/iam/users/{beta_user}", alpha_token, 404, None),
        (
            "alpha project via beta",
            "GET",
            f"{GATEWAY}/api/v1/tasks/projects/{alpha_project['id']}",
            beta_token,
            404,
            None,
        ),
        (
            "monitoring suspend beta device",
            "POST",
            f"{GATEWAY}/api/v1/monitor/devices/{device_id}/suspend",
            alpha_token,
            404,
            None,
        ),
        (
            "monitoring heartbeat beta session",
            "POST",
            f"{GATEWAY}/api/v1/monitor/sessions/{beta_session_id}/heartbeat",
            alpha_token,
            404,
            {"active_seconds": 1},
        ),
        (
            "monitoring stop beta session",
            "POST",
            f"{GATEWAY}/api/v1/monitor/sessions/{beta_session_id}/stop",
            alpha_token,
            404,
            {},
        ),
        (
            "monitoring read beta capture",
            "GET",
            f"{GATEWAY}/api/v1/monitor/screenshots/{beta_shot_id}/content",
            alpha_token,
            404,
            None,
        ),
        (
            "monitoring delete beta capture",
            "DELETE",
            f"{GATEWAY}/api/v1/monitor/screenshots/{beta_shot_id}",
            alpha_token,
            404,
            None,
        ),
        (
            "reports download beta export",
            "GET",
            f"{GATEWAY}/api/v1/reports/exports/{beta_export_id}/download",
            alpha_token,
            404,
            None,
        ),
    ]
    failed = 0
    for label, method, url, token, expected, body in checks:
        status, _ = call(method, url, body=body, token=token)
        ok = status == expected
        failed += 0 if ok else 1
        print(f"{'PASS' if ok else 'FAIL'} {label}: {status} (expected {expected})")

    status, sheet = call(
        "GET",
        f"{GATEWAY}/api/v1/work/timesheet?user_id={beta_user}",
        token=alpha_token,
    )
    rows = sheet.get("data", {}).get("entries", []) if status == 200 else []
    ok = status == 200 and rows == []
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta timesheet via alpha: {status}, {len(rows)} rows")

    status, report = call(
        "GET",
        f"{GATEWAY}/api/v1/reports/time?from=2026-01-01&to=2026-12-31&project_id={project_id}",
        token=alpha_token,
    )
    report_rows = report.get("data", {}).get("rows", []) if status == 200 else []
    ok = status == 200 and report_rows == []
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta time report via alpha: {status}, {len(report_rows)} rows")

    status, velocity = call(
        "GET",
        f"{GATEWAY}/api/v1/reports/velocity?project_id={project_id}",
        token=alpha_token,
    )
    sprints = velocity.get("data", {}).get("sprints", []) if status == 200 else []
    ok = status == 200 and sprints == []
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta velocity via alpha: {status}, {len(sprints)} sprints")

    status, burndown = call(
        "GET",
        f"{GATEWAY}/api/v1/reports/burndown?sprint_id={sprint_id}",
        token=alpha_token,
    )
    burndown_data = burndown.get("data", {}) if status == 200 else {}
    ok = status == 200 and float(burndown_data.get("total_points", 0)) == 0
    failed += 0 if ok else 1
    print(
        f"{'PASS' if ok else 'FAIL'} beta burndown via alpha: {status}, "
        f"{burndown_data.get('total_points')} points"
    )

    status, monitoring_report = call(
        "GET",
        f"{GATEWAY}/api/v1/reports/monitoring?from=2026-01-01&to=2026-12-31",
        token=alpha_token,
    )
    report_users = (
        monitoring_report.get("data", {}).get("users", [])
        if status == 200
        else []
    )
    leaked_users = [row for row in report_users if row.get("user_id") == str(beta_user)]
    ok = status == 200 and leaked_users == []
    failed += 0 if ok else 1
    print(
        f"{'PASS' if ok else 'FAIL'} beta monitoring report via alpha: {status}, "
        f"{len(leaked_users)} leaked users"
    )

    status, sessions = call(
        "GET",
        f"{GATEWAY}/api/v1/monitor/sessions?user_id={beta_user}",
        token=alpha_token,
    )
    session_rows = sessions.get("data", []) if status == 200 else []
    ok = status == 200 and session_rows == []
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta monitoring sessions via alpha: {status}, {len(session_rows)} rows")

    status, shots = call(
        "GET",
        f"{GATEWAY}/api/v1/monitor/screenshots?user_id={beta_user}",
        token=alpha_token,
    )
    shot_rows = shots.get("data", []) if status == 200 else []
    ok = status == 200 and shot_rows == []
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta screenshots via alpha: {status}, {len(shot_rows)} rows")

    status, devices = call("GET", f"{GATEWAY}/api/v1/monitor/devices", token=alpha_token)
    device_ids = [row["id"] for row in devices.get("data", [])] if status == 200 else []
    ok = status == 200 and device_id not in device_ids
    failed += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} beta device hidden from alpha: {status}")

    call(
        "DELETE",
        f"{GATEWAY}/api/v1/monitor/screenshots/{beta_shot_id}",
        token=beta_token,
    )
    call(
        "POST",
        f"{GATEWAY}/api/v1/monitor/sessions/{beta_session_id}/stop",
        {},
        beta_token,
    )
    _, stop = call(
        "POST", f"{GATEWAY}/api/v1/work/stop", {"elapsed_seconds": 5}, beta_token
    )
    entry = stop.get("data", {}).get("entry") if isinstance(stop, dict) else None
    if entry:
        call(
            "DELETE",
            f"{GATEWAY}/api/v1/work/entries/{entry['id']}",
            token=beta_token,
        )

    print(f"\ntenants: alpha={alpha_tenant} beta={beta_tenant}")
    print(f"result: {'PASS' if failed == 0 else f'{failed} FAILED'}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
