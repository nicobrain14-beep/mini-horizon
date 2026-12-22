"""Buildings standing on the asphalt: how far each footprint reaches into a road (metres), worst first.

    python3 tools/world/check_buildings_on_roads.py [min_overlap]
"""
import json, math, os, sys
import numpy as np
from scipy.spatial import cKDTree
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
A = json.load(open(os.path.join(R, 'assets/world/godot/area_a.json'))); M = A['models']
roads = json.load(open(os.path.join(R, 'assets/world/roads.json')))['roads']
P, W, I = [], [], []
for k, r in enumerate(roads):
    q = np.array(r['pts'], float)
    for a, b in zip(q, q[1:]):
        n = max(1, int(np.linalg.norm(b - a) / 1.0))
        for t in range(n): P.append(a + (b - a) * t / n); W.append(r['hw']); I.append(k)
P, W = np.array(P), np.array(W); T = cKDTree(P[:, [0, 2]])
least = float(sys.argv[1]) if len(sys.argv) > 1 else .3
bad = []
for i, b in enumerate(A['buildings']):
    m = M[int(b[0])]; s = b[5]; c, sn = math.cos(b[4]), math.sin(b[4])
    near = T.query_ball_point((b[1], b[3]), max(m['max'][0] - m['min'][0], m['max'][2] - m['min'][2]) * s + 10)
    if not near: continue
    d = P[near] - np.array([b[1], b[2], b[3]])
    lx, lz = (d[:, 0] * c - d[:, 2] * sn) / s, (d[:, 0] * sn + d[:, 2] * c) / s
    ox = np.maximum(np.maximum(m['min'][0] - lx, lx - m['max'][0]), 0) * s; oz = np.maximum(np.maximum(m['min'][2] - lz, lz - m['max'][2]), 0) * s
    into = W[near] - np.hypot(ox, oz); into[(d[:, 1] > 9) | (d[:, 1] < -9)] = -9      # not roads on a bridge above or far below
    j = int(np.argmax(into))
    if into[j] > least: bad.append((round(float(into[j]), 2), i, roads[I[near[j]]]['kind'], round(W[near[j]], 1), os.path.basename(m['path']), [round(float(v), 1) for v in P[near[j]]], round(b[2] - P[near[j]][1], 1)))
bad.sort(reverse=True)
print(len(bad), 'buildings reach more than', least, 'm into a road')
for q in bad[:40]: print(*q)
