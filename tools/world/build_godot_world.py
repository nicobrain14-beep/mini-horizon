"""Exports a playable area of Valle Alto for Godot (run after build_roads.py and build_zones.py).

    python3 tools/world/build_godot_world.py

Area A (4 x 4 km): the festival, San Lucero, Tlacotal, the lake and the volcano. Writes to
assets/world/godot/:
- area_a.json: where the area is, the terrain spacing, the textures, the lake level, the spawn point.
- height_a.bin: terrain heights, float32, one per vertex (2 m apart), from the carved terrain.
- control_a.bin: Terrain3D control map, uint32 per vertex: base and overlay texture and blend, painted by
  rules (rock on steep slopes, forest floor in the woods, dry ground, fields, sand, snow, ash, mud by the
  rivers, gravel under dirt tracks and along road shoulders), texture rotation varied with noise so the
  ground does not repeat.
- meshes_a.bin + meshes_a.json: ready-made meshes in 500 m chunks: asphalt (with the marking style, the
  side position and the distance along the road in vertex colours and UVs, for the road shader), sidewalks
  with curbs in towns (cut at crossings), the lake surface and the rivers.
Road surfaces sit 7 cm over the terrain they are sampled from, so the ground never shows through.
"""
import json, math, os, time
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
OUT = os.path.join(W, 'godot')
T0 = time.time()
def log(*a): print(f'[{time.time() - T0:5.1f}s]', *a, flush=True)

AREA = dict(x0=-2600.0, z0=-1200.0, size=4000.0, spacing=2.0)
NA = int(AREA['size'] / AREA['spacing'])                         # vertices per side
CHUNK = 500.0
TEXTURES = ['grass', 'forest', 'rock', 'dry', 'farm', 'sand', 'snow', 'ash', 'mud', 'gravel']   # Terrain3D ids 0..9
TID = {n: i for i, n in enumerate(TEXTURES)}
STYLE = {'street': 0, 'calle': 1, 'road': 2, 'avenue': 3, 'ring': 4, 'hwy': 4}   # 5 = cobblestone (San Lucero)
TOWN = ('street', 'calle', 'avenue')
LIFT = 0.07

D = json.load(open(os.path.join(W, 'world.json')))
R = json.load(open(os.path.join(W, 'roads.json')))
C = np.load(os.path.join(W, 'cache.npz'))
SIZE, N = D['size'], D['n']; CELL = SIZE / (N - 1)
H4 = np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(N, N)

def bilinear(grid, x, z):
    fx = np.clip((np.asarray(x, np.float64) + SIZE / 2) / CELL, 0, N - 1.0001); fz = np.clip((np.asarray(z, np.float64) + SIZE / 2) / CELL, 0, N - 1.0001)
    ix, iz = fx.astype(int), fz.astype(int); tx, tz = fx - ix, fz - iz
    g = grid if grid.dtype == np.float32 else grid.astype(np.float32)
    return (g[iz, ix] * (1 - tx) + g[iz, ix + 1] * tx) * (1 - tz) + (g[iz + 1, ix] * (1 - tx) + g[iz + 1, ix + 1] * tx) * tz

# ---------------------------------------------------------------- terrain heights at 2 m
xs = AREA['x0'] + np.arange(NA) * AREA['spacing']; zs = AREA['z0'] + np.arange(NA) * AREA['spacing']
XA, ZA = np.meshgrid(xs, zs)
HA = bilinear(H4, XA, ZA).astype(np.float32)
os.makedirs(OUT, exist_ok=True)
HA.astype('<f4').tofile(os.path.join(OUT, 'height_a.bin'))
log('height', HA.min(), HA.max())
def terrain_h(x, z):
    """The terrain as Godot will have it (bilinear on the 2 m grid)."""
    fx = np.clip((np.asarray(x, np.float64) - AREA['x0']) / AREA['spacing'], 0, NA - 1.0001)
    fz = np.clip((np.asarray(z, np.float64) - AREA['z0']) / AREA['spacing'], 0, NA - 1.0001)
    ix, iz = fx.astype(int), fz.astype(int); tx, tz = fx - ix, fz - iz
    return (HA[iz, ix] * (1 - tx) + HA[iz, ix + 1] * tx) * (1 - tz) + (HA[iz + 1, ix] * (1 - tx) + HA[iz + 1, ix + 1] * tx) * tz

