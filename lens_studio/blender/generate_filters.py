"""Procedural 3D hairstyle and beard models for the New Looks Lens Studio Lenses.

Run (headless, Blender 4.2+):

    blender -b -P lens_studio/blender/generate_filters.py -- --out lens_studio --styles all --preview

Everything here is original: the geometry is computed from scratch (hair-card strands grown from a scalp or
a lower-face surface) and the textures are drawn procedurally, so there is nothing third-party to license.

What it produces per style (lens_studio/assets/<style>/):
  <style>.glb          the model (hair cards + a thin undercoat; beards also get a skin-hugging shell)
  <style>_strands.png  hair-card texture (RGBA), <style>_shell.png undercoat/stubble texture (beards)
  meta.json            polygon counts and the head/face reference the model was grown on

Coordinates: Blender Z up, the face looks toward -Y (the glTF exporter turns that into Lens Studio's Y up,
+Z towards the camera). Units are metres (a 15.6 cm wide head = 0.156); Lens Studio works in cm, so import with
scale 100 (see lens_studio/README.md).

IMPORTANT LIMITS (also stated in the README): the reference head is an average ellipsoid, not Snap's Head
Binding mesh. Fit on a real tracked face is NOT verified: it needs Lens Studio and a physical device.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

# ----------------------------------------------------------------------------- reference head (metres)
HEAD_C = np.array([0.0, 0.0, 0.0])
HEAD_R = np.array([0.078, 0.095, 0.115])  # width/2, depth/2, height/2 of the skull
FACE_C = np.array([0.0, -0.012, -0.040])
FACE_R = np.array([0.071, 0.088, 0.078])  # lower-face / jaw ellipsoid (chin bottom at z = -0.118)
MOUTH = np.array([0.0, -0.068])  # (x, z) of the lip line, for beard cut-outs

SIDE, COMB = 1.0, None


def ell_normal(p: np.ndarray, c: np.ndarray, r: np.ndarray) -> np.ndarray:
    n = (p - c) / (r * r)
    return n / (np.linalg.norm(n) + 1e-9)


def ell_surface(v: np.ndarray, c: np.ndarray, r: np.ndarray) -> np.ndarray:
    """Point on the ellipsoid in the direction of unit vector v (from the centre)."""
    return c + v * r


def hairline_z(phi: float) -> float:
    """Lowest z where hair may grow, by azimuth (0 = front, pi = back)."""
    c = math.cos(phi)
    return -0.004 + (0.056 + 0.004) * c if c >= 0 else -0.004 + (-0.075 + 0.004) * (-c)


def unit(v: np.ndarray) -> np.ndarray:
    return v / (np.linalg.norm(v) + 1e-12)


def smoothstep(a: float, b: float, x: float) -> float:
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# ----------------------------------------------------------------------------- strand growth
def grow(root, normal, length, comb, lift, gravity, back, curl, rng, n=5, cut=None):
    """Points of one strand. `comb` is the style's direction, `lift` how far it first stands off the scalp
    (1 = along the normal), `gravity` how much it falls, `back` a sweep to the back, `curl` = (turns, radius)."""
    comb_t = comb - normal * float(np.dot(comb, normal))
    comb_t = unit(comb_t) if np.linalg.norm(comb_t) > 1e-6 else unit(np.array([0, 0, -1.0]) - normal * -normal[2])
    d = unit(normal * lift + comb_t * (1 - lift))
    pts = [root.copy()]
    p = root.copy()
    step = length / n
    for i in range(1, n + 1):
        t = i / n
        d = unit(d + np.array([0, 0, -1.0]) * gravity * 0.32 * t + np.array([0, 1.0, 0]) * back * 0.30 * t
                 + comb_t * 0.06 + rng.normal(0, 0.035, 3))
        p = p + d * step
        # keep strands outside the skull
        s = np.sum(((p - HEAD_C) / (HEAD_R * 1.035)) ** 2)
        if s < 1.0:
            q = (p - HEAD_C) / (HEAD_R * 1.035)
            p = HEAD_C + q / math.sqrt(max(s, 1e-6)) * HEAD_R * 1.035
        q = p
        if curl[0] > 0:
            a = 2 * math.pi * curl[0] * t
            u = unit(np.cross(d, normal)) if abs(np.dot(d, normal)) < 0.98 else unit(np.cross(d, [1, 0, 0]))
            w = unit(np.cross(d, u))
            q = p + curl[1] * ((math.cos(a) - 1) * u + math.sin(a) * w) * min(1.0, t * 3)
        if cut is not None and q[1] < -0.02 and q[2] < cut:
            if len(pts) >= 3:
                break
        pts.append(q.copy())
    return np.array(pts)


def ribbon(strands, normals, widths, rng, du=0.34):
    """Hair-card mesh from strand polylines: returns verts, faces, uvs."""
    V, F, UV = [], [], []
    for pts, nrm, w in zip(strands, normals, widths):
        n = len(pts)
        if n < 3:
            continue
        u0 = rng.uniform(0, 1 - du)
        base = len(V)
        for i, p in enumerate(pts):
            t = i / (n - 1)
            tan = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
            b = np.cross(unit(tan), nrm)
            b = unit(b) if np.linalg.norm(b) > 1e-6 else np.array([1.0, 0, 0])
            hw = w * 0.5 * (1.0 - 0.72 * t ** 1.6)
            V += [p - b * hw, p + b * hw]
            UV += [(u0, t), (u0 + du, t)]
        for i in range(n - 1):
            a = base + 2 * i
            F.append((a, a + 1, a + 3, a + 2))
    return np.array(V), F, UV


def make_mesh(name, V, F, UV, material):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in V], [], [tuple(f) for f in F])
    me.update()
    uv = me.uv_layers.new(name="UVMap")
    for poly in me.polygons:
        for li in poly.loop_indices:
            uv.data[li].uv = UV[me.loops[li].vertex_index]
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.append(material)
    for p in me.polygons:
        p.use_smooth = True
    return ob


# ----------------------------------------------------------------------------- textures
def save_image(name: str, arr: np.ndarray, path: Path) -> bpy.types.Image:
    h, w, _ = arr.shape
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels.foreach_set(np.clip(arr, 0, 1).astype(np.float32).ravel())
    img.filepath_raw = str(path)
    img.file_format = "PNG"
    img.save()
    img.pack()
    return img


def strand_texture(color, rng, w=256, h=512, streaks=26, hl=0.0) -> np.ndarray:
    """RGBA hair-card atlas: many fine strands side by side, dark at the root, lighter and thinning to the tip."""
    out = np.zeros((h, w, 4), np.float32)
    xs = np.linspace(0, 1, w, endpoint=False)
    ys = np.linspace(0, 1, h)[:, None]
    col = np.array(color, np.float32)
    alpha = np.zeros((h, w), np.float32)
    shade = np.zeros((h, w), np.float32)
    for k in range(streaks):
        cx = (k + rng.uniform(0.25, 0.75)) / streaks
        half = rng.uniform(0.012, 0.024)
        wob = rng.uniform(0, 6.28)
        centre = cx + 0.006 * np.sin(ys * 9 + wob)
        d = np.abs(xs[None, :] - centre) / half
        tip = rng.uniform(0.80, 1.0)
        profile = np.clip(1 - d, 0, 1) ** 0.7 * np.clip((tip - ys) / 0.28, 0, 1) * np.clip(ys / 0.03, 0.35, 1)
        alpha = np.maximum(alpha, profile)
        shade = np.maximum(shade, profile * rng.uniform(0.55, 1.15))
    root = 0.45 + 0.55 * np.clip(ys / 0.35, 0, 1)
    sheen = 1 + hl * np.exp(-((ys - 0.45) / 0.18) ** 2)
    for c in range(3):
        out[..., c] = np.clip(col[c] * shade * root * sheen, 0, 1)
    out[..., 3] = (alpha > 0.18).astype(np.float32) * np.clip(alpha * 1.6, 0, 1)
    # transparent pixels keep a valid colour so mip-maps do not bleed black
    out[out[..., 3] < 0.01, :3] = col * 0.6
    return out


def shell_texture(zone, color, rng, size=1024, density=0.5, speckle=0.0) -> np.ndarray:
    """Face-space texture (u = x, v = z over the face): an undercoat with feathered edges, optionally stubble dots."""
    h = w = size
    X = (np.linspace(-0.085, 0.085, w))[None, :].repeat(h, 0)
    Z = (np.linspace(-0.125, 0.02, h))[:, None].repeat(w, 1)
    mask = zone(X, Z)
    out = np.zeros((h, w, 4), np.float32)
    noise = rng.random((h, w)).astype(np.float32)
    if speckle > 0:  # stubble: a field of tiny dark dots, thicker towards the middle of the zone
        dots = (noise < speckle * (0.35 + 0.65 * mask)).astype(np.float32)
        a = np.clip(dots * 1.0, 0, 1) * (mask > 0.04)
        base = 0.0
    else:
        a = np.clip(mask * density, 0, 1)
        base = 1.0
    tone = 0.75 + 0.5 * rng.random((h, w)).astype(np.float32)
    for c in range(3):
        out[..., c] = np.clip(color[c] * tone, 0, 1)
    out[..., 3] = a if speckle > 0 else np.clip(a * (0.85 + 0.15 * noise) * base, 0, 1)
    return out


# ----------------------------------------------------------------------------- materials
def hair_material(name, image, double_sided=True, rough=0.62) -> bpy.types.Material:
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.interpolation = "Linear"
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Specular IOR Level"].default_value = 0.12
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    m.use_backface_culling = not double_sided
    try:
        m.surface_render_method = "DITHERED"  # exported as glTF BLEND/MASK
    except AttributeError:  # older Blender
        m.blend_method = "HASHED"
    return m


# ----------------------------------------------------------------------------- styles
HAIR_COLOR = {"brown": (0.16, 0.085, 0.045), "black": (0.045, 0.04, 0.04), "chestnut": (0.26, 0.12, 0.05)}


def sample_scalp(rng, count, accept):
    roots, normals = [], []
    tries = 0
    while len(roots) < count and tries < count * 40:
        tries += 1
        v = unit(rng.normal(size=3))
        if v[2] < -0.1:
            continue
        p = ell_surface(v, HEAD_C, HEAD_R)
        phi = math.atan2(p[0], -p[1])
        if p[2] < hairline_z(phi):
            continue
        if not accept(p, phi, rng):
            continue
        n = ell_normal(p, HEAD_C, HEAD_R)
        roots.append(p - n * rng.uniform(0, 0.003))
        normals.append(n)
    return roots, normals


def hair_style(style, rng):
    """Return strand polylines, normals and widths for one hairstyle."""
    S, N, W = [], [], []

    def add(roots, normals, fn, width):
        for r, n in zip(roots, normals):
            L, comb, lift, g, back, curl, cut = fn(r, n)
            S.append(grow(r, n, L, comb, lift, g, back, curl, rng, n=(12 if curl[0] > 0 else 5), cut=cut))
            N.append(n)
            W.append(width * rng.uniform(0.8, 1.35))

    top = lambda p: smoothstep(0.040, 0.095, p[2])  # 0 on the sides/back (faded), 1 on top

    if style == "classic_short":
        def fn(p, n):
            t = top(p)
            L = (0.010 + 0.020 * t) * rng.uniform(0.85, 1.2)
            comb = np.array([0.30, -0.65, -0.1]) if t > 0.3 else np.array([0, 0, -1.0])
            return L, comb, 0.22 * t + 0.08, 0.55, 0.0, (0, 0), None
        r, n = sample_scalp(rng, 1750, lambda p, phi, g: True)
        add(r, n, fn, 0.0098)
    elif style == "textured_crop":
        def fn(p, n):
            t = top(p)
            L = (0.009 + 0.032 * t) * rng.uniform(0.6, 1.35)  # choppy, uneven lengths
            comb = np.array([rng.uniform(-0.3, 0.3), -1.0, -0.15]) if p[1] < 0.02 else np.array([0, 0.3, -0.5])
            return L, comb, 0.35 * t + 0.1, 0.28, 0.0, (0, 0), 0.052  # fringe cut just above the brow
        r, n = sample_scalp(rng, 1900, lambda p, phi, g: True)
        add(r, n, fn, 0.0098)
    elif style == "side_part":
        part_x = 0.028

        def fn(p, n):
            t = top(p)
            L = (0.010 + 0.040 * t) * rng.uniform(0.9, 1.15)
            if t > 0.25:
                comb = np.array([-1.0, -0.25, -0.2]) if p[0] < part_x else np.array([1.0, -0.15, -0.25])
            else:
                comb = np.array([0, 0, -1.0])
            return L, comb, 0.30 * t + 0.1, 0.55, 0.0, (0, 0), None
        r, n = sample_scalp(rng, 1900, lambda p, phi, g: True)
        add(r, n, fn, 0.0098)
    elif style == "modern_quiff":
        def fn(p, n):
            t = top(p)
            front = smoothstep(-0.02, -0.07, p[1])  # 1 at the front of the head
            L = (0.009 + 0.034 * t + 0.030 * t * front) * rng.uniform(0.9, 1.15)
            comb = np.array([0.0, -0.6, 1.0]) if front > 0.2 else np.array([0, 0.5, 0.2])
            return L, comb, 0.55 * t * (0.4 + 0.6 * front) + 0.1, 0.20 + 0.3 * (1 - front), 0.9 * front, (0, 0), None
        r, n = sample_scalp(rng, 2000, lambda p, phi, g: True)
        add(r, n, fn, 0.0100)
    elif style == "curly_top":
        def fn(p, n):
            t = top(p)
            L = (0.010 + 0.052 * t) * rng.uniform(0.8, 1.2)
            curl = (rng.uniform(1.4, 2.4), 0.011 * t) if t > 0.15 else (0, 0)
            return L, np.array([0, -0.3, 0.2]), 0.65 * t + 0.1, 0.35, 0.0, curl, None
        r, n = sample_scalp(rng, 1150, lambda p, phi, g: True)
        add(r, n, fn, 0.0150)
    else:
        raise ValueError(style)
    return S, N, W


# beard zones: weight 0..1 over (x, z) of the face; also used to place strand roots
def _mouth_hole(x, z):
    return np.clip((((x - MOUTH[0]) / 0.024) ** 2 + ((z - MOUTH[1]) / 0.0105) ** 2) - 1.0, 0, 1)


def _soft(v, k):
    return np.clip(v / k, 0, 1)


def zone_full(x, z):
    ax = np.abs(x)
    jaw_top = -0.022 - 0.030 * np.clip(1 - (ax / 0.07), 0, 1) ** 0.8  # cheek line: high at the ears, lower at the centre
    region = _soft(jaw_top - z, 0.012) * _soft(0.085 - ax, 0.012) * _soft(z + 0.125, 0.004)
    under_nose = np.where((ax < 0.028) & (z > -0.052), 0.0, 1.0)  # keep the philtrum clean
    return region * np.minimum(_mouth_hole(x, z) * 4, 1) * (0.55 + 0.45 * under_nose)


def zone_goatee(x, z):
    return _soft(1 - np.hypot(x / 0.027, (z + 0.101) / 0.024), 0.25) * np.minimum(_mouth_hole(x, z) * 4, 1)


def zone_mustache(x, z):
    return _soft(1 - np.hypot(x / 0.034, (z + 0.053) / 0.0105), 0.3) * np.minimum(_mouth_hole(x, z) * 4, 1)


def zone_stubble(x, z):
    return np.clip(zone_full(x, z) * 1.5 + 0.0, 0, 1) * (1 - 0.25 * np.exp(-(((z + 0.075) / 0.03) ** 2)))


BEARD = {
    # style: (zone, strand length, strand width, count, direction, undercoat density, speckle, hair colour)
    "light_stubble": (zone_stubble, 0.0, 0, 0, None, 0.0, 0.62, "black"),
    "short_boxed_beard": (zone_full, 0.017, 0.0058, 1500, "down", 0.80, 0.0, "brown"),
    "full_beard": (zone_full, 0.042, 0.0085, 1900, "down", 0.88, 0.0, "brown"),
    "goatee": (zone_goatee, 0.038, 0.0075, 650, "down", 0.88, 0.0, "chestnut"),
    "mustache": (zone_mustache, 0.020, 0.0062, 520, "out", 0.85, 0.0, "black"),
}


def face_point(x, z, rng):
    """Surface point of the lower face at (x, z), or None when the ellipsoid does not reach there."""
    q = 1 - ((x - FACE_C[0]) / FACE_R[0]) ** 2 - ((z - FACE_C[2]) / FACE_R[2]) ** 2
    if q <= 0.02:
        return None
    y = FACE_C[1] - FACE_R[1] * math.sqrt(q)
    return np.array([x, y, z])


def beard_strands(style, rng):
    zone, L, W, count, mode, *_ = BEARD[style]
    S, N, Wd = [], [], []
    tries = 0
    while len(S) < count and tries < count * 200:
        tries += 1
        x = rng.uniform(-0.085, 0.085)
        z = rng.uniform(-0.125, 0.0)
        if rng.random() > float(zone(np.array([x]), np.array([z]))[0]):
            continue
        p = face_point(x, z, rng)
        if p is None:
            continue
        n = ell_normal(p, FACE_C, FACE_R)
        if mode == "out":  # moustache: sweep sideways and down from the centre
            comb = np.array([np.sign(x) * 0.9, -0.25, -0.45])
            lift, g = 0.55, 0.45
        else:
            comb = np.array([-0.35 * np.sign(x) * min(1, abs(x) / 0.05), -0.3, -1.0])  # down, a little inwards at the jaw
            lift, g = 0.40, 0.55
        ln = L * rng.uniform(0.8, 1.25) * (1.0 + 0.4 * smoothstep(-0.09, -0.118, z) if style in ("full_beard", "goatee") else 1.0)
        pts = grow(p - n * 0.001, n, ln, comb, lift, g, 0.0, (0, 0), rng, n=4)
        # keep clear of the face surface: strands never sink into the skin
        for i in range(len(pts)):
            s = np.sum(((pts[i] - FACE_C) / (FACE_R * 1.012)) ** 2)
            if s < 1 and pts[i][1] < 0.02:
                pts[i] = FACE_C + (pts[i] - FACE_C) / math.sqrt(max(s, 1e-6)) * 1.012 * FACE_R
        S.append(pts)
        N.append(n)
        Wd.append(W * rng.uniform(0.85, 1.3))
    return S, N, Wd


def shell_mesh(zone, offset, material, name, res=96):
    """Thin skin-hugging surface over the beard zone (the undercoat / the stubble carrier)."""
    xs = np.linspace(-0.085, 0.085, res)
    zs = np.linspace(-0.125, 0.02, res)
    V, idx, UV = [], {}, []
    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            p = face_point(x, z, None)
            if p is None:
                continue
            n = ell_normal(p, FACE_C, FACE_R)
            idx[(i, j)] = len(V)
            V.append(p + n * offset)
            UV.append(((x + 0.085) / 0.17, (z + 0.125) / 0.145))
    F = []
    for j in range(res - 1):
        for i in range(res - 1):
            q = [idx.get((i, j)), idx.get((i + 1, j)), idx.get((i + 1, j + 1)), idx.get((i, j + 1))]
            if None in q:
                continue
            cx = xs[i] + 0.0
            cz = zs[j] + 0.0
            if zone(np.array([cx]), np.array([cz]))[0] < 0.02:
                continue
            F.append(tuple(q))
    return make_mesh(name, np.array(V), F, UV, material)


# ----------------------------------------------------------------------------- scene helpers
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def build_mannequin():
    """A plain clay head for previews only (never exported)."""
    mat = bpy.data.materials.new("skin")
    mat.use_nodes = True
    b = mat.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (0.62, 0.43, 0.33, 1)
    b.inputs["Roughness"].default_value = 0.6
    objs = []

    def ell(name, c, r, mat_=mat, seg=64):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=seg // 2, location=tuple(c))
        o = bpy.context.object
        o.name = name
        o.scale = tuple(r)
        bpy.ops.object.shade_smooth()
        o.data.materials.append(mat_)
        objs.append(o)
        return o

    ell("skull", HEAD_C, HEAD_R)
    ell("jaw", FACE_C, FACE_R)
    ell("nose", (0, -0.093, -0.030), (0.012, 0.016, 0.026))
    ell("ear_l", (0.076, 0.004, -0.012), (0.008, 0.016, 0.028), seg=24)
    ell("ear_r", (-0.076, 0.004, -0.012), (0.008, 0.016, 0.028), seg=24)
    lip = bpy.data.materials.new("lip")
    lip.use_nodes = True
    lip.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.45, 0.2, 0.2, 1)
    ell("lips", (0, -0.0875, -0.068), (0.022, 0.0125, 0.0075), lip, seg=24)
    eye = bpy.data.materials.new("eye")
    eye.use_nodes = True
    eye.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.92, 0.92, 0.92, 1)
    for s in (1, -1):
        ell(f"eye{s}", (0.032 * s, -0.083, 0.012), (0.012, 0.007, 0.007), eye, seg=16)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.05, depth=0.12, location=(0, 0.01, -0.16))
    neck = bpy.context.object
    neck.data.materials.append(mat)
    objs.append(neck)
    return objs


def setup_render(out_png: Path, yaw_deg: float, size=560, elev_deg: float = 0.0):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 28
    sc.cycles.device = "CPU"
    sc.render.resolution_x = sc.render.resolution_y = size
    sc.render.film_transparent = False
    sc.render.filepath = str(out_png)
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.20, 0.21, 0.23, 1)
    w.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.8
    sc.world = w
    for o in [o for o in bpy.data.objects if o.type in ("CAMERA", "LIGHT")]:
        bpy.data.objects.remove(o)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    sc.camera = cam
    r = 0.62
    a = math.radians(yaw_deg)
    e = math.radians(elev_deg)
    cam.location = (math.sin(a) * r * math.cos(e), -math.cos(a) * r * math.cos(e), r * math.sin(e))
    direction = Vector((0, 0, -0.025)) - cam.location
    cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = 70
    for loc, energy in (((0.5, -0.6, 0.5), 120), ((-0.6, -0.3, 0.2), 55), ((0.0, 0.6, 0.5), 70)):
        li = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
        li.data.energy = energy
        li.data.size = 0.5
        li.location = loc
        li.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(li)


def export_glb(objs, path: Path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", use_selection=True, export_apply=True,
        export_image_format="AUTO", export_materials="EXPORT", export_yup=True,
    )


def tri_count(objs) -> int:
    return sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)


# ----------------------------------------------------------------------------- main
HAIR_STYLES = {"classic_short": "brown", "textured_crop": "black", "side_part": "chestnut", "modern_quiff": "brown", "curly_top": "black"}


def build(style: str, out: Path, preview: bool) -> dict:
    clear_scene()
    rng = np.random.default_rng(sum(map(ord, style)) * 7919)  # deterministic: same files every run
    folder = out / "assets" / style
    folder.mkdir(parents=True, exist_ok=True)
    objs: list = []
    info: dict = {"style": style, "kind": "hair" if style in HAIR_STYLES else "beard"}

    if style in HAIR_STYLES:
        color = HAIR_COLOR[HAIR_STYLES[style]]
        tex = strand_texture(color, rng, hl=0.35)
        img = save_image(f"{style}_strands", tex, folder / f"{style}_strands.png")
        mat = hair_material(f"{style}_hair", img)
        S, Nn, Wd = hair_style(style, rng)
        V, F, UV = ribbon(S, Nn, Wd, rng)
        objs.append(make_mesh(f"{style}_cards", V, F, UV, mat))
        # undercoat: the scalp cap in a dark shade of the hair colour, so no skin shows between the cards
        cap_img = save_image(f"{style}_cap", _flat(color, 0.55), folder / f"{style}_cap.png")
        cap_mat = hair_material(f"{style}_cap", cap_img, double_sided=False, rough=0.7)
        cap = scalp_cap(cap_mat, f"{style}_cap")
        objs.append(cap)
        info["strands"] = len(S)
    else:
        zone, L, W, count, mode, density, speckle, cname = BEARD[style]
        color = HAIR_COLOR[cname]
        shell_tex = shell_texture(zone, color, rng, density=density, speckle=speckle)
        simg = save_image(f"{style}_shell", shell_tex, folder / f"{style}_shell.png")
        smat = hair_material(f"{style}_shell", simg, double_sided=False, rough=0.75)
        objs.append(shell_mesh(zone, 0.0016, smat, f"{style}_shell"))
        if count:
            tex = strand_texture(color, rng, hl=0.3)
            img = save_image(f"{style}_strands", tex, folder / f"{style}_strands.png")
            mat = hair_material(f"{style}_hair", img)
            S, Nn, Wd = beard_strands(style, rng)
            V, F, UV = ribbon(S, Nn, Wd, rng)
            objs.append(make_mesh(f"{style}_cards", V, F, UV, mat))
            info["strands"] = len(S)

    info["triangles"] = tri_count(objs)
    export_glb(objs, folder / f"{style}.glb")
    info["glb_bytes"] = (folder / f"{style}.glb").stat().st_size
    info["head_reference"] = {"centre": HEAD_C.tolist(), "radii": HEAD_R.tolist(), "face_centre": FACE_C.tolist(), "face_radii": FACE_R.tolist()}
    (folder / "meta.json").write_text(json.dumps(info, indent=1))

    if preview:
        prev = out / "previews"
        prev.mkdir(parents=True, exist_ok=True)
        build_mannequin()
        views = [("front", 0, 0), ("three_quarter", 38, 0), ("side", 90, 0)]
        if style in HAIR_STYLES:
            views.append(("top", 20, 55))
        for name, yaw, elev in views:
            setup_render(prev / f"{style}_{name}.png", yaw, elev_deg=elev)
            bpy.ops.render.render(write_still=True)
    return info


def _flat(color, k):
    a = np.zeros((8, 8, 4), np.float32)
    a[..., :3] = np.array(color, np.float32) * k
    a[..., 3] = 1
    return a


def scalp_cap(material, name, seg=112, rings=56):
    V, F, UV = [], [], []
    idx = {}
    for j in range(rings + 1):
        th = (math.pi / 2) * j / rings  # crown -> equator
        for i in range(seg):
            ph = 2 * math.pi * i / seg
            p = np.array([HEAD_R[0] * math.sin(th) * math.sin(ph), -HEAD_R[1] * math.sin(th) * math.cos(ph), HEAD_R[2] * math.cos(th)])
            idx[(i, j)] = len(V)
            V.append(p * 1.012)
            UV.append((i / seg, j / rings))
    for j in range(rings):
        for i in range(seg):
            q = (idx[(i, j)], idx[((i + 1) % seg, j)], idx[((i + 1) % seg, j + 1)], idx[(i, j + 1)])
            cz = np.mean([V[k][2] for k in q])
            cx = np.mean([V[k][0] for k in q])
            cy = np.mean([V[k][1] for k in q])
            phi = math.atan2(cx, -cy)
            if cz < hairline_z(phi) + 0.002:
                continue
            F.append(q)
    return make_mesh(name, np.array(V), F, UV, material)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = Path("lens_studio")
    styles = list(HAIR_STYLES) + list(BEARD)
    preview = "--preview" in argv
    if "--out" in argv:
        out = Path(argv[argv.index("--out") + 1])
    if "--styles" in argv and argv[argv.index("--styles") + 1] != "all":
        styles = argv[argv.index("--styles") + 1].split(",")
    report = [build(s, out, preview) for s in styles]
    (out / "assets" / "report.json").write_text(json.dumps(report, indent=1))
    for r in report:
        print(f"{r['style']:<18} {r['kind']:<6} triangles={r['triangles']:>6} glb={r['glb_bytes'] // 1024} KB")


if __name__ == "__main__":
    main()
