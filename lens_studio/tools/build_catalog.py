#!/usr/bin/env python3
"""Build the 150-filter catalogue manifest from the generated models (reproducible, local, no network).

    python3 lens_studio/tools/build_catalog.py [--skip-render]

Run after `generate_filters.py` (the 10 originals), `generate_catalog.py` (90 hair + 45 beards) and `generate_catalog.py --improved`
(fixed copies of 4 original strand beards). It

  1. derives the shipping beard files `<id>_jaw.glb` (a `jawOpen` morph target added by add_jaw_morph.py; sources untouched),
  2. renders a thumbnail and two previews per model with Blender (render_previews.py) and converts them to JPEG,
  3. measures every shipping GLB with backend/app/services/model_3d.py (validity, size, triangles, textures, template fit), and
  4. writes lens_studio/catalog/catalog.json plus lens_studio/catalog/{thumbnails,previews}/.

Nothing is uploaded anywhere. Originals under lens_studio/assets/<original id>/ are never written to.
"""
from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
sys.path.insert(0, str(ROOT / "lens_studio" / "blender"))
sys.path.insert(0, str(ROOT / "lens_studio" / "tools"))

import add_jaw_morph  # noqa: E402
from app.services.model_3d import analyze_glb  # noqa: E402
from catalog_specs import IMPROVED_HAIR, NEW_BEARD_NAMES, NEW_HAIR, ORIGINAL_BEARD, ORIGINAL_HAIR  # noqa: E402
from PIL import Image  # noqa: E402

ASSETS = ROOT / "lens_studio" / "assets"
IMPROVED = ROOT / "lens_studio" / "improved" / "assets"
OUT = ROOT / "lens_studio" / "catalog"
FIXED_ORIGINAL_BEARDS = {"short_boxed_beard", "full_beard", "goatee", "mustache"}  # roots collapsed to the centre in the originals
# Generator modes that only approximate their real-world look (reviewed on the preview renders). They are valid, fitted models, but a
# person must decide whether they are good enough to publish; the admin panel and the docs show this note.
APPROXIMATE_STYLES = {
    "ropes": "Approximation: drawn as long strand cards, not as real braids / locs / twists (they look like loose long hair).",
    "rows": "Approximation: cornrows are drawn as combed strand rows; the braided tails look like loose strands.",
}
# The 2D filters that ship in the app (mobile/lib/features/filters/data/bundled_filters.dart) have a 3D counterpart bundled too: the ten
# originals plus these five generated hairstyles (pompadour, undercut, slick_back, wavy_medium, long_layered). Everything else is downloaded.
BUNDLED_GENERATED_HAIR = {"pompadour", "undercut", "slick_back", "wavy_medium", "long_layered"}
BUNDLED = {i for i, _ in ORIGINAL_HAIR + ORIGINAL_BEARD} | BUNDLED_GENERATED_HAIR
BLENDER = "/opt/homebrew/bin/blender"


def hair_tags(p: dict) -> list[str]:
    longest = max(p["top"], p["side"], p["back"])
    tags = ["short" if longest < 0.04 else "medium" if longest < 0.095 else "long"]
    if p["mode"] == "ropes":
        tags.append("locs")
    elif p["mode"] == "afro":
        tags.append("curly")
    elif p["curl"][0] > 0:
        tags.append("curly" if p["curl"][1] >= 0.009 and p["curl"][0] >= 1.8 else "wavy")
    else:
        tags.append("straight")
    if p["fade"] is not None or p["side"] < 0.006:
        tags.append("fade")
    return tags


def beard_tags(id_: str, length: float, speckle: float) -> list[str]:
    if speckle > 0:
        return ["stubble"]
    t = ["short" if length <= 0.03 else "long"]
    if "mustache" in id_ or id_ in ("fu_manchu", "imperial_beard", "zappa_style"):
        t.append("mustache")
    if any(k in id_ for k in ("goatee", "soul", "chin", "van_dyke", "balbo", "anchor", "circle", "spade", "ducktail")):
        t.append("chin")
    if any(k in id_ for k in ("mutton", "sideburn", "hulihee", "dutch")):
        t.append("sideburns")
    return t