# ---------------------------------------------------------------- control map by rules
m = {k: np.clip(bilinear(C[k].astype(np.float32), XA, ZA), 0, 1) for k in ('forest', 'farmland', 'semidesert', 'snow', 'beach', 'ash', 'mud', 'n1', 'n2', 'water')}
gz, gx = np.gradient(HA, AREA['spacing'])
slope = np.degrees(np.arctan(np.hypot(gx, gz)))
rock = np.clip((slope - 30.0) / 12.0, 0, 1)
W_ = np.stack([
    np.maximum(np.clip(1 - m['forest'] - m['farmland'] - m['semidesert'] - m['beach'] - m['snow'] - m['ash'], 0, 1) * 0.9,
               m['forest'] * 0.75),                                                                               # grass (also under the woods)
    m['forest'] * (0.3 + 0.25 * m['n1']),                                                                         # forest floor, as patches in the grass
    np.zeros_like(rock),                                                                                          # rock (overlay)
    m['semidesert'], m['farmland'], np.clip(m['beach'] * 1.5, 0, 1), m['snow'] * 1.5, m['ash'] * 1.2,
    np.clip(m['mud'] * 1.6 + m['water'] * 0.8, 0, 1), np.zeros_like(rock)])
order = np.argsort(-W_, axis=0)
base = order[0]; second = order[1]
w1 = np.take_along_axis(W_, order[:1], 0)[0]; w2 = np.take_along_axis(W_, order[1:2], 0)[0]
over = np.where(rock > 0.12, TID['rock'], second)
blend = np.where(rock > 0.12, rock, np.clip(w2 / np.maximum(w1 + w2, 1e-4), 0, 0.5) * 2 * (0.7 + 0.6 * m['n2']))
# gravel under dirt tracks and along paved shoulders (drawn at 1 px = 2 m)
dirt = Image.new('L', (NA, NA), 0); dd = ImageDraw.Draw(dirt)
shoulder = Image.new('L', (NA, NA), 0); sd = ImageDraw.Draw(shoulder)
def apx(x, z): return ((x - AREA['x0']) / AREA['spacing'], (z - AREA['z0']) / AREA['spacing'])
for r in R['roads']:
    P = [apx(p[0], p[2]) for p in r['pts']]
    if r['kind'] == 'dirt': dd.line(P, fill=255, width=max(2, int(2 * r['hw'] / AREA['spacing'])), joint='curve')
    else: sd.line(P, fill=255, width=int((2 * r['hw'] + 3.0) / AREA['spacing']), joint='curve')
dirt = np.asarray(dirt) > 0; shoulder = np.asarray(shoulder) > 0
base = np.where(dirt, TID['gravel'], base)
over = np.where(dirt, TID['mud'], np.where(shoulder, TID['gravel'], over))         # shoulders: gravel blended into the grass
blend = np.where(dirt, 0.25 + 0.4 * m['n1'], np.where(shoulder, 0.45 + 0.2 * m['n1'], blend))
angle = (m['n1'] * 31).astype(np.int64) % 16                      # texture rotation drifts with noise: less tiling
ctrl = ((base.astype(np.uint32) & 31) << 27) | ((over.astype(np.uint32) & 31) << 22) | ((np.clip(blend * 255, 0, 255).astype(np.uint32) & 255) << 14) | ((angle.astype(np.uint32) & 15) << 10)
ctrl.astype('<u4').tofile(os.path.join(OUT, 'control_a.bin'))
log('control map', np.bincount(base.ravel(), minlength=10))

