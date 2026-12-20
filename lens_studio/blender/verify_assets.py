"""Static checks of the generated models (no Blender needed): `python3 lens_studio/blender/verify_assets.py`.

Reads each .glb header and JSON chunk and checks what can be checked without a renderer: valid container,
triangle budget, texture count/size, materials, finite bounds, and that hair sits on the upper head and beards
on the lower face of the reference head the models were grown on. It does NOT check how a model looks on a
real face: that needs Lens Studio and a device.
"""

import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "assets"
HAIR = ["classic_short", "textured_crop", "side_part", "modern_quiff", "curly_top"]
BEARD = ["light_stubble", "short_boxed_beard", "full_beard", "goatee", "mustache"]
MAX_TRIANGLES = {"hair": 35_000, "beard": 25_000}
MAX_GLB_BYTES = 4 * 1024 * 1024


def read_glb(path: Path) -> dict:
    data = path.read_bytes()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    assert magic == b"glTF" and version == 2 and length == len(data), "not a valid GLB 2.0 container"
    clen, ctype = struct.unpack_from("<I4s", data, 12)
    assert ctype == b"JSON"
    return json.loads(data[20 : 20 + clen])


def check(style: str, kind: str) -> list[str]:
    problems = []
    path = ROOT / style / f"{style}.glb"
    if not path.exists():
        return [f"missing {path.name}"]
    if path.stat().st_size > MAX_GLB_BYTES:
        problems.append(f"{path.stat().st_size // 1024} KB is over the {MAX_GLB_BYTES // 1024} KB budget")
    g = read_glb(path)
    tris = 0
    lo, hi = [1e9] * 3, [-1e9] * 3
    for mesh in g["meshes"]:
        for prim in mesh["primitives"]:
            tris += g["accessors"][prim["indices"]]["count"] // 3
            acc = g["accessors"][prim["attributes"]["POSITION"]]
            for i in range(3):
                lo[i], hi[i] = min(lo[i], acc["min"][i]), max(hi[i], acc["max"][i])
            if "TEXCOORD_0" not in prim["attributes"]:
                problems.append("a primitive has no UVs")
    if tris > MAX_TRIANGLES[kind]:
        problems.append(f"{tris} triangles (budget {MAX_TRIANGLES[kind]})")
    if not g.get("materials") or not g.get("images"):
        problems.append("no material or texture")
    for img in g.get("images", []):
        if img.get("mimeType") != "image/png":
            problems.append(f"texture is {img.get('mimeType')}")
    # glTF is Y up with the face towards +Z: head half-height 0.115, half-depth 0.095, half-width 0.078
    if not all(-0.2 < v < 0.2 for v in lo + hi):
        problems.append(f"bounds out of range {lo} {hi}")
    if kind == "hair" and not (hi[1] > 0.09 and lo[1] > -0.1):
        problems.append(f"hair should cover the crown and stay above the neck: y {lo[1]:.3f}..{hi[1]:.3f}")
    if kind == "beard" and not (hi[1] < 0.0 and lo[1] > -0.18):  # long beards hang up to ~5 cm below the chin
        problems.append(f"beard should sit on the lower face: y {lo[1]:.3f}..{hi[1]:.3f}")
    print(f"{style:<18} {kind:<6} {tris:>6} tris  {path.stat().st_size // 1024:>5} KB  "
          f"bounds(cm) x {lo[0]*100:5.1f}..{hi[0]*100:5.1f}  y {lo[1]*100:5.1f}..{hi[1]*100:5.1f}  z {lo[2]*100:5.1f}..{hi[2]*100:5.1f}  "
          f"{'OK' if not problems else 'PROBLEM'}")
    return problems


if __name__ == "__main__":
    bad = {s: p for kind, names in (("hair", HAIR), ("beard", BEARD)) for s in names if (p := check(s, kind))}
    for s, p in bad.items():
        print(f"  {s}: " + "; ".join(p))
    sys.exit(1 if bad else 0)
