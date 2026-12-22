"""Generate the 90 NEW hairstyles and 45 NEW beards of the 150-filter New Looks catalogue (headless Blender).

    blender -b -P lens_studio/blender/generate_catalog.py -- --out lens_studio [--only id1,id2] [--kind hair|beard]

The ten original models (see ORIGINAL_* in catalog_specs.py) are produced by generate_filters.py and are NOT touched here: this script
never writes into their folders. Everything is original procedural geometry (hair-card strands grown from a scalp / face template and
procedurally drawn textures); there is nothing third-party to license. It reuses the strand-growth, ribbon, texture, material and export
code of generate_filters.py, so every model is authored on the SAME reference head (see its header), which is what makes the automatic
fitting possible (offsets are the same for all hair and all beards; per-model metadata is MEASURED from the geometry afterwards by
backend/app/services/model_3d.py).

HONEST LIMITS: hair/beard are hair-card ribbons with procedurally drawn strand textures: stylised, not photoreal. Gathered styles
(buns, ponytails), ropes (dreads, braids, twists) and curls are approximations built from the same cards. The reference head is an
ellipsoid; a long style can pass through shoulders because no body is tracked.
"""

from __future__ import annotations

import functools
import json
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_filters as gf  # noqa: E402  (needs bpy: run inside Blender)
from catalog_specs import HAIR_COLOURS, HAIR_DEFAULT, IMPROVED_HAIR, NEW_BEARD_NAMES, NEW_HAIR  # noqa: E402

HEAD_C, HEAD_R, FACE_C, FACE_R = gf.HEAD_C, gf.HEAD_R, gf.FACE_C, gf.FACE_R
unit, smoothstep = gf.unit, gf.smoothstep


# ----------------------------------------------------------------------------------------------- obstacles
def _push_out(p, c, r, k):
    """Move p onto the ellipsoid (centre c, radii r*k) when it is inside it, along the ray from the centre."""
    q = (p - c) / (r * k)
    s = float(np.dot(q, q))
    if s >= 1.0:
        return p, False
    return c + q / math.sqrt(max(s, 1e-9)) * (r * k), True


def avoid(pts: np.ndarray) -> np.ndarray:
    """Keep a strand outside the skull, the lower-face ellipsoid and a neck cylinder (so long hair does not cut through them).
    The three obstacles overlap, so the pushes repeat until nothing moves (the skull is applied last in each pass)."""
    out = pts.copy()
    for i, p in enumerate(out):
        for _ in range(4):
            moved = False
            if p[2] < -0.09:
                d = np.array([p[0], p[1] - 0.012])
                r = float(np.linalg.norm(d))
                if r < 0.058:
                    d = d / r * 0.058 if r > 1e-6 else np.array([0.0, 0.058])
                    p, moved = np.array([d[0], d[1] + 0.012, p[2]]), True
            if p[1] < FACE_C[1] + 0.02:
                p, m = _push_out(p, FACE_C, FACE_R, 1.03)
                moved |= m
            p, m = _push_out(p, HEAD_C, HEAD_R, 1.035)
            moved |= m
            if not moved:
                break
        out[i] = p
    return out


# ----------------------------------------------------------------------------------------------- hair
def length_at(p, P):
    t = smoothstep(0.040, 0.095, p[2])
    front = smoothstep(-0.02, -0.07, p[1])
    back = smoothstep(0.0, 0.06, p[1])

    def faded(base):
        if P["fade"] is None:
            return base
        low, z0, z1 = P["fade"]
        return low + (base - low) * smoothstep(z0, z1, p[2])

    low_part = faded(P["side"]) * (1 - back) + faded(P["back"]) * back
    top = P["top"] + ((P["front"] - P["top"]) * front if P["front"] is not None else 0.0)
    return low_part * (1 - t) + top * t, t, front, back


