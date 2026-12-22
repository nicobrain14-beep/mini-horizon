"""Makes room for the Festival Horizonte (scripts/world/festival/festival.gd stands its models there): a flat
site by the lake road, painted as trodden ground, without plants; walking routes for people, the player's start
and the festival's place on the map. Run after build_godot_world.py (it patches its files) and before
build_missions.py. Running it twice changes nothing more.
"""
import json, math, os
import numpy as np
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world'); G = os.path.join(W, 'godot')
A = json.load(open(os.path.join(G, 'area_a.json')))
n, ar = A['vertices'], A['area']; sp = ar['spacing']
RECT = (-487.0, -136.0, -372.0, -6.0)                      # x0, z0, x1, z1 of the flat site
LEVEL = 106.9
BLEND = 24.0
CENTRE = (-438.0, -75.0)                                   # the plaza
h = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n).copy()
ctl = np.fromfile(os.path.join(G, 'control_a.bin'), '<u4').reshape(n, n).copy()
x = ar['x0'] + np.arange(n) * sp; z = ar['z0'] + np.arange(n) * sp
X, Z = np.meshgrid(x, z)
dx = np.maximum(np.maximum(RECT[0] - X, X - RECT[2]), 0); dz = np.maximum(np.maximum(RECT[1] - Z, Z - RECT[3]), 0)
D = np.hypot(dx, dz)
rng = np.random.default_rng(5)
noise = nd.gaussian_filter(rng.standard_normal((n, n)).astype(np.float32), 5); noise /= noise.std()
done = A.get('festival_site')                              # already patched: the ground stays as it is
near = D < BLEND
R = json.load(open(os.path.join(W, 'roads.json')))['roads']
droad = np.full((n, n), 1e9, np.float32)
for r in R:
    for p in r['pts']:
        if RECT[0] - 60 < p[0] < RECT[2] + 60 and RECT[1] - 60 < p[2] < RECT[3] + 60:
            i0 = int((p[2] - ar['z0']) / sp); j0 = int((p[0] - ar['x0']) / sp)
            s = np.s_[max(i0 - 12, 0):i0 + 13, max(j0 - 12, 0):j0 + 13]
            droad[s] = np.minimum(droad[s], np.hypot(X[s] - p[0], Z[s] - p[2]) - r['hw'])
if not done:
    t = np.clip(D / BLEND, 0, 1); w = 1 - t * t * (3 - 2 * t)
    # the road keeps its own ground: full effect only 8 m away from its edge
    k = np.clip((droad - 2.0) / 6.0, 0, 1); w *= k * k * (3 - 2 * k)
    h2 = h * (1 - w) + LEVEL * w
    print('moved up to', round(float(np.abs(h2 - h).max()), 1), 'm,', int((np.abs(h2 - h) > 0.02).sum()), 'points')
    h = h2.astype('<f4'); h.tofile(os.path.join(G, 'height_a.bin'))
    # paint: gravel and dry earth trodden in the middle, grass coming back at the edges
    tex = {t: i for i, t in enumerate(A['textures'])}
    keep = ctl & 0x3FFF
    d2 = D + noise * 3.5
    core = np.hypot(X - CENTRE[0], Z - CENTRE[1])
    blend = np.clip(150 + 70 * noise, 0, 255).astype(np.uint32)
    trod = (tex['gravel'] << 27) | (tex['dry'] << 22) | (blend << 14)
    edge = (tex['dry'] << 27) | (tex['grass'] << 22) | (np.clip(60 + d2 * 16, 0, 255).astype(np.uint32) << 14)
    m1 = (D < 1) & (d2 < 2) & (droad > 1.0); m2 = (d2 < 11) & ~m1 & (droad > 1.0)
    ctl[m1] = (trod[m1] | keep[m1]).astype(np.uint32); ctl[m2] = (edge[m2] | keep[m2]).astype(np.uint32)
    ctl.astype('<u4').tofile(os.path.join(G, 'control_a.bin'))
