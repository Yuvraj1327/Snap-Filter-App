"""Renders docs/images/auto_alignment_vs_hand_tuned.png: for each of the 15 bundled filters, the
hand-tuned thumbnail the app ships (left) next to what the automatic pipeline produced from the same
picture with no per-filter setting (right).

    cd backend && .venv/bin/python scripts/render_alignment_report.py
"""

import io
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))

from app.services import filter_imaging as imaging  # noqa: E402

ASSETS = ROOT / "mobile" / "assets" / "filters"
OUT = ROOT / "docs" / "images" / "auto_alignment_vs_hand_tuned.png"
CELL = 192
PAD = 10


def main() -> None:
    items = [(p.stem, p) for folder in ("hairstyles", "beards") for p in sorted((ASSETS / folder).glob("*.webp"))]
    cols = 3  # three filters per row, each as a hand-tuned | automatic pair
    rows = (len(items) + cols - 1) // cols
    w = cols * (2 * CELL + PAD) + PAD
    h = rows * (CELL + 22 + PAD) + PAD + 24
    sheet = Image.new("RGB", (w, h), (16, 18, 26))
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 6), "left: hand-tuned thumbnail shipped with the app    right: automatic pipeline, same picture, no per-filter setting", fill=(200, 205, 215))
    for i, (slug, path) in enumerate(items):
        buf = io.BytesIO()
        Image.open(path).convert("RGBA").save(buf, "PNG")
        auto = Image.open(io.BytesIO(imaging.process_filter_image(buf.getvalue()).thumbnail_webp)).convert("RGB").resize((CELL, CELL))
        hand = Image.open(ASSETS / "thumbs" / f"{slug}.webp").convert("RGB").resize((CELL, CELL))
        x = PAD + (i % cols) * (2 * CELL + PAD)
        y = 24 + PAD + (i // cols) * (CELL + 22 + PAD)
        sheet.paste(hand, (x, y))
        sheet.paste(auto, (x + CELL, y))
        draw.text((x + 4, y + CELL + 4), slug, fill=(200, 205, 215))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