def gathered_strand(root, P, rng):
    tie = np.array(P["tie"], float) + rng.normal(0, 0.003, 3)
    pts = [root.copy()]
    for k in range(1, 5):
        pts.append(root + (tie - root) * (k / 5))
    pts.append(tie)
    if P["bun"] > 0:  # wrap a bun around the tie point
        turns = rng.uniform(1.2, 1.9)
        for a in np.linspace(0.4, 2 * math.pi * turns, 9):
            r = P["bun"] * (1.0 - 0.3 * a / (2 * math.pi * turns)) * rng.uniform(0.9, 1.05)
            pts.append(tie + np.array([r * math.cos(a), 0.30 * r * math.sin(a * 0.7) + 0.004, r * math.sin(a)]))
    else:  # ponytail hanging from the tie
        for k in range(1, 6):
            f = k / 5
            pts.append(tie + np.array([rng.normal(0, 0.009) * min(1.0, f * 1.6), 0.010 * f * f + rng.normal(0, 0.006) * f, -P["hang"] * f]))
    return avoid(np.array(pts))


def hair_strands(P, rng):
    S, N, W = [], [], []
    mode = P["mode"]

    def accept(p, phi, g):
        if P["hair_raise"] and p[2] < gf.hairline_z(phi) + P["hair_raise"]:
            return False
        if mode == "mohawk":
            return abs(p[0]) < P["accept_x"] and p[2] > 0.0
        if mode == "rows":
            k = round(p[0] / P["spacing"])
            return abs(p[0] - k * P["spacing"]) < 0.0013 and p[2] > -0.004
        return True

    roots, normals = gf.sample_scalp(rng, P["n_roots"], accept)
    for r, n in zip(roots, normals):
        L, t, front, back = length_at(r, P)
        L = max(L * rng.uniform(0.85, 1.2), 0.0016)
        if mode == "gather" and L >= 0.05:
            S.append(gathered_strand(r, P, rng))
            N.append(n)
            W.append(P["width"] * rng.uniform(0.8, 1.3))
            continue
        if t > 0.3:
            c = np.array(P["comb"], float)
            if P["front_comb"] is not None and front > 0.35:
                c = np.array(P["front_comb"], float)
            if P["part"] is not None:
                sign = 1.0 if r[0] >= P["part"] else -1.0
                c = np.array([sign * abs(c[0] if abs(c[0]) > 1e-6 else 1.0) * P["part_dir"], c[1], c[2]])
        else:
            c = np.array([0.0, 0.25 * back + (0.6 if P["back_sweep"] > 0.5 else 0.0) * back, -1.0])
        if L > 0.07 and front > 0.15 and mode != "afro":  # long hair at the hairline falls to the sides, not over the face
            c = np.array([(1.0 if r[0] >= 0 else -1.0) * 1.2, 0.5, -0.6])
        lift = P["lift_top"] * t + P["lift_side"] * (1 - t)
        curl = P["curl"] if (P["curl"][0] > 0 and (L > 0.02 or mode == "afro")) else (0, 0)
        steps = min(16, max(5, int(L / 0.011)))
        if curl[0] > 0:
            steps = min(18, max(12, int(curl[0] * 5)))
        cut = P["cut"] if (P["cut"] is not None and front > 0.3) else None
        pts = gf.grow(r, n, L, c, lift, P["grav"], P["back_sweep"] * (0.5 + 0.5 * t), curl, rng, n=steps, cut=cut)
        if P["jitter"] > 0.05:  # rough styles: extra random wobble of each point
            pts[1:] += rng.normal(0, P["jitter"] * 0.05, pts[1:].shape)
        S.append(avoid(pts))
        N.append(n)
        W.append(P["width"] * rng.uniform(0.8, 1.35))
    return S, N, W


def scalp_cap(material, name, raise_=0.0, seg=120, rings=40):
    """Scalp dome whose lower edge follows the hairline EXACTLY (every azimuth column is stretched to its own hairline, so there is
    no stair-stepped edge as in the quad-dropping cap of generate_filters.py, which is kept untouched for the original models)."""
    V, F, UV, idx = [], [], [], {}
    for i in range(seg):
        ph = 2 * math.pi * i / seg
        h = gf.hairline_z(math.atan2(math.sin(ph), math.cos(ph))) + raise_ + 0.002
        th_h = math.acos(max(-1.0, min(1.0, h / (HEAD_R[2] * 1.012))))
        for j in range(rings + 1):
            th = th_h * j / rings
            p = np.array([HEAD_R[0] * math.sin(th) * math.sin(ph), -HEAD_R[1] * math.sin(th) * math.cos(ph), HEAD_R[2] * math.cos(th)])
            idx[(i, j)] = len(V)
            V.append(p * 1.012)
            UV.append((i / seg, j / rings))
    for j in range(rings):
        for i in range(seg):
            F.append((idx[(i, j)], idx[((i + 1) % seg, j)], idx[((i + 1) % seg, j + 1)], idx[(i, j + 1)]))
    return gf.make_mesh(name, np.array(V), F, UV, material)


