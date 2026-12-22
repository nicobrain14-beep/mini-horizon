"""Colour along the roads: rows of jacarandas and flame trees by the main roads, bougainvilleas and huizaches at their
edges, magueys and columnar cacti on the verges. Added after the plants of build_godot_world.py (veg_a.bin); running it
again first takes away what it planted before. Never closer than CLEAR metres to a road, wall or water (grass_mask.bin),
nor on ramps, barns, bonus boards or lookouts. Run after build_grass_mask.py.

    python3 tools/world/plant_roadsides.py
"""
import json, math, os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world'); G = os.path.join(W, 'godot')
AREA_FILE = os.path.join(G, 'area_a.json')
A = json.load(open(AREA_FILE)); ar = A['area']; n = A['vertices']; sp = ar['spacing']
lib = json.load(open(os.path.join(ROOT, 'assets', 'models', 'vegetation', 'library.json')))['plants']
KIND = {p['name']: i for i, p in enumerate(lib)}
veg = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, 6)
base = A['vegetation'].get('wild', len(veg))                    # plants before the roadsides
veg = veg[:base]
free = np.asarray(Image.open(os.path.join(G, 'grass_mask.bin'))).astype(np.float32) / 4.0     # metres to the nearest road or wall
H = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n)
gz, gx = np.gradient(H, sp); steep = np.hypot(gx, gz)
rng = np.random.default_rng(2024)

# the woods: ocote pines, with encino oaks among them on the lower slopes, in patches (by position: the same every time)
WOODS = [KIND[k] for k in ('pine', 'spruce', 'encino')]
tree = np.isin(veg[:, 0].astype(int), WOODS); vx, vy, vz = veg[tree, 1], veg[tree, 2], veg[tree, 3]
dice = np.modf(np.abs(np.sin(vx * 12.9898 + vz * 78.233) * 43758.547))[0]; dice2 = np.modf(dice * 971.3)[0]
patch = .5 + .5 * np.sin(vx * .011 + 1.3 * np.sin(vz * .007)) * np.sin(vz * .013 + 1.1 * np.sin(vx * .006))
gap = free[np.clip(np.round((vz - ar['z0']) / sp).astype(int), 0, n - 1), np.clip(np.round((vx - ar['x0']) / sp).astype(int), 0, n - 1)]
oak = (dice < np.clip(.62 - vy / 560, 0, .55) * 1.5 * patch) & (gap > 4.5)
veg[tree, 0] = np.where(oak, KIND['encino'], np.where(dice2 < np.clip(.3 + vy / 1500, .3, .6), KIND['spruce'], KIND['pine']))

CLEAR = {'jacaranda': 3.4, 'tabachin': 3.4, 'huizache': 2.8, 'bugambilia': 2.0, 'maguey': 1.6, 'cactus_column': 2.0, 'yucca_tall': 2.0, 'bush': 1.6, 'palm_fan': 3.0}
GAP = {'encino': 6.0, 'jacaranda': 7.0, 'tabachin': 7.0, 'huizache': 5.0, 'bugambilia': 3.0, 'maguey': 1.7, 'cactus_column': 2.0, 'yucca_tall': 2.4, 'bush': 1.6, 'palm_fan': 5.0}
AVOID = [(c['pos'][0], c['pos'][2], {'salto': 60.0, 'granero': 30.0, 'mirador': 26.0, 'letrero': 12.0}.get(c['kind'], 0.0))
         for c in json.load(open(os.path.join(W, 'challenges.json')))['challenges']]
taken = {}                                                      # 8 m cells: (x, z, gap) of what stands there


