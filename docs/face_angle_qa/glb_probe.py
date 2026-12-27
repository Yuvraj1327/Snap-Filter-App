"""Where do a model's vertices sit relative to its depth-only occluder ellipsoid? (model space, metres)
f < 1 means inside the ellipsoid: a depth-only occluder drawn in front of / around such a vertex hides it from every direction."""
import json, struct, sys, numpy as np

def read_glb(path):
    b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]
    j = json.loads(b[20:20 + n]); off = 20 + n; bl = struct.unpack('<I', b[off:off + 4])[0]
    return j, b[off + 8:off + 8 + bl]

def positions(j, bin_, prim):
    a = j['accessors'][prim['attributes']['POSITION']]; bv = j['bufferViews'][a['bufferView']]
    o = bv.get('byteOffset', 0) + a.get('byteOffset', 0); stride = bv.get('byteStride', 12)
    raw = np.frombuffer(bin_, dtype=np.uint8, count=a['count'] * stride, offset=o).reshape(a['count'], stride)[:, :12].copy()
    return raw.view('<f4').reshape(-1, 3)

def ell_f(P, e):
    c = np.array(e['centerM']); r = np.array(e['radiiM']) * e.get('scale', 0.985)
    return (((P - c) / r) ** 2).sum(axis=1)

if __name__ == '__main__':
    glb, fit_key = sys.argv[1], sys.argv[2]
    fit = json.load(open('mobile/assets/models/3d/fit.json'))['models'][fit_key]
    j, bin_ = read_glb(glb)
    print(fit_key, 'occluders:', json.dumps(fit['occluders']))
    for m in j['meshes']:
        for p in m['primitives']:
            P = positions(j, bin_, p)
            print(f"  mesh {m['name']:28s} verts {len(P):6d}  y[{P[:,1].min():.3f},{P[:,1].max():.3f}] z[{P[:,2].min():.3f},{P[:,2].max():.3f}]")
            for k, e in enumerate(fit['occluders']):
                f = ell_f(P, e); keep = P[:, 1] >= e['minYM']      # below minYM the occluder is flattened onto a plane
                print(f"     occluder {k}: inside (f<1) {100*(f<1).mean():5.1f}% of vertices; of those above its cut plane {100*((f<1)&keep).mean():5.1f}%; f min/median {f.min():.2f}/{np.median(f):.2f}")