def build_hair(style: str, P: dict, out: Path) -> dict:
    gf.clear_scene()
    rng = np.random.default_rng(sum(map(ord, style)) * 7919)
    folder = out / "assets" / style
    folder.mkdir(parents=True, exist_ok=True)
    color = HAIR_COLOURS[P["color"]]
    tex = gf.strand_texture(color, rng, w=128, h=256, streaks=18, hl=P["hl"])
    img = gf.save_image(f"{style}_strands", tex, folder / f"{style}_strands.png")
    mat = gf.hair_material(f"{style}_hair", img)
    S, Nn, Wd = hair_strands(P, rng)
    V, F, UV = gf.ribbon(S, Nn, Wd, rng)
    objs = [gf.make_mesh(f"{style}_cards", V, F, UV, mat)]
    if P["mode"] not in ("mohawk", "rows"):  # a mohawk / cornrows leave the real scalp visible between the strands
        cap_img = gf.save_image(f"{style}_cap", gf._flat(color, 0.55), folder / f"{style}_cap.png")
        cap_mat = gf.hair_material(f"{style}_cap", cap_img, double_sided=False, rough=0.7)
        objs.append(scalp_cap(cap_mat, f"{style}_cap", P["hair_raise"]))
    return finish(style, "hair", objs, folder, {"strands": len(S), "params": {k: v for k, v in P.items() if k != "color"}, "color": P["color"]})


def finish(style, kind, objs, folder, extra):
    info = {"style": style, "kind": kind, **extra}
    info["triangles"] = gf.tri_count(objs)
    gf.export_glb(objs, folder / f"{style}.glb")
    info["glb_bytes"] = (folder / f"{style}.glb").stat().st_size
    info["head_reference"] = {"centre": HEAD_C.tolist(), "radii": HEAD_R.tolist(), "face_centre": FACE_C.tolist(), "face_radii": FACE_R.tolist()}
    (folder / "meta.json").write_text(json.dumps(info, indent=1, default=lambda o: list(o) if isinstance(o, tuple) else str(o)))
    return info


# ----------------------------------------------------------------------------------------------- beard zones
def _soft(v, k):
    return np.clip(v / k, 0, 1)


def ell(cx, cz, rx, rz, k=0.25):
    return lambda x, z: _soft(1 - np.hypot((x - cx) / rx, (z - cz) / rz), k)


def box(cx, cz, hx, hz, k=0.004):
    return lambda x, z: _soft(hx - np.abs(x - cx), k) * _soft(hz - np.abs(z - cz), k)


def both_sides(f, cx, *a, **kw):
    """Mirror an ellipse/box given for +x."""
    g1, g2 = f(cx, *a, **kw), f(-cx, *a, **kw)
    return lambda x, z: np.maximum(g1(x, z), g2(x, z))


def U(*fs):
    return lambda x, z: np.maximum.reduce([f(x, z) for f in fs])


def SUB(a, b):
    return lambda x, z: a(x, z) * (1 - np.clip(b(x, z) * 1.6, 0, 1))


def jaw(lineup=-0.022, half=0.085, floor=-0.125, curve=0.030, philtrum=True):
    def f(x, z):
        ax = np.abs(x)
        jaw_top = lineup - curve * np.clip(1 - (ax / 0.07), 0, 1) ** 0.8
        region = _soft(jaw_top - z, 0.012) * _soft(half - ax, 0.012) * _soft(z - floor, 0.004)
        if philtrum:
            region = region * (0.55 + 0.45 * np.where((ax < 0.028) & (z > -0.052), 0.0, 1.0))
        return region
    return f


