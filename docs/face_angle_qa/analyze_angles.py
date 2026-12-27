"""Face-angle smoke test: crops the 3x3 reference image and measures each face with the app's MediaPipe model.
Run:  python analyze_angles.py   (needs: mediapipe, pillow, numpy).  Output: crops/*.png, landmarks.json, measurements.json
This is an AI-generated reference, NOT calibrated camera footage: labelled angles are not ground truth."""
import json, math, os, sys
import numpy as np
from PIL import Image
import mediapipe as mp
from mediapipe.tasks import python as mpt
from mediapipe.tasks.python import vision

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
SRC = os.path.join(ROOT, 'qa_photos', 'face_angle_reference.png')
MODEL = os.path.join(ROOT, 'mobile', 'assets', 'models', 'face_landmarker.task')
COLS = [(7, 415), (420, 827), (833, 1248)]
ROWS = [(7, 417), (422, 832), (838, 1247)]
LABEL_STRIP = 0.15  # the caption pill sits in the bottom ~15% of every tile
NAMES = [['left45', 'front', 'right45'], ['left90', 'up30', 'right90'], ['down30', 'tiltleft20', 'tiltright20']]
LABELS = {'left45': (-45, 0, 0), 'front': (0, 0, 0), 'right45': (45, 0, 0), 'left90': (-90, 0, 0), 'right90': (90, 0, 0),
          'up30': (0, 30, 0), 'down30': (0, -30, 0), 'tiltleft20': (0, 0, -20), 'tiltright20': (0, 0, 20)}  # (yaw, pitch, roll) as labelled

# Constants copied from mobile/android/.../render/FaceFit.kt (CanonicalFace)
CHEEK_HALF_WIDTH_CM = 7.664182
CHIN_Y_CM = -9.403378
FOREHEAD_Y_CM = 8.261778
HAIR_OFFSET_Y_CM = 2.7      # fit.json hair offsetCm[1]
BEARD_OFFSET_Y_CM = 2.45    # fit.json beard offsetCm[1]
BEARD_CHIN_MODEL_Y_CM, BEARD_SCALE = -11.8, 0.95
VFOV = 63.0
IDX = dict(nose=1, chin=152, cheekL=234, cheekR=454, forehead=10, jawL=172, jawR=397, mouthL=61, mouthR=291, mouthTop=13, mouthBot=14)

def crop_all():
    im = Image.open(SRC).convert('RGB')
    out = {}
    os.makedirs(os.path.join(HERE, 'crops'), exist_ok=True)
    for r, (y0, y1) in enumerate(ROWS):
        for c, (x0, x1) in enumerate(COLS):
            h = y1 - y0
            tile = im.crop((x0, y0, x1, y0 + int(h * (1 - LABEL_STRIP))))
            name = NAMES[r][c]
            tile.save(os.path.join(HERE, 'crops', f'{name}.png'))
            out[name] = tile
    return out

def canon(L, i, M, aspect, zk=1.0):
    """Same maths as FaceFit.landmarkInCanonical; zk scales the landmark-depth term (1.0 = the app's current formula)."""
    d0 = -M[2, 3]
    tanV = math.tan(math.radians(VFOV / 2)); tanH = tanV * aspect
    d = d0 + zk * L[i].z * (2 * tanH * d0)
    cx = (2 * L[i].x - 1) * tanH * d; cy = (1 - 2 * L[i].y) * tanV * d; cz = -d
    s = np.linalg.norm(M[:3, 0])
    p = np.array([cx, cy, cz]) - M[:3, 3]
    return (M[:3, :3].T @ p) / (s * s)

def euler(M):
    s = np.linalg.norm(M[:3, 0]); R = M[:3, :3] / s
    yaw = math.degrees(math.atan2(R[0, 2], R[2, 2]))     # forward axis (+Z of canonical) in camera space
    pitch = math.degrees(math.asin(max(-1, min(1, R[1, 2]))))
    roll = math.degrees(math.atan2(R[1, 0], R[0, 0]))
    return yaw, pitch, roll, float(s)

