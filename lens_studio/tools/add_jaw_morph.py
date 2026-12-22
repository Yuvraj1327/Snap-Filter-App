#!/usr/bin/env python3
"""Adds a `jawOpen` morph target to a beard GLB (custom 3D AR engine, phase 4).

Why: a rigid beard cannot follow an opening mouth. glTF morph targets are supported by gltfio, so the runtime can drive the
weight from MediaPipe's `jawOpen` blendshape. This script writes a NEW file; the source model is never modified.

What it does (pure standard library, deterministic, no Blender needed):
  * reads every mesh primitive's POSITION accessor,
  * computes, per vertex, the displacement that rotating the part of the beard below the lips about the jaw hinge by
    MAX_ANGLE_DEG would cause (weight 0 above the upper lip line, 1 under the lower lip, smooth in between),
  * appends those displacements as a morph target named `jawOpen` (accessors + bufferViews appended to the BIN chunk),
  * leaves every other byte of the file (materials, textures, indices, attributes) untouched.

Coordinates are the GLB's own: metres, Y up, face toward +Z, origin in the middle of the reference skull
(see lens_studio/blender/generate_filters.py: HEAD_R, FACE_C, MOUTH).

Usage: add_jaw_morph.py SRC.glb DST.glb
"""
import json
import math
import struct
import sys

# Hinge of the jaw (temporomandibular joint) in model space, metres: ear height, just behind the middle of the head.
HINGE = (0.0, -0.0145, 0.0140)
# Weight along Y (model space): 0 above UPPER (the lip line is at y = -0.068), 1 below LOWER.
UPPER = -0.058
LOWER = -0.082
MAX_ANGLE_DEG = 24.0
TARGET_NAME = "jawOpen"


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def read_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<III", data, 0)
    assert magic == 0x46546C67 and version == 2 and length == len(data), "not a GLB 2.0"
    off = 12
    json_chunk = bin_chunk = None
    while off < len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        body = data[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            json_chunk = json.loads(body.decode("utf-8"))
        elif ctype == 0x004E4942:
            bin_chunk = bytearray(body)
        off += 8 + clen
    assert json_chunk is not None and bin_chunk is not None
    return json_chunk, bin_chunk


def write_glb(path, doc, binary):
    js = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    js += b" " * ((4 - len(js) % 4) % 4)
    binary = bytes(binary) + b"\0" * ((4 - len(binary) % 4) % 4)
    total = 12 + 8 + len(js) + 8 + len(binary)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(binary), 0x004E4942) + binary)


def positions(doc, binary, accessor_index):
    acc = doc["accessors"][accessor_index]
    assert acc["componentType"] == 5126 and acc["type"] == "VEC3", "POSITION must be float VEC3"
    view = doc["bufferViews"][acc["bufferView"]]
    stride = view.get("byteStride", 12)
    base = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    return [struct.unpack_from("<3f", binary, base + i * stride) for i in range(acc["count"])]


def jaw_delta(p):
    w = smoothstep(UPPER, LOWER, p[1])  # smoothstep rises as y goes from UPPER down to LOWER because LOWER < UPPER
    if w <= 0.0:
        return (0.0, 0.0, 0.0)
    phi = math.radians(MAX_ANGLE_DEG)
    qy, qz = p[1] - HINGE[1], p[2] - HINGE[2]
    ny = qy * math.cos(phi) - qz * math.sin(phi)
    nz = qy * math.sin(phi) + qz * math.cos(phi)
    return (0.0, (ny - qy) * w, (nz - qz) * w)


def main(src, dst):
    doc, binary = read_glb(src)
    for mesh_index, mesh in enumerate(doc["meshes"]):
        for prim in mesh["primitives"]:
            if "targets" in prim:
                raise SystemExit("the model already has morph targets")
            pts = positions(doc, binary, prim["attributes"]["POSITION"])
            deltas = [jaw_delta(p) for p in pts]
            while len(binary) % 4:
                binary.append(0)
            offset = len(binary)
            for d in deltas:
                binary += struct.pack("<3f", *d)
            doc["bufferViews"].append({"buffer": 0, "byteOffset": offset, "byteLength": 12 * len(deltas), "target": 34962})
            doc["accessors"].append({
                "bufferView": len(doc["bufferViews"]) - 1, "componentType": 5126, "count": len(deltas), "type": "VEC3",
                "min": [min(d[i] for d in deltas) for i in range(3)], "max": [max(d[i] for d in deltas) for i in range(3)],
            })
            prim["targets"] = [{"POSITION": len(doc["accessors"]) - 1}]
        mesh["weights"] = [0.0]
        mesh.setdefault("extras", {})["targetNames"] = [TARGET_NAME]
    doc["buffers"][0]["byteLength"] = len(binary)
    doc.setdefault("asset", {}).setdefault("extras", {})["newlooksJawMorph"] = {
        "hinge": HINGE, "upper": UPPER, "lower": LOWER, "maxAngleDeg": MAX_ANGLE_DEG, "source": "add_jaw_morph.py",
    }
    write_glb(dst, doc, binary)
    moved = sum(1 for m in doc["meshes"] for _ in m["primitives"])
    print(f"wrote {dst}: {moved} primitives with a '{TARGET_NAME}' morph target")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(sys.argv[1], sys.argv[2])