def edge_z(x):
    return -0.04 - 0.078 * np.sqrt(np.maximum(0.0, 0.98 - (x / 0.071) ** 2))


def strap(width, reach=0.068):
    """Band along the jawline from ear to ear."""
    def f(x, z):
        d = z - edge_z(x)
        return _soft(d, 0.003) * _soft(width - d, 0.004) * _soft(reach - np.abs(x), 0.008)
    return f


def patchy(f, seed=5, scale=1.0):
    rs = np.random.default_rng(seed)
    ph = rs.uniform(0, 6.28, 4)
    return lambda x, z: f(x, z) * np.clip(0.9 + 1.1 * (np.sin(x * 160 * scale + ph[0]) * np.cos(z * 140 * scale + ph[1]) * 0.5
                                                 + np.sin((x + z) * 90 * scale + ph[2]) * 0.5), 0, 1)


def mouth_clear(f):
    return lambda x, z: f(x, z) * np.minimum(gf._mouth_hole(x, z) * 4, 1)


M_Z = -0.053  # moustache centre line


def must(w=0.034, h=0.0105, z=M_Z):
    return ell(0, z, w, h, 0.3)


# (zone, L, W, count, mode, density, speckle, colour); modes: down | out | point | mix
def beard_specs():
    S = {}
    # ---- stubble family: no strands, the dots carry the look (differences = zone, density, a short-strand layer on 'heavy')
    S["designer_stubble"] = (jaw(-0.030, 0.080, -0.118, 0.020), 0.0, 0, 0, None, 0.0, 0.50, "black")
    S["heavy_stubble"] = (jaw(-0.012, 0.085, -0.125, 0.030), 0.0045, 0.0035, 700, "down", 0.35, 0.95, "black")
    S["five_oclock_shadow"] = (U(jaw(-0.020, 0.085, -0.125, 0.030), must(0.030, 0.012)), 0.0, 0, 0, None, 0.0, 0.40, "dark_brown")
    S["patchy_stubble"] = (patchy(jaw(-0.024, 0.085, -0.122, 0.030)), 0.006, 0.004, 260, "down", 0.18, 0.75, "dark_brown")
    S["stubble_goatee"] = (U(ell(0, -0.101, 0.027, 0.024), must(0.030, 0.011)), 0.0, 0, 0, None, 0.0, 0.85, "black")
    # ---- short full beards
    S["corporate_beard"] = (jaw(-0.026, 0.078, -0.118, 0.020), 0.012, 0.0055, 1300, "down", 0.78, 0.0, "dark_brown")
    S["trimmed_beard"] = (jaw(-0.024, 0.082, -0.120, 0.028), 0.010, 0.0052, 1200, "down", 0.74, 0.0, "brown")
    S["scruff_beard"] = (patchy(jaw(-0.018, 0.084, -0.124, 0.030), 9, 0.8), 0.009, 0.0050, 950, "down", 0.55, 0.0, "chestnut")
    S["tapered_beard"] = (jaw(-0.030, 0.072, -0.120, 0.055), 0.018, 0.0062, 1400, "down", 0.80, 0.0, "black")
    S["ducktail_beard"] = (U(jaw(-0.030, 0.070, -0.112, 0.045), ell(0, -0.114, 0.020, 0.022)), 0.030, 0.0070, 1500, "point", 0.85, 0.0, "brown")
    S["rounded_beard"] = (jaw(-0.020, 0.080, -0.125, 0.012), 0.024, 0.0068, 1500, "down", 0.85, 0.0, "chestnut")
    S["square_beard"] = (jaw(-0.020, 0.080, -0.120, 0.0), 0.030, 0.0072, 1500, "down", 0.86, 0.0, "black")
    # ---- long beards
    S["garibaldi_beard"] = (jaw(-0.018, 0.085, -0.125, 0.028), 0.055, 0.0090, 2000, "down", 0.92, 0.0, "dirty_blond")
    S["long_full_beard"] = (jaw(-0.016, 0.086, -0.125, 0.030), 0.075, 0.0095, 2000, "down", 0.92, 0.0, "dark_brown")
    S["viking_beard"] = (jaw(-0.014, 0.086, -0.125, 0.030), 0.085, 0.0105, 2100, "down", 0.94, 0.0, "ginger")
    S["wizard_beard"] = (jaw(-0.012, 0.086, -0.125, 0.030), 0.115, 0.0110, 2100, "down", 0.95, 0.0, "white")
    S["verdi_beard"] = (jaw(-0.020, 0.080, -0.125, 0.024), 0.050, 0.0088, 1800, "point", 0.90, 0.0, "salt_pepper")
    S["lumberjack_beard"] = (jaw(-0.008, 0.086, -0.125, 0.034), 0.048, 0.0090, 2000, "down", 0.92, 0.0, "auburn")
    # ---- chin beards
    S["van_dyke"] = (U(must(0.034, 0.0105), ell(0, -0.102, 0.017, 0.026)), 0.028, 0.0066, 750, "mix", 0.85, 0.0, "black")
    S["extended_goatee"] = (U(ell(0, -0.101, 0.030, 0.026), strap(0.012, 0.062), must(0.030, 0.010)), 0.030, 0.0070, 1000, "mix", 0.85, 0.0, "brown")
    S["circle_beard"] = (U(must(0.034, 0.0105), ell(0, -0.101, 0.027, 0.024), both_sides(ell, 0.027, -0.075, 0.010, 0.022)), 0.020, 0.0062, 900, "mix", 0.85, 0.0, "dark_brown")
    S["balbo"] = (U(must(0.036, 0.012), ell(0, -0.105, 0.046, 0.020)), 0.030, 0.0072, 1000, "mix", 0.88, 0.0, "black")
    S["anchor_beard"] = (U(strap(0.008, 0.060), ell(0, -0.108, 0.014, 0.020), must(0.030, 0.0055)), 0.014, 0.0058, 800, "mix", 0.82, 0.0, "black")
    S["soul_patch"] = (ell(0, -0.082, 0.009, 0.008), 0.020, 0.0060, 140, "down", 0.9, 0.0, "dark_brown")
    S["chin_puff"] = (ell(0, -0.098, 0.022, 0.014), 0.030, 0.0068, 320, "down", 0.88, 0.0, "chestnut")
    S["chin_strap"] = (strap(0.008, 0.066), 0.010, 0.0054, 800, "down", 0.8, 0.0, "black")
    S["chin_curtain"] = (strap(0.020, 0.066), 0.050, 0.0085, 1200, "down", 0.9, 0.0, "grey")
    S["pointed_goatee"] = (ell(0, -0.100, 0.020, 0.030), 0.048, 0.0078, 600, "point", 0.9, 0.0, "black")
    S["imperial_beard"] = (U(ell(0, -0.053, 0.046, 0.009, 0.3), both_sides(ell, 0.048, -0.046, 0.008, 0.012), ell(0, -0.101, 0.014, 0.020)), 0.022, 0.0062, 850, "mix", 0.85, 0.0, "salt_pepper")
    S["spade_beard"] = (U(ell(0, -0.092, 0.040, 0.030), jaw(-0.060, 0.050, -0.118, 0.0)), 0.036, 0.0072, 1300, "point", 0.88, 0.0, "dark_brown")
    # ---- moustaches
    S["handlebar_mustache"] = (U(must(0.040, 0.0105), both_sides(ell, 0.046, -0.046, 0.008, 0.013)), 0.022, 0.0064, 560, "out", 0.85, 0.0, "chestnut")
    S["walrus_mustache"] = (U(ell(0, -0.056, 0.040, 0.016), both_sides(ell, 0.037, -0.067, 0.009, 0.014)), 0.032, 0.0075, 800, "out", 0.88, 0.0, "salt_pepper")
    S["pencil_mustache"] = (ell(0, -0.0535, 0.030, 0.0055), 0.008, 0.0045, 300, "out", 0.8, 0.0, "black")
    S["fu_manchu"] = (U(must(0.032, 0.0095), both_sides(ell, 0.027, -0.088, 0.006, 0.034)), 0.055, 0.0070, 700, "mix", 0.85, 0.0, "black")
    S["horseshoe_mustache"] = (U(must(0.031, 0.0105), both_sides(ell, 0.031, -0.088, 0.007, 0.036)), 0.026, 0.0070, 800, "mix", 0.86, 0.0, "dark_brown")
    S["chevron_mustache"] = (box(0, M_Z, 0.033, 0.0125, 0.006), 0.017, 0.0064, 600, "out", 0.88, 0.0, "brown")
    S["english_mustache"] = (U(ell(0, -0.052, 0.030, 0.0070, 0.3), both_sides(ell, 0.037, -0.046, 0.011, 0.004)), 0.021, 0.0058, 420, "out", 0.82, 0.0, "chestnut")
    S["toothbrush_mustache"] = (box(0, M_Z, 0.014, 0.0100, 0.004), 0.010, 0.0056, 300, "down", 0.85, 0.0, "black")
    S["dali_mustache"] = (U(ell(0, -0.052, 0.025, 0.0040, 0.3), both_sides(ell, 0.046, -0.040, 0.003, 0.014)), 0.020, 0.0050, 340, "out", 0.8, 0.0, "black")
    S["zappa_style"] = (U(must(0.036, 0.0110), ell(0, -0.082, 0.010, 0.014)), 0.022, 0.0066, 640, "mix", 0.86, 0.0, "black")
    # ---- sideburns
    S["mutton_chops"] = (U(box(0.062, -0.060, 0.013, 0.040, 0.008), box(-0.062, -0.060, 0.013, 0.040, 0.008)), 0.035, 0.0078, 1000, "down", 0.9, 0.0, "brown")
    S["friendly_mutton_chops"] = (U(box(0.062, -0.060, 0.013, 0.040, 0.008), box(-0.062, -0.060, 0.013, 0.040, 0.008), ell(0, -0.055, 0.062, 0.012, 0.3)), 0.030, 0.0074, 1300, "mix", 0.9, 0.0, "auburn")
    S["sideburns"] = (both_sides(box, 0.064, -0.046, 0.007, 0.030, 0.006), 0.020, 0.0066, 520, "down", 0.85, 0.0, "dark_brown")
    S["old_dutch"] = (SUB(strap(0.030, 0.068), must(0.034, 0.016)), 0.030, 0.0074, 1100, "down", 0.9, 0.0, "grey")
    S["hulihee"] = (U(both_sides(box, 0.062, -0.058, 0.010, 0.050, 0.006), ell(0, -0.055, 0.060, 0.011, 0.3), strap(0.006, 0.062)), 0.026, 0.0070, 1100, "mix", 0.86, 0.0, "salt_pepper")
    return {k: (mouth_clear(v[0]),) + tuple(v[1:]) for k, v in S.items()}