class _P:  # minimal landmark object for canon()
    def __init__(self, x, y, z): self.x, self.y, self.z = x, y, z

def depth_sweep(landmarks, meas):
    """Self-consistency of the depth term. The SAME face seen at different angles must land on the SAME canonical positions.
    For each scaling zk of the landmark-depth term, unproject all 478 landmarks of every pose into the canonical frame and
    measure how far each landmark moves between poses (mean per-landmark std, cm) and the canonical cheek half-width (3D).
    Evidence only: the labelled angles are AI-generated, and profiles self-occlude."""
    sets = {'frontal-ish (front, +-45, up, down, tilts)': ['front', 'left45', 'right45', 'up30', 'down30', 'tiltleft20', 'tiltright20'],
            'all nine (adds both profiles)': list(landmarks)}
    out = {}
    for label, names in sets.items():
        names = [n for n in names if n in landmarks and meas[n].get('detected')]
        rows = []
        for zk in [round(0.1 * i, 1) for i in range(0, 16)]:
            allp = []
            for n in names:
                M = np.array(meas[n]['matrix_row_major']).reshape(4, 4)
                w, h = meas[n]['image_px']
                L = [_P(*p) for p in landmarks[n]]
                allp.append(np.array([canon(L, i, M, w / h, zk) for i in range(len(L))]))
            A = np.stack(allp)                                  # poses x 478 x 3
            spread = float(np.linalg.norm(A.std(axis=0), axis=1).mean())
            cheek = [float(np.linalg.norm(a[IDX['cheekR']] - a[IDX['cheekL']]) / 2) for a in allp]
            rows.append({'zk': zk, 'mean_landmark_spread_cm': spread, 'cheek_half_width_3d_cm_mean': float(np.mean(cheek)),
                         'cheek_half_width_3d_cm_min': float(min(cheek)), 'cheek_half_width_3d_cm_max': float(max(cheek)),
                         'width_factor_raw_mean': float(np.mean(cheek) / CHEEK_HALF_WIDTH_CM)})
        out[label] = rows
    return out

