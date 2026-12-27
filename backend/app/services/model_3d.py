"""Validation and automatic fitting metadata for 3D hairstyle / beard models (GLB).

Input: the bytes of a GLB file. Output: a `ModelAnalysis` that says whether the file is safe for the on-device renderer and, if so,
what kind of model it is and how it fits the face. Nothing here is typed in by an admin: every number is measured from the geometry.

The consistent fitting template
-------------------------------
Every New Looks model is authored on ONE reference head (the Blender generator's ellipsoid skull / lower-face; see
`lens_studio/blender/generate_filters.py`): metres, glTF Y-up, face toward +Z, origin in the middle of the skull. The app places that
head on MediaPipe's canonical face with a fixed, per-kind offset (`TEMPLATE`), found once by fitting the template to the canonical mesh.
For a given model this module MEASURES, against the same template:

* kind (hair / beard) from where the vertices are,
* penetration: the share of vertices inside the template skull / face (a model that sinks into the head is flagged),
* contact: the share of vertices within 1 cm of the template surface (a model that floats away from the head is flagged),
* modelScale: the head-contact width of the model against the template's, so a model authored slightly larger is normalised (a narrower
  contact is a style, not a smaller model, and keeps scale 1),
* bounds, triangle/vertex counts, materials, textures, morph targets (a `jawOpen` target is what lets a beard follow the mouth).

A model that is not authored on the template (an arbitrary downloaded GLB) is NOT silently accepted as fitted: it gets status
`needs_review` with the measured reason, and the admin must replace it. Pure standard library on purpose (the backend has no numpy).
"""

from __future__ import annotations

import hashlib
import json
import math
import struct
from dataclasses import dataclass, field
from typing import Any

GLB_MAGIC = 0x46546C67
CHUNK_JSON = 0x4E4F534A
CHUNK_BIN = 0x004E4942

FIT_SCHEMA = 1

# Mobile budgets (hard limits make a file "invalid"; soft ones only warn).
MAX_BYTES = 8 * 1024 * 1024
MAX_TRIANGLES = 140_000
MAX_TEXTURE_DIM = 2048
MAX_TEXTURES = 8
MAX_MATERIALS = 8
MAX_MESHES = 8
WARN_BYTES = int(3.5 * 1024 * 1024)
WARN_TRIANGLES = 90_000

# Extensions the on-device loader (Filament gltfio 1.75.1, as built) is NOT guaranteed to decode or that change geometry unpredictably.
UNSUPPORTED_REQUIRED = {
    "KHR_draco_mesh_compression",
    "EXT_meshopt_compression",
    "KHR_texture_basisu",
    "EXT_texture_webp",
    "KHR_mesh_quantization_unknown",
}

# Template ellipsoids in glTF coordinates (metres): centre, radii (x, y, z).
SKULL = {"center": (0.0, 0.0, 0.0), "radii": (0.078, 0.115, 0.095)}
FACE = {"center": (0.0, -0.04, 0.012), "radii": (0.071, 0.078, 0.088)}

TEMPLATE = {
    "hair": {
        "offsetCm": [0.0, 2.7, -4.2],
        "occluders": [
            {"centerM": [0.0, 0.0, 0.0], "radiiM": [0.078, 0.115, 0.095], "minYM": -0.02, "scale": 0.985},
            # Lower face: hides the back-of-head hair that would otherwise be drawn through the eyes, nose and cheeks (the skull
            # ellipsoid above stops at eye level). Same shape the app adds on its own for older hair profiles.
            {"centerM": [0.0, -0.0425, 0.015], "radiiM": [0.071, 0.078, 0.088], "minYM": -0.2, "scale": 0.985},
        ],
    },
    "beard": {
        "offsetCm": [0.0, 2.45, -3.9],
        "chinModelYCm": -11.8,
        "occluders": [
            {"centerM": [0.0, -0.04, 0.012], "radiiM": [0.071, 0.078, 0.088], "minYM": -0.062, "scale": 0.985}
        ],
    },
}
ADAPT_RANGE = 0.10
JAW_MORPH = "jawOpen"
JAW_GAIN = 1.2

_COMPONENT = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
_TYPE_COUNT = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}


class GlbError(ValueError):
    """The file is not a usable GLB; the message is safe to show to an admin."""