# ---------------------------------------------------------------- meshes
NODES = np.array([[n[0], n[2]] for n in R['graph']['nodes']]); DEG = np.zeros(len(NODES), int)
for e in R['graph']['edges']: DEG[e[0]] += 1; DEG[e[1]] += 1
NH = {}
for i, (x, z) in enumerate(NODES):
    if DEG[i] >= 3: NH.setdefault((int(x // 25), int(z // 25)), []).append(i)
def junction_dist(x, z):
    best = 1e9; kx, kz = int(x // 25), int(z // 25)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for ni in NH.get((kx + i, kz + j), ()):
                best = min(best, math.hypot(NODES[ni][0] - x, NODES[ni][1] - z))
    return best
inside = lambda x, z: AREA['x0'] + 4 < x < AREA['x0'] + AREA['size'] - 6 and AREA['z0'] + 4 < z < AREA['z0'] + AREA['size'] - 6
chunks = {}                                                       # (material, cx, cz) -> lists
def chunk_of(x, z): return (int((x - AREA['x0']) // CHUNK), int((z - AREA['z0']) // CHUNK))
def add_strip(mat, rows):
    """rows: list of (positions [k x 3], uvs [k x 2], colors [k x 4]) across, one row per point along."""
    if len(rows) < 2: return
    mid = rows[len(rows) // 2][0][len(rows[0][0]) // 2]
    key = (mat,) + chunk_of(mid[0], mid[2])
    c = chunks.setdefault(key, dict(pos=[], uv=[], col=[], idx=[]))
    k = len(rows[0][0]); base_i = len(c['pos'])
    for pos, uv, col in rows: c['pos'] += list(map(tuple, pos)); c['uv'] += list(map(tuple, uv)); c['col'] += list(map(tuple, col))
    for i in range(len(rows) - 1):
        for j in range(k - 1):
            a = base_i + i * k + j; b = a + 1; cc = a + k; d = cc + 1
            c['idx'] += [a, cc, b, b, cc, d]
def runs_by_chunk(P, ok):
    """Splits a polyline into runs of points that are ok, breaking where the chunk changes (sharing the point)."""
    out, cur, ck = [], [], None
    for i, p in enumerate(P):
        if not ok[i]:
            if len(cur) > 1: out.append(cur)
            cur, ck = [], None; continue
        c = chunk_of(p[0], p[2])
        if ck is not None and c != ck:
            cur.append(i)
            if len(cur) > 1: out.append(cur)
            cur = [i]
        else: cur.append(i)
        ck = c
    if len(cur) > 1: out.append(cur)
    return out
n_roads = 0
for ri, r in enumerate(R['roads']):
    if r['kind'] == 'dirt': continue
    P = np.array(r['pts'], np.float64)
    ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 2: continue
    n_roads += 1
    hw = r['hw']; style = 5 if r['id'].startswith('san_lucero_') else STYLE[r['kind']]; lift = LIFT + (ri % 7) * 0.004     # a different hair of height per road: no flicker where they cross   # style 5: San Lucero's cobbled streets
    bridge = np.zeros(len(P), bool); bridge[r['bridge']] = True
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6)
    nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
    jd = np.array([junction_dist(p[0], p[2]) for p in P])
    fade = np.clip((jd - (hw + 6.0)) / 6.0, 0, 1)                   # markings stop short of crossings
    def surface_y(x, z, i):
        return (P[i][1] + LIFT) if bridge[i] else (terrain_h(x, z) + lift)
    for run in runs_by_chunk(P, ok):
        rows = []
        for i in run:
            pos, uv, col = [], [], []
            for o in (-1.0, 0.0, 1.0):
                x, z = P[i][0] + nrm[i][0] * o * hw, P[i][2] + nrm[i][1] * o * hw
                pos.append((x, float(surface_y(x, z, i)), z)); uv.append((o, along[i])); col.append((style / 8.0, fade[i], hw / 10.0, 1.0))
            rows.append((pos, uv, col))
        add_strip('asphalt', rows)
        if r['kind'] in TOWN:                                     # sidewalks with a curb, cut at crossings
            okw = np.zeros(len(P), bool); okw[run] = jd[run] > hw + 5.0
            for side in (-1.0, 1.0):
                for sub in runs_by_chunk(P, okw):
                    rows = []
                    for i in sub:
                        pos, uv, col = [], [], []
                        for o, up in ((hw, 0.0), (hw, 0.16), (hw + 2.4, 0.16)):
                            x, z = P[i][0] + nrm[i][0] * o * side, P[i][2] + nrm[i][1] * o * side
                            y = float(surface_y(x, z, i)) + up
                            pos.append((x, y, z)); uv.append((o * side, along[i])); col.append((1, 1, 1, 1))
                        if side < 0: pos, uv, col = pos[::-1], uv[::-1], col[::-1]     # keep the faces up
                        rows.append((pos, uv, col))
                    add_strip('sidewalk', rows)
log('roads', n_roads)
# rivers: a water ribbon at the river's surface
for rv in D['rivers']:
    P = np.array(rv['pts'], np.float64); ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 2: continue
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6); nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
    w = rv['hw'] + 3.0
    for run in runs_by_chunk(P, ok):
        rows = [([(P[i][0] + nrm[i][0] * o * w, P[i][1] - 1.2, P[i][2] + nrm[i][1] * o * w) for o in (-1.0, 0.0, 1.0)],
                 [(o, along[i]) for o in (-1.0, 0.0, 1.0)], [(1, 1, 1, 1)] * 3) for i in run]
        add_strip('water', rows)
# the lake: a grid of 12 m cells over the lake (the shore terrain hides the edges)
LAKE = D['lake']['level']
lk = bilinear(C['lake'].astype(np.float32), XA[::6, ::6], ZA[::6, ::6]) > 0.05
for i in range(lk.shape[0] - 1):
    for j in range(lk.shape[1] - 1):
        if not lk[i:i + 2, j:j + 2].any(): continue
        x0_, z0_ = XA[0, j * 6], ZA[i * 6, 0]; s = 12.0
        rows = [([(x0_, LAKE, z0_ + a * s), (x0_ + s, LAKE, z0_ + a * s)], [(0, 0), (1, 0)], [(1, 1, 1, 1)] * 2) for a in (0, 1)]
        add_strip('water', rows)
log('water')
# write: one binary, an index of byte ranges
index = []; blob = bytearray()
for (mat, cx, cz), c in sorted(chunks.items()):
    pos = np.array(c['pos'], np.float32); uv = np.array(c['uv'], np.float32); col = np.array(c['col'], np.float32); idx = np.array(c['idx'], np.int32)
    # normals from the faces
    nrm = np.zeros_like(pos); tri = idx.reshape(-1, 3)
    fn = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    for k in range(3): np.add.at(nrm, tri[:, k], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
    nrm[nrm[:, 1] < 0] *= -1
    entry = dict(material=mat, chunk=[cx, cz], vertices=len(pos), indices=len(idx))
    for name, arr in (('pos', pos), ('nrm', nrm.astype(np.float32)), ('uv', uv), ('col', col), ('idx', idx)):
        entry[name] = [len(blob), arr.nbytes]; blob += arr.tobytes()
    index.append(entry)
open(os.path.join(OUT, 'meshes_a.bin'), 'wb').write(blob)
fx, fz = D['places'][[p['id'] for p in D['places']].index('festival')]['x'], D['places'][[p['id'] for p in D['places']].index('festival')]['z']
# spawn: on the road nearest the festival, facing along it
best = None
for r in R['roads']:
    if r['kind'] in ('hwy', 'road'):
        P = np.array(r['pts']); d = np.hypot(P[:, 0] - fx, P[:, 2] - fz); i = int(np.argmin(d))
        if best is None or d[i] < best[0]: best = (d[i], P, i)
_, P, i = best; j = min(i + 1, len(P) - 1); k = max(i - 1, 0)
heading = math.atan2(P[j][0] - P[k][0], -(P[j][2] - P[k][2]))
# ---------------------------------------------------------------- houses and walkways (towns)
# Row houses along town streets, the way Mexican towns are built: facades side by side on the sidewalk,
# 6-12 m wide, one or two floors, painted walls; corners kept clear at crossings; never on a road or in water.
rng = np.random.default_rng(21)
road_px = np.asarray(Image.fromarray(shoulder.astype(np.uint8) * 255))         # paved roads + 1.5 m, 2 m pixels
def on_road(x, z):
    j = int((x - AREA['x0']) / AREA['spacing']); i = int((z - AREA['z0']) / AREA['spacing'])
    return not (0 <= i < NA and 0 <= j < NA) or road_px[i, j] > 0
WATER_F = C['water'].astype(np.float32)
def on_water(x, z): return float(bilinear(WATER_F, x, z)) > 0.2
colonial_m = C['colonial'].astype(np.float32)
houses = []; HH = {}
def free_spot(x, z, r):
    kx, kz = int(x // 20), int(z // 20)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for (qx, qz, qr) in HH.get((kx + i, kz + j), ()):
                if math.hypot(qx - x, qz - z) < (r + qr) * 0.72: return False
    return True
walkways = []
for ri, r in enumerate(R['roads']):
    if r['kind'] not in TOWN: continue
    P = np.array(r['pts'], np.float64)
    ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 3: continue
    hw = r['hw']
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6); nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    jd = np.array([junction_dist(p[0], p[2]) for p in P])
    colonial = float(bilinear(colonial_m, P[len(P) // 2][0], P[len(P) // 2][2])) > 0.4
    for side in (-1.0, 1.0):
        # the sidewalk's middle line, for people to walk on
        cur = []
        for i in range(len(P)):
            if ok[i] and jd[i] > hw + 5.0:
                x, z = P[i][0] + nrm[i][0] * side * (hw + 1.2), P[i][2] + nrm[i][1] * side * (hw + 1.2)
                cur.append([round(float(x), 2), round(float(terrain_h(x, z)) + LIFT + 0.17, 2), round(float(z), 2)])
            elif len(cur) > 3: walkways.append(cur[::2]); cur = []
            else: cur = []
        if len(cur) > 3: walkways.append(cur[::2])
        # houses, facade on the sidewalk
        i = 2
        while i < len(P) - 2:
            w = rng.uniform(6.0, 12.0); d = rng.uniform(9.0, 15.0)
            step = max(int(w / 4.0), 1)
            if not ok[i] or jd[i] < hw + 9.0: i += 1; continue
            if rng.random() < 0.06: i += step; continue                    # an empty lot now and then
            cx = P[i][0] + nrm[i][0] * side * (hw + 2.5 + d / 2); cz = P[i][2] + nrm[i][1] * side * (hw + 2.5 + d / 2)
            ang = math.atan2(t[i][0], t[i][1])
            ca, sa = math.cos(ang), math.sin(ang)
            corners = [(cx + sa * a * w / 2 + ca * b * d / 2, cz + ca * a * w / 2 - sa * b * d / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]   # w along the street, d deep
            if any(on_road(*c) or on_water(*c) for c in corners) or not free_spot(cx, cz, max(w, d) / 2): i += step; continue
            hs = [float(terrain_h(*c)) for c in corners]
            if max(hs) - min(hs) > 4.0: i += step; continue                    # too steep for a house
            floors = 1 if rng.random() < (0.55 if colonial else 0.75) else 2
            palette = [0, 1, 2, 3, 4, 5, 6] if colonial else [4, 4, 3, 3, 2, 0, 6]
            houses.append([round(cx, 2), round(cz, 2), round(w, 2), round(d, 2), round(ang, 4), round(min(hs) - 0.4, 2),
                           round(max(hs) - min(hs) + 0.4 + floors * 3.1 + 0.6, 2), int(palette[rng.integers(len(palette))]), floors])
            HH.setdefault((int(cx // 20), int(cz // 20)), []).append((cx, cz, max(w, d) / 2))
            i += step
log('houses', len(houses), 'walkways', len(walkways))
json.dump(dict(area=AREA, vertices=NA, textures=TEXTURES, lake_level=LAKE, chunk=CHUNK, houses=houses, walkways=walkways,
               spawn=dict(x=round(float(P[i][0]), 2), y=round(float(terrain_h(P[i][0], P[i][2])) + 1.2, 2), z=round(float(P[i][2]), 2), heading=round(heading, 4)),
               meshes=index), open(os.path.join(OUT, 'area_a.json'), 'w'), indent=1)
log('meshes', len(index), 'blocks', round(len(blob) / 1e6, 1), 'MB')
