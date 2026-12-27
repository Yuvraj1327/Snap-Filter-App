"""Offline software re-render of the 3D hair/beard on the nine reference crops (numpy + pillow only).
Uses: the saved pose matrices (measurements.json), the model GLBs, fit.json, the app's model-matrix formula
p_cam = 0.01 * M * (o + diag(S) * 100 k p)  and the same depth-only occluder ellipsoids as OccluderGlb.kt.
Alpha-blended cards are approximated by an alpha cut-off on the texture, so this shows WHERE geometry lands and what the depth-only
occluders hide; it is not pixel-identical to Filament. Used to find causes, then confirmed on the emulator."""
import io, json, math, os, struct, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
from glb_probe import read_glb, positions

VFOV = 63.0

def accessor(j, b, idx, ncomp, dtype):
    a = j['accessors'][idx]; bv = j['bufferViews'][a['bufferView']]
    o = bv.get('byteOffset', 0) + a.get('byteOffset', 0); size = np.dtype(dtype).itemsize * ncomp
    stride = bv.get('byteStride', size)
    raw = np.frombuffer(b, dtype=np.uint8, count=a['count'] * stride, offset=o).reshape(a['count'], stride)[:, :size].copy()
    return raw.view(dtype).reshape(a['count'], ncomp) if ncomp > 1 else raw.view(dtype).reshape(-1)

def load_model(path):
    j, b = read_glb(path); meshes = []
    textures = []
    for im in j.get('images', []):
        bv = j['bufferViews'][im['bufferView']]
        textures.append(np.array(Image.open(io.BytesIO(b[bv.get('byteOffset', 0):bv.get('byteOffset', 0) + bv['byteLength']])).convert('RGBA')))
    for m in j['meshes']:
        for p in m['primitives']:
            pos = positions(j, b, p); uv = accessor(j, b, p['attributes']['TEXCOORD_0'], 2, '<f4')
            idx = accessor(j, b, p['indices'], 1, '<u2' if j['accessors'][p['indices']]['componentType'] == 5123 else '<u4').astype(np.int64)
            mat = j['materials'][p['material']]; ti = mat['pbrMetallicRoughness']['baseColorTexture']['index']
            meshes.append(dict(name=m['name'], pos=pos, uv=uv, tris=idx.reshape(-1, 3), tex=textures[j['textures'][ti]['source']],
                               double=bool(mat.get('doubleSided'))))
    return meshes

def ellipsoid(e, rings=24, segs=40):
    rx, ry, rz = (np.array(e['radiiM']) * e.get('scale', 0.985)); c = np.array(e['centerM']); pts = []
    for r in range(rings + 1):
        th = math.pi * r / rings
        for s in range(segs + 1):
            ph = 2 * math.pi * s / segs
            p = c + np.array([rx * math.sin(th) * math.cos(ph), ry * math.cos(th), rz * math.sin(th) * math.sin(ph)])
            p[1] = max(p[1], e.get('minYM', -1)); pts.append(p)
    pts = np.array(pts); tris = []
    for r in range(rings):
        for s in range(segs):
            a = r * (segs + 1) + s; bb = a + segs + 1
            tris += [[a, a + 1, bb], [a + 1, bb + 1, bb]]
    return pts, np.array(tris)

def lower_face(offset_cm, k):
    """Same volume as FitProfileCodec.lowerFaceFor (face frame centre (0,-1.55,-2.7) cm, radii 7.1/7.8/8.8 cm)."""
    return dict(centerM=[(0 - offset_cm[0]) / 100 / k, (-1.55 - offset_cm[1]) / 100 / k, (-2.7 - offset_cm[2]) / 100 / k],
                radiiM=[0.071 / k, 0.078 / k, 0.088 / k], minYM=-1.0, scale=0.985)