def beard_strands_v2(style, spec, rng):
    zone, L, W, count, mode, *_ = spec
    S, N, Wd = [], [], []
    tries = 0
    while len(S) < count and tries < count * 250:
        tries += 1
        x = rng.uniform(-0.085, 0.085)
        z = rng.uniform(-0.125, 0.0)
        if rng.random() > float(zone(np.array([x]), np.array([z]))[0]):
            continue
        p = gf.face_point(x, z, rng)
        if p is None:
            continue
        n = gf.ell_normal(p, FACE_C, FACE_R)
        m = mode
        if mode == "mix":
            m = "out" if z > -0.07 and abs(x) < 0.05 else "down"
        if m == "out":
            comb, lift, g = np.array([np.sign(x) * 0.9, -0.25, -0.45]), 0.55, 0.45
        elif m == "point":
            comb, lift, g = np.array([-np.sign(x) * min(1, abs(x) / 0.02) * 1.0, -0.2, -1.0]), 0.35, 0.7
        else:
            comb, lift, g = np.array([-0.35 * np.sign(x) * min(1, abs(x) / 0.05), -0.3, -1.0]), 0.40, 0.55
        ln = L * rng.uniform(0.8, 1.25) * (1.0 + 0.4 * smoothstep(-0.09, -0.118, z) if L > 0.03 else 1.0)
        steps = min(10, max(3, int(ln / 0.012)))
        pts = gf.grow(p - n * 0.001, n, ln, comb, lift, g, 0.0, (0, 0), rng, n=steps)
        for i in range(len(pts)):  # never inside the skin (NB generate_filters.py normalises this push wrongly, which collapses the
            if pts[i][1] < 0.02:   # strand roots to the face centre; it is kept untouched for the ten original models)
                pts[i], _ = _push_out(pts[i], FACE_C, FACE_R, 1.012)
        S.append(pts)
        N.append(n)
        Wd.append(W * rng.uniform(0.85, 1.3))
    return S, N, Wd