def entries() -> list[dict]:
    items = []
    for i, (id_, name) in enumerate(ORIGINAL_HAIR):
        items.append({"id": id_, "name": name, "kind": "hair", "origin": "original", "src": ASSETS / id_ / f"{id_}.glb", "tags": []})
    for id_, name, p in NEW_HAIR:
        issue = APPROXIMATE_STYLES.get(p["mode"])
        retuned = id_ in IMPROVED_HAIR  # the first version did not look like its name: the shipped file is the re-tuned rebuild
        p = {**p, **IMPROVED_HAIR.get(id_, {})}
        items.append({"id": id_, "name": name, "kind": "hair", "origin": "generated",
                      "src": (IMPROVED if retuned else ASSETS) / id_ / f"{id_}.glb", "tags": hair_tags(p), "knownIssue": issue,
                      "note": "Re-tuned rebuild (the first version was a dishevelled curly quiff, not a wavy medium cut)." if retuned else None})
    for id_, name in ORIGINAL_BEARD:
        src = (IMPROVED / id_ / f"{id_}.glb") if id_ in FIXED_ORIGINAL_BEARDS else (ASSETS / id_ / f"{id_}.glb")
        items.append({"id": id_, "name": name, "kind": "beard", "origin": "original", "src": src, "tags": [],
                      "note": "The original GLB's strand roots collapse to the face centre (generator bug); the shipped file is the fixed rebuild." if id_ in FIXED_ORIGINAL_BEARDS else None})
    for id_, name in NEW_BEARD_NAMES:
        meta = json.loads((ASSETS / id_ / "meta.json").read_text())
        items.append({"id": id_, "name": name, "kind": "beard", "origin": "generated", "src": ASSETS / id_ / f"{id_}.glb",
                      "tags": beard_tags(id_, meta.get("length_m", 0.0), 1.0 if ("stubble" in id_ or "shadow" in id_) else 0.0)})
    return items


def main() -> None:
    skip_render = "--skip-render" in sys.argv
    items = entries()
    (OUT / "thumbnails").mkdir(parents=True, exist_ok=True)
    (OUT / "previews").mkdir(parents=True, exist_ok=True)

    # 1. shipping files
    for it in items:
        if it["kind"] == "beard":
            jaw = it["src"].with_name(f"{it['id']}_jaw.glb")
            add_jaw_morph.main(str(it["src"]), str(jaw)) if not jaw.exists() or jaw.stat().st_mtime < it["src"].stat().st_mtime else None
            it["ship"] = jaw
        else:
            it["ship"] = it["src"]

    # 2. previews
    jobs = [{"id": it["id"], "kind": it["kind"], "glb": str(it["ship"]), "front": str(OUT / "previews" / f"{it['id']}_front.png"),
             "side": str(OUT / "previews" / f"{it['id']}_side.png")} for it in items]
    if not skip_render:
        tmp = OUT / "_jobs.json"
        tmp.write_text(json.dumps(jobs))
        subprocess.run([BLENDER, "-b", "-P", str(ROOT / "lens_studio/blender/render_previews.py"), "--", "--jobs", str(tmp)], check=True,
                       stdout=subprocess.DEVNULL)
        tmp.unlink()
    for it, j in zip(items, jobs):
        for key, out_name in (("front", "front"), ("side", "side")):
            png = Path(j[key])
            if png.exists():
                im = Image.open(png).convert("RGB")
                im.save(OUT / "previews" / f"{it['id']}_{out_name}.jpg", quality=82, optimize=True)
                if key == "front":
                    im.resize((256, 256), Image.LANCZOS).save(OUT / "thumbnails" / f"{it['id']}.jpg", quality=84, optimize=True)
                png.unlink()

    # 3. measure and 4. manifest
    out_items = []
    for it in items:
        data = it["ship"].read_bytes()
        a = analyze_glb(data)
        thumb = OUT / "thumbnails" / f"{it['id']}.jpg"
        rec = {
            "id": it["id"], "name": it["name"], "kind": it["kind"], "category": "Hairstyles" if it["kind"] == "hair" else "Beards",
            "type": "3D AR", "origin": it["origin"], "tags": it["tags"], "bundled": it["id"] in BUNDLED,
            "model": str(it["ship"].relative_to(ROOT)), "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
            "thumbnail": str(thumb.relative_to(ROOT)) if thumb.exists() else None,
            "previews": [str((OUT / "previews" / f"{it['id']}_{v}.jpg").relative_to(ROOT)) for v in ("front", "side")],
            "previewKind": "mannequin_render", "analysis": a.to_meta(),
        }
        if it.get("knownIssue"):
            rec["knownIssue"] = it["knownIssue"]
        if it.get("note"):
            rec["note"] = it["note"]
        if it["origin"] == "original":
            rec["sourceModel"] = str((ASSETS / it["id"] / f"{it['id']}.glb").relative_to(ROOT))
        out_items.append(rec)

    ok = sum(1 for r in out_items if r["analysis"]["status"] == "ok")
    manifest = {
        "schema": 1,
        "about": "150-filter New Looks custom 3D AR catalogue. Generated by lens_studio/tools/build_catalog.py; nothing here is uploaded or published.",
        "counts": {"total": len(out_items), "hair": sum(r["kind"] == "hair" for r in out_items),
                   "beard": sum(r["kind"] == "beard" for r in out_items), "validOk": ok,
                   "bytesTotal": sum(r["bytes"] for r in out_items), "bytesBundled": sum(r["bytes"] for r in out_items if r["bundled"])},
        "items": out_items,
    }
    (OUT / "catalog.json").write_text(json.dumps(manifest, indent=1))
    print(json.dumps(manifest["counts"], indent=1))
    for r in out_items:
        if r["analysis"]["status"] != "ok":
            print("NOT OK:", r["id"], r["analysis"]["status"], r["analysis"]["problems"], r["analysis"]["warnings"][:1])


if __name__ == "__main__":
    main()
