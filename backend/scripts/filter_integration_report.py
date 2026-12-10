#!/usr/bin/env python3
"""Real filter-integration status against the 150-filter target.

Reads the database (SUPABASE_DB_URL) and counts what actually exists. It never
invents or seeds rows. Optionally (--check-storage) confirms the asset and
thumbnail objects exist in Supabase Storage.

What the numbers mean
---------------------
* ``ready_filters``: active filters whose asset and thumbnail are set (the
  database constraint guarantees this for every active filter) and, when
  --check-storage is used, whose files exist in storage. This is CATALOG
  READINESS.
* ``integrated_ar_filters``: filters proven to render on a device with the
  selected AR SDK. The database cannot know that, and no AR SDK has been
  selected, so this is 0 until one is chosen and each filter is verified on a
  device. Thumbnails and database rows are never counted as integrated filters.

Usage (from backend/):
    python scripts/filter_integration_report.py [--target 150] [--check-storage] [--json]
"""

from __future__ import annotations

import argparse
import json
import sys
from typing import Any, Protocol

TARGET_DEFAULT = 150
MAX_LISTED = 25


class StorageLike(Protocol):
    def exists(self, bucket: str, path: str) -> bool: ...


def build_report(
    conn: Any,
    *,
    target: int = TARGET_DEFAULT,
    ar_sdk: str | None = None,
    storage: StorageLike | None = None,
    bucket_assets: str = "filter-assets",
    bucket_previews: str = "filter-previews",
) -> dict[str, Any]:
    """Counts from the live database. ``conn`` is a psycopg connection with dict rows."""
    rows = conn.execute(
        """select f.id::text as id, f.name, f.is_active, f.asset_path, f.thumbnail_path,
                  c.name as category, c.is_active as category_active
             from public.filters f
             join public.filter_categories c on c.id = f.category_id
            order by c.sort_order, c.name, f.sort_order, f.name"""
    ).fetchall()
    categories = conn.execute("select count(*) as n from public.filter_categories").fetchone()["n"]

    total = len(rows)
    active = [r for r in rows if r["is_active"]]
    with_files = [r for r in rows if r["asset_path"] and r["thumbnail_path"]]
    missing_asset = [r for r in rows if not r["asset_path"]]
    missing_thumbnail = [r for r in rows if not r["thumbnail_path"]]

    # Visible to customers: active filter inside an active category.
    visible = [r for r in active if r["category_active"]]

    storage_missing: list[dict[str, str]] = []
    if storage is not None:
        for r in with_files:
            if not storage.exists(bucket_assets, r["asset_path"]):
                storage_missing.append({"id": r["id"], "name": r["name"], "object": "asset"})
            if not storage.exists(bucket_previews, r["thumbnail_path"]):
                storage_missing.append({"id": r["id"], "name": r["name"], "object": "thumbnail"})
    broken_ids = {m["id"] for m in storage_missing}

    ready = [r for r in visible if r["id"] not in broken_ids]
    ready_ids = {r["id"] for r in ready}

    return {
        "target": target,
        "categories": categories,
        "filter_rows": total,
        "active_rows": len(active),
        "visible_to_customers": len(visible),
        "with_asset_and_thumbnail_paths": len(with_files),
        "rows_missing_asset": len(missing_asset),
        "rows_missing_thumbnail": len(missing_thumbnail),
        "storage_checked": storage is not None,
        "storage_objects_missing": storage_missing[:MAX_LISTED],
        "ready_filters": len(ready),
        "still_needed_for_target": max(target - len(ready), 0),
        "ar_sdk_selected": ar_sdk,
        # Not knowable from the database; see the module docstring.
        "integrated_ar_filters": 0 if ar_sdk is None else None,
        "integration_note": (
            "No AR SDK is selected, so no filter can be rendered: 0 integrated."
            if ar_sdk is None
            else f"SDK '{ar_sdk}' chosen: each filter must still be verified on a device; the database cannot show this."
        ),
        "unready_rows": [
            {"id": r["id"], "name": r["name"], "category": r["category"], "active": r["is_active"],
             "has_asset": bool(r["asset_path"]), "has_thumbnail": bool(r["thumbnail_path"])}
            for r in rows
            if r["id"] not in ready_ids
        ][:MAX_LISTED],
    }


def format_report(report: dict[str, Any]) -> str:
    ar = report["integrated_ar_filters"]
    lines = [
        "FILTER INTEGRATION STATUS",
        "=" * 40,
        f"Target filters .................. {report['target']}",
        f"Categories in database .......... {report['categories']}",
        f"Filter rows in database ......... {report['filter_rows']}",
        f"  active ........................ {report['active_rows']}",
        f"  visible to customers .......... {report['visible_to_customers']}",
        f"  with asset + thumbnail ........ {report['with_asset_and_thumbnail_paths']}",
        f"  missing asset ................. {report['rows_missing_asset']}",
        f"  missing thumbnail ............. {report['rows_missing_thumbnail']}",
        f"Storage objects verified ........ {'yes' if report['storage_checked'] else 'NO (run with --check-storage)'}",
        f"Catalog-ready filters ........... {report['ready_filters']} / {report['target']}",
        f"Still needed for the target ..... {report['still_needed_for_target']}",
        f"AR filters integrated (rendering) {'unknown (verify on device)' if ar is None else ar} / {report['target']}",
        "",
        report["integration_note"],
    ]
    if report["storage_objects_missing"]:
        lines += ["", "Rows pointing at missing storage objects:"]
        lines += [f"  - {m['name']} ({m['object']})" for m in report["storage_objects_missing"]]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--target", type=int, default=TARGET_DEFAULT)
    parser.add_argument("--ar-sdk", default=None, help="Name of the approved AR SDK, once one is chosen.")
    parser.add_argument("--check-storage", action="store_true", help="Confirm files exist in Supabase Storage.")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)

    import psycopg
    from psycopg.rows import dict_row

    from app.config import get_settings
    from app.integrations.storage import UnconfiguredStorage, create_storage_client

    settings = get_settings()
    dsn = settings.supabase_db_url.get_secret_value()
    if not dsn:
        print("SUPABASE_DB_URL is not set; cannot read the database.", file=sys.stderr)
        return 2

    storage = create_storage_client(settings) if args.check_storage else None
    if isinstance(storage, UnconfiguredStorage):
        print("--check-storage needs SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY (server-side only).", file=sys.stderr)
        return 2
    with psycopg.connect(dsn, autocommit=True, row_factory=dict_row) as conn:
        report = build_report(
            conn,
            target=args.target,
            ar_sdk=args.ar_sdk,
            storage=storage,
            bucket_assets=settings.supabase_bucket_filter_assets,
            bucket_previews=settings.supabase_bucket_filter_previews,
        )
    print(json.dumps(report, indent=2) if args.json else format_report(report))
    return 0


if __name__ == "__main__":
    sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parents[1]))
    raise SystemExit(main())