def build_beard(style: str, spec: tuple, out: Path) -> dict:
    gf.clear_scene()
    rng = np.random.default_rng(sum(map(ord, style)) * 7919)
    folder = out / "assets" / style
    folder.mkdir(parents=True, exist_ok=True)
    zone, L, W, count, mode, density, speckle, cname = spec
    color = HAIR_COLOURS[cname]
    shell_tex = gf.shell_texture(zone, color, rng, size=512, density=density, speckle=speckle)
    simg = gf.save_image(f"{style}_shell", shell_tex, folder / f"{style}_shell.png")
    smat = gf.hair_material(f"{style}_shell", simg, double_sided=False, rough=0.75)
    objs = [gf.shell_mesh(zone, 0.0016, smat, f"{style}_shell", res=72)]
    n_strands = 0
    if count:
        tex = gf.strand_texture(color, rng, w=128, h=256, streaks=18, hl=0.3)
        img = gf.save_image(f"{style}_strands", tex, folder / f"{style}_strands.png")
        mat = gf.hair_material(f"{style}_hair", img)
        S, Nn, Wd = beard_strands_v2(style, spec, rng)
        V, F, UV = gf.ribbon(S, Nn, Wd, rng)
        if len(F):
            objs.append(gf.make_mesh(f"{style}_cards", V, F, UV, mat))
        n_strands = len(S)
    return finish(style, "beard", objs, folder, {"strands": n_strands, "length_m": L, "mode": mode, "color": cname})


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = Path(argv[argv.index("--out") + 1]) if "--out" in argv else Path("lens_studio")
    only = set(argv[argv.index("--only") + 1].split(",")) if "--only" in argv else None
    kind = argv[argv.index("--kind") + 1] if "--kind" in argv else "all"
    report = []
    if "--improved" in argv:
        # Fixed copies of the four original strand beards (see beard_strands_v2): written to <out>/improved/, the originals stay untouched.
        for id_ in ("short_boxed_beard", "full_beard", "goatee", "mustache"):
            report.append(build_beard(id_, gf.BEARD[id_], out / "improved"))
        (out / "improved" / "assets" / "report.json").write_text(json.dumps(report, indent=1, default=str))
        for r in report:
            print(f"{r['style']:<24} {r['kind']:<6} triangles={r['triangles']:>6} glb={r['glb_bytes'] // 1024} KB", flush=True)
        return
    if "--improved-hair" in argv:
        # Re-tuned hairstyles (catalog_specs.IMPROVED_HAIR): written to <out>/improved/, the first versions stay untouched.
        names = {i: (n, P) for i, n, P in NEW_HAIR}
        for id_, change in IMPROVED_HAIR.items():
            report.append(build_hair(id_, {**names[id_][1], **change}, out / "improved"))
        (out / "improved" / "assets" / "report_hair.json").write_text(json.dumps(report, indent=1, default=str))
        for r in report:
            print(f"{r['style']:<24} {r['kind']:<6} triangles={r['triangles']:>6} glb={r['glb_bytes'] // 1024} KB", flush=True)
        return
    if kind in ("all", "hair"):
        for id_, _name, P in NEW_HAIR:
            if only is None or id_ in only:
                report.append(build_hair(id_, P, out))
    if kind in ("all", "beard"):
        specs = beard_specs()
        for id_, _name in NEW_BEARD_NAMES:
            if only is None or id_ in only:
                report.append(build_beard(id_, specs[id_], out))
    (out / "assets" / ("report_new_%s.json" % kind)).write_text(json.dumps(report, indent=1, default=str))
    for r in report:
        print(f"{r['style']:<24} {r['kind']:<6} triangles={r['triangles']:>6} glb={r['glb_bytes'] // 1024} KB", flush=True)


if __name__ == "__main__":
    main()