@dataclass
class ModelAnalysis:
    status: str = "invalid"  # ok | needs_review | invalid
    kind: str | None = None
    problems: list[str] = field(default_factory=list)  # make the file unusable
    warnings: list[str] = field(default_factory=list)  # usable, but worth a look
    stats: dict[str, Any] = field(default_factory=dict)
    fit: dict[str, Any] | None = None

    def to_meta(self) -> dict[str, Any]:
        """The JSON stored with the filter (`model_meta`)."""
        return {
            "schema": FIT_SCHEMA,
            "status": self.status,
            "kind": self.kind,
            "problems": self.problems,
            "warnings": self.warnings,
            "stats": self.stats,
            "fit": self.fit,
        }


# ---------------------------------------------------------------------------------------------------------------- parsing
def parse_glb(data: bytes) -> tuple[dict[str, Any], bytes]:
    if len(data) < 20:
        raise GlbError("The file is too small to be a GLB.")
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != GLB_MAGIC:
        raise GlbError("Not a GLB file (wrong magic). Upload a binary .glb, not .gltf or another format.")
    if version != 2:
        raise GlbError(f"Unsupported glTF version {version}; need glTF 2.0.")
    if length != len(data):
        raise GlbError("The GLB header length does not match the file size (truncated or corrupt).")
    doc: dict[str, Any] | None = None
    binary = b""
    off = 12
    first = True
    while off + 8 <= len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        body = data[off + 8 : off + 8 + clen]
        if len(body) != clen:
            raise GlbError("A GLB chunk runs past the end of the file.")
        if first and ctype != CHUNK_JSON:
            raise GlbError("The first GLB chunk must be JSON.")
        first = False
        if ctype == CHUNK_JSON:
            try:
                doc = json.loads(body.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                raise GlbError("The GLB JSON chunk is not valid JSON.") from exc
        elif ctype == CHUNK_BIN and not binary:
            binary = body
        off += 8 + clen
    if not isinstance(doc, dict):
        raise GlbError("The GLB has no JSON chunk.")
    return doc, binary


def _view_bytes(doc: dict, binary: bytes, view_idx: int) -> tuple[int, int, int]:
    views = doc.get("bufferViews") or []
    if not (0 <= view_idx < len(views)):
        raise GlbError("A buffer view index is out of range.")
    v = views[view_idx]
    if v.get("buffer", 0) != 0:
        raise GlbError("Only the embedded GLB buffer is supported (no external buffers).")
    start = int(v.get("byteOffset", 0))
    length = int(v["byteLength"])
    if start < 0 or length < 0 or start + length > len(binary):
        raise GlbError("A buffer view runs past the end of the binary chunk.")
    return start, length, int(v.get("byteStride", 0))


def read_accessor(doc: dict, binary: bytes, idx: int) -> list[tuple]:
    accs = doc.get("accessors") or []
    if not (0 <= idx < len(accs)):
        raise GlbError("An accessor index is out of range.")
    a = accs[idx]
    if "bufferView" not in a:
        raise GlbError("Sparse or empty accessors are not supported.")
    if a.get("sparse"):
        raise GlbError("Sparse accessors are not supported.")
    fmt, size = _COMPONENT.get(a.get("componentType"), (None, 0))
    n_comp = _TYPE_COUNT.get(a.get("type"))
    if fmt is None or n_comp is None:
        raise GlbError("An accessor has an unknown component or type.")
    count = int(a["count"])
    start, length, stride = _view_bytes(doc, binary, a["bufferView"])
    elem = size * n_comp
    stride = stride or elem
    first = start + int(a.get("byteOffset", 0))
    if count < 0 or first + stride * (count - 1) + elem > start + length if count else False:
        raise GlbError("An accessor runs past its buffer view.")
    out = []
    unpack = struct.Struct("<" + fmt * n_comp).unpack_from
    for i in range(count):
        out.append(unpack(binary, first + i * stride))
    return out


def _image_dims(blob: bytes, mime: str | None) -> tuple[int, int, str]:
    if blob[:8] == b"\x89PNG\r\n\x1a\n" and len(blob) >= 24:
        w, h = struct.unpack_from(">II", blob, 16)
        return w, h, "png"
    if blob[:2] == b"\xff\xd8":
        i = 2
        while i + 9 < len(blob):
            if blob[i] != 0xFF:
                i += 1
                continue
            marker = blob[i + 1]
            if marker in (0xC0, 0xC1, 0xC2):
                h, w = struct.unpack_from(">HH", blob, i + 5)
                return w, h, "jpeg"
            seg = struct.unpack_from(">H", blob, i + 2)[0]
            i += 2 + seg
        raise GlbError("A JPEG texture has no size header.")
    raise GlbError("A texture is not PNG or JPEG (the renderer decodes only those).")


def _mat_mul(a: list[float], b: list[float]) -> list[float]:
    return [sum(a[r + 4 * k] * b[k + 4 * c] for k in range(4)) for c in range(4) for r in range(4)]


def _node_matrix(node: dict) -> list[float]:
    if "matrix" in node:
        m = [float(x) for x in node["matrix"]]
        if len(m) != 16:
            raise GlbError("A node matrix does not have 16 numbers.")
        return m
    tx, ty, tz = node.get("translation", (0, 0, 0))
    qx, qy, qz, qw = node.get("rotation", (0, 0, 0, 1))
    sx, sy, sz = node.get("scale", (1, 1, 1))
    xx, yy, zz, xy, xz, yz, wx, wy, wz = qx * qx, qy * qy, qz * qz, qx * qy, qx * qz, qy * qz, qw * qx, qw * qy, qw * qz
    return [
        (1 - 2 * (yy + zz)) * sx,
        (2 * (xy + wz)) * sx,
        (2 * (xz - wy)) * sx,
        0,
        (2 * (xy - wz)) * sy,
        (1 - 2 * (xx + zz)) * sy,
        (2 * (yz + wx)) * sy,
        0,
        (2 * (xz + wy)) * sz,
        (2 * (yz - wx)) * sz,
        (1 - 2 * (xx + yy)) * sz,
        0,
        tx,
        ty,
        tz,
        1,
    ]


def _world_meshes(doc: dict) -> list[tuple[int, list[float]]]:
    """(mesh index, world matrix) for every mesh instance in the default scene."""
    nodes = doc.get("nodes") or []
    scenes = doc.get("scenes") or []
    roots = scenes[doc.get("scene", 0)].get("nodes", []) if scenes else list(range(len(nodes)))
    out: list[tuple[int, list[float]]] = []
    seen = 0

    def walk(i: int, parent: list[float], depth: int) -> None:
        nonlocal seen
        seen += 1
        if depth > 64 or seen > 100_000 or not (0 <= i < len(nodes)):
            raise GlbError("The node hierarchy is invalid or too deep.")
        n = nodes[i]
        w = _mat_mul(parent, _node_matrix(n))
        if "mesh" in n:
            out.append((int(n["mesh"]), w))
        for c in n.get("children", []):
            walk(int(c), w, depth + 1)

    ident = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
    for r in roots:
        walk(int(r), ident, 0)
    return out


# ---------------------------------------------------------------------------------------------------------------- analysis
def _norm_r(p: tuple[float, float, float], e: dict) -> float:
    return math.sqrt(sum(((p[i] - e["center"][i]) / e["radii"][i]) ** 2 for i in range(3)))


def analyze_glb(data: bytes, *, max_bytes: int = MAX_BYTES, force_kind: str | None = None) -> ModelAnalysis:
    res = ModelAnalysis()
    res.stats = {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
    if len(data) > max_bytes:
        res.problems.append(f"The file is {len(data) / 1048576:.1f} MB; the limit is {max_bytes // 1048576} MB.")
        return res
    try:
        return _analyze(data, res, force_kind)
    except GlbError as exc:
        res.problems.append(str(exc))
    except (KeyError, IndexError, TypeError, ValueError, struct.error, RecursionError) as exc:  # malformed structure
        res.problems.append(f"The GLB structure is malformed ({type(exc).__name__}).")
    res.status = "invalid"
    return res


def _analyze(data: bytes, res: ModelAnalysis, force_kind: str | None = None) -> ModelAnalysis:
    doc, binary = parse_glb(data)
    if str(doc.get("asset", {}).get("version")) != "2.0":
        raise GlbError("asset.version must be 2.0.")
    bad_ext = sorted(set(doc.get("extensionsRequired", [])) & UNSUPPORTED_REQUIRED)
    if bad_ext:
        raise GlbError("Requires unsupported extension(s): " + ", ".join(bad_ext) + ". Export without compression.")
    for key in ("buffers", "images"):
        for item in doc.get(key, []):
            if "uri" in item and not str(item["uri"]).startswith("data:"):
                raise GlbError("External files are not allowed: embed buffers and textures in the GLB.")
    meshes = doc.get("meshes") or []
    if not meshes:
        raise GlbError("The GLB contains no mesh.")
    if len(meshes) > MAX_MESHES:
        res.problems.append(f"{len(meshes)} meshes (limit {MAX_MESHES}).")

    # ---- textures
    images = doc.get("images") or []
    dims = []
    tex_bytes = 0
    for im in images:
        if "bufferView" not in im:
            raise GlbError("Every texture must be embedded in the GLB.")
        s, ln, _ = _view_bytes(doc, binary, im["bufferView"])
        tex_bytes += ln
        w, h, fmt = _image_dims(binary[s : s + ln], im.get("mimeType"))
        dims.append((w, h, fmt))
        if max(w, h) > MAX_TEXTURE_DIM:
            res.problems.append(f"A texture is {w}x{h}; the limit is {MAX_TEXTURE_DIM} px.")
        if w < 1 or h < 1:
            res.problems.append("A texture has no pixels.")
    if len(images) > MAX_TEXTURES:
        res.problems.append(f"{len(images)} textures (limit {MAX_TEXTURES}).")
    materials = doc.get("materials") or []
    if len(materials) > MAX_MATERIALS:
        res.problems.append(f"{len(materials)} materials (limit {MAX_MATERIALS}).")
    tex_count = len(doc.get("textures") or [])
    for m in materials:
        pbr = m.get("pbrMetallicRoughness", {})
        t = (pbr.get("baseColorTexture") or {}).get("index")
        if t is not None and not (0 <= t < tex_count):
            res.problems.append("A material points to a missing texture.")
    modes = sorted({m.get("alphaMode", "OPAQUE") for m in materials})

    # ---- geometry
    inst = _world_meshes(doc)
    if not inst:
        raise GlbError("No mesh is part of the default scene.")
    pts: list[tuple[float, float, float]] = []
    tris = 0
    morphs: set[str] = set()
    primitives = 0
    for mesh_idx, w in inst:
        mesh = meshes[mesh_idx]
        names = (mesh.get("extras") or {}).get("targetNames") or []
        for prim in mesh["primitives"]:
            primitives += 1
            if prim.get("mode", 4) != 4:
                raise GlbError("Only triangle meshes are supported.")
            attrs = prim.get("attributes", {})
            if "POSITION" not in attrs:
                raise GlbError("A mesh primitive has no POSITION attribute.")
            if "NORMAL" not in attrs:
                res.warnings.append("A primitive has no normals; lighting will be flat.")
            if "TEXCOORD_0" not in attrs and any(
                "baseColorTexture" in m.get("pbrMetallicRoughness", {}) for m in materials
            ):
                res.warnings.append("A textured primitive has no UVs.")
            pos = read_accessor(doc, binary, attrs["POSITION"])
            for p in pos:
                if not all(math.isfinite(c) for c in p):
                    raise GlbError("The mesh contains NaN or infinite vertex positions.")
            if "indices" in prim:
                idx = read_accessor(doc, binary, prim["indices"])
                if idx and max(i[0] for i in idx) >= len(pos):
                    raise GlbError("A triangle index points past the vertex list.")
                if len(idx) % 3:
                    raise GlbError("The index count is not a multiple of 3.")
                tris += len(idx) // 3
            else:
                tris += len(pos) // 3
            morphs.update(names)
            for p in pos:
                pts.append(
                    (
                        w[0] * p[0] + w[4] * p[1] + w[8] * p[2] + w[12],
                        w[1] * p[0] + w[5] * p[1] + w[9] * p[2] + w[13],
                        w[2] * p[0] + w[6] * p[1] + w[10] * p[2] + w[14],
                    )
                )
    if not pts:
        raise GlbError("The mesh has no vertices.")
    if tris > MAX_TRIANGLES:
        res.problems.append(f"{tris} triangles (limit {MAX_TRIANGLES}).")
    if res.stats["bytes"] > WARN_BYTES:
        res.warnings.append(f"Large file ({res.stats['bytes'] / 1048576:.1f} MB): slow to download on mobile data.")
    if tris > WARN_TRIANGLES:
        res.warnings.append(f"Heavy mesh ({tris} triangles).")
    if doc.get("skins"):
        res.warnings.append("The model has a skin; the app fits it rigidly and ignores the skeleton.")
    if doc.get("animations"):
        res.warnings.append("The model has animations; they are not played.")

    xs, ys, zs = zip(*pts, strict=True)
    bmin = [min(xs), min(ys), min(zs)]
    bmax = [max(xs), max(ys), max(zs)]
    extents = [bmax[i] - bmin[i] for i in range(3)]
    if max(extents) < 0.02 or max(extents) > 3.0:
        res.problems.append(
            f"The model is {max(extents):.3f} m across; expected a head-sized model authored in metres (2 cm to 3 m)."
        )
    res.stats.update(
        {
            "triangles": tris,
            "vertices": len(pts),
            "meshes": len(meshes),
            "primitives": primitives,
            "materials": len(materials),
            "textures": len(images),
            "textureBytes": tex_bytes,
            "textureMaxPx": max((max(d[0], d[1]) for d in dims), default=0),
            "alphaModes": modes,
            "boundsMin": [round(v, 5) for v in bmin],
            "boundsMax": [round(v, 5) for v in bmax],
            "extentsM": [round(v, 5) for v in extents],
            "morphTargets": sorted(morphs),
        }
    )
    if res.problems:
        res.status = "invalid"
        return res

    # ---- kind
    upper = sum(1 for p in pts if p[1] > 0.0) / len(pts)
    res.stats["upperShare"] = round(upper, 4)
    if bmax[1] > 0.07 and upper >= 0.3:
        detected = "hair"  # reaches above the template's brow line and a fair share sits on the head
    elif bmax[1] < 0.03 and upper <= 0.12:
        detected = "beard"  # stays on the lower face
    else:
        detected = None
    res.stats["detectedKind"] = detected
    if force_kind:
        res.kind = force_kind  # the admin chose the category; the geometry check above is reported, not overruled
        if detected and detected != force_kind:
            res.warnings.append(f"The shape looks like a {detected}, but it was filed as a {force_kind}.")
    elif detected:
        res.kind = detected
    else:
        res.kind = None
        res.warnings.append(
            "Could not tell whether this is a hairstyle or a beard from its shape; a person must confirm the type."
        )

    # ---- fit against the template
    reviewed = res.kind is None
    if res.kind:
        tpl = TEMPLATE[res.kind]
        ell = SKULL if res.kind == "hair" else FACE
        rmean = sum(ell["radii"]) / 3
        inside = sum(1 for p in pts if _norm_r(p, ell) < 0.96)
        near = [p for p in pts if abs(_norm_r(p, ell) - 1.0) * rmean < 0.010]
        pen = inside / len(pts)
        contact = len(near) / len(pts)
        res.stats["penetrationRatio"] = round(pen, 4)
        res.stats["contactRatio"] = round(contact, 4)
        scale = 1.0
        if near:
            half_w = max(abs(p[0]) for p in near)
            target = ell["radii"][0] * 1.012
            ratio = target / half_w if half_w > 1e-6 else 1.0
            # Only a model that is *wider* than the template head (or within 5% of it) can be normalised from its contact width. A
            # narrower contact is a style (a goatee, a mohawk, a moustache never reaches the cheeks), not a smaller model: scaling it
            # up would inflate every partial beard, so it keeps scale 1 (the runtime still adapts to the real face width).
            scale = 1.0 if abs(ratio - 1.0) < 0.02 or ratio > 1.05 else round(max(0.8, ratio), 3)
            res.stats["contactHalfWidthM"] = round(half_w, 5)
        if pen > 0.02:
            res.warnings.append(
                f"{pen * 100:.1f}% of the vertices sink into the template head; the model was not authored on the New Looks reference head."
            )
            reviewed = True
        if contact < 0.02:
            res.warnings.append(
                "The model barely touches the template head (floating); it was not authored on the New Looks reference head."
            )
            reviewed = True
        if res.kind == "beard" and bmax[1] > 0.02:
            res.warnings.append("The beard geometry extends above the eyes; check the type.")
            reviewed = True
        if res.kind == "hair" and bmin[1] > 0.0:
            res.warnings.append("The hairstyle sits entirely above the template ears; check the type.")
            reviewed = True
        fit: dict[str, Any] = {
            "kind": res.kind,
            "offsetCm": list(tpl["offsetCm"]),
            "modelScale": scale,
            "adaptWidth": True,
            "adaptChin": res.kind == "beard",
            "adaptRange": ADAPT_RANGE,
            "occluders": tpl["occluders"],
            "template": "newlooks_reference_head_v1",
        }
        if res.kind == "beard":
            fit["chinModelYCm"] = tpl["chinModelYCm"]
            if JAW_MORPH in morphs:
                fit["jawMorph"] = JAW_MORPH
                fit["jawGain"] = JAW_GAIN
        res.fit = fit
    res.status = "needs_review" if reviewed else "ok"
    return res