def main():
    tiles = crop_all()
    opts = vision.FaceLandmarkerOptions(base_options=mpt.BaseOptions(model_asset_path=MODEL), output_face_blendshapes=True,
                                        output_facial_transformation_matrixes=True, num_faces=1, running_mode=vision.RunningMode.IMAGE)
    lm = vision.FaceLandmarker.create_from_options(opts)
    landmarks, meas = {}, {}
    for name, tile in tiles.items():
        path = os.path.join(HERE, 'crops', f'{name}.png')
        img = mp.Image.create_from_file(path)
        res = lm.detect(img)
        w, h = tile.size
        rec = {'label_yaw_pitch_roll': LABELS[name], 'image_px': [w, h]}
        if not res.face_landmarks:
            rec['detected'] = False
            meas[name] = rec
            continue
        L = res.face_landmarks[0]
        M = np.array(res.facial_transformation_matrixes[0]).reshape(4, 4)
        a = w / h
        yaw, pitch, roll, s = euler(M)
        xs = np.array([p.x for p in L]); ys = np.array([p.y for p in L])
        rec.update(detected=True, landmark_count=len(L), tracking_confidence='n/a (the Face Landmarker task does not expose one)',
                   pose_deg={'yaw': yaw, 'pitch': pitch, 'roll': roll}, matrix_scale=s, distance_cm=float(-M[2, 3]),
                   face_bbox_px={'width': float((xs.max() - xs.min()) * w), 'height': float((ys.max() - ys.min()) * h)},
                   landmarks_out_of_frame=int(((xs < 0) | (xs > 1) | (ys < 0) | (ys > 1)).sum()))
        # width / hairline / beard measurements for several scalings of the depth term (1.0 = current app formula)
        variants = {}
        for zk in (1.0, 0.5, 0.0):
            P = {k: canon(L, i, M, a, zk) for k, i in IDX.items()}
            half_x = abs(P['cheekR'][0] - P['cheekL'][0]) / 2
            half_3d = float(np.linalg.norm(P['cheekR'] - P['cheekL'])) / 2
            width_raw = half_x / CHEEK_HALF_WIDTH_CM
            hair_sy_raw = (P['forehead'][1] - HAIR_OFFSET_Y_CM) / (FOREHEAD_Y_CM - HAIR_OFFSET_Y_CM)
            beard_denom = -BEARD_CHIN_MODEL_Y_CM * BEARD_SCALE
            beard_sy_raw = (BEARD_OFFSET_Y_CM - P['chin'][1]) / beard_denom
            variants[f'zk={zk}'] = {
                'cheek_half_width_cm_xaxis': float(half_x), 'cheek_half_width_cm_3d': half_3d,
                'width_factor_raw': float(width_raw), 'width_factor_clamped_10pct': float(min(1.1, max(0.9, width_raw))),
                'hairline_sy_raw': float(hair_sy_raw), 'hairline_sy_clamped': float(min(1.1, max(0.9, hair_sy_raw))),
                'chin_y_cm': float(P['chin'][1]), 'forehead_y_cm': float(P['forehead'][1]),
                'jaw_half_width_cm_xaxis': float(abs(P['jawR'][0] - P['jawL'][0]) / 2),
                'jaw_half_width_cm_3d': float(np.linalg.norm(P['jawR'] - P['jawL']) / 2),
                'beard_sy_raw': float(beard_sy_raw), 'beard_sy_clamped': float(min(1.1, max(0.9, beard_sy_raw))),
                'mouth_width_cm_3d': float(np.linalg.norm(P['mouthR'] - P['mouthL'])),
                'nose_to_chin_cm': float(np.linalg.norm(P['chin'] - P['nose'])),
            }
        rec['variants'] = variants
        bs = {b.category_name: round(b.score, 3) for b in res.face_blendshapes[0]} if res.face_blendshapes else {}
        rec['blendshapes_jaw_mouth'] = {k: bs.get(k) for k in ('jawOpen', 'mouthClose', 'mouthSmileLeft', 'mouthSmileRight')}
        rec['key_landmarks_normalized'] = {k: [round(L[i].x, 4), round(L[i].y, 4), round(L[i].z, 4)] for k, i in IDX.items()}
        rec['matrix_row_major'] = M.reshape(-1).tolist()
        landmarks[name] = [[round(p.x, 5), round(p.y, 5), round(p.z, 5)] for p in L]
        meas[name] = rec
    json.dump(landmarks, open(os.path.join(HERE, 'landmarks.json'), 'w'))
    sweep = depth_sweep(landmarks, meas)
    json.dump(sweep, open(os.path.join(HERE, 'depth_sweep.json'), 'w'), indent=1)
    json.dump(meas, open(os.path.join(HERE, 'measurements.json'), 'w'), indent=1)
    print(f"{'pose':12s} det  yaw   pitch  roll  dist  | zk=1 wr  zk=.5 wr  zk=0 wr | cheek3D(zk=1) | hair sy | beard sy | chinY")
    for n in [x for row in NAMES for x in row]:
        r = meas[n]
        if not r['detected']:
            print(f'{n:12s} NO FACE'); continue
        v1, v5, v0 = (r['variants'][k] for k in ('zk=1.0', 'zk=0.5', 'zk=0.0'))
        p = r['pose_deg']
        print(f"{n:12s} yes {p['yaw']:6.1f} {p['pitch']:6.1f} {p['roll']:6.1f} {r['distance_cm']:5.1f} | {v1['width_factor_raw']:.3f} {v5['width_factor_raw']:.3f} {v0['width_factor_raw']:.3f} | {v1['cheek_half_width_cm_3d']:.2f} | {v1['hairline_sy_raw']:.3f} | {v1['beard_sy_raw']:.3f} | {v1['chin_y_cm']:.2f}")

if __name__ == '__main__':
    main()
