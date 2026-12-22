"""Automatic thumbnail and preview for an uploaded 3D model, drawn on the server with Pillow (no GPU, no Blender).

This is a SCHEMATIC render: the model's triangles are projected orthographically (front and side), flat-shaded with the average colour of
each material's texture and painted back to front over a plain template head. It shows size, shape and where the model sits on the head.
It does not show strand detail, transparency or real lighting; the filter list labels such a preview as automatic. An admin can replace the
thumbnail with a better picture (the existing asset manager); the 150 catalogue thumbnails are real Blender renders instead.
"""

from __future__ import annotations

import io
import math

from PIL import Image, ImageDraw

from app.services.model_3d import (
    FACE,
    SKULL,
    GlbError,
    _world_meshes,
    parse_glb,
    read_accessor,
)

BG = (104, 108, 114)
SKIN = (236, 214, 200)
SS = 2  # supersampling
MAX_DRAWN_TRIANGLES = 160_000


def _material_colours(doc: dict, binary: bytes) -> list[tuple[int, int, int]]:
    """Average opaque colour of every material (base colour factor x mean of the base texture's opaque pixels)."""
    out: list[tuple[int, int, int]] = []
    images = doc.get("images") or []
    textures = doc.get("textures") or []
    for m in doc.get("materials") or []:
        pbr = m.get("pbrMetallicRoughness", {})
        factor = pbr.get("baseColorFactor", [1, 1, 1, 1])
        rgb = [factor[0], factor[1], factor[2]]
        tex = (pbr.get("baseColorTexture") or {}).get("index")
        if tex is not None and 0 <= tex < len(textures):
            src = textures[tex].get("source")
            if src is not None and 0 <= src < len(images) and "bufferView" in images[src]:
                view = doc["bufferViews"][images[src]["bufferView"]]
                start = int(view.get("byteOffset", 0))
                try:
                    im = Image.open(io.BytesIO(binary[start : start + int(view["byteLength"])])).convert("RGBA")
                    im.thumbnail((48, 48))
                    px = [p for p in im.getdata() if p[3] > 64]
                    if px:
                        mean = [sum(p[c] for p in px) / len(px) / 255.0 for c in range(3)]
                        rgb = [rgb[c] * mean[c] for c in range(3)]
                except Exception:  # an undecodable texture only costs the colour, never the upload
                    pass
        out.append(tuple(int(max(0.0, min(1.0, v)) * 255) for v in rgb))  # type: ignore[arg-type]
    return out or [(120, 80, 50)]


def _triangles(doc: dict, binary: bytes) -> list[tuple[tuple, tuple, tuple, tuple[int, int, int]]]:
    colours = _material_colours(doc, binary)
    meshes = doc["meshes"]
    tris: list = []
    for mesh_idx, w in _world_meshes(doc):
        for prim in meshes[mesh_idx]["primitives"]:
            pos = read_accessor(doc, binary, prim["attributes"]["POSITION"])
            world = [
                (
                    w[0] * p[0] + w[4] * p[1] + w[8] * p[2] + w[12],
                    w[1] * p[0] + w[5] * p[1] + w[9] * p[2] + w[13],
                    w[2] * p[0] + w[6] * p[1] + w[10] * p[2] + w[14],
                )
                for p in pos
            ]
            col = colours[min(prim.get("material", 0) or 0, len(colours) - 1)]
            idx = (
                [i[0] for i in read_accessor(doc, binary, prim["indices"])]
                if "indices" in prim
                else list(range(len(world)))
            )
            for k in range(0, len(idx) - 2, 3):
                tris.append((world[idx[k]], world[idx[k + 1]], world[idx[k + 2]], col))
    return tris


def _draw_view(tris: list, view: str, kind: str | None, size: int) -> Image.Image:
    """One square view. front: x right, y up, nearer = +z.  side: face toward the left, nearer = +x."""
    px = size * SS
    img = Image.new("RGB", (px, px), BG)
    d = ImageDraw.Draw(img)
    center, half = {"hair": ((0.0, 0.03), 0.20), "beard": ((0.0, -0.075), 0.13)}.get(kind or "", ((0.0, 0.0), 0.22))
    if tris:  # long models are never cut off
        ys = [v[1] for t in tris for v in t[:3]]
        lo, hi = min(ys), max(ys)
        half = max(half, (hi - lo) / 2 + 0.02, abs((hi + lo) / 2 - center[1]) + 0.02)
    scale = px / (2 * half)

    def sx(x: float, z: float) -> float:
        return px / 2 + ((x - center[0]) if view == "front" else -z) * scale

    def sy(y: float) -> float:
        return px / 2 - (y - center[1]) * scale

    # template head: skull, lower face, neck
    if view == "front":
        for e in (SKULL, FACE):
            cx, cy, _ = e["center"]
            rx, ry, _ = e["radii"]
            d.ellipse([sx(cx - rx, 0), sy(cy + ry), sx(cx + rx, 0), sy(cy - ry)], fill=SKIN)
        d.rectangle([sx(-0.05, 0), sy(-0.10), sx(0.05, 0), sy(-0.25)], fill=SKIN)
    else:
        for e in (SKULL, FACE):
            _, cy, cz = e["center"]
            _, ry, rz = e["radii"]
            d.ellipse([sx(0, cz + rz), sy(cy + ry), sx(0, cz - rz), sy(cy - ry)], fill=SKIN)
        d.rectangle([sx(0, 0.045), sy(-0.10), sx(0, -0.065), sy(-0.25)], fill=SKIN)

    light = (-0.4, 0.5, 0.75) if view == "front" else (0.75, 0.5, 0.4)
    ln = math.sqrt(sum(c * c for c in light))
    light = tuple(c / ln for c in light)
    depth_axis = 2 if view == "front" else 0
    drawn = []
    for a, b, c, col in tris[:MAX_DRAWN_TRIANGLES]:
        depth = (a[depth_axis] + b[depth_axis] + c[depth_axis]) / 3
        drawn.append((depth, a, b, c, col))
    drawn.sort(key=lambda t: t[0])  # far first
    for _, a, b, c, col in drawn:
        ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
        nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        nl = math.sqrt(nx * nx + ny * ny + nz * nz) or 1.0
        shade = 0.55 + 0.45 * abs((nx * light[0] + ny * light[1] + nz * light[2]) / nl)
        fill = tuple(min(255, int(ch * shade * 1.2 + 20)) for ch in col)
        d.polygon([(sx(a[0], a[2]), sy(a[1])), (sx(b[0], b[2]), sy(b[1])), (sx(c[0], c[2]), sy(c[1]))], fill=fill)
    return img.resize((size, size), Image.LANCZOS)


def render_previews(data: bytes, kind: str | None) -> tuple[bytes, bytes]:
    """(thumbnail WebP 256x256, preview WebP 2 views side by side). Raises GlbError for an unreadable file."""
    doc, binary = parse_glb(data)
    try:
        tris = _triangles(doc, binary)
    except (KeyError, IndexError, TypeError, ValueError) as exc:
        raise GlbError("The model could not be drawn.") from exc
    front = _draw_view(tris, "front", kind, 320)
    side = _draw_view(tris, "side", kind, 320)
    thumb = front.resize((256, 256), Image.LANCZOS)
    preview = Image.new("RGB", (640, 320), BG)
    preview.paste(front, (0, 0))
    preview.paste(side, (320, 0))
    out = []
    for im in (thumb, preview):
        buf = io.BytesIO()
        im.save(buf, "WEBP", quality=82)
        out.append(buf.getvalue())
    return out[0], out[1]
