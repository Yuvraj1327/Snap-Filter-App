#!/usr/bin/env python3
"""Export the filters that ship inside the app (the 10 originals) from the catalogue manifest into mobile/assets.

    python3 lens_studio/tools/export_bundled.py

Writes (all reproducible from lens_studio/catalog/catalog.json, nothing is hand-edited):
  * mobile/assets/models/3d/fit.json            the fit profile + name + thumbnail + sha256 of each bundled model,
  * mobile/assets/models/derived/<id>_jaw.glb   the shipping beard files (jawOpen morph; the improved rebuilds for the 4 beards whose
                                                 original generator collapsed the strand roots),
  * mobile/assets/models/previews/<id>.webp     the thumbnail of each filter: a realistic AI-generated human portrait wearing that look
                                                 (lens_studio/previews/source/<id>.png, 1254 px, generated with Codex/ImageGen; see
                                                 docs/CUSTOM_AR_ENGINE_COMPLETE.md). It is a picture for lists only: the live effect is
                                                 always the model in `asset`. A filter without a portrait has no thumbnail (the app shows a
                                                 placeholder): the old Blender mannequin renders in assets/models/thumbs/ are no longer used.

The 5 hairstyle originals are referenced where they are (mobile/assets/models/3d/, byte-identical to lens_studio/assets, never
written). The fit of every model is the one the backend's analyzer measured against the reference head (backend/app/services/model_3d.py):
the same code that fits a model uploaded through the admin panel, so a bundled and a downloaded model are treated identically.
"""
from __future__ import annotations

import hashlib
import json
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "lens_studio" / "catalog" / "catalog.json"
MOBILE = ROOT / "mobile" / "assets" / "models"


PREVIEW_SOURCE = ROOT / "lens_studio" / "previews" / "source"
PREVIEW_SIZE = 512


def export_preview(model_id: str) -> str | None:
    """Square 512 px WebP of the human portrait of [model_id]; an existing file is kept (assets are never overwritten)."""
    from PIL import Image

    src = PREVIEW_SOURCE / f"{model_id}.png"
    out = MOBILE / "previews" / f"{model_id}.webp"
    rel = f"assets/models/previews/{model_id}.webp"
    if out.exists():
        return rel
    if not src.exists():
        return None
    im = Image.open(src).convert("RGB")
    side = min(im.size)
    left, top = (im.width - side) // 2, (im.height - side) // 2
    im.crop((left, top, left + side, top + side)).resize((PREVIEW_SIZE, PREVIEW_SIZE), Image.LANCZOS).save(
        out, "WEBP", quality=82, method=6
    )
    return rel


def main() -> None:
    items = [i for i in json.loads(CATALOG.read_text())["items"] if i["bundled"]]
    (MOBILE / "derived").mkdir(parents=True, exist_ok=True)
    (MOBILE / "previews").mkdir(parents=True, exist_ok=True)
    keep = set()
    models: dict[str, dict] = {}
    for it in items:
        src = ROOT / it["model"]
        assert hashlib.sha256(src.read_bytes()).hexdigest() == it["sha256"], f"{it['id']}: catalogue is stale, rebuild it"
        if it["kind"] == "hair" and it["origin"] == "generated":
            # The five generated hairstyles that have a bundled 2D counterpart live beside (not inside) the ten originals, so
            # assets/models/3d/ keeps holding exactly the original models.
            asset = f"assets/models/generated/{it['id']}.glb"
            (MOBILE / "generated").mkdir(parents=True, exist_ok=True)
            dest = ROOT / "mobile" / asset
            if not dest.exists():
                shutil.copyfile(src, dest)
            assert dest.read_bytes() == src.read_bytes(), f"{it['id']}: bundled file differs from the catalogue model"
        elif it["kind"] == "hair":
            asset = f"assets/models/3d/{it['id']}.glb"
            assert (ROOT / "mobile" / asset).read_bytes() == src.read_bytes(), f"{it['id']}: bundled original differs"
        else:
            asset = f"assets/models/derived/{it['id']}_jaw.glb"
            shutil.copyfile(src, ROOT / "mobile" / asset)
            keep.add(Path(asset).name)
        thumb = export_preview(it["id"])
        fit = {k: v for k, v in it["analysis"]["fit"].items() if k != "template"}
        entry = {"name": it["name"], "kind": it["kind"], "asset": asset}
        if it["kind"] == "beard":
            entry["sourceAsset"] = f"assets/models/3d/{it['id']}.glb"
        if thumb:
            entry["thumbnail"] = thumb
        entry.update({"sha256": it["sha256"], "tags": it["tags"]})
        entry.update({k: v for k, v in fit.items() if k != "kind"})
        models[it["id"]] = entry
    for old in (MOBILE / "derived").glob("*.glb"):
        if old.name not in keep:
            old.unlink()  # stale derived files (the previous prototype beard) must not ship
    doc = {
        "schema": 1,
        "about": (
            "Automatic-fit profiles of the filters bundled with the app. Generated by lens_studio/tools/export_bundled.py from "
            "lens_studio/catalog/catalog.json: the fit is what backend/app/services/model_3d.py measured against the reference head "
            "(offsetCm = where the model origin sits in MediaPipe's canonical face frame, centimetres; modelScale = measured contact "
            "width against the template; occluders are model-space ellipsoids, metres). Do not edit by hand: re-run the script."
        ),
        "models": models,
    }
    (MOBILE / "3d" / "fit.json").write_text(json.dumps(doc, indent=2) + "\n")
    print(f"exported {len(models)} bundled models; derived: {sorted(keep)}")


if __name__ == "__main__":
    main()