def cell(x, z): return int(x // 8), int(z // 8)


for k, x, y, z, yaw, s in veg:
    taken.setdefault(cell(x, z), []).append((x, z, GAP.get(lib[int(k)]['name'], 3.5)))
out = []


def at(F, x, z):
    i, j = int(round((z - ar['z0']) / sp)), int(round((x - ar['x0']) / sp))
    return F[i, j] if 0 <= i < n and 0 <= j < n else 0.0


def height(x, z):
    fx, fz = (x - ar['x0']) / sp, (z - ar['z0']) / sp
    i, j = int(fz), int(fx); tx, tz = fx - j, fz - i
    if not (0 <= i < n - 1 and 0 <= j < n - 1): return -1.0
    return (H[i, j] * (1 - tx) + H[i, j + 1] * tx) * (1 - tz) + (H[i + 1, j] * (1 - tx) + H[i + 1, j + 1] * tx) * tz


def plant(name, x, z, scale, road_y=None):
    if at(free, x, z) < CLEAR[name] or at(steep, x, z) > .75: return False
    y = height(x, z)
    if y < 1.0 or (road_y is not None and abs(y - road_y) > 7): return False
    if any((x - a) ** 2 + (z - b) ** 2 < r * r for a, b, r in AVOID): return False
    cx, cz = cell(x, z); g = GAP[name]
    for i in range(-1, 2):
        for j in range(-1, 2):
            for a, b, q in taken.get((cx + i, cz + j), ()):
                m = max(g, q) if name in ('jacaranda', 'tabachin') and q > 5 else min(g, q)
                if (x - a) ** 2 + (z - b) ** 2 < m * m: return False
    taken.setdefault((cx, cz), []).append((x, z, g))
    out.append((KIND[name], x, y - .06, z, rng.uniform(0, 6.283), scale)); return True


# per road type: metres between the big trees of a row, share of the road with rows, metres between verge plants
PLAN = {'hwy': (17, .55, 5.5), 'road': (14, .5, 4.2), 'avenue': (13, .6, 6), 'ring': (15, .6, 6), 'dirt': (20, .22, 4.6), 'street': (17, .16, 14), 'calle': (17, .12, 16)}
count = {}
for r in json.load(open(os.path.join(W, 'roads.json')))['roads']:
    P = np.array(r['pts'], float); gap, share, verge = PLAN[r['kind']]
    seg = np.hypot(*np.diff(P[:, [0, 2]], axis=0).T); d = np.concatenate([[0], np.cumsum(seg)])
    if d[-1] < 40: continue
    pos = lambda s: np.array([np.interp(s, d, P[:, k]) for k in range(3)])
    # rows: stretches of 90-260 m with one kind of tree, with open stretches (the view!) between them
    s = rng.uniform(0, 60)
    while s < d[-1]:
        L = rng.uniform(90, 260)
        if rng.random() < share:
            kind = rng.choice(['jacaranda', 'tabachin', 'huizache', 'palm_fan'], p=[.44, .24, .24, .08] if r['kind'] != 'dirt' else [.1, .1, .8, 0])
            sides = (-1, 1) if rng.random() < .55 else (rng.choice([-1, 1]),)
            t = s
            while t < min(s + L, d[-1]):
                p, q = pos(t), pos(min(t + 2, d[-1])); v = q - p; m = math.hypot(v[0], v[2])
                if m > .1:
                    for sd in sides:
                        o = r['hw'] + 5.2 + rng.uniform(-.5, 1.2)
                        plant(kind, p[0] - v[2] / m * o * sd, p[2] + v[0] / m * o * sd, rng.uniform(.8, 1.18), p[1])
                t += gap * rng.uniform(.85, 1.15)
        s += L + rng.uniform(20, 130)
    # verges: clumps of low plants
    s = rng.uniform(0, 20)
    while s < d[-1]:
        p, q = pos(s), pos(min(s + 2, d[-1])); v = q - p; m = math.hypot(v[0], v[2])
        if m > .1:
            sd = rng.choice([-1, 1]); dry = p[2] < -300 or p[0] > 600
            kind = rng.choice(['bugambilia', 'maguey', 'bush', 'cactus_column', 'yucca_tall', 'huizache'], p=[.1, .38, .22, .12, .08, .1] if dry else [.15, .28, .36, .04, .05, .12])
            for _ in range(rng.integers(1, 6 if kind in ('maguey', 'bugambilia', 'bush') else 3)):
                o = r['hw'] + (6.4 if kind == 'huizache' else 3.4) + rng.uniform(0, 5.5); u = rng.uniform(-6, 6)
                plant(kind, p[0] - v[2] / m * o * sd + v[0] / m * u, p[2] + v[0] / m * o * sd + v[2] / m * u, rng.uniform(.75, 1.25), p[1])
        s += verge * rng.uniform(1.2, 4.0)
# the square of San Lucero: jacarandas around the kiosk, on the paving (heights measured in the game)
for x, y, z, s in [(-1662.24, 68.41, 1388.38, .82), (-1667.3, 68.23, 1386.29, .7), (-1674.99, 68.17, 1378.6, .9), (-1636.52, 70.56, 1362.66, .8)]:
    out.append((KIND['jacaranda'], x, y - .05, z, rng.uniform(0, 6.283), s))
new = np.array(out, '<f4')
np.vstack([veg, new]).astype('<f4').tofile(os.path.join(G, 'veg_a.bin'))
A['vegetation']['wild'] = int(base); A['vegetation']['count'] = int(base + len(new))
json.dump(A, open(AREA_FILE, 'w'), indent=1)
print('roadside plants', len(new), {lib[k]['name']: int((new[:, 0] == k).sum()) for k in np.unique(new[:, 0]).astype(int)}, 'of', base)