class Raster:
    def __init__(self, w, h, aspect):
        self.w, self.h = w, h; self.tanV = math.tan(math.radians(VFOV / 2)); self.tanH = self.tanV * aspect
        self.depth = np.full((h, w), np.inf); self.cover = np.zeros((h, w), bool); self.src = np.full((h, w), -1, np.int16)

    def project(self, cam):
        z = -cam[:, 2]; x = cam[:, 0] / (z * self.tanH); y = cam[:, 1] / (z * self.tanV)
        return np.stack([(x + 1) / 2 * self.w, (1 - y) / 2 * self.h, z], 1)

    def tri(self, P, uv=None, tex=None, depth_only=False, cutoff=0.35, tag=0, test=True, cull=None):
        xs, ys = P[:, 0], P[:, 1]
        x0, x1 = int(max(0, math.floor(xs.min()))), int(min(self.w - 1, math.ceil(xs.max())))
        y0, y1 = int(max(0, math.floor(ys.min()))), int(min(self.h - 1, math.ceil(ys.max())))
        if x1 < x0 or y1 < y0: return
        d = (P[1, 1] - P[2, 1]) * (P[0, 0] - P[2, 0]) + (P[2, 0] - P[1, 0]) * (P[0, 1] - P[2, 1])
        if abs(d) < 1e-9: return
        if cull is not None and ((d > 0) == cull): return
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        l0 = ((P[1, 1] - P[2, 1]) * (gx - P[2, 0]) + (P[2, 0] - P[1, 0]) * (gy - P[2, 1])) / d
        l1 = ((P[2, 1] - P[0, 1]) * (gx - P[2, 0]) + (P[0, 0] - P[2, 0]) * (gy - P[2, 1])) / d
        l2 = 1 - l0 - l1; m = (l0 >= 0) & (l1 >= 0) & (l2 >= 0)
        if not m.any(): return
        z = l0 * P[0, 2] + l1 * P[1, 2] + l2 * P[2, 2]
        sl = (slice(y0, y1 + 1), slice(x0, x1 + 1)); depth = self.depth[sl]
        if test: m &= z < depth
        if not m.any(): return
        if depth_only:
            depth[m] = z[m]; return
        u = l0 * uv[0, 0] + l1 * uv[1, 0] + l2 * uv[2, 0]; v = l0 * uv[0, 1] + l1 * uv[1, 1] + l2 * uv[2, 1]
        th, tw = tex.shape[:2]
        a = tex[np.clip((v % 1) * th, 0, th - 1).astype(int), np.clip((u % 1) * tw, 0, tw - 1).astype(int), 3] / 255.0
        m &= a > cutoff
        self.cover[sl] |= m; self.src[sl][m] = tag

def render(meas, pose, model_path, fit, factors=(1, 1, 1), size=(640, 544), extra_occ=(), drop_occ=(), jaw=0.0):
    M = np.array(meas[pose]['matrix_row_major']).reshape(4, 4); w0, h0 = meas[pose]['image_px']
    r = Raster(size[0], size[1], w0 / h0); k = fit['modelScale']; o = np.array(fit['offsetCm']); S = np.array(factors)
    def to_cam(p):  # model metres -> camera (same units as M's translation, cm)
        q = o + S * (100 * k * p); return (M[:3, :3] @ q.T).T + M[:3, 3]
    occ = [e for i, e in enumerate(fit['occluders']) if i not in drop_occ] + list(extra_occ)
    for e in occ:
        pts, tris = ellipsoid(e); P = r.project(to_cam(pts))
        for t in tris: r.tri(P[t], depth_only=True, cull=None)
    for mesh in load_model(model_path):
        P = r.project(to_cam(mesh['pos']))
        for t in mesh['tris']: r.tri(P[t], mesh['uv'][t], mesh['tex'], tag=1 if 'cards' in mesh['name'] else 2, cull=None if mesh['double'] else None)
    return r

def overlay(crop_path, r, out_path, color=(0, 0, 0), alpha=0.85):
    im = Image.open(crop_path).convert('RGB').resize((r.w, r.h)); a = np.array(im).astype(float)
    a[r.cover] = a[r.cover] * (1 - alpha) + np.array(color) * alpha
    Image.fromarray(a.astype('uint8')).save(out_path)
