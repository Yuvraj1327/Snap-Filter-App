"""Regenerates `app/data/bundled_filters.json`: the looks that ship INSIDE the Flutter app (not in the database).

The admin panel shows them next to the database catalogue, so the totals match what a customer can actually use. The list is read
from the app's own source files, never typed by hand:

    python scripts/sync_bundled_filters.py          # rewrite the JSON
    python scripts/sync_bundled_filters.py --check  # exit 1 when it is out of date (the test suite does the same)

Run it whenever a filter is added to / removed from `mobile/lib/features/filters/data/bundled_filters.dart` or
`mobile/lib/features/custom_ar/renderer/domain/ar_model_catalog.dart`.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MOBILE = ROOT / "mobile"
OUT = ROOT / "backend" / "app" / "data" / "bundled_filters.json"
FILTERS_2D = MOBILE / "lib/features/filters/data/bundled_filters.dart"
MODELS_3D = MOBILE / "lib/features/custom_ar/renderer/domain/ar_model_catalog.dart"
PUBSPEC = MOBILE / "pubspec.yaml"


def build() -> dict:
    two_d = re.findall(
        r"BundledFilter\(slug: '([a-z_]+)', name: '([^']+)', isBeard: (true|false)", FILTERS_2D.read_text()
    )
    three_d = re.findall(
        r"ArModel\(id: '([a-z_]+)', name: '([^']+)', category: ArModelCategory\.(hairstyle|beard)", MODELS_3D.read_text()
    )
    if not two_d:
        raise SystemExit("No bundled 2D filters found: the Dart source changed shape, update this script.")
    version = re.search(r"^version:\s*(\S+)", PUBSPEC.read_text(), re.M).group(1)
    looks: dict[str, dict] = {}
    for slug, name, is_beard in two_d:
        looks[slug] = {"slug": slug, "name": name, "kind": "beard" if is_beard == "true" else "hair", "has_2d": True, "has_3d": False}
    for slug, name, category in three_d:
        kind = "beard" if category == "beard" else "hair"
        item = looks.setdefault(slug, {"slug": slug, "name": name, "kind": kind, "has_2d": False, "has_3d": False})
        item["has_3d"] = True
    return {"app_version": version, "items": list(looks.values())}


def main() -> int:
    data = build()
    text = json.dumps(data, indent=2) + "\n"
    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text() != text:
            print("bundled_filters.json is out of date: run scripts/sync_bundled_filters.py")
            return 1
        return 0
    OUT.write_text(text)
    print(f"{len(data['items'])} looks written to {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
