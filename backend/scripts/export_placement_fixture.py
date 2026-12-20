"""Writes mobile/test/fixtures/filter_placements.json: the analyzer's output for the 15 bundled filters.

The Flutter tests check their placement maths against it (same metadata in, same picture rectangle on
the template face out), and `tests/test_filter_placement.py` fails when it is stale.

    cd backend && .venv/bin/python scripts/export_placement_fixture.py
"""

import io
import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from app.services import filter_imaging as imaging  # noqa: E402

ASSETS = ROOT / "mobile" / "assets" / "filters"
OUT = ROOT / "mobile" / "test" / "fixtures" / "filter_placements.json"


def main() -> None:
    result = {}
    for folder in ("hairstyles", "beards"):
        for path in sorted((ASSETS / folder).glob("*.webp")):
            buf = io.BytesIO()
            Image.open(path).convert("RGBA").save(buf, "PNG")
            r = imaging.process_filter_image(buf.getvalue())
            rect = [round(v, 2) for v in imaging.layout_on_template(r.placement)]
            result[path.stem] = {"placement": r.placement, "template_rect": rect}
    # Same order as the test builds it: hair in HAIR order, then beards; compare as dicts so order is free.
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(result, indent=1, sort_keys=True) + "\n")
    print(f"wrote {OUT} ({len(result)} filters)")


if __name__ == "__main__":
    main()
