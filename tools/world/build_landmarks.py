"""Finds where each town's big letters stand ("SAN LUCERO"...): flat free ground by the plaza or the way in,
facing the nearest street. Adds `landmarks` to area_a.json. Run after build_festival.py."""
import json, math, os
import numpy as np
from scipy import ndimage as nd
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
G = os.path.join(ROOT, 'assets', 'world', 'godot')
A = json.load(open(os.path.join(G, 'area_a.json'))); n = A['vertices']; ar = A['area']
h = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n)
R = json.load(open(os.path.join(ROOT, 'assets', 'world', 'roads.json')))['roads']
RP = np.array([[p[0], p[1], p[2], r['hw']] for r in R for p in r['pts']])
B = np.array([[b[1], b[3], max(A['models'][b[0]]['max'][0] - A['models'][b[0]]['min'][0], A['models'][b[0]]['max'][2] - A['models'][b[0]]['min'][2]) * b[5] / 2] for b in A['buildings']])
P = np.array([[b[1], b[3]] for b in A['props']])
W = [np.array([[q[0], q[2]] for q in w]) for w in A['walkways']]
v = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, 6)
H = lambda x, z: float(nd.map_coordinates(h, [[(z - ar['z0']) / 2], [(x - ar['x0']) / 2]], order=1)[0])
TOWNS = [('letters_san_lucero', -1657, 1368, 11.9, 420), ('letters_tlacotal', -1190, -530, 10.1, 420), ('letters_ciudad_alta', 1080, 200, 12.4, 700)]
out = []
for name, cx, cz, width, reach in TOWNS:
    rp = RP[np.hypot(RP[:, 0] - cx, RP[:, 2] - cz) < reach + 60]; bb = B[np.hypot(B[:, 0] - cx, B[:, 1] - cz) < reach + 60]; pp = P[np.hypot(P[:, 0] - cx, P[:, 1] - cz) < reach + 60]
    vv = v[np.hypot(v[:, 1] - cx, v[:, 3] - cz) < reach + 60][:, [1, 3]]
    best = None
    for x in np.arange(cx - reach, cx + reach, 7.0):
        for z in np.arange(cz - reach, cz + reach, 7.0):
            d = np.hypot(rp[:, 0] - x, rp[:, 2] - z) - rp[:, 3]; i = int(d.argmin())
            if not 5.0 < d[i] < 13.0: continue
            to = math.atan2(rp[i, 0] - x, rp[i, 2] - z)                     # faces the street (+z of the model)
            ax = np.array([math.cos(to), -math.sin(to)])                    # along the letters
            pts = [np.array([x, z]) + ax * t for t in np.linspace(-width / 2 - 1, width / 2 + 1, 9)]
            hs = [H(*p) for p in pts]
            if max(hs) - min(hs) > 0.7 or abs(np.mean(hs) - rp[i, 1]) > 1.3: continue
            if min(np.min(np.hypot(rp[:, 0] - p[0], rp[:, 2] - p[1]) - rp[:, 3]) for p in pts) < 3.2: continue
            if min(np.min(np.hypot(bb[:, 0] - p[0], bb[:, 1] - p[1]) - bb[:, 2]) for p in pts) < 1.0: continue
            if min(np.min(np.hypot(pp[:, 0] - p[0], pp[:, 1] - p[1])) for p in pts) < 1.6: continue
            if len(vv) and min(np.min(np.hypot(vv[:, 0] - p[0], vv[:, 1] - p[1])) for p in pts) < 2.5: continue
            kind_bonus = -25 * (rp[i, 3] >= 4.9)
            s = math.hypot(x - cx, z - cz) + kind_bonus + (max(hs) - min(hs)) * 30
            if best is None or s < best[0]: best = (s, x, min(hs), z, to)
    print(name, best and [round(float(b), 2) for b in best])
    if best: out.append(dict(model=f'res://assets/models/festival/{name}.glb', x=round(float(best[1]), 2), y=round(best[2] - 0.05, 2), z=round(float(best[3]), 2), yaw=round(best[4], 4)))
A['landmarks'] = out
json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
