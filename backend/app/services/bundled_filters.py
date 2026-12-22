"""The looks built into the Flutter app. They are not in the database, so the list is a generated manifest
(`scripts/sync_bundled_filters.py` reads it from the app's own source; a test fails when the two disagree)."""

import json
from functools import lru_cache
from pathlib import Path

from app.schemas.admin_bundled import BundledFilters, BundledLook

MANIFEST = Path(__file__).resolve().parents[1] / "data" / "bundled_filters.json"


def _style(item: dict) -> str | None:
    if item["kind"] != "beard":
        return None
    return "moustache" if "mustache" in item["slug"] or "moustache" in item["slug"] else "beard"


@lru_cache(maxsize=1)
def bundled_filters() -> BundledFilters:
    data = json.loads(MANIFEST.read_text())
    items = [BundledLook(**i, style=_style(i)) for i in data["items"]]
    return BundledFilters(
        app_version=data["app_version"],
        total=len(items),
        hair=sum(i.kind == "hair" for i in items),
        beard=sum(i.kind == "beard" for i in items),
        moustache=sum(i.style == "moustache" for i in items),
        images_2d=sum(i.has_2d for i in items),
        models_3d=sum(i.has_3d for i in items),
        items=items,
    )
