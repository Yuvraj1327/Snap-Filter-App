"""Tiny GLB builder for tests (a few triangles, optional embedded PNG)."""

import io
import json
import struct

from PIL import Image


def png_bytes(w=8, h=8, color=(120, 80, 40, 255)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGBA", (w, h), color).save(buf, "PNG")
    return buf.getvalue()


def make_glb(positions, indices=None, *, doc_patch=None, texture: bytes | None = None, version=2, truncate=0) -> bytes:
    """positions: list of (x, y, z) metres. indices: triangle list (default sequential)."""
    pos_blob = b"".join(struct.pack("<3f", *p) for p in positions)
    idx = indices if indices is not None else list(range(len(positions)))
    idx_blob = struct.pack(f"<{len(idx)}H", *idx)
    idx_blob += b"\0" * ((4 - len(idx_blob) % 4) % 4)
    binary = pos_blob + idx_blob
    views = [
        {"buffer": 0, "byteOffset": 0, "byteLength": len(pos_blob), "target": 34962},
        {"buffer": 0, "byteOffset": len(pos_blob), "byteLength": len(idx) * 2, "target": 34963},
    ]
    xs, ys, zs = zip(*positions, strict=True)
    doc = {
        "asset": {"version": "2.0"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1, "material": 0}]}],
        "materials": [{"pbrMetallicRoughness": {"baseColorFactor": [0.2, 0.1, 0.05, 1]}, "alphaMode": "BLEND"}],
        "accessors": [
            {
                "bufferView": 0,
                "componentType": 5126,
                "count": len(positions),
                "type": "VEC3",
                "min": [min(xs), min(ys), min(zs)],
                "max": [max(xs), max(ys), max(zs)],
            },
            {"bufferView": 1, "componentType": 5123, "count": len(idx), "type": "SCALAR"},
        ],
        "bufferViews": views,
    }
    if texture is not None:
        off = len(binary)
        binary += texture + b"\0" * ((4 - len(texture) % 4) % 4)
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(texture)})
        doc["images"] = [{"bufferView": 2, "mimeType": "image/png"}]
        doc["textures"] = [{"source": 0}]
        doc["materials"][0]["pbrMetallicRoughness"]["baseColorTexture"] = {"index": 0}
    doc["buffers"] = [{"byteLength": len(binary)}]
    if doc_patch:
        doc_patch(doc)
    js = json.dumps(doc).encode()
    js += b" " * ((4 - len(js) % 4) % 4)
    body = struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(binary), 0x004E4942) + binary
    total = 12 + len(body)
    out = struct.pack("<III", 0x46546C67, version, total) + body
    return out[: len(out) - truncate] if truncate else out


def cap_on_skull(n=40):
    """A shell hugging the template skull top (hair-like) as triangles."""
    import math

    pts = []
    for i in range(n):
        a, b = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        for u, v in ((a, 0.3), (b, 0.3), (a, 1.7)):
            pts.append((0.0789 * math.sin(v) * math.cos(u), 0.1163 * math.cos(v), 0.0961 * math.sin(v) * math.sin(u)))
    return pts


def chin_beard(n=40):
    """A shell hugging the template lower face (beard-like)."""
    import math

    pts = []
    for i in range(n):
        a, b = math.pi * i / n, math.pi * (i + 1) / n
        for u, y in ((a, -0.10), (b, -0.10), (a, -0.07)):
            pts.append((0.0719 * math.cos(u), y - 0.0, 0.012 + 0.0891 * math.sin(u)))
    return pts
