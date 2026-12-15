#!/usr/bin/env python3
"""Nightly platform disaster-recovery dump (IMP-BKP-01).

Runs ``pg_dump`` for every logical database and, when a backup bucket is configured, uploads the
custom-format dumps under a dated prefix. Tenant-scoped restores use `NSBK` archives instead; this
job is the whole-platform DR copy.

Usage:
    python scripts/backup_platform.py
    python scripts/backup_platform.py --dry-run
    python scripts/backup_platform.py --retention-days 14 --report /var/backups/platform.json

The job reads the standard libpq variables (PGHOST, PGPORT, PGUSER, PGPASSWORD) or the
BACKUP_PG_* equivalents. Set BACKUP_S3_BUCKET (and optionally S3_ENDPOINT/S3_ACCESS_KEY/
S3_SECRET_KEY) to upload; without it dumps stay in BACKUP_PLATFORM_DIR.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DATABASES = (
    "db_iam",
    "db_core",
    "db_task",
    "db_team",
    "db_worklog",
    "db_monitoring",
    "db_chat",
    "db_reports",
    "db_ai",
)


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


def setting(name: str, default: str | None = None) -> str | None:
    return ENV.get(name) or default


def databases(override: str | None) -> list[str]:
    raw = override or setting("BACKUP_DATABASES")
    if not raw:
        return list(DEFAULT_DATABASES)
    return [item.strip() for item in raw.split(",") if item.strip()]


def pg_environment() -> dict[str, str]:
    env = dict(os.environ)
    mapping = {
        "PGHOST": setting("BACKUP_PG_HOST")
        or setting("PGHOST")
        or setting("POSTGRES_HOST", "localhost"),
        "PGPORT": setting("BACKUP_PG_PORT") or setting("PGPORT", "5432"),
        "PGUSER": setting("BACKUP_PG_USER")
        or setting("PGUSER")
        or setting("POSTGRES_USER", "neatsprint"),
        "PGPASSWORD": setting("BACKUP_PG_PASSWORD")
        or setting("PGPASSWORD")
        or setting("POSTGRES_PASSWORD", ""),
    }
    for key, value in mapping.items():
        if value:
            env[key] = str(value)
    return env


def date_directory(day: date) -> str:
    return day.strftime("%Y%m%d")


def dump_path(base: Path, day: date, database: str) -> Path:
    return base / date_directory(day) / f"{database}.dump"


def prune_plan(directories: list[Path], retention_days: int, today: date) -> list[Path]:
    """Directories to delete: older than retention, never the newest one."""
    dated: list[tuple[date, Path]] = []
    for path in directories:
        try:
            parsed = datetime.strptime(path.name, "%Y%m%d").date()
        except ValueError:
            continue
        dated.append((parsed, path))
    dated.sort(reverse=True)
    cutoff = today - timedelta(days=retention_days)
    keep_newest = dated[0][1] if dated else None
    return [
        path
        for parsed, path in dated
        if path != keep_newest and parsed < cutoff
    ]


def upload_file(local: Path, bucket: str, key: str) -> None:
    try:
        import boto3  # type: ignore[import-untyped]
        from botocore.client import Config  # type: ignore[import-untyped]
    except ImportError as exc:  # pragma: no cover - deployment dependency
        raise RuntimeError(
            "boto3 is required to upload platform dumps; install scripts/requirements-backup.txt"
        ) from exc
    client = boto3.client(
        "s3",
        endpoint_url=setting("BACKUP_S3_ENDPOINT") or setting("S3_ENDPOINT"),
        aws_access_key_id=setting("BACKUP_S3_ACCESS_KEY") or setting("S3_ACCESS_KEY"),
        aws_secret_access_key=setting("BACKUP_S3_SECRET_KEY") or setting("S3_SECRET_KEY"),
        region_name=setting("BACKUP_S3_REGION") or setting("S3_REGION", "us-east-1"),
        config=Config(signature_version="s3v4"),
    )
    extra: dict[str, Any] = {}
    sse = setting("BACKUP_S3_SSE")
    if sse:
        extra["ServerSideEncryption"] = sse
    client.upload_file(str(local), bucket, key, ExtraArgs=extra or None)


def prune_s3(bucket: str, prefix: str, retention_days: int, today: date) -> int:
    try:
        import boto3  # type: ignore[import-untyped]
        from botocore.client import Config  # type: ignore[import-untyped]
    except ImportError as exc:  # pragma: no cover
        raise RuntimeError("boto3 is required to prune platform dumps") from exc
    client = boto3.client(
        "s3",
        endpoint_url=setting("BACKUP_S3_ENDPOINT") or setting("S3_ENDPOINT"),
        aws_access_key_id=setting("BACKUP_S3_ACCESS_KEY") or setting("S3_ACCESS_KEY"),
        aws_secret_access_key=setting("BACKUP_S3_SECRET_KEY") or setting("S3_SECRET_KEY"),
        region_name=setting("BACKUP_S3_REGION") or setting("S3_REGION", "us-east-1"),
        config=Config(signature_version="s3v4"),
    )
    paginator = client.get_paginator("list_objects_v2")
    prefixes = sorted(
        (
            item["Prefix"]
            for page in paginator.paginate(Bucket=bucket, Prefix=prefix, Delimiter="/")
            for item in page.get("CommonPrefixes", [])
        ),
        reverse=True,
    )
    cutoff = today - timedelta(days=retention_days)
    removed = 0
    keep_newest = prefixes[0] if prefixes else None
    for item in prefixes:
        name = item.rstrip("/").rsplit("/", 1)[-1]
        try:
            parsed = datetime.strptime(name, "%Y%m%d").date()
        except ValueError:
            continue
        if item == keep_newest or parsed >= cutoff:
            continue
        for page in paginator.paginate(Bucket=bucket, Prefix=item):
            keys = [{"Key": obj["Key"]} for obj in page.get("Contents", [])]
            if keys:
                client.delete_objects(Bucket=bucket, Delete={"Objects": keys, "Quiet": True})
                removed += len(keys)
    return removed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Dump every logical database for DR")
    parser.add_argument("--databases", help="comma-separated override")
    parser.add_argument("--output", type=Path, help="base directory (default BACKUP_PLATFORM_DIR)")
    parser.add_argument("--retention-days", type=int, default=14)
    parser.add_argument("--skip-upload", action="store_true")
    parser.add_argument("--skip-prune", action="store_true")
    parser.add_argument(
        "--docker",
        action="store_true",
        help="run pg_dump through the local postgres container (development)",
    )
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--report", type=Path)
    args = parser.parse_args(argv)

    today = datetime.now(UTC).date()
    base = args.output or Path(setting("BACKUP_PLATFORM_DIR", str(ROOT / "backups" / "platform")))
    names = databases(args.databases)
    bucket = setting("BACKUP_S3_BUCKET")
    prefix = (setting("BACKUP_PLATFORM_S3_PREFIX", "backups/platform") or "").strip("/")
    pg_dump = setting("PG_DUMP_BIN", "pg_dump") or "pg_dump"
    env = pg_environment()

    print(f"platform dumps: {len(names)} database(s) -> {base / date_directory(today)}")
    if args.dry_run:
        for name in names:
            if args.docker:
                print(f"  docker compose exec -T postgres pg_dump -Fc {name}")
            else:
                print(
                    f"  {pg_dump} -Fc --no-owner --no-privileges {name} "
                    f"-> {dump_path(base, today, name)}"
                )
        if bucket and not args.skip_upload:
            for name in names:
                print(f"  upload s3://{bucket}/{prefix}/{date_directory(today)}/{name}.dump")
        return 0

    started = time.perf_counter()
    failures: list[str] = []
    for name in names:
        target = dump_path(base, today, name)
        target.parent.mkdir(parents=True, exist_ok=True)
        if args.docker:
            command = [
                "docker",
                "compose",
                "exec",
                "-T",
                "postgres",
                "pg_dump",
                "-U",
                setting("POSTGRES_USER", "neatsprint") or "neatsprint",
                "-Fc",
                "--no-owner",
                "--no-privileges",
                name,
            ]
            with target.open("wb") as handle:
                result = subprocess.run(command, stdout=handle, stderr=subprocess.PIPE)
            stderr = result.stderr.decode(errors="replace")
        else:
            command = [
                pg_dump,
                "-Fc",
                "--no-owner",
                "--no-privileges",
                "--file",
                str(target),
                name,
            ]
            result = subprocess.run(command, env=env, capture_output=True, text=True)
            stderr = result.stderr
        if result.returncode != 0:
            failures.append(f"{name}: {stderr.strip()[:300]}")
            print(f"  FAILED {name}", file=sys.stderr)
        else:
            print(f"  ok     {name}  {target.stat().st_size} bytes")

    uploaded = 0
    if failures:
        print("skipping upload and prune because a dump failed", file=sys.stderr)
    else:
        if bucket and not args.skip_upload:
            for name in names:
                key = f"{prefix}/{date_directory(today)}/{name}.dump"
                upload_file(dump_path(base, today, name), bucket, key)
                uploaded += 1
            print(f"uploaded {uploaded} dump(s) to s3://{bucket}/{prefix}/")

        if not args.skip_prune:
            local_dirs = [path for path in base.iterdir() if path.is_dir()]
            removed = 0
            for path in prune_plan(local_dirs, args.retention_days, today):
                shutil.rmtree(path)
                removed += 1
            print(f"pruned {removed} local dump directorie(s)")
            if bucket:
                s3_removed = prune_s3(bucket, f"{prefix}/", args.retention_days, today)
                print(f"pruned {s3_removed} object(s) from s3://{bucket}/{prefix}/")

    report = {
        "format": "neatsprint.backup-platform",
        "version": 1,
        "date": date_directory(today),
        "ok": not failures,
        "databases": names,
        "failures": failures,
        "uploaded": uploaded,
        "duration_seconds": round(time.perf_counter() - started, 2),
    }
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"report: {args.report}")
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
