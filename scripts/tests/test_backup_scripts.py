from __future__ import annotations

import sys
from datetime import date, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import backup_all  # noqa: E402
import backup_platform  # noqa: E402


def tenant(slug: str, status: str, identifier: str) -> dict[str, str]:
    return {"slug": slug, "status": status, "id": identifier}


def test_select_tenants_includes_active_and_suspended_by_default() -> None:
    rows = [
        tenant("acme", "ACTIVE", "01a"),
        tenant("paused", "SUSPENDED", "01b"),
        tenant("gone", "PURGED", "01c"),
    ]
    assert [row["slug"] for row in backup_all.select_tenants(rows)] == ["acme", "paused"]


def test_select_tenants_filters_and_sorts() -> None:
    rows = [
        tenant("zeta", "ACTIVE", "01a"),
        tenant("alpha", "SUSPENDED", "01b"),
    ]
    assert backup_all.select_tenants(rows, active_only=True) == [rows[0]]
    assert backup_all.select_tenants(rows, slugs=["ALPHA"]) == [rows[1]]
    assert backup_all.select_tenants(rows, slugs=["01a"]) == [rows[0]]


def test_prune_plan_keeps_newest_and_recent(tmp_path: Path) -> None:
    for stamp in ("20261101", "20261210", "20261215"):
        (tmp_path / stamp).mkdir()
    (tmp_path / "not-a-date").mkdir()

    doomed = backup_platform.prune_plan(
        [path for path in tmp_path.iterdir() if path.is_dir()],
        retention_days=14,
        today=date(2026, 12, 15),
    )
    assert [path.name for path in doomed] == ["20261101"]
    assert date(2026, 12, 1) == date(2026, 12, 15) - timedelta(days=14)


def test_prune_plan_never_deletes_the_only_dump(tmp_path: Path) -> None:
    old = tmp_path / "20200101"
    old.mkdir()
    assert backup_platform.prune_plan([old], retention_days=1, today=date(2026, 12, 15)) == []


def test_dump_path_is_dated(tmp_path: Path) -> None:
    target = backup_platform.dump_path(tmp_path, date(2026, 12, 15), "db_iam")
    assert target == tmp_path / "20261215" / "db_iam.dump"