hs = lambda px, pz: float(h[min(max(int(round((pz - ar['z0']) / sp)), 0), n - 1), min(max(int(round((px - ar['x0']) / sp)), 0), n - 1)])
# bounding boxes: 128 cells per chunk (WorldTerrain.CHUNK_CELLS), a little margin
CELLS = 128
for e in A['ground_chunks']:
    cx, cz = int(e[0]), int(e[1])
    b = h[cz * CELLS:min((cz + 1) * CELLS + 1, n), cx * CELLS:min((cx + 1) * CELLS + 1, n)]
    if b.size: e[2] = round(min(float(e[2]), float(b.min())), 2); e[3] = round(max(float(e[3]), float(b.max())), 2)
# plants off the site, and standing on the new ground around it
v = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, A['vegetation']['stride'])
inside = (v[:, 1] > RECT[0] - 5) & (v[:, 1] < RECT[2] + 5) & (v[:, 3] > RECT[1] - 5) & (v[:, 3] < RECT[3] + 5)
v = v[~inside].copy()
if not done:
    ring = np.where((v[:, 1] > RECT[0] - 30) & (v[:, 1] < RECT[2] + 30) & (v[:, 3] > RECT[1] - 30) & (v[:, 3] < RECT[3] + 30))[0]
    for i in ring:
        fx, fz = (v[i, 1] - ar['x0']) / sp, (v[i, 3] - ar['z0']) / sp
        a, b = int(fz), int(fx); u, w_ = fx - b, fz - a
        v[i, 2] = (h[a, b] * (1 - u) + h[a, b + 1] * u) * (1 - w_) + (h[a + 1, b] * (1 - u) + h[a + 1, b + 1] * u) * w_ - 0.05
v.astype('<f4').tofile(os.path.join(G, 'veg_a.bin')); A['vegetation']['count'] = len(v)
print('plants removed', int(inside.sum()))
# people: loops around the plaza, along the avenue and by the food (closed loops: the ends join)
Y = LEVEL + 0.05
def loop(pts, step=2.0):
    out = []
    for p, q in zip(pts, pts[1:]):
        k = max(1, int(math.hypot(q[0] - p[0], q[1] - p[1]) / step))
        for i in range(k): out.append([round(p[0] + (q[0] - p[0]) * i / k, 2), Y, round(p[1] + (q[1] - p[1]) * i / k, 2)])
    out.append([round(pts[-1][0], 2), Y, round(pts[-1][1], 2)])
    return out
cx, cz = CENTRE
ring = lambda r, a0, a1, m=24: [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / m)), cz + r * math.sin(math.radians(a0 + (a1 - a0) * i / m))) for i in range(m + 1)]
ways = [ring(25.5, 200, 340), ring(25.5, 20, 160), ring(27.5, 205, 335), ring(27.5, 25, 155),
        [(-479, -83.2), (-464, -83.0), (-462.5, -84)], [(-479, -66.8), (-464, -67.0), (-462.5, -66)],
        [(-452, -99.5), (-436, -100.5), (-420, -100.5), (-409, -99)], [(-411.5, -96), (-411.0, -75), (-411.5, -54)],
        [(-409.5, -92), (-409.0, -75), (-409.5, -58)], [(-451, -40.0), (-440, -40.5), (-428, -40.0)]]
old = A.get('festival_ways', 0)
if old: A['walkways'] = A['walkways'][:-old]; A['walkway_ends'] = A['walkway_ends'][:-old]
A['walkways'] += [loop(w) for w in ways]; A['walkway_ends'] += [[0, 0]] * len(ways); A['festival_ways'] = len(ways)
A['festival_site'] = dict(rect=list(RECT), level=LEVEL, centre=list(CENTRE))
A['spawn'] = dict(x=-456.0, y=LEVEL + 1.1, z=-75.0, heading=round(-math.pi / 2, 4))       # by the plaza, looking out through the arch
json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
p = os.path.join(W, 'events.json'); E = json.load(open(p))
for e in E['events']:
    if e['type'] == 'festival': e['pos'] = [cx, LEVEL, cz]
json.dump(E, open(p, 'w'), ensure_ascii=False, indent=1)
print('spawn', A['spawn'])
