"""Offline regression metrics for the three rendering defects (mirrors FitProfileCodec's occluders). Run: python defect_metrics.py
Needs numpy + pillow. 'before' = skull + lower-face occluders only; 'after' = + ears + eye/cheek slab (what FitProfileCodec now adds)."""
import json, os, sys
import numpy as np
from PIL import Image, ImageDraw
D = os.path.dirname(os.path.abspath(__file__)) + '/'
sys.path.insert(0, D)
from sim_render import render, lower_face, ellipsoid, Raster
R = os.path.abspath(D + '../../mobile/assets/models/3d/')
meas = json.load(open(D + 'measurements.json')); lm = json.load(open(D + 'landmarks.json'))
fit = json.load(open(R + '/fit.json'))['models']['curly_top']; G = R + '/curly_top.glb'
lf = lower_face(fit['offsetCm'], fit['modelScale'])
ears = [dict(centerM=[s * 0.076, -0.012, -0.004], radiiM=[0.016, 0.0364, 0.0208], minYM=-1, scale=1.0) for s in (1, -1)]
slab = dict(centerM=[0, -0.01, 0.09], radiiM=[0.085, 0.05, 0.05], minYM=-1, scale=1.0)
EYE = [[33,7,163,144,145,153,154,155,133,173,157,158,159,160,161,246],[362,382,381,380,374,373,390,249,263,466,388,387,386,385,384,398]]
BROW = [[70,63,105,66,107,55,65,52,53,46],[300,293,334,296,336,285,295,282,283,276]]
def mask(pose, groups, w, h):
    im = Image.new('L', (w, h)); d = ImageDraw.Draw(im)
    for g in groups: d.polygon([(lm[pose][i][0] * w, lm[pose][i][1] * h) for i in g], fill=255)
    return np.array(im) > 0
def ear_mask(pose, w, h):  # where the (enlarged) ear volumes project: the real ear lies inside it
    M = np.array(meas[pose]['matrix_row_major']).reshape(4, 4); w0, h0 = meas[pose]['image_px']
    k = fit['modelScale']; o = np.array(fit['offsetCm']); m = np.zeros((h, w), bool)
    for e in ears:
        pts, tris = ellipsoid(e); cam = (M[:3, :3] @ (o + 100 * k * pts).T).T + M[:3, 3]
        r2 = Raster(w, h, w0 / h0); P = r2.project(cam)
        for t in tris: r2.tri(P[t], depth_only=True)
        m |= np.isfinite(r2.depth)
    return m
for name, extra in (('before', []), ('after', ears + [slab])):
    f = dict(fit); f['occluders'] = fit['occluders'] + [lf] + extra
    out = []
    for pose in ('up30', 'front', 'left90', 'right90', 'left45', 'right45'):
        r = render(meas, pose, G, f)
        if pose == 'up30': m = mask(pose, EYE + BROW, r.w, r.h); out.append(f'{pose} eye+brow covered {100 * (r.cover & m).sum() / m.sum():.0f}%')
        elif pose.endswith('90'): m = ear_mask(pose, r.w, r.h); out.append(f'{pose} ear covered {100 * (r.cover & m).sum() / m.sum():.0f}%')
        else: out.append(f'{pose} hair {r.cover.sum()} px')
    print(f'{name:7s}', ' | '.join(out))
