"""Exports a playable area of Valle Alto for Godot (run after build_roads.py, build_zones.py and build_races.py).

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
  with curbs in towns (cut at crossings and wherever they would lie on another road), the lake surface and the
  rivers. Where roads overlap, the higher class of road lies on top: the one below is drawn a little further back there (UV2 for
  the road shader; its ground stays put, so cars drive over smoothly) or left out where fully covered.
Road surfaces sit 7 cm over the terrain they are sampled from, so the ground never shows through.
"""
import collections, json, math, os, re, time
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', os.environ.get('WORLD', 'world'))   # WORLD=world_city for Ciudad Alta
OUT = os.path.join(W, 'godot')
T0 = time.time()
def log(*a): print(f'[{time.time() - T0:5.1f}s]', *a, flush=True)

AREA = dict(x0=-2600.0, z0=-1200.0, size=4000.0, spacing=2.0)
NA = int(AREA['size'] / AREA['spacing'])                         # vertices per side
CHUNK = 500.0
TEXTURES = ['grass', 'forest', 'rock', 'dry', 'farm', 'sand', 'snow', 'ash', 'mud', 'gravel', 'concrete', 'pavers']   # Terrain3D ids 0..11
TID = {n: i for i, n in enumerate(TEXTURES)}
STYLE = {'street': 0, 'calle': 1, 'road': 2, 'avenue': 3, 'ring': 4, 'hwy': 4}   # 5 = cobblestone (San Lucero)
TOWN = ('street', 'calle', 'avenue')
LIFT = 0.07

D = json.load(open(os.path.join(W, 'world.json')))
if 'area' in D: AREA = dict(D['area']); NA = int(AREA['size'] / AREA['spacing'])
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
# set pieces: whole city blocks placed as they are (tools/world/setpieces.json). The ground under each is made
# flat (blending into the terrain around it) and nothing generated goes inside it.
import struct as _st
def _gltf_bounds(path):
    j = json.load(open(path)) if path.endswith('.gltf') else None
    mn = [1e9] * 3; mx = [-1e9] * 3
    for msh in j['meshes']:
        for p in msh['primitives']:
            a = j['accessors'][p['attributes']['POSITION']]
            for k in range(3): mn[k] = min(mn[k], a['min'][k]); mx[k] = max(mx[k], a['max'][k])
    return mn, mx
SETPIECES = []
_sp = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'setpieces.json')
if os.path.exists(_sp) and W.endswith('world'):
    for e in json.load(open(_sp))['pieces']:
        f = os.path.join(ROOT, e['path'][len('res://'):])
        if not os.path.exists(f): continue
        mn, mx = _gltf_bounds(f); e = dict(e, min=mn, max=mx)
        ca, sa = math.cos(e['yaw']), math.sin(e['yaw'])
        U = (XA - e['x']) * ca - (ZA - e['z']) * sa; V = (XA - e['x']) * sa + (ZA - e['z']) * ca     # model space (x, z)
        dx = np.maximum(np.maximum(mn[0] - U, U - mx[0]), 0); dz = np.maximum(np.maximum(mn[2] - V, V - mx[2]), 0)
        dist = np.hypot(dx, dz)                                   # metres outside the footprint (0 inside)
        level = float(np.median(HA[dist == 0])) if (dist == 0).any() else float(bilinear(H4, e['x'], e['z']))
        wgt = np.clip(1 - (dist - 4.0) / 40.0, 0, 1)              # flat inside and 4 m around, blends over 40 m
        HA[:] = HA * (1 - wgt) + (level - 0.35 * (dist == 0)) * wgt     # a little under the block's own streets (no z-fighting)
        e['y'] = round(level, 3); SETPIECES.append(e)
    log('set pieces', [(e['name'], e['y']) for e in SETPIECES])
def in_setpiece(x, z, margin=3.0):
    for e in SETPIECES:
        ca, sa = math.cos(e['yaw']), math.sin(e['yaw'])
        u = (x - e['x']) * ca - (z - e['z']) * sa; v = (x - e['x']) * sa + (z - e['z']) * ca
        if e['min'][0] - margin <= u <= e['max'][0] + margin and e['min'][2] - margin <= v <= e['max'][2] + margin: return True
    return False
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
# towns: the ground along the streets is paved (lots, driveways, the space between buildings), the plazas are
# paved with pavers, and only the yards behind (far from any street) stay green
townA = np.clip(bilinear(np.clip(C['metro'].astype(np.float32) + C['colonial'].astype(np.float32) + C['mini'].astype(np.float32), 0, 1), XA, ZA), 0, 1) > 0.45
street_zone = Image.new('L', (NA, NA), 0); szd = ImageDraw.Draw(street_zone)
for r in R['roads']:
    if r['kind'] in ('street', 'calle', 'avenue'):
        szd.line([apx(p[0], p[2]) for p in r['pts']], fill=255, width=int((2 * r['hw'] + 2 * 30.0) / AREA['spacing']), joint='curve')
street_zone = np.asarray(street_zone) > 0
paved = townA & street_zone & ~dirt & (m['water'] < 0.3)
plaza = np.zeros_like(paved)
for k, c in D['cities'].items():
    plaza |= np.hypot(XA - c['x'], ZA - c['z']) < (70.0 if c.get('tier') != 'mini' else 45.0)
base = np.where(paved, np.where(plaza, TID['pavers'], TID['concrete']), base)
over = np.where(paved, np.where(plaza, TID['concrete'], TID['grass']), over)
blend = np.where(paved, np.clip((m['n2'] - 0.55) * 1.2, 0, 0.35), blend)   # a few weedy, worn patches
spm = np.zeros_like(paved)
for e in SETPIECES:
    ca, sa = math.cos(e['yaw']), math.sin(e['yaw'])
    U = (XA - e['x']) * ca - (ZA - e['z']) * sa; V = (XA - e['x']) * sa + (ZA - e['z']) * ca
    spm |= (U > e['min'][0] - 4) & (U < e['max'][0] + 4) & (V > e['min'][2] - 4) & (V < e['max'][2] + 4)
base = np.where(spm, TID['concrete'], base); over = np.where(spm, TID['concrete'], over); blend = np.where(spm, 0.0, blend)
yards = townA & ~street_zone & ~dirt & (m['water'] < 0.3)
over = np.where(yards, TID['concrete'], over); blend = np.where(yards, np.clip((m['n1'] - 0.6) * 1.5, 0, 0.4), blend)
angle = (m['n1'] * 31).astype(np.int64) % 16                      # texture rotation drifts with noise: less tiling
ctrl = ((base.astype(np.uint32) & 31) << 27) | ((over.astype(np.uint32) & 31) << 22) | ((np.clip(blend * 255, 0, 255).astype(np.uint32) & 255) << 14) | ((angle.astype(np.uint32) & 15) << 10)
ctrl.astype('<u4').tofile(os.path.join(OUT, 'control_a.bin'))
log('control map', np.bincount(base.ravel(), minlength=len(TEXTURES)))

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
inside = lambda x, z: AREA['x0'] + 4 < x < AREA['x0'] + AREA['size'] - 6 and AREA['z0'] + 4 < z < AREA['z0'] + AREA['size'] - 6 and not in_setpiece(x, z)
chunks = {}                                                       # (material, cx, cz) -> lists
def chunk_of(x, z): return (int((x - AREA['x0']) // CHUNK), int((z - AREA['z0']) // CHUNK))
def add_strip(mat, rows, keep=None):
    """rows: list of (positions [k x 3], uvs [k x 2], colors [k x 4][, uv2s [k x 2]]) across, one row per point
    along. keep: which quads to make ([rows - 1] x [k - 1] booleans; all if None)."""
    if len(rows) < 2: return
    mid = rows[len(rows) // 2][0][len(rows[0][0]) // 2]
    key = (mat,) + chunk_of(mid[0], mid[2])
    c = chunks.setdefault(key, dict(pos=[], uv=[], col=[], uv2=[], idx=[]))
    k = len(rows[0][0]); base_i = len(c['pos'])
    for row in rows:
        pos, uv, col = row[:3]
        c['pos'] += list(map(tuple, pos)); c['uv'] += list(map(tuple, uv)); c['col'] += list(map(tuple, col))
        c['uv2'] += list(map(tuple, row[3])) if len(row) > 3 else [(0.0, 0.0)] * len(pos)
    for i in range(len(rows) - 1):
        for j in range(k - 1):
            if keep is not None and not keep[i][j]: continue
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
# Where roads overlap (a crossing, a street leaving a road at a narrow angle, two streets side by side) one surface
# wins cleanly: the higher class of road lies on top (highway, ring, avenue, road, calle, street; within a class
# the later road). It is a few millimetres higher; the parts of the road below that lie under it are left out where
# they are wholly under it, and the rest is drawn a little further from the camera than it is (UV2.x: how much, for
# the road shader), so the two never flicker or cut each other into triangles, while the ground the car drives on
# stays smooth (no steps: those stopped the cars in tight corners). The lower road's painted lines fade out before
# it meets the road on top. Sidewalks are never laid over another road or a dirt track, nor over the sidewalk of a
# higher road.
PRIO = {'dirt': 0, 'street': 1, 'calle': 2, 'road': 3, 'avenue': 4, 'ring': 5, 'hwy': 6}   # as in build_roads.py (PRIO_R)
TIER_LIFT = 0.003                                                 # metres higher per class of road
ROAD_BED = 0.15                    # build_roads.py carves the ground this far under a road's level
OWN_LEVEL = (0.2, 0.8)             # ground this far (m) off the road's level: follow it fully .. not at all
SIDEWALK_W = 2.4
ACROSS_WIDE = (-1.0, -0.5, 0.0, 0.5, 1.0)
RANK = np.array([PRIO.get(r['kind'], 1) * 10000 + ri for ri, r in enumerate(R['roads'])])
_sa, _sb, _shw, _sri = [], [], [], []
for ri, r in enumerate(R['roads']):
    P = np.array(r['pts'], np.float64)
    okp = np.array([inside(p[0], p[2]) for p in P]); br = np.zeros(len(P), bool); br[r['bridge']] = True
    good = okp[:-1] & okp[1:] & ~br[:-1] & ~br[1:]                # a bridge covers nothing below it
    _sa.append(P[:-1][good]); _sb.append(P[1:][good]); _shw.append(np.full(int(good.sum()), float(r['hw']))); _sri.append(np.full(int(good.sum()), ri))
SA, SB, SHW, SRI = np.concatenate(_sa), np.concatenate(_sb), np.concatenate(_shw), np.concatenate(_sri).astype(int)
SRANK = RANK[SRI]
SKIND = np.array([R['roads'][k]['kind'] for k in SRI])
SMESH = SKIND != 'dirt'; STOWN = np.isin(SKIND, TOWN)
SLO = np.minimum(SA[:, [0, 2]], SB[:, [0, 2]]) - SHW[:, None] - SIDEWALK_W - 1.0
SHI = np.maximum(SA[:, [0, 2]], SB[:, [0, 2]]) + SHW[:, None] + SIDEWALK_W + 1.0
del _sa, _sb, _shw, _sri
def clearance(Q, sel, extra=0.0, block=48):
    """For each point of Q (k x 3: x, y, z), metres to the edge of the nearest road surface picked by `sel` (a mask
    over the segments) that is within 1.5 m of its height; negative on it. `extra` widens those surfaces."""
    Q = np.asarray(Q, np.float64); out = np.full(len(Q), 1e9)
    for s0 in range(0, len(Q), block):
        q = Q[s0:s0 + block]
        lo = q[:, [0, 2]].min(0); hi = q[:, [0, 2]].max(0)
        c = np.nonzero(sel & (SHI[:, 0] >= lo[0]) & (SLO[:, 0] <= hi[0]) & (SHI[:, 1] >= lo[1]) & (SLO[:, 1] <= hi[1]))[0]
        if len(c) == 0: continue
        A = SA[c]; AB = SB[c] - A
        L2 = np.maximum(AB[:, 0] ** 2 + AB[:, 2] ** 2, 1e-9)
        dx = q[:, None, 0] - A[None, :, 0]; dz = q[:, None, 2] - A[None, :, 2]
        t = np.clip((dx * AB[None, :, 0] + dz * AB[None, :, 2]) / L2, 0, 1)
        ex = dx - AB[None, :, 0] * t; ez = dz - AB[None, :, 2] * t
        d = np.sqrt(ex * ex + ez * ez) - SHW[c][None, :] - extra
        d[np.abs(q[:, None, 1] - (A[None, :, 1] + AB[None, :, 1] * t)) > 1.5] = 1e9
        out[s0:s0 + block] = d.min(1)
    return out
def min_runs(mask, n=3):
    """The mask without runs of True shorter than n (no scraps of sidewalk)."""
    out = mask.copy(); i = 0
    while i < len(mask):
        if mask[i]:
            j = i
            while j < len(mask) and mask[j]: j += 1
            if j - i < n: out[i:j] = False
            i = j
        else: i += 1
    return out
_CITY = {}
def city_of(r):
    """The town a street belongs to: by its id (san_lucero_12), else (a road or a dirt track that became a town
    street where it crosses a town, build_roads.py town_streets) the town it runs through."""
    if r['id'] in _CITY: return _CITY[r['id']]
    base = re.sub(r'_?\d+$', '', r['id']); base = 'ciudad' if base == 'avenida' else base
    if base not in D['cities']:
        P = r['pts']; mx, mz = P[len(P) // 2][0], P[len(P) // 2][2]
        near = min(D['cities'].items(), key=lambda kv: math.hypot(kv[1]['x'] - mx, kv[1]['z'] - mz))
        if math.hypot(near[1]['x'] - mx, near[1]['z'] - mz) < near[1]['r'] * 1.8: base = near[0]
    _CITY[r['id']] = base
    return base
SIDEWALK_OK = {}                                                  # (road index, side) -> mask over its points
n_roads = 0; n_dropped = 0
for ri, r in enumerate(R['roads']):
    if r['kind'] == 'dirt': continue
    P = np.array(r['pts'], np.float64)
    ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 2: continue
    n_roads += 1
    hw = r['hw']; style = 5 if r['id'].startswith('san_lucero_') or (r['kind'] == 'street' and city_of(r) == 'san_lucero') else STYLE[r['kind']]      # style 5: San Lucero's cobbled streets
    lift = LIFT + PRIO.get(r['kind'], 1) * TIER_LIFT
    bridge = np.zeros(len(P), bool); bridge[r['bridge']] = True
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6)
    nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
    jd = np.array([junction_dist(p[0], p[2]) for p in P])
    above = SMESH & (SRANK > RANK[ri]) & (SRI != ri)              # the roads that lie on top of this one
    ACROSS = ACROSS_WIDE if hw >= 5.0 else (-1.0, 0.0, 1.0)      # wider roads: more points across, so two roads that
                                                                  # overlap follow the same ground closely (no seam)
    # every vertex: how deep it lies under a road on top (metres in from that road's edge)
    V = np.array([[P[i][0] + nrm[i][0] * o * hw, P[i][1], P[i][2] + nrm[i][1] * o * hw] for i in range(len(P)) for o in ACROSS])
    depth = (-clearance(V, above)).reshape(len(P), len(ACROSS))
    depth[bridge] = -1e9
    fade = np.clip((jd - (hw + 6.0)) / 6.0, 0, 1)                   # markings stop short of crossings
    fade = np.minimum(fade, np.clip((-depth[:, len(ACROSS) // 2] - 2.0) / 6.0, 0, 1))      # ...and before the road on top
    push = np.clip(depth / 1.5, 0.0, 1.0)                           # drawn further back: 0 outside, 1 from 1.5 m in
    def surface_y(x, z, i):
        """On the ground the road is laid on (carved to its level, shared with the roads it meets, so junctions
        join without a step); where that ground is not at the road's own level (a bridge, the seaward edge of a
        coast road, the edge of another road's cutting) the road keeps its own level, blending over half a metre."""
        if bridge[i]: return P[i][1] + lift
        base = P[i][1] - ROAD_BED                                   # the level build_roads.py carves the ground to
        diff = terrain_h(x, z) - base
        w = np.clip((abs(diff) - OWN_LEVEL[0]) / (OWN_LEVEL[1] - OWN_LEVEL[0]), 0.0, 1.0)
        return base + diff * (1.0 - w) + lift
    for run in runs_by_chunk(P, ok):
        rows = []
        for i in run:
            pos, uv, col, uv2 = [], [], [], []
            for j, o in enumerate(ACROSS):
                x, z = P[i][0] + nrm[i][0] * o * hw, P[i][2] + nrm[i][1] * o * hw
                pos.append((x, float(surface_y(x, z, i)), z)); uv.append((o, along[i])); col.append((style / 8.0, fade[i], hw / 10.0, min(float(jd[i]) / 40.0, 1.0)))   # alpha: metres to the nearest crossing / 40
                uv2.append((float(push[i][j]), 0.0))
            rows.append((pos, uv, col, uv2))
        under = depth[run] > 0.3                                     # wholly under the road on top: left out
        keep = ~(under[:-1, :-1] & under[:-1, 1:] & under[1:, :-1] & under[1:, 1:])
        n_dropped += int((~keep).sum())
        add_strip('asphalt', rows, keep)
    if r['kind'] in TOWN:                                         # sidewalks with a curb, cut at crossings and other roads
        others = SRI != ri; higher_town = STOWN & (SRANK > RANK[ri])
        for side in (-1.0, 1.0):
            Q = np.array([[P[i][0] + nrm[i][0] * o * side, P[i][1], P[i][2] + nrm[i][1] * o * side] for i in range(len(P)) for o in (hw + 0.15, hw + SIDEWALK_W * 0.5, hw + SIDEWALK_W)])
            free = (clearance(Q, others) > 0.2).reshape(len(P), 3).all(1) & (clearance(Q, higher_town, extra=SIDEWALK_W) > 0.05).reshape(len(P), 3).all(1)
            okw = min_runs(ok & (jd > hw + 5.0) & free & ~bridge)
            SIDEWALK_OK[(ri, side)] = okw
            for sub in runs_by_chunk(P, okw):
                rows = []
                for i in sub:
                    pos, uv, col = [], [], []
                    for o, up in ((hw, 0.0), (hw, 0.16), (hw + SIDEWALK_W, 0.16)):
                        x, z = P[i][0] + nrm[i][0] * o * side, P[i][2] + nrm[i][1] * o * side
                        y = float(surface_y(x, z, i)) + up
                        pos.append((x, y, z)); uv.append((o * side, along[i])); col.append((1, 1, 1, 1))
                    if side < 0: pos, uv, col = pos[::-1], uv[::-1], col[::-1]     # keep the faces up
                    rows.append((pos, uv, col))
                add_strip('sidewalk', rows)
log('roads', n_roads, 'quads left out under other roads', n_dropped)
# ---------------------------------------------------------------- bridges
# A bridge is a concrete slab under the road with a parapet along each edge, so the cars cannot drive off it (a rival
# fell 17 m off the coast road's spiral), and piers down to the ground where it stands high. Dirt roads are painted
# on the ground, which lies far below their bridges (a dirt bridge had no surface at all, and the cars fell into
# the ravine): theirs get a concrete deck. The parapets stop where another road joins the bridge. All of it has collision.
BRIDGE_SLAB = 1.2                  # metres of slab under the road
PARAPET = (0.9, 0.35)              # height, thickness (m); it stands on the deck's edge
PIER_EVERY = 28.0                  # metres between piers
PIER_MIN = 3.0                     # piers only where the slab is this far over the ground
PIER_SIZE = (1.4, 0.55)            # along the road (m); across, a share of the half width
def add_face(rows, want):
    """rows: [[p0, p1], ...], a pair of points per row along. Turns the face so it faces `want` (a vector) and
    adds it as a 'bridge' strip (its own vertices: flat shading at the corners)."""
    if len(rows) < 2: return
    a, b, c = np.asarray(rows[0][0]), np.asarray(rows[0][1]), np.asarray(rows[1][0])
    if np.dot(np.cross(c - a, b - a), want) < 0: rows = [[q, p] for p, q in rows]
    add_strip('bridge', [([tuple(map(float, p)), tuple(map(float, q))], [(0.0, 0.0)] * 2, [(1, 1, 1, 1)] * 2) for p, q in rows])
UP, DOWN = np.array([0.0, 1.0, 0.0]), np.array([0.0, -1.0, 0.0])
def build_bridges():
    """The bridges' slabs, parapets, decks and piers (in a function: its names stay its own)."""
    n_bridges = n_piers = 0
    ALL = np.ones(len(SA), bool)
    for ri, r in enumerate(R['roads']):
        if not r['bridge']: continue
        P = np.array(r['pts'], np.float64); n = len(P)
        ok = np.array([inside(p[0], p[2]) for p in P])
        br = np.zeros(n, bool); br[r['bridge']] = True
        if not (br & ok).any(): continue
        n_bridges += 1
        hw = float(r['hw']); lift = LIFT + PRIO.get(r['kind'], 1) * TIER_LIFT
        t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6)
        nrm = np.stack([-t[:, 1], t[:, 0]], 1)
        ext = br.copy(); ext[1:] |= br[:-1]; ext[:-1] |= br[1:]      # one point on to the land at each end
        deck_y = np.where(br, P[:, 1] + lift, P[:, 1] - ROAD_BED + lift)     # the road's surface (as surface_y gives it)
        at = lambda i, o, dy: np.array([P[i][0] + nrm[i][0] * o, deck_y[i] + dy, P[i][2] + nrm[i][1] * o])
        out = lambda i, s: np.array([nrm[i][0] * s, 0.0, nrm[i][1] * s])
        mask = ext & ok
        for run in runs_by_chunk(P, mask):
            if r['kind'] == 'dirt':                                   # the deck the car drives on
                add_face([[at(i, -hw, 0.0), at(i, 0.0, 0.0)] for i in run], UP)
                add_face([[at(i, 0.0, 0.0), at(i, hw, 0.0)] for i in run], UP)
            for s in (-1.0, 1.0):                                     # the slab's edges
                add_face([[at(i, s * hw, 0.0), at(i, s * hw, -BRIDGE_SLAB)] for i in run], out(run[len(run) // 2], s))
            add_face([[at(i, -hw, -BRIDGE_SLAB), at(i, hw, -BRIDGE_SLAB)] for i in run], DOWN)
        H, TH = PARAPET
        for s in (-1.0, 1.0):                                         # parapets, cut where another road joins
            Q = np.array([at(i, s * (hw - TH * 0.5), -lift) for i in range(n)])
            free = min_runs(mask & (clearance(Q, SRI != ri) > 0.5), 2)
            for run in runs_by_chunk(P, free):
                m = run[len(run) // 2]
                add_face([[at(i, s * (hw - TH), 0.0), at(i, s * (hw - TH), H)] for i in run], -out(m, s))
                add_face([[at(i, s * (hw - TH), H), at(i, s * hw, H)] for i in run], UP)
                add_face([[at(i, s * hw, H), at(i, s * hw, 0.0)] for i in run], out(m, s))
                for i, k, f in ((run[0], run[0] - 1, -1.0), (run[-1], run[-1] + 1, 1.0)):      # the ends
                    if 0 <= k < n and free[k]: continue                  # (only a chunk border)
                    add_face([[at(i, s * (hw - TH), 0.0), at(i, s * hw, 0.0)], [at(i, s * (hw - TH), H), at(i, s * hw, H)]],
                             np.array([t[i][0] * f, 0.0, t[i][1] * f]))
        # piers: every PIER_EVERY m along the bridge where it stands high and nothing (a road below) is in the way
        along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
        nxt = None
        for i in range(n):
            if not (br[i] and ok[i]): nxt = None; continue
            if nxt is None: nxt = along[i] + PIER_EVERY * 0.5
            if along[i] < nxt: continue
            a_, c_ = PIER_SIZE[0] * 0.5, PIER_SIZE[1] * hw
            corners = [np.array([P[i][0] + t[i][0] * u + nrm[i][0] * v, P[i][2] + t[i][1] * u + nrm[i][1] * v])
                       for u, v in ((-a_, -c_), (a_, -c_), (a_, c_), (-a_, c_))]
            ground = [float(terrain_h(x, z)) for x, z in corners]
            top = deck_y[i] - BRIDGE_SLAB + 0.1
            if top - max(ground) < PIER_MIN: continue
            Qg = np.array([[x, g, z] for (x, z), g in zip(corners, ground)])
            if (clearance(Qg, ALL, extra=1.0) < 0).any(): nxt = along[i] + 4.0; continue      # a road below: a little further
            bot = min(ground) - 1.0
            ctr = np.array([P[i][0], 0.0, P[i][2]])
            for k in range(4):
                (x0, z0), (x1, z1) = corners[k], corners[(k + 1) % 4]
                mid = np.array([(x0 + x1) * 0.5, 0.0, (z0 + z1) * 0.5])
                add_face([[np.array([x0, bot, z0]), np.array([x0, top, z0])], [np.array([x1, bot, z1]), np.array([x1, top, z1])]], mid - ctr)
            n_piers += 1; nxt = along[i] + PIER_EVERY

    return n_bridges, n_piers
n_bridges, n_piers = build_bridges()
log('bridges', n_bridges, 'piers', n_piers)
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
lk &= LAKE > -50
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
    if mat != 'bridge': nrm[nrm[:, 1] < 0] *= -1                 # (a bridge's walls and underside face where they face)
    entry = dict(material=mat, chunk=[cx, cz], vertices=len(pos), indices=len(idx))
    arrays = [('pos', pos), ('nrm', nrm.astype(np.float32)), ('uv', uv), ('col', col), ('idx', idx)]
    if mat == 'asphalt': arrays.insert(4, ('uv2', np.array(c['uv2'], np.float32)))
    for name, arr in arrays:
        entry[name] = [len(blob), arr.nbytes]; blob += arr.tobytes()
    index.append(entry)
open(os.path.join(OUT, 'meshes_a.bin'), 'wb').write(blob)
# the ground a little lower under the asphalt and sidewalks, so it never shows through them (the meshes keep the
# true heights; buildings and props are placed on them too)
# (and where a road keeps its own level below the ground, the ground goes down under it too: each grid point under
# a road or sidewalk goes CARVE under the lowest surface over it)
CARVE = 0.25
low = np.full((NA, NA), np.inf)
for (mat, cx_, cz_), c in chunks.items():
    if mat in ('water', 'bridge') or not c['idx']: continue        # (nothing under a bridge is lowered)
    T_ = np.array(c['pos'], np.float64)[np.array(c['idx']).reshape(-1, 3)]           # n x 3 x 3
    gx_ = (T_[:, :, 0] - AREA['x0']) / AREA['spacing']; gz_ = (T_[:, :, 2] - AREA['z0']) / AREA['spacing']
    i0 = np.floor(gx_.min(1)).astype(int); k0 = np.floor(gz_.min(1)).astype(int)
    span = int(max(np.ceil(gx_.max(1) - i0).max(), np.ceil(gz_.max(1) - k0).max())) + 1
    oi, ok_ = np.meshgrid(np.arange(span), np.arange(span)); oi = oi.ravel(); ok_ = ok_.ravel()
    for b0 in range(0, len(T_), 20000):
        sl = slice(b0, b0 + 20000)
        PX = i0[sl, None] + oi[None, :]; PZ = k0[sl, None] + ok_[None, :]                 # candidate grid points
        ax, az = gx_[sl, 0:1], gz_[sl, 0:1]
        v0x, v0z = gx_[sl, 1:2] - ax, gz_[sl, 1:2] - az; v1x, v1z = gx_[sl, 2:3] - ax, gz_[sl, 2:3] - az
        v2x, v2z = PX - ax, PZ - az
        den = v0x * v1z - v1x * v0z; den = np.where(np.abs(den) < 1e-12, 1e-12, den)
        u = (v2x * v1z - v1x * v2z) / den; w_ = (v0x * v2z - v2x * v0z) / den
        inside_ = (u >= -0.02) & (w_ >= -0.02) & (u + w_ <= 1.02) & (PX >= 0) & (PX < NA) & (PZ >= 0) & (PZ < NA)
        y_ = T_[sl, 0, 1:2] + u * (T_[sl, 1, 1:2] - T_[sl, 0, 1:2]) + w_ * (T_[sl, 2, 1:2] - T_[sl, 0, 1:2])
        np.minimum.at(low, (PZ[inside_], PX[inside_]), y_[inside_])
carve = np.isfinite(low); LOW_MESH = low                       # (`low` is used again further down)
def game_ground():
    """The heights Godot gets (height_a.bin): the terrain, lowered under every road and sidewalk."""
    return np.where(carve, np.minimum(HA - CARVE, LOW_MESH - LIFT - CARVE), HA)
game_ground().astype('<f4').tofile(os.path.join(OUT, 'height_a.bin'))
log('ground lowered under roads and sidewalks', int(carve.sum()), 'vertices', 'below its road by more than the carve', int((carve & (LOW_MESH - LIFT < HA)).sum()))
# What really is under a point in the game: the top of a road or sidewalk there, else the lowered ground. Street
# props stand on it, so a cart on a corner where the sidewalk is cut stands on the ground, not 23 cm in the air.
TRI_CELL = 4.0
_tri = [np.array(c['pos'], np.float64)[np.array(c['idx']).reshape(-1, 3)] for (mat, cx_, cz_), c in chunks.items() if mat in ('asphalt', 'sidewalk') and c['idx']]
TRI = np.concatenate(_tri); del _tri
_ar = (TRI[:, 1, 0] - TRI[:, 0, 0]) * (TRI[:, 2, 2] - TRI[:, 0, 2]) - (TRI[:, 2, 0] - TRI[:, 0, 0]) * (TRI[:, 1, 2] - TRI[:, 0, 2])
TRI = TRI[np.abs(_ar) > 1e-6]                                   # not the upright faces of the curbs
_x0 = np.floor(TRI[:, :, 0].min(1) / TRI_CELL).astype(np.int64); _nx = np.floor(TRI[:, :, 0].max(1) / TRI_CELL).astype(np.int64) - _x0 + 1
_z0 = np.floor(TRI[:, :, 2].min(1) / TRI_CELL).astype(np.int64); _nz = np.floor(TRI[:, :, 2].max(1) / TRI_CELL).astype(np.int64) - _z0 + 1
_cnt = _nx * _nz; _ti = np.repeat(np.arange(len(TRI)), _cnt); _k = np.arange(_cnt.sum()) - np.repeat(np.cumsum(_cnt) - _cnt, _cnt)
def _cell_key(cx_, cz_): return (np.asarray(cx_, np.int64) + 100000) * 200000 + (np.asarray(cz_, np.int64) + 100000)
_keys = _cell_key(_x0[_ti] + _k % _nx[_ti], _z0[_ti] + _k // _nx[_ti]); _o = np.argsort(_keys, kind='stable')
TRI_KEYS, TRI_IDX = _keys[_o], _ti[_o]; del _ti, _k, _keys, _o
def mesh_top(x, z):
    """The highest road or sidewalk surface right over x, z, or None."""
    k = _cell_key(math.floor(x / TRI_CELL), math.floor(z / TRI_CELL))
    lo, hi = np.searchsorted(TRI_KEYS, k), np.searchsorted(TRI_KEYS, k, 'right')
    if lo == hi: return None
    T_ = TRI[TRI_IDX[lo:hi]]
    v0x, v0z = T_[:, 1, 0] - T_[:, 0, 0], T_[:, 1, 2] - T_[:, 0, 2]; v1x, v1z = T_[:, 2, 0] - T_[:, 0, 0], T_[:, 2, 2] - T_[:, 0, 2]
    v2x, v2z = x - T_[:, 0, 0], z - T_[:, 0, 2]
    den = v0x * v1z - v1x * v0z
    u = (v2x * v1z - v1x * v2z) / den; w_ = (v0x * v2z - v2x * v0z) / den
    inn = (u >= -1e-4) & (w_ >= -1e-4) & (u + w_ <= 1.0001)
    if not inn.any(): return None
    return float((T_[inn, 0, 1] + u[inn] * (T_[inn, 1, 1] - T_[inn, 0, 1]) + w_[inn] * (T_[inn, 2, 1] - T_[inn, 0, 1])).max())
def ground_at(x, z):
    """The top of what the game has at x, z: a road or sidewalk, else the ground (as lowered beside them)."""
    m_ = mesh_top(x, z)
    if m_ is not None: return m_
    fx = min(max((x - AREA['x0']) / AREA['spacing'], 0.0), NA - 1.0001); fz = min(max((z - AREA['z0']) / AREA['spacing'], 0.0), NA - 1.0001)
    ix, iz = int(fx), int(fz); tx, tz = fx - ix, fz - iz
    def g(a, b): return min(HA[a, b] - CARVE, LOW_MESH[a, b] - LIFT - CARVE) if carve[a, b] else HA[a, b]
    return float((g(iz, ix) * (1 - tx) + g(iz, ix + 1) * tx) * (1 - tz) + (g(iz + 1, ix) * (1 - tx) + g(iz + 1, ix + 1) * tx) * tz)
log('surfaces for the props', len(TRI), 'triangles')
fx, fz = D['places'][[p['id'] for p in D['places']].index('festival')]['x'], D['places'][[p['id'] for p in D['places']].index('festival')]['z']
# spawn: on the road nearest the festival, facing along it
best = None
for r in R['roads']:
    if r['kind'] in ('hwy', 'road', 'avenue'):
        P = np.array(r['pts']); d = np.hypot(P[:, 0] - fx, P[:, 2] - fz)
        d[[not inside(p[0], p[2]) for p in P]] = 1e9
        i = int(np.argmin(d))
        if best is None or d[i] < best[0]: best = (d[i], P, i)
_, P, i = best; j = min(i + 1, len(P) - 1); k = max(i - 1, 0)
heading = math.atan2(P[j][0] - P[k][0], -(P[j][2] - P[k][2]))
SPAWN = dict(x=round(float(P[i][0]), 2), y=round(float(terrain_h(P[i][0], P[i][2])) + 1.2, 2), z=round(float(P[i][2]), 2), heading=round(heading, 4))   # kept now: P and i are reused below
# ---------------------------------------------------------------- town buildings and walkways
# Buildings stand on the town blocks with their front on the sidewalk, turned to follow the street. A 1 m
# occupancy map keeps them off roads, sidewalks, water and each other, so corners sort themselves out.
# The buildings are real models from Sketchfab (CC-BY, listed in assets/models/buildings/library.json and
# CREDITS.md), sorted by kind: what stands where depends on the town and the street:
#   Ciudad Alta: townhouses and modern blocks on avenues and calles, townhouses, houses and barrio houses on
#   the side streets, big blocks by the highway. San Lucero: colonial houses with tile roofs, a palace or two
#   and the church near the plaza, barrio houses further out. Small towns: barrio houses, houses, some
#   colonial ones and a church. Street lights and power poles (Kenney, CC0) line the streets; the traffic lights
#   are real models (Sketchfab, CC BY 4.0, props library), turned to the cars that drive up to them.
import struct, glob, re, zlib
WATER_F = C['water'].astype(np.float32)
KENNEY = os.path.join(ROOT, 'assets', 'models', 'kenney')
LIB_DIR = os.path.join(ROOT, 'assets', 'models', 'buildings')
def glb_bounds(path):
    """Bounds of all meshes in a .glb or .gltf (the models have no node transforms)."""
    if path.endswith('.gltf'): j = json.load(open(path))
    else: b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n])
    mn = [1e9] * 3; mx = [-1e9] * 3
    for msh in j['meshes']:
        for p in msh['primitives']:
            a = j['accessors'][p['attributes']['POSITION']]
            for k in range(3): mn[k] = min(mn[k], a['min'][k]); mx[k] = max(mx[k], a['max'][k])
    return mn, mx
MODELS = []                                                    # [path, kit, min, max]
def models_of(kit, pattern):
    out = []
    for f in sorted(glob.glob(os.path.join(KENNEY, kit, pattern))):
        mn, mx = glb_bounds(f); MODELS.append(['res://assets/models/kenney/%s/%s' % (kit, os.path.basename(f)), kit, mn, mx]); out.append(len(MODELS) - 1)
    return out
LIGHT = models_of('roads', 'light-curved.glb')[0]; POLE = models_of('roads', 'electricity-pole.glb')[0]
PROP_SCALE = {LIGHT: 10.0, POLE: 15.0}
# street props (Poly Haven, CC0; assets/models/props/library.json): role -> model indices
PROPS = {}
MODEL_EXTRA = {}                                               # model index -> collide / radius / view / shadow
PROP_ID = {}                                                   # library id -> model index
_pl = os.path.join(ROOT, 'assets', 'models', 'props', 'library.json')
if os.path.exists(_pl):
    for e in json.load(open(_pl))['models']:
        mn, mx = glb_bounds(os.path.join(ROOT, e['path'][len('res://'):]))
        MODELS.append([e['path'], 'prop_' + e['role'], mn, mx]); PROPS.setdefault(e['role'], []).append(len(MODELS) - 1)
        PROP_ID[e['id']] = len(MODELS) - 1
        if 'collide' in e:                                     # how the game treats it (scripts/world/town_models.gd)
            MODEL_EXTRA[len(MODELS) - 1] = {k: e[k] for k in ('collide', 'radius', 'view', 'shadow') if k in e}
# ---------------------------------------------------------------- life in the towns (doorsteps, corners, yards)
LIFE_SHOP = 0.55                   # share of shop fronts near the centre with goods out on the sidewalk
LIFE_HOME = 0.75                   # share of house fronts with something by the door
SHOP_NEAR = 300.0                  # metres from a town's centre where the ground floors are shops
# doorstep scenes: (weight, [(role, along the facade as a share of its width, metres off the wall, turn, aligned)])
# turn: 0 faces the street, 1 along the facade; off: 0.35 m is against the wall, 2.3 m is at the curb
SHOP_SCENES = [
    (3, [('shop', -0.25, 0.45, 1, True), ('yard', 0.05, 0.5, 0, False), ('shop', 0.3, 0.45, 0, False)]),     # shelves, crates, a basket
    (2, [('shop', 0.0, 0.5, 0, False), ('pot', 0.35, 0.4, 0, False)]),                                      # chalkboard or rack and a pot
    (2, [('table', 0.0, 0.9, 0, False), ('chair', -0.18, 0.9, 0, False), ('chair', 0.18, 0.9, 2, False)]),  # a table with two plastic chairs
    (1, [('barrel', -0.3, 0.45, 0, False), ('yard', 0.25, 0.45, 0, False)]),
    (1, [('moto', 0.0, 2.15, 1, True)]),                                                                    # a scooter at the curb
]
HOME_SCENES = [
    (4, [('pot', -0.3, 0.4, 0, False), ('pot', 0.3, 0.4, 0, False)]),                                        # pots each side of the door
    (3, [('seat', -0.2, 0.55, 0, False), ('pot', 0.3, 0.4, 0, False)]),                                     # a chair to watch the street
    (2, [('chair', -0.15, 0.6, 0, False), ('chair', 0.12, 0.6, 0, False)]),
    (2, [('barrel', -0.35, 0.4, 0, False), ('yard', -0.2, 0.4, 0, False)]),                                 # the water drum and a bucket
    (2, [('bike', 0.1, 0.4, 1, True)]),                                                                     # a bike against the wall
    (2, [('moto', 0.0, 2.15, 1, True)]),
    (1, [('yard', 0.3, 0.4, 0, False), ('pot', -0.3, 0.4, 0, False), ('planter', 0.0, 0.35, 0, False)]),     # gas tank or crates and plants
    (1, [('clutter', 0.25, 0.4, 0, False), ('clutter', 0.32, 0.5, 0, False)]),                              # bags out for the truck
]
def pick_scene(scenes):
    w = np.array([s_[0] for s_ in scenes], float); return scenes[rng.choice(len(scenes), p=w / w.sum())][1]
def doorstep(scenes, at_, hw, width, front_, t_c):
    """One small scene in front of a building: `at_(off, along)` gives a point `off` metres from the street's
    middle and `along` metres along it."""
    heading = math.atan2(t_c[0], t_c[1])
    for role, a, off, turn, al in pick_scene(scenes):
        if role not in PROPS: continue
        yaw = front_ if turn == 0 else (heading if turn == 1 else front_ + rng.uniform(0.5, 1.2))
        x_, z_ = at_(hw + min(2.8 - off, SIDEWALK_W - 0.25), a * width + rng.uniform(-0.15, 0.15))
        prop(role, x_, z_, yaw + (0 if al else rng.uniform(-0.3, 0.3)), 1.0, align=al)
LONG_ROLES = ('bike', 'moto', 'vendor', 'yard_big', 'busstop', 'dumpster', 'bench', 'table', 'shop')
PROP_GAP = 0.45                    # metres kept between a new prop and any other (nothing stands inside a lamp post)
_prop_cells = {}; _prop_seen = [0]
def prop_clear(x, z, r):
    """No prop yet within r metres of x, z (props put by any step so far)."""
    for k in range(_prop_seen[0], len(props)):
        p_ = props[k]; _prop_cells.setdefault((int(p_[1] // 2), int(p_[3] // 2)), []).append((p_[1], p_[3]))
    _prop_seen[0] = len(props)
    ci, cj = int(x // 2), int(z // 2)
    return not any((px_ - x) ** 2 + (pz_ - z) ** 2 < r * r for i in (ci - 1, ci, ci + 1) for j in (cj - 1, cj, cj + 1) for px_, pz_ in _prop_cells.get((i, j), ()))
STEP_REJ = collections.Counter()
PROP_STEP = 0.2                    # metres: a footprint across a step (a curb, a bank) more than half this is moved off it or left out
PROP_NUDGE = 0.75                  # metres a prop may move to stand wholly on a sidewalk or wholly beside it
PROP_TILT = 12.0                   # degrees a bigger prop may lean to follow the slope under it (a car on a hillside yard)
PROP_SMALL = 0.8                   # metres: things this small (a pot, a chair, a drum) stand upright on a slope instead of leaning
POLE_ROLES = ('lamp', 'lamp_city', 'umbrella', 'sign', 'phone', 'tree', 'tree_plaza', 'planter_tree', 'utility', 'hydrant')
def settle(x, z, yaw, mn_, mx_, scale, pole):
    """Where and how a prop stands on what is really there: (x, z, height, ground normal x, normal z) or None.
    Its footprint is moved (up to PROP_NUDGE) until it is all on a sidewalk or all beside it, then it leans with
    the plane through its corners; poles (lamps, umbrellas, trees) stand straight on the point under them."""
    cy_, sy_ = math.cos(yaw), math.sin(yaw)
    if pole:                                                  # the foot of the post
        offs = [(0.0, 0.0), (0.2, 0.0), (-0.2, 0.0), (0.0, 0.2), (0.0, -0.2)]
    else:                                                     # the corners of the footprint
        offs = [(0.0, 0.0)] + [((u * cy_ + v * sy_) * scale * 0.85, (-u * sy_ + v * cy_) * scale * 0.85) for u, v in ((mn_[0], mn_[2]), (mx_[0], mn_[2]), (mx_[0], mx_[2]), (mn_[0], mx_[2]))]
    moved = 0.0
    while True:
        pts = [(x + a, z + b) for a, b in offs]
        tops = [mesh_top(*p_) for p_ in pts]
        on = [t_ is not None for t_ in tops]
        if all(on) or not any(on): break
        if moved >= PROP_NUDGE: STEP_REJ['across a curb'] += 1; return None
        dx = np.mean([p_[0] for p_, o in zip(pts, on) if o]) - np.mean([p_[0] for p_, o in zip(pts, on) if not o])
        dz = np.mean([p_[1] for p_, o in zip(pts, on) if o]) - np.mean([p_[1] for p_, o in zip(pts, on) if not o])
        L = math.hypot(dx, dz)
        if L < 1e-6: STEP_REJ['across a curb'] += 1; return None
        k = 0.15 / L * (1.0 if 2 * sum(on) >= len(on) else -1.0)
        x += dx * k; z += dz * k; moved += 0.15
    ys = np.array([t_ if t_ is not None else ground_at(*p_) for t_, p_ in zip(tops, pts)])
    if pole or max(mx_[0] - mn_[0], mx_[2] - mn_[2]) * scale <= PROP_SMALL:   # posts and small things stand upright
        if ys.max() - ys.min() > PROP_STEP: STEP_REJ['uneven'] += 1; return None
        return x, z, float(ys.min() + 0.25 * (ys.max() - ys.min())), 0.0, 0.0
    A_ = np.array([[a, b, 1.0] for a, b in offs]); sol = np.linalg.lstsq(A_, ys, rcond=None)[0]
    if np.abs(ys - A_ @ sol).max() > PROP_STEP * 0.5: STEP_REJ['uneven'] += 1; return None
    n_ = np.array([-sol[0], 1.0, -sol[1]]); n_ /= np.linalg.norm(n_)
    tilt = math.degrees(math.acos(min(n_[1], 1.0)))
    if tilt > PROP_TILT: STEP_REJ['too steep'] += 1; return None
    if tilt < 0.6: n_ = np.array([0.0, 1.0, 0.0])
    return x, z, float(sol[2]), float(n_[0]), float(n_[2])
_big_cells = {}                                                # 2 m cell -> footprints of the big props over it
def _rect(x, z, yaw, mn_, mx_, scale, shrink=0.1):
    return (x, z, math.cos(yaw), math.sin(yaw), mn_[0] * scale + shrink, mx_[0] * scale - shrink, mn_[2] * scale + shrink, mx_[2] * scale - shrink)
def _in_rect(r_, px, pz):
    dx, dz = px - r_[0], pz - r_[1]; u = dx * r_[2] - dz * r_[3]; v = dx * r_[3] + dz * r_[2]
    return r_[4] < u < r_[5] and r_[6] < v < r_[7]
def _rect_cells(r_):
    ext = max(abs(r_[4]), abs(r_[5]), abs(r_[6]), abs(r_[7])) + 0.2
    return [(i, j) for i in range(int((r_[0] - ext) // 2), int((r_[0] + ext) // 2) + 1) for j in range(int((r_[1] - ext) // 2), int((r_[1] + ext) // 2) + 1)]
def inside_big(px, pz):
    """Inside the footprint of a big prop already put (a cart, a table, a car)."""
    return any(_in_rect(r_, px, pz) for r_ in _big_cells.get((int(px // 2), int(pz // 2)), ()))
def covers_props(r_):
    """A footprint with a prop already standing inside it."""
    prop_clear(r_[0], r_[1], 0.0)                              # (brings the cells up to date)
    return any(_in_rect(r_, px_, pz_) for c_ in _rect_cells(r_) for px_, pz_ in _prop_cells.get(c_, ()))
def prop(role, x, z, yaw, scale=1.0, lift=0.0, align=False):
    """A street prop standing on what is at x, z (a sidewalk, a road or the ground), `lift` metres over it. Never on the lanes of another road than
    the street it belongs to (CUR_ROAD), e.g. where a street runs into the highway at a shallow angle. With
    align=True the model's long side lies along `yaw` (a bike against a wall, a cart along the curb). Returns
    the model index, or None when nothing was put."""
    if role not in PROPS: return None
    mi = PROPS[role][rng.integers(len(PROPS[role]))]
    mn_, mx_ = MODELS[mi][2], MODELS[mi][3]
    if align and (mx_[0] - mn_[0]) > (mx_[2] - mn_[2]): yaw += math.pi / 2
    st_ = settle(x, z, yaw, mn_, mx_, scale, role in POLE_ROLES)
    if st_ is None: return None
    x, z, y, nx_, nz_ = st_
    half = 2.5 if role == 'car' else max(mx_[0] - mn_[0], mx_[2] - mn_[2]) * scale * 0.5 if role in LONG_ROLES else 0.0
    spots = [(x + math.sin(yaw) * k, z + math.cos(yaw) * k) for k in ((-half, 0.0, half) if half else (0.0,))]
    if any(on_other_road(*p_) for p_ in spots): return None
    if role in ('car', 'works', 'barrier', 'vendor', 'busstop', 'dumpster') and any(on_race_route(*p_) for p_ in spots): return None
    gap = PROP_GAP * (0.55 if role == 'clutter' else 1.0)
    chk = list(spots)
    if role not in POLE_ROLES and max(mx_[0] - mn_[0], mx_[2] - mn_[2]) * scale > PROP_SMALL:   # a big one: its corners too
        cy_, sy_ = math.cos(yaw), math.sin(yaw)
        chk += [(x + (u * cy_ + v * sy_) * scale * 0.85, z + (-u * sy_ + v * cy_) * scale * 0.85) for u, v in ((mn_[0], mn_[2]), (mx_[0], mn_[2]), (mx_[0], mx_[2]), (mn_[0], mx_[2]))]
    if not all(prop_clear(*p_, gap) for p_ in chk) or any(inside_big(*p_) for p_ in chk): return None
    big = role not in POLE_ROLES and max(mx_[0] - mn_[0], mx_[2] - mn_[2]) * scale > PROP_SMALL
    if big:
        r_ = _rect(x, z, yaw, mn_, mx_, scale)
        if covers_props(r_): return None
        for c_ in _rect_cells(r_): _big_cells.setdefault(c_, []).append(r_)
    e_ = [mi, round(float(x), 2), round(float(y + lift), 2), round(float(z), 2), round(float(yaw), 3), round(float(scale), 3)]
    if nx_ or nz_: e_ += [round(nx_, 3), round(nz_, 3)]       # leaning with the ground: its normal's x and z
    props.append(e_)
    return mi
LIB = json.load(open(os.path.join(LIB_DIR, 'library.json')))
POOL = {}                                                      # kind -> model indices
MATS = {}                                                      # model index -> materials (draw calls per copy group)
for e in LIB['models']:
    f = os.path.join(ROOT, e['path'][len('res://'):])
    mn, mx = glb_bounds(f)
    MODELS.append([e['path'], e['kind'], mn, mx])
    if not e.get('skip'): POOL.setdefault(e['kind'], []).append(len(MODELS) - 1)   # `skip`: ugly or floating, left out
    MATS[len(MODELS) - 1] = len(json.load(open(f)).get('materials', [])) if f.endswith('.gltf') else 1
USE = {}
PALETTE_CELL = 280.0                                           # each neighbourhood uses its own handful of models
PALETTE_SIZE = 7
_palettes = {}
def palette(kind, x, z):
    key = (kind, int(math.floor(x / PALETTE_CELL)), int(math.floor(z / PALETTE_CELL)))
    if key not in _palettes:
        pool = POOL[kind]
        prng = np.random.default_rng(zlib.crc32(repr(key).encode()))
        _palettes[key] = [int(v) for v in prng.choice(pool, min(PALETTE_SIZE, len(pool)), replace=False)]
    return _palettes[key]
def model_h(m): return MODELS[m][3][1] - MODELS[m][2][1]
def pick_model(kind, x, z, target_h=None):
    """Three random models from the neighbourhood's palette of this kind; the least used wins (models with many
    materials count as more used), so the palette's models share the street and none repeats too much. Fewer
    different models per neighbourhood also means fewer draw calls. With a target height (from the reference
    city), the one closest to it wins."""
    pool = palette(kind, x, z)
    cands = [pool[rng.integers(len(pool))] for _ in range(3 if target_h is None else 4)]
    cost = lambda m: (USE.get(m, 0) + 1) * (1.0 + 0.35 * max(0, MATS.get(m, 1) - 3))
    if target_h is not None:
        return min(cands, key=lambda m: abs(math.log(max(model_h(m), 2.0) / max(target_h, 4.0))) * 6.0 + 0.02 * cost(m))
    return min(cands, key=cost)
# building heights of the reference city (the city world): how tall the buildings behind each stretch of street are
REFH = None
_ref = os.path.join(W, 'reference', 'layout.npz')
if os.path.exists(_ref):
    _L = np.load(_ref); REFH = _L['height'].astype(np.float32); REF_W, REF_H = [float(v) for v in _L['size']]
def ref_height(x, z, nx, nz, side, hw):
    """The tallest reference building in the strip 6-26 m behind the sidewalk at x, z (0 if none or no reference)."""
    if REFH is None: return None
    best = 0.0
    for depth in (6.0, 12.0, 18.0, 26.0):
        for along in (-6.0, 0.0, 6.0):
            px = x + nx * side * (hw + 3.0 + depth) + nz * along; pz = z + nz * side * (hw + 3.0 + depth) - nx * along
            c = int((px + REF_W / 2) / 2.0); r = int((pz + REF_H / 2) / 2.0)
            if 0 <= r < REFH.shape[0] and 0 <= c < REFH.shape[1]: best = max(best, float(REFH[r, c]))
    return best
log('building library', {k: len(v) for k, v in POOL.items()})
# kinds by place: (weights, gap between buildings in m)
MIX = {
    'ciudad_main': ({'centro': 0.55, 'modern': 0.45}, (0.0, 0.6)),
    'ciudad_side': ({'centro': 0.6, 'house': 0.4}, (0.0, 0.5)),
    'ciudad_hwy': ({'modern': 1.0}, (6.0, 14.0)),
    'ref_tower': ({'modern': 1.0}, (0.0, 3.0)),                 # the city world: by the reference's heights
    'ref_mid': ({'modern': 0.55, 'centro': 0.45}, (0.0, 1.5)),
    'ref_low': ({'centro': 0.85, 'house': 0.15}, (0.0, 1.0)),
    'ref_house': ({'house': 0.55, 'centro': 0.45}, (0.0, 2.5)),
    'colonial_centre': ({'colonial': 0.55, 'centro': 0.35, 'palace': 0.1}, (0.0, 0.0)),
    'colonial_out': ({'colonial': 0.45, 'centro': 0.25, 'house': 0.3}, (0.0, 0.5)),
    'pueblo': ({'house': 0.55, 'colonial': 0.45}, (0.0, 0.7)),
}
EDGE_GAP = 3.0                     # extra metres between houses where the town thins out (town mask 0.55 -> 0)
CORNER_CLEAR = 3.0                 # metres past the street's half width from a junction where buildings may start
REAR_SHARE = 0.85                  # share of the front buildings in the busier blocks with one more behind them
REAR_TOWN = 0.45                   # town mask from which blocks get that back row
REAR_THIRD = 0.75                  # town mask from which a block may get a third row behind the second
PALACE_MAX = 3                     # palaces per town, on the streets around the plaza
PALACE_NEAR = 160.0                # metres from the town's centre
PALACES = {}
STREET_TREE_STEP = (10.0, 13.0)    # metres between street trees (one spacing per street side)
STREET_TREES = []                  # (plant, x, z, scale): rows of trees along the sidewalks, into the vegetation
def narrow_model(kind, x, z, k):
    """The k-th narrowest model of the neighbourhood's palette of this kind (to fill a short stretch)."""
    pool = sorted(palette(kind, x, z), key=lambda m: MODELS[m][3][0] - MODELS[m][2][0])
    return pool[min(k, len(pool) - 1)] if pool else None
LANDMARK = {'ciudad': [], 'san_lucero': ['church', 'church', 'kiosk', 'market_hall'], 'tlacotal': ['church'], 'puerto_chico': ['church'], 'los_magueyes': ['church']}
def pick_kind(mix):
    ks = [k for k in mix if POOL.get(k)]; w = np.array([mix[k] for k in ks]); return ks[rng.choice(len(ks), p=w / w.sum())]
rng = np.random.default_rng(21)
OCC_RES = 1.0
NO = int(AREA['size'] / OCC_RES)
occ = Image.new('L', (NO, NO), 0); od = ImageDraw.Draw(occ)
def opx(x, z): return ((x - AREA['x0']) / OCC_RES, (z - AREA['z0']) / OCC_RES)
for r in R['roads']:                                           # roads with their sidewalks are taken
    w = 2 * r['hw'] + (5.6 if r['kind'] in TOWN else 3.0)
    od.line([opx(p[0], p[2]) for p in r['pts']], fill=255, width=int(w / OCC_RES) + 1, joint='curve')
occ = np.asarray(occ).copy()
# the lanes of every road (road index + 1; the through roads drawn last win where they overlap a street), so no
# street prop stands on another road's lanes; drawn twice in opposite orders, so where two roads overlap each
# shows in one of the two
def _lanes(order):
    im = Image.new('I', (NO, NO), 0); dr = ImageDraw.Draw(im)
    for k in order:
        dr.line([opx(p[0], p[2]) for p in R['roads'][k]['pts']], fill=k + 1, width=int((2 * R['roads'][k]['hw'] + 0.6) / OCC_RES) + 1, joint='curve')
    return np.asarray(im).copy()
_order = sorted(range(len(R['roads'])), key=lambda k_: R['roads'][k_]['kind'] not in TOWN)
road_px = _lanes(_order); road_px2 = _lanes(_order[::-1])
# the race routes (tools/world/build_races.py, run before this): no parked cars or road works on them, the roads are
# closed for the races
race_px = Image.new('L', (NO, NO), 0); _rd = ImageDraw.Draw(race_px)
if os.path.exists(os.path.join(W, 'races.json')):
    for rc in json.load(open(os.path.join(W, 'races.json')))['races']:
        P_ = rc['pts'] + (rc['pts'][:1] if rc['circuit'] else [])
        for k in range(len(P_) - 1):
            _rd.line([opx(P_[k][0], P_[k][2]), opx(P_[k + 1][0], P_[k + 1][2])], fill=255, width=int((2 * rc['hw'][min(k, len(rc['hw']) - 1)] + 1.0) / OCC_RES) + 1)
race_px = np.asarray(race_px) > 0; del _rd
CUR_ROAD = -1                                                  # the street whose furniture is being placed
def on_other_road(x, z):
    i = int((z - AREA['z0']) / OCC_RES); j = int((x - AREA['x0']) / OCC_RES)
    if not (0 <= i < NO and 0 <= j < NO): return False
    return any(v != 0 and v != CUR_ROAD + 1 for v in (int(road_px[i, j]), int(road_px2[i, j])))
def on_race_route(x, z):
    i = int((z - AREA['z0']) / OCC_RES); j = int((x - AREA['x0']) / OCC_RES)
    return 0 <= i < NO and 0 <= j < NO and bool(race_px[i, j])
water_m = bilinear(WATER_F, *np.meshgrid(AREA['x0'] + (np.arange(NO) + 0.5) * OCC_RES, AREA['z0'] + (np.arange(NO) + 0.5) * OCC_RES)) > 0.2
occ[water_m] = 255
for e in SETPIECES:                                            # set pieces are taken
    gx_, gz_ = np.meshgrid(AREA['x0'] + (np.arange(NO) + 0.5) * OCC_RES, AREA['z0'] + (np.arange(NO) + 0.5) * OCC_RES)
    ca, sa = math.cos(e['yaw']), math.sin(e['yaw'])
    U = (gx_ - e['x']) * ca - (gz_ - e['z']) * sa; V = (gx_ - e['x']) * sa + (gz_ - e['z']) * ca
    occ[(U > e['min'][0] - 3) & (U < e['max'][0] + 3) & (V > e['min'][2] - 3) & (V < e['max'][2] + 3)] = 255
    del gx_, gz_, U, V
del water_m
def footprint_cells(cx, cz, w, d, ang):
    """1 m cells under a w x d rectangle (w along the street) centred at cx, cz."""
    u = np.arange(-w / 2 + 0.5, w / 2, 1.0); v = np.arange(-d / 2 + 0.5, d / 2, 1.0)
    U, V = np.meshgrid(u, v); sa, ca = math.sin(ang), math.cos(ang)
    X = cx + U * sa + V * ca; Z = cz + U * ca - V * sa
    i = ((Z - AREA['z0']) / OCC_RES).astype(int); j = ((X - AREA['x0']) / OCC_RES).astype(int)
    ok = (i >= 0) & (i < NO) & (j >= 0) & (j < NO)
    return i[ok], j[ok], ok.all()
hwy_px = Image.new('L', (NA, NA), 0); hd = ImageDraw.Draw(hwy_px)
for r in R['roads']:
    if r['kind'] in ('hwy', 'ring'): hd.line([apx(p[0], p[2]) for p in r['pts']], fill=255, width=int(240 / AREA['spacing']))
hwy_px = np.asarray(hwy_px) > 0
def near_highway(x, z):
    j = int((x - AREA['x0']) / AREA['spacing']); i = int((z - AREA['z0']) / AREA['spacing'])
    return 0 <= i < NA and 0 <= j < NA and hwy_px[i, j]
town_m = np.clip(C['metro'].astype(np.float32) + C['colonial'].astype(np.float32) + C['mini'].astype(np.float32), 0, 1)
buildings = []; props = []; walkways = []
LAST_D = [0.0]                                                 # depth of the last building placed (m)
def try_place(mi, x0_, z0_, t_i, n_i, side, hw, back=0.0, max_dh=3.5, pad=False, sc=None):
    """Puts model `mi` on the block beside the street point (the middle of its front), front to the street (`back`
    metres behind the sidewalk for the back row of a block). Returns its width or 0. With pad=True (houses in the
    country) the ground under it is levelled into a terrace that blends into the hillside, so it may stand on
    steeper land."""
    path_, kit, mn, mx = MODELS[mi]
    if sc is None: sc = rng.uniform(0.96, 1.04)
    d = (mx[2] - mn[2]) * sc
    ang = math.atan2(t_i[0], t_i[1])                           # the street's heading
    off = hw + 2.8 + 0.3 + back + d / 2
    cx, cz = x0_ + n_i[0] * side * off, z0_ + n_i[1] * side * off
    return place_building(mi, cx, cz, ang, side, sc, max_dh, pad)
def place_building(mi, cx, cz, ang, side, sc, max_dh=3.5, pad=False, margin=0.0):
    """Puts model `mi` with its footprint centred at cx, cz, its sides along the heading `ang` and its front
    (+Z) towards the street on `side`. `margin` metres around it must be free too (a yard between houses).
    Returns its width or 0."""
    path_, kit, mn, mx = MODELS[mi]
    w = (mx[0] - mn[0]) * sc; d = (mx[2] - mn[2]) * sc
    yaw = ang + (math.pi / 2 if side > 0 else -math.pi / 2)    # the model's front (+Z) points to the road
    ci, cj, inside_all = footprint_cells(cx, cz, max(w - 1.2 + 2 * margin, 1.0), max(d - 1.2 + 2 * margin, 1.0), ang)
    if not inside_all or occ[ci, cj].any(): return 0.0
    ci, cj, _ = footprint_cells(cx, cz, w, d, ang)
    corners = [(cx + math.sin(ang) * a * w / 2 + math.cos(ang) * b * d / 2, cz + math.cos(ang) * a * w / 2 - math.sin(ang) * b * d / 2) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    hs = [float(terrain_h(*c)) for c in corners]
    if max(hs) - min(hs) > max_dh: return 0.0
    occ[ci, cj] = 200
    if pad:
        hs = [flatten_pad(cx, cz, w, d, ang, float(np.median(hs)))] * 4
    # the model's own centre may be off its origin: shift so the footprint is where we measured it
    mcx, mcz = (mn[0] + mx[0]) / 2 * sc, (mn[2] + mx[2]) / 2 * sc
    cy, sy = math.cos(yaw), math.sin(yaw)
    px = cx - (mcx * cy + mcz * sy); pz = cz - (-mcx * sy + mcz * cy)
    buildings.append([mi, round(px, 2), round(min(hs) - 0.25, 2), round(pz, 2), round(yaw, 4), round(sc, 3)])
    LAST_D[0] = d
    return w
# landmarks first: the church (and the kiosk, the market hall) on the streets closest to each town's centre
for city, kinds in LANDMARK.items():
    if city not in D['cities']: continue
    cxy = (D['cities'][city]['x'], D['cities'][city]['z'])
    if not inside(*cxy): continue
    spots = []
    for r in R['roads']:
        if r['kind'] not in TOWN or city_of(r) != city: continue
        P = np.array(r['pts'], np.float64)
        t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6); nrm = np.stack([-t[:, 1], t[:, 0]], 1)
        for i in range(0, len(P), 2):
            if inside(P[i][0], P[i][2]) and junction_dist(P[i][0], P[i][2]) > r['hw'] + 9.0:
                spots.append((math.hypot(P[i][0] - cxy[0], P[i][2] - cxy[1]), P[i][0], P[i][2], t[i], nrm[i], r['hw']))
    spots.sort(key=lambda s_: s_[0])
    for kind in kinds:
        pool = POOL.get(kind, [])
        if not pool: continue
        mi = pool[rng.integers(len(pool))]
        for d_, x_, z_, t_, n_, hw_ in spots[:400]:
            if try_place(mi, x_, z_, t_, n_, 1.0 if rng.random() < 0.5 else -1.0, hw_): break
for ri, r in enumerate(R['roads']):
    if r['kind'] not in TOWN: continue
    CUR_ROAD = ri
    P = np.array(r['pts'], np.float64)
    ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 3: continue
    hw = r['hw']
    city = city_of(r)
    cxy = (D['cities'][city]['x'], D['cities'][city]['z']) if city in D['cities'] else (1e9, 1e9)
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6); nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    jd = np.array([junction_dist(p[0], p[2]) for p in P])
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
    for side in (-1.0, 1.0):
        # the sidewalk's middle line, for people to walk on
        # (the middle line and the way out to the houses; finished at the end, once every prop stands where it goes)
        cur = []
        walk_ok = SIDEWALK_OK.get((ri, side), ok & (jd > hw + 5.0))       # where the sidewalk was laid
        for i in range(len(P)):
            if walk_ok[i]:
                x, z = P[i][0] + nrm[i][0] * side * (hw + SIDEWALK_W * 0.5), P[i][2] + nrm[i][1] * side * (hw + SIDEWALK_W * 0.5)
                cur.append((float(x), float(z), float(nrm[i][0] * side), float(nrm[i][1] * side)))
            elif len(cur) > 3: walkways.append(cur); cur = []
            else: cur = []
        if len(cur) > 3: walkways.append(cur)
        # street furniture along the sidewalk: classic lamps every ~32 m (alternating sides), street trees in the
        # residential streets, hydrants near the corners, now and then a utility box; cars parked at the curb
        face = lambda i: math.atan2(-nrm[i][0] * side, -nrm[i][1] * side)      # towards the road
        along_yaw = lambda i: math.atan2(t[i][0], t[i][1])
        cd = math.hypot(P[0][0] - (D['cities'].get(city_of(r), {'x': 1e9})['x']), P[0][2] - (D['cities'].get(city_of(r), {'z': 1e9})['z']))
        taken_s = []                                                   # where lamps and benches stand on this side
        s = rng.uniform(0, 20) + (0 if side > 0 else 16)
        while s < along[-1]:
            i = min(int(np.searchsorted(along, s)), len(P) - 1)
            if ok[i] and jd[i] > hw + 6:
                taken_s += [s, s + 5.0]
                o = hw + 0.45
                modern = r['kind'] == 'avenue' or city_of(r) == 'ciudad'      # tall modern lamps; classic ones in the towns
                prop('lamp_city' if modern and 'lamp_city' in PROPS else 'lamp', P[i][0] + nrm[i][0] * side * o, P[i][2] + nrm[i][1] * side * o, face(i))
                # a bench (with its bin) a few metres on, against the facades, in the busier streets
                if float(bilinear(town_m, P[i][0], P[i][2])) > 0.5 and rng.random() < 0.4:
                    j = min(int(np.searchsorted(along, s + 5.0)), len(P) - 1)
                    if ok[j] and jd[j] > hw + 6:
                        ob = hw + 2.35
                        bx, bz = P[j][0] + nrm[j][0] * side * ob, P[j][2] + nrm[j][1] * side * ob
                        prop('bench', bx, bz, face(j), 1.0)
                        prop('bin', bx + t[j][0] * 1.3, bz + t[j][1] * 1.3, face(j), 1.0)
            s += rng.uniform(28, 36) * 2
        # avenues: big planters with a tree along the sidewalk
        if r['kind'] == 'avenue' and 'planter_tree' in PROPS:
            s = rng.uniform(10, 30)
            while s < along[-1]:
                i = min(int(np.searchsorted(along, s)), len(P) - 1)
                if ok[i] and jd[i] > hw + 10:
                    o = hw + 1.7
                    prop('planter_tree', P[i][0] + nrm[i][0] * side * o, P[i][2] + nrm[i][1] * side * o, rng.uniform(0, 6.283), rng.uniform(0.55, 0.7))
                s += rng.uniform(22, 34)
        # road works now and then: cones, barriers and drums closing the outer lane for a stretch
        works = 'works' if 'works' in PROPS else 'barrier'           # cones and drums, or concrete barriers
        if works in PROPS and rng.random() < 0.06 and along[-1] > 80:
            s0 = rng.uniform(20, along[-1] - 40); n_w = int(rng.integers(4, 9))
            for q in range(n_w):
                i = min(int(np.searchsorted(along, s0 + q * (2.6 if works == 'works' else 1.6))), len(P) - 1)
                if not ok[i] or jd[i] < hw + 8: continue
                o = hw - 1.4 - (0.6 if q in (0, n_w - 1) and works == 'works' else 0.0)
                prop(works, P[i][0] + nrm[i][0] * side * o, P[i][2] + nrm[i][1] * side * o, math.atan2(t[i][0], t[i][1]) + rng.uniform(-0.3, 0.3), 1.0, 0.0)
        s = rng.uniform(6, 14)
        while s < along[-1]:
            i = min(int(np.searchsorted(along, s)), len(P) - 1)
            if ok[i] and jd[i] > hw + 8:
                roll = rng.random(); o = hw + 1.6
                x, z = P[i][0] + nrm[i][0] * side * o, P[i][2] + nrm[i][1] * side * o
                if 0.5 <= roll < 0.54: prop('utility', P[i][0] + nrm[i][0] * side * (hw + 2.1), P[i][2] + nrm[i][1] * side * (hw + 2.1), face(i) + math.pi)
                elif 0.54 <= roll < 0.8 and r['kind'] != 'avenue':
                    oc = hw - 1.25                                             # parked at the curb, along the street
                    prop('car', P[i][0] + nrm[i][0] * side * oc, P[i][2] + nrm[i][1] * side * oc, along_yaw(i) + (0 if side > 0 else math.pi), 1.0, 0.0)
            s += rng.uniform(14, 24)
        # street trees: one row along the curb, evenly spaced, in the residential streets of the pueblos and the
        # outer barrios of San Lucero (its colonial centre has none, like the real ones); not at the corners, by a
        # lamp or a bench. They are plants of the vegetation (impostors far away, wind, trunks the car hits).
        if r['kind'] in ('street', 'calle') and city != 'ciudad':
            step = rng.uniform(*STREET_TREE_STEP); kind_t = 'fig' if rng.random() < 0.6 else 'broadleaf'
            s = rng.uniform(3.0, step)
            while s < along[-1]:
                i = min(int(np.searchsorted(along, s)), len(P) - 1)
                cd_ = math.hypot(P[i][0] - cxy[0], P[i][2] - cxy[1])
                if ok[i] and jd[i] > hw + 9 and not (city == 'san_lucero' and cd_ < 240) and float(bilinear(town_m, P[i][0], P[i][2])) > 0.2 \
                        and all(abs(s - q) > 3.5 for q in taken_s):
                    o = hw + 0.75; x, z = P[i][0] + nrm[i][0] * side * o, P[i][2] + nrm[i][1] * side * o
                    if not on_other_road(x, z):
                        STREET_TREES.append((kind_t, x, z, rng.uniform(0.85, 1.1) if kind_t == 'fig' else rng.uniform(0.55, 0.68)))
                s += step
        for end_i in (0, len(P) - 1):                                     # a hydrant near each corner
            j = int(np.searchsorted(along, along[end_i] + (12 if end_i == 0 else -12))); j = min(max(j, 0), len(P) - 1)
            if ok[j] and rng.random() < 0.35 and jd[j] > hw + 5:
                o = hw + 0.6
                prop('hydrant', P[j][0] + nrm[j][0] * side * o, P[j][2] + nrm[j][1] * side * o, face(j))
        # buildings, front on the sidewalk, one beside the other like a real street: each stands on its own stretch
        # of the street (the middle of its front there), so the fronts follow the sidewalk line with no overlaps and
        # no random gaps; never the same model twice in a row. Where a model does not fit (the ground, a corner),
        # narrower ones are tried before the stretch is left empty. In the busier blocks some get a building right
        # behind them, parallel, so the block fills in rows instead of houses scattered at random angles.
        s = rng.uniform(0, 2); last = -1
        while s < along[-1]:
            i = min(int(np.searchsorted(along, s)), len(P) - 1)
            if not ok[i] or jd[i] < hw + CORNER_CLEAR: s += 1.5; continue
            x0_, z0_ = P[i][0], P[i][2]
            townness = float(bilinear(town_m, x0_, z0_))
            if townness < 0.3 and rng.random() < 0.35: s += 8.0; continue
            centre_d = math.hypot(x0_ - cxy[0], z0_ - cxy[1])
            target_h = None
            if city == 'ciudad' and REFH is not None:
                # what the reference city has here: towers, mid-rise blocks, low city buildings or houses
                th = ref_height(x0_, z0_, nrm[i][0], nrm[i][1], side, hw)
                if th >= 55: place, target_h = 'ref_tower', th
                elif th >= 22: place, target_h = 'ref_mid', th
                elif th >= 9: place, target_h = 'ref_low', th
                else: place, target_h = 'ref_house', 8.0
            elif city == 'ciudad':
                place = 'ciudad_hwy' if near_highway(x0_, z0_) and townness < 0.6 else ('ciudad_main' if r['kind'] in ('avenue', 'calle') else 'ciudad_side')
            elif city == 'san_lucero':
                place = 'colonial_centre' if centre_d < 240 else 'colonial_out'
            else:
                place = 'pueblo'
            mix, gap = MIX[place]
            placed = 0.0; c = i
            for attempt in range(10):                         # a model that does not fit: another, then narrower ones
                kind_pick = pick_kind(mix)
                if kind_pick == 'palace' and (centre_d > PALACE_NEAR or PALACES.get(city, 0) >= PALACE_MAX): kind_pick = 'colonial'
                if kind_pick == 'palace' and attempt >= 6: continue
                mi = pick_model(kind_pick, x0_, z0_, target_h) if attempt < 6 else narrow_model(kind_pick, x0_, z0_, attempt - 6)
                if mi is None or mi == last: continue
                sc = rng.uniform(0.96, 1.04); w_ = (MODELS[mi][3][0] - MODELS[mi][2][0]) * sc
                if s + w_ > along[-1]: continue
                c = min(int(np.searchsorted(along, s + w_ / 2)), len(P) - 1)
                if not ok[c]: continue
                placed = try_place(mi, P[c][0], P[c][2], t[c], nrm[c], side, hw, sc=sc)
                if placed:
                    USE[mi] = USE.get(mi, 0) + 1
                    if MODELS[mi][1] == 'palace': PALACES[city] = PALACES.get(city, 0) + 1
                    break
            if not placed: s += 1.0; continue
            front_d = LAST_D[0]
            x0_, z0_ = P[c][0], P[c][2]
            # now and then something in front of the door: a planter, a potted plant, bags or crates by a shop
            kind_ = MODELS[mi][1]
            front_ = math.atan2(-nrm[c][0] * side, -nrm[c][1] * side)            # facing the road
            at_ = lambda o, a: (x0_ + nrm[c][0] * side * o + t[c][0] * a, z0_ + nrm[c][1] * side * o + t[c][1] * a)
            life = rng.random()
            if kind_ in ('centro', 'colonial', 'palace') and centre_d < 260 and life < 0.16 and 'cafe' in PROPS and placed > 6:
                for q in range(int(rng.integers(1, 3))):                       # a cafe's tables along the facade
                    prop('cafe', *at_(hw + 2.15, (q - 0.5) * 2.3 + rng.uniform(-0.3, 0.3)), math.atan2(t[c][0], t[c][1]) + rng.uniform(-0.15, 0.15))
            elif kind_ in ('house', 'colonial') and place in ('pueblo', 'colonial_out') and life < 0.14 and 'chair' in PROPS:
                for q in range(int(rng.integers(1, 3))):                       # plastic chairs by the door, to sit and watch the street
                    prop('chair', *at_(hw + 2.3, rng.uniform(-0.3, 0.3) * placed + q * 0.8), front_ + rng.uniform(-0.5, 0.5))
            elif kind_ in ('centro', 'colonial', 'palace') and (centre_d < SHOP_NEAR or city == 'ciudad') and life < LIFE_SHOP and placed > 4:
                doorstep(SHOP_SCENES, at_, hw, placed, front_, t[c])
            elif kind_ in ('centro', 'colonial', 'house') and life < LIFE_HOME:
                doorstep(HOME_SCENES, at_, hw, placed, front_, t[c])
            # the back rows: buildings right behind this one, parallel to it, no wider than it by much (a third row
            # only in the densest blocks), so the block fills in rows instead of houses scattered at random angles
            depth, prev = front_d, mi
            rear_mix = {k: v for k, v in mix.items() if k != 'palace'}
            for row in range(2 if townness >= REAR_THIRD else 1):
                if townness < REAR_TOWN or rng.random() >= REAR_SHARE: break
                put = False
                for attempt in range(5):
                    mi2 = pick_model(pick_kind(rear_mix), x0_, z0_) if attempt < 3 else narrow_model(pick_kind(rear_mix), x0_, z0_, attempt - 3)
                    if mi2 is None or mi2 == prev: continue
                    sc2 = rng.uniform(0.96, 1.04)
                    if (MODELS[mi2][3][0] - MODELS[mi2][2][0]) * sc2 > placed + 1.5: continue
                    if try_place(mi2, x0_, z0_, t[c], nrm[c], side, hw, back=depth + rng.uniform(0.5, 1.5), sc=sc2):
                        USE[mi2] = USE.get(mi2, 0) + 1; depth += LAST_D[0] + 1.0; prev = mi2; put = True; break
                if not put: break
            last = mi
            s += placed + rng.uniform(*gap) + max(0.0, 0.55 - townness) * EDGE_GAP
CUR_ROAD = -1
# the plazas: jacarandas and benches (each with a bin) around each town's centre, where the ground is free
for k, c in D['cities'].items():
    if not inside(c['x'], c['z']): continue
    for ring_r, count in ((26.0, 10), (40.0, 14)):
        for q in range(count):
            a = q / count * 2 * math.pi + rng.uniform(-0.1, 0.1)
            x, z = c['x'] + math.cos(a) * ring_r, c['z'] + math.sin(a) * ring_r
            ci, cj = int((z - AREA['z0']) / OCC_RES), int((x - AREA['x0']) / OCC_RES)
            if not (0 <= ci < NO and 0 <= cj < NO) or occ[max(ci - 3, 0):ci + 4, max(cj - 3, 0):cj + 4].any(): continue
            occ[max(ci - 3, 0):ci + 4, max(cj - 3, 0):cj + 4] = 150
            if q % 2 == 0:
                if ring_r > 30: prop('tree_plaza', x, z, rng.uniform(0, 6.283), rng.uniform(0.55, 0.75), 0.0)
                else: prop('planter_tree' if 'planter_tree' in PROPS and q % 4 == 0 else 'tree', x, z, rng.uniform(0, 6.283), 0.6 if q % 4 == 0 else 1.0, 0.0)
            else:
                yaw = math.atan2(c['x'] - x, c['z'] - z)                         # benches face the middle of the plaza
                prop('bench', x, z, yaw, 1.0, 0.0); prop('bin', x + math.cos(a + 1.57) * 1.4, z + math.sin(a + 1.57) * 1.4, yaw, 1.0, 0.0)
    # an outer ring with street food carts and picnic tables, where the ground is free
    for q in range(8):
        a = q / 8 * 2 * math.pi + rng.uniform(-0.2, 0.2)
        x, z = c['x'] + math.cos(a) * 52.0, c['z'] + math.sin(a) * 52.0
        ci, cj = int((z - AREA['z0']) / OCC_RES), int((x - AREA['x0']) / OCC_RES)
        if not (0 <= ci < NO and 0 <= cj < NO) or occ[max(ci - 3, 0):ci + 4, max(cj - 3, 0):cj + 4].any(): continue
        occ[max(ci - 3, 0):ci + 4, max(cj - 3, 0):cj + 4] = 150
        role = 'cart' if q % 2 == 0 else 'picnic'
        if role in PROPS: prop(role, x, z, math.atan2(c['x'] - x, c['z'] - z) + (0.0 if role == 'cart' else rng.uniform(0, 3.14)), 1.0, 0.0)
n_front = len(buildings)
log('town buildings (front and back rows)', n_front)
log('props', {k: sum(1 for p_ in props if MODELS[p_[0]][1] == 'prop_' + k) for k in PROPS})
# ---------------------------------------------------------------- life in the towns: corners, empty lots, yards
# The street corners get a small scene on the sidewalk (a bench with its bin, a food cart under an umbrella with
# plastic chairs, a phone, pots, an ALTO sign); the empty lots of the blocks get houses, front to the nearest
# street like their neighbours; the yards behind the houses get what people keep there (water drums, a table
# with chairs, a wheelbarrow and cinder blocks, a tinaco, pots, a bike, a car). Everything lines up with the
# nearest street, so the blocks stay tidy.
from scipy.ndimage import distance_transform_edt
from scipy.spatial import cKDTree
CORNER_SHARE = 0.75                # share of the town corners with a scene
LOT_R = 4.5                        # metres of free ground all around (a disc) where a house may go
LOT_MARGIN = 0.8                   # metres kept free around a new house (its yard)
LOT_SHARE = 0.85                   # share of the empty lots that get a house
PLAZA_KEEP = 75.0                  # metres around each town's centre kept open (the plaza)
YARD_STEP = 6.5                    # metres between yard scenes (a jittered grid)
YARD_SHARE = 0.75                  # share of the yard spots with a scene (times the town mask)
YARD_NEAR = 9.0                    # a yard is at most this far from a house
SIGNAL_TOWN = 0.5                  # town mask above which a crossing of four or more streets may get traffic lights
SIGNAL_SHARE = 0.35                # share of those crossings with traffic lights
SIGNAL_ARM = 0.4                   # share of them with a curved arm over the street (the others: a pole at the corner)
CORNER_SCENES = [                  # (weight, [(role, across, back from the corner, turn)]); turn 0 faces the crossing
    (4, [('bench', 0.0, 0.3, 0), ('bin', 1.4, 0.3, 0), ('planter', -1.5, 0.4, 0)]),
    (3, [('vendor', 0.0, 0.9, 1), ('umbrella', 2.2, 1.0, 0), ('chair', 1.7, 2.3, 2), ('chair', 2.8, 2.1, 2)]),
    (2, [('phone', 0.0, 0.2, 0), ('bin', 1.1, 0.2, 0), ('pot', -1.0, 0.5, 0)]),
    (2, [('pot', -0.7, 0.3, 0), ('pot', 0.7, 0.3, 0), ('bench', 0.0, 1.3, 0)]),
    (1, [('dumpster', 0.0, 1.1, 1)]),
    (1, [('busstop', 0.0, 1.0, 0)]),
]
YARD_SCENES = [                    # (weight, minimum free radius, [(role, across, along)]) in the frame of the nearest street
    (3, 1.2, [('barrel', 0.0, 0.0), ('barrel', 0.0, 0.75), ('yard', 0.7, 0.3)]),
    (3, 1.8, [('table', 0.0, 0.0), ('seat', -0.85, 0.0), ('seat', 0.85, 0.1), ('chair', 0.0, 0.9)]),
    (2, 1.8, [('yard_big', 0.0, 0.0), ('yard', 1.3, 0.2), ('yard', 1.4, -0.6), ('yard', -1.2, 0.5)]),
    (2, 1.2, [('tinaco', 0.0, 0.0)]),
    (2, 1.2, [('pot', 0.0, 0.0), ('pot', 0.6, 0.15), ('pot', -0.55, 0.25), ('planter', 0.0, 0.9)]),
    (1, 1.5, [('yard', 0.0, 0.0), ('yard', 0.6, 0.3), ('clutter', -0.5, 0.2), ('clutter', 0.2, 0.8)]),
    (1, 2.8, [('car', 0.0, 0.0)]),
    (1, 1.0, [('bike', 0.0, 0.0)]),
    (1, 1.5, [('moto', 0.0, 0.0), ('yard', 0.9, 0.3)]),
]
def free_cell(x, z, r=0):
    i = int((z - AREA['z0']) / OCC_RES); j = int((x - AREA['x0']) / OCC_RES)
    if not (r <= i < NO - r and r <= j < NO - r): return False
    return not occ[i - r:i + r + 1, j - r:j + r + 1].any()
def take_cell(x, z, r=1, v=120):
    i = int((z - AREA['z0']) / OCC_RES); j = int((x - AREA['x0']) / OCC_RES)
    occ[max(i - r, 0):i + r + 1, max(j - r, 0):j + r + 1] = np.maximum(occ[max(i - r, 0):i + r + 1, max(j - r, 0):j + r + 1], v)
def near_centre(x, z):
    return min(math.hypot(x - c['x'], z - c['z']) for c in D['cities'].values()) < PLAZA_KEEP
n_b, n_p = len(buildings), len(props)
# the streets of the towns: nearest point, heading and half width for any place in a block
_rp, _rt, _rh, _rc = [], [], [], []
for r in R['roads']:
    if r['kind'] not in TOWN: continue
    P = np.array(r['pts'], np.float64)[:, [0, 2]]
    if len(P) < 2: continue
    t_ = np.gradient(P, axis=0); t_ /= np.maximum(np.linalg.norm(t_, axis=1, keepdims=True), 1e-6)
    _rp.append(P); _rt.append(t_); _rh.append(np.full(len(P), r['hw'])); _rc += [city_of(r)] * len(P)
RP = np.vstack(_rp); RT = np.vstack(_rt); RH = np.concatenate(_rh); RTREE = cKDTree(RP)
def street_frame(x, z):
    """(heading, side, distance to the street's middle, half width, city) of the nearest town street."""
    d_, k = RTREE.query([x, z]); t_ = RT[k]; n_ = (-t_[1], t_[0])
    side = 1.0 if (x - RP[k][0]) * n_[0] + (z - RP[k][1]) * n_[1] >= 0 else -1.0
    return math.atan2(t_[0], t_[1]), side, float(d_), float(RH[k]), _rc[k]
# corners (and the traffic lights of the busier crossings: on two opposite corners, at the curb)
CUR_ROAD = -1
n_corner = 0; n_lights = 0; CSTAT = collections.Counter()
def taken(px, pz):                                         # a house, a plaza or another scene (the sidewalk is fine)
    i_, j_ = int((pz - AREA['z0']) / OCC_RES), int((px - AREA['x0']) / OCC_RES)
    return not (0 <= i_ < NO and 0 <= j_ < NO) or occ[i_, j_] in (200, 150, 120)
for ni, (x, z) in enumerate(NODES):
    if DEG[ni] < 3 or not inside(x, z): continue
    town_ = float(bilinear(town_m, x, z))
    if town_ < 0.3: continue
    signal = DEG[ni] >= 4 and town_ > SIGNAL_TOWN and rng.random() < SIGNAL_SHARE
    scenes = rng.random() <= CORNER_SHARE
    if not (signal or scenes): continue
    arms = []
    for e in R['graph']['edges']:
        if ni not in (e[0], e[1]): continue
        r = R['roads'][e[2]]
        if r['kind'] not in TOWN: continue
        P = r['pts']; i0, i1 = (e[3], e[4]) if e[0] == ni else (e[4], e[3])
        k = i0 + (4 if i1 > i0 else -4); k = min(max(k, 0), len(P) - 1)
        dx, dz = P[k][0] - P[i0][0], P[k][2] - P[i0][2]; L = math.hypot(dx, dz)
        if L > 1.0: arms.append((math.atan2(dz, dx), dx / L, dz / L, r['hw']))
    CSTAT['crossings'] += 1
    if len(arms) < 2: CSTAT['no arms'] += 1; continue
    arms.sort()
    corners = []                                               # (spot x, z, bisector x, z, distance, first arm)
    for q in range(len(arms)):
        a1, a2 = arms[q], arms[(q + 1) % len(arms)]
        th = (a2[0] - a1[0]) % (2 * math.pi)
        if not (math.radians(40) < th < math.radians(170)): CSTAT['angle'] += 1; continue
        bx, bz = a1[1] + a2[1], a1[2] + a2[2]; bl = math.hypot(bx, bz); bx, bz = bx / bl, bz / bl
        base_d = (max(a1[3], a2[3]) + 1.9) / max(math.sin(th / 2), 0.35)
        for dist in (base_d, base_d + 1.2, base_d + 2.4):      # the first spot on the sidewalk, off every road
            dist = min(max(dist, 5.0), 24.0); ox, oz = x + bx * dist, z + bz * dist
            if inside(ox, oz) and not on_other_road(ox, oz): break
        else: CSTAT['on a road'] += 1; continue
        corners.append((ox, oz, bx, bz, dist, a1))
    if signal and len(corners) >= 2:
        far = max(((c1, c2) for i, c1 in enumerate(corners) for c2 in corners[i + 1:]), key=lambda cc: math.hypot(cc[0][0] - cc[1][0], cc[0][1] - cc[1][1]))
        # one kind per crossing, and one colour: the two corners face the cars of the same street, both ways
        trng = np.random.default_rng(1000003 + ni)               # its own dice: the main sequence (houses, yards...) stays
        arm = trng.random() < SIGNAL_ARM
        tl = PROP_ID.get('traffic_light_%s_%s' % ('arm' if arm else 'pole', 'green' if trng.random() < 0.5 else 'red'))
        for ox, oz, bx, bz, dist, a1 in far:
            lx, lz = x + bx * (dist - 1.1), z + bz * (dist - 1.1)
            if tl is None or on_other_road(lx, lz) or taken(lx, lz): continue
            # which cars it is for: the corner is past the crossing on their right (a pole, as usual) or on their
            # left (the arm then reaches over the street they drive into). The lamps face +Z, the arm +X.
            side = -1.0 if arm else 1.0
            best = None
            for _, ux, uz, _hw in arms:                    # u: along the arm, away from the crossing
                rx_, rz_ = uz, -ux                         # the right of a driver coming in (driving along -u)
                wx, wz = -ux + side * rx_, -uz + side * rz_
                score = (bx * wx + bz * wz) / math.hypot(wx, wz)
                if best is None or score > best[0]: best = (score, ux, uz)
            props.append([tl, round(lx, 2), round(ground_at(lx, lz), 2), round(lz, 2), round(math.atan2(best[1], best[2]), 3), 1.0])
            take_cell(lx, lz, 1); n_lights += 1
    if not scenes: continue
    for ox, oz, bx, bz, dist, a1 in corners:
        rx, rz = -bz, bx                                       # across the corner
        face = math.atan2(-bx, -bz)                            # towards the crossing
        spots = [(role, ox + rx * u + bx * v, oz + rz * u + bz * v, turn) for role, u, v, turn in pick_scene(CORNER_SCENES) if role in PROPS]
        spots = [sp for sp in spots if not taken(sp[1], sp[2])]
        put = []
        for role, px, pz, turn in spots:
            yaw = face if turn == 0 else (math.atan2(rx, rz) if turn == 1 else face + rng.uniform(-1.2, 1.2))
            if prop(role, px, pz, yaw, 1.0, align=(turn == 1)) is not None: put.append((px, pz))
        for px, pz in put: take_cell(px, pz, 1)
        if 'sign' in PROPS and not signal and rng.random() < 0.5:  # an ALTO sign at the curb of the smaller street
            sx, sz = x + bx * (dist - 1.6), z + bz * (dist - 1.6)
            if not on_other_road(sx, sz) and not taken(sx, sz): prop('sign', sx, sz, math.atan2(a1[1], a1[2]), 1.0)
        n_corner += len(put) > 0; CSTAT['with a scene' if put else 'nothing fit'] += 1
log('traffic lights', n_lights)
log('town corners with a scene', n_corner, dict(CSTAT))
# empty lots: houses, front to the nearest street
def free_radius():
    b2 = occ.reshape(NO // 2, 2, NO // 2, 2).max(axis=(1, 3)) > 0
    return distance_transform_edt(~b2).astype(np.float32) * 2.0
FR = free_radius()
ii, jj = np.nonzero(FR >= LOT_R)
cx_all = AREA['x0'] + (jj + 0.5) * 2.0; cz_all = AREA['z0'] + (ii + 0.5) * 2.0
twn_all = bilinear(town_m, cx_all, cz_all)
sel = twn_all > 0.35
cx_all, cz_all, fr_all = cx_all[sel], cz_all[sel], FR[ii[sel], jj[sel]]
order = rng.permutation(len(cx_all))
seen = set(); n_lot = 0
for k in order:
    x, z = float(cx_all[k]), float(cz_all[k])
    key = (int(x // 6), int(z // 6))
    if key in seen: continue
    seen.add(key)
    if not inside(x, z) or near_centre(x, z) or rng.random() > LOT_SHARE: continue
    ang, side, dd, hw_, city = street_frame(x, z)
    if city == 'ciudad': continue                              # the city blocks follow the reference city's layout
    cd = min(math.hypot(x - c['x'], z - c['z']) for c in D['cities'].values())
    place = 'colonial_out' if city == 'san_lucero' else 'pueblo'
    mix = {k_: v_ for k_, v_ in MIX[place][0].items() if k_ != 'palace'}
    for attempt in range(6):
        kind_pick = pick_kind(mix)
        mi = pick_model(kind_pick, x, z) if attempt < 3 else narrow_model(kind_pick, x, z, attempt - 3)
        if mi is None: continue
        if place_building(mi, x, z, ang, side, rng.uniform(0.96, 1.04), 3.0, False, LOT_MARGIN):
            USE[mi] = USE.get(mi, 0) + 1; n_lot += 1; break
log('houses on empty lots', n_lot)
# yards: small scenes behind and beside the houses
FR = free_radius()
bocc = (occ.reshape(NO // 2, 2, NO // 2, 2) == 200).any(axis=(1, 3))
BD = distance_transform_edt(~bocc).astype(np.float32) * 2.0        # metres to the nearest house
n_yard = 0
for gz in np.arange(AREA['z0'] + 3, AREA['z0'] + AREA['size'] - 3, YARD_STEP):
    for gx in np.arange(AREA['x0'] + 3, AREA['x0'] + AREA['size'] - 3, YARD_STEP):
        x, z = gx + rng.uniform(-2.2, 2.2), gz + rng.uniform(-2.2, 2.2)
        i2, j2 = int((z - AREA['z0']) / 2.0), int((x - AREA['x0']) / 2.0)
        if not (0 <= i2 < NO // 2 and 0 <= j2 < NO // 2) or FR[i2, j2] < 1.0 or BD[i2, j2] > YARD_NEAR: continue
        tw = float(bilinear(town_m, x, z))
        if tw < 0.3 or rng.random() > YARD_SHARE * min(1.0, tw + 0.2) or not inside(x, z) or near_centre(x, z): continue
        w_ = np.array([s_[0] for s_ in YARD_SCENES], float)
        _, need, items = YARD_SCENES[rng.choice(len(YARD_SCENES), p=w_ / w_.sum())]
        if FR[i2, j2] < need: continue
        ang, side, dd, hw_, city = street_frame(x, z)
        if dd < hw_ + 3.5: continue                                       # not on the sidewalk
        ux, uz = math.cos(ang), -math.sin(ang)                            # across the street's heading
        tx_, tz_ = math.sin(ang), math.cos(ang)                           # along it
        spots = [(role, x + ux * u + tx_ * v, z + uz * u + tz_ * v) for role, u, v in items if role in PROPS]
        spots = [sp for sp in spots if free_cell(sp[1], sp[2])]          # checked before any of them takes its ground
        put = []
        for role, px, pz in spots:
            yaw = ang + rng.choice([0.0, math.pi / 2, math.pi, -math.pi / 2]) + rng.uniform(-0.15, 0.15)
            if prop(role, px, pz, yaw, 1.0) is not None: put.append((role, px, pz))
        for role, px, pz in put: take_cell(px, pz, 2 if role in ('car', 'tinaco', 'yard_big', 'table') else 1)
        n_yard += len(put) > 0
log('yard scenes', n_yard)
log('life in the towns: buildings', len(buildings) - n_b, 'props', len(props) - n_p)
log('props left out where they cannot stand', dict(STEP_REJ))
# ---------------------------------------------------------------- the countryside: farms and houses along the roads
# Every few hundred metres along the roads and dirt tracks outside the towns, now and then a ranch: a house (or the
# hacienda) back from the road, a second building beside it, a pickup or two and some clutter by the door. More of
# them by the fields, fewer up in the woods. On a hillside the house stands on a terrace cut into the slope.
n_b0, n_p0 = len(buildings), len(props)
HA_BEFORE_RANCH = HA.copy()                                      # the terraces change the ground under what is already there
from scipy.ndimage import distance_transform_edt
ROAD_D = (distance_transform_edt(~carve) * AREA['spacing']).astype(np.float32)   # metres to the nearest road mesh
PAD = np.zeros((NA, NA), bool)
def flatten_pad(cx, cz, w, d, ang, y):
    """Levels the ground to y under a w x d footprint (2 m yard around it) and blends it back into the slope
    over 10 m: a terrace cut into the hill. Never touches the roads (the blend fades out 3-8 m from them)."""
    rr = max(w, d) / 2 + 14.0
    j0, j1 = max(int((cx - rr - AREA['x0']) / AREA['spacing']), 0), min(int((cx + rr - AREA['x0']) / AREA['spacing']) + 1, NA - 1)
    i0, i1 = max(int((cz - rr - AREA['z0']) / AREA['spacing']), 0), min(int((cz + rr - AREA['z0']) / AREA['spacing']) + 1, NA - 1)
    sub = (slice(i0, i1 + 1), slice(j0, j1 + 1))
    X_, Z_ = XA[sub] - cx, ZA[sub] - cz; sa, ca = math.sin(ang), math.cos(ang)
    U = np.abs(X_ * sa + Z_ * ca) - w / 2 - 2.0; V = np.abs(X_ * ca - Z_ * sa) - d / 2 - 2.0
    e = np.hypot(np.maximum(U, 0), np.maximum(V, 0))
    x_ = np.clip(e / 10.0, 0, 1); wgt = (1 - x_ * x_ * (3 - 2 * x_)) * np.clip((ROAD_D[sub] - 3.0) / 5.0, 0, 1)
    HA[sub] += (y - HA[sub]) * wgt
    PAD[sub] |= (e <= 0) & (wgt > 0.99)
    return y
RURAL_MIX = {'house': 0.75, 'hacienda': 0.25}
RANCH_STEP = (170.0, 420.0)        # metres along a country road from one ranch to the next (before: 280-650)
RANCH_SKIP = (120.0, 260.0)        # and past a stretch left empty (before: 200-400)
farm_m = np.clip(C['farmland'].astype(np.float32) + C['farm'].astype(np.float32), 0, 1)
forest_f = C['forest'].astype(np.float32)
n_farms = 0
for r in R['roads']:
    if r['kind'] not in ('road', 'dirt'): continue
    P = np.array(r['pts'], np.float64)
    ok = np.array([inside(p[0], p[2]) for p in P])
    if ok.sum() < 10: continue
    hw = r['hw']
    t = np.gradient(P[:, [0, 2]], axis=0); t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6); nrm = np.stack([-t[:, 1], t[:, 0]], 1)
    along = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))])
    jd = np.array([junction_dist(p[0], p[2]) for p in P])
    s = rng.uniform(60, 300)
    while s < along[-1] - 30:
        i = min(int(np.searchsorted(along, s)), len(P) - 1)
        x0_, z0_ = P[i][0], P[i][2]
        if not ok[i] or jd[i] < hw + 25 or float(bilinear(town_m, x0_, z0_)) > 0.15:
            s += 40.0; continue
        fm = float(bilinear(farm_m, x0_, z0_)); fo = float(bilinear(forest_f, x0_, z0_))
        if rng.random() > 0.85 + 0.15 * fm - 0.25 * fo:             # more ranches by the fields, fewer in the woods
            s += rng.uniform(RANCH_SKIP[0], RANCH_SKIP[1]); continue
        placed = 0.0
        for attempt in range(8):                                    # both sides, near and farther back
            side = 1.0 if (attempt + n_farms) % 2 else -1.0
            back = rng.uniform(5.0, 9.0) if attempt < 4 else rng.uniform(10.0, 18.0)
            mi = pick_model(pick_kind(RURAL_MIX), x0_, z0_)
            placed = try_place(mi, x0_, z0_, t[i], nrm[i], side, hw - 2.0, back=back, max_dh=7.0, pad=True)
            if placed: USE[mi] = USE.get(mi, 0) + 1; break
        if placed:
            n_farms += 1
            # a second building beside the first (a shed, the family's other house), a pickup, crates by the door
            j = min(int(np.searchsorted(along, s + placed / 2 + rng.uniform(8, 14))), len(P) - 1)
            if ok[j] and rng.random() < 0.7:
                for attempt in range(4):
                    mi2 = pick_model('house', P[j][0], P[j][2])
                    if try_place(mi2, P[j][0], P[j][2], t[j], nrm[j], side, hw - 2.0, back=back + rng.uniform(2, 8), max_dh=7.0, pad=True): break
            face_ = math.atan2(t[i][0], t[i][1])
            o = hw + 1.0 + back * 0.5
            x, z = x0_ + nrm[i][0] * side * o - t[i][0] * (placed / 2 + 3), z0_ + nrm[i][1] * side * o - t[i][1] * (placed / 2 + 3)
            ci, cj = int((z - AREA['z0']) / OCC_RES), int((x - AREA['x0']) / OCC_RES)
            if 0 <= ci < NO and 0 <= cj < NO and not occ[max(ci - 2, 0):ci + 3, max(cj - 2, 0):cj + 3].any():
                prop('car', x, z, face_ + rng.uniform(-0.4, 0.4), 1.0, 0.0); occ[max(ci - 3, 0):ci + 4, max(cj - 3, 0):cj + 4] = 150
            for q in range(int(rng.integers(1, 4))):
                x, z = x0_ + nrm[i][0] * side * (o + rng.uniform(-2, 2)) + t[i][0] * rng.uniform(-6, 6), z0_ + nrm[i][1] * side * (o + rng.uniform(-2, 2)) + t[i][1] * rng.uniform(-6, 6)
                ci, cj = int((z - AREA['z0']) / OCC_RES), int((x - AREA['x0']) / OCC_RES)
                if 0 <= ci < NO and 0 <= cj < NO and not occ[ci, cj]:
                    prop(['clutter', 'pot', 'chair'][q % 3], x, z, rng.uniform(0, 6.283), 1.0, 0.0)
            s += placed + rng.uniform(RANCH_STEP[0], RANCH_STEP[1])
        else:
            s += 25.0
log('ranches along the country roads', n_farms, 'buildings', len(buildings) - n_b0, 'props', len(props) - n_p0)
# what stood on ground that a terrace then levelled goes down (or up) with it; things on roads and sidewalks stay
_dHA = HA - HA_BEFORE_RANCH; n_moved = 0
def _ground_change(x, z):
    fx = min(max((x - AREA['x0']) / AREA['spacing'], 0.0), NA - 1.0001); fz = min(max((z - AREA['z0']) / AREA['spacing'], 0.0), NA - 1.0001)
    ix, iz = int(fx), int(fz); tx, tz = fx - ix, fz - iz
    return float((_dHA[iz, ix] * (1 - tx) + _dHA[iz, ix + 1] * tx) * (1 - tz) + (_dHA[iz + 1, ix] * (1 - tx) + _dHA[iz + 1, ix + 1] * tx) * tz)
for lst, n0 in ((props, n_p0), (buildings, n_b0)):
    for e in lst[:n0]:
        dy = _ground_change(e[1], e[3])
        if abs(dy) > 0.01 and (lst is buildings or mesh_top(e[1], e[3]) is None):
            e[2] = round(e[2] + dy, 2); n_moved += 1
log('moved with the ranch terraces', n_moved)
# the terraces into the heightmap and the yards painted as packed earth
game_ground().astype('<f4').tofile(os.path.join(OUT, 'height_a.bin'))
ctrl[PAD] = (np.uint32(TID['dry']) << 27) | (np.uint32(TID['dry']) << 22)
ctrl.astype('<u4').tofile(os.path.join(OUT, 'control_a.bin'))
log('ranch terraces', int(PAD.sum() * AREA['spacing'] ** 2), 'm2')

# ---------------------------------------------------------------- vegetation by biome
# Real plants from Sketchfab (CC BY, assets/models/vegetation/library.json), placed by the same masks that paint
# the ground and the map: pine and fir woods up the volcano and the hills (oaks and broadleaf trees mixed in
# lower down), groves and lone trees in the open land with dry scrub (yuccas, columnar cacti, wild magueys),
# magueys in rows in some of the fields, willows by the lake, palms by the sea, fig trees and palms in the town
# yards. Never on roads, shoulders, sidewalks, buildings, plazas or water (the occupancy map, 3 m clear), never
# on cliffs or snow. Written to veg_a.bin: float32 records (plant, x, y, z, yaw, scale).
from scipy.ndimage import maximum_filter, gaussian_filter, distance_transform_edt
WOODS_MORE = 1.2                   # tree density x this in the woods (before: 1)
OPEN_MORE = 1.4                    # and in the open land and by the fields
YARD_DENS = (0.06, 0.13)           # plants per 5 m cell in the town yards: near a street, deep in a block (before: 0.035)
VEG = json.load(open(os.path.join(ROOT, 'assets', 'models', 'vegetation', 'library.json')))
VNAMES = [p['name'] for p in VEG['plants']]; VID = {n: i for i, n in enumerate(VNAMES)}
vrng = np.random.default_rng(77)
free = ~maximum_filter(occ > 0, size=7)                                  # 3 m clear of everything taken
GS = 5.0
NV = int(AREA['size'] / GS)
VX, VZ = np.meshgrid(AREA['x0'] + (np.arange(NV) + 0.5) * GS, AREA['z0'] + (np.arange(NV) + 0.5) * GS)
VX = VX + vrng.uniform(-2.3, 2.3, VX.shape); VZ = VZ + vrng.uniform(-2.3, 2.3, VZ.shape)
ia = np.clip(((VZ - AREA['z0']) / AREA['spacing']).astype(int), 0, NA - 1); ja = np.clip(((VX - AREA['x0']) / AREA['spacing']).astype(int), 0, NA - 1)
oi = np.clip(((VZ - AREA['z0']) / OCC_RES).astype(int), 0, NO - 1); oj = np.clip(((VX - AREA['x0']) / OCC_RES).astype(int), 0, NO - 1)
clump = gaussian_filter(vrng.random(VX.shape), 6.0); clump = (clump.argsort(axis=None).argsort().reshape(clump.shape) / clump.size).astype(np.float32)   # groves ~60 m across
fine = gaussian_filter(vrng.random(VX.shape), 1.5); fine = (fine.argsort(axis=None).argsort().reshape(fine.shape) / fine.size).astype(np.float32)
hh = HA[ia, ja]; sl = slope[ia, ja]
fo = m['forest'][ia, ja]; fa = np.clip(m['farmland'][ia, ja] + np.clip(bilinear(C['farm'].astype(np.float32), VX, VZ), 0, 1), 0, 1)
ash = m['ash'][ia, ja]; snow = m['snow'][ia, ja]; wet = m['water'][ia, ja]
twn = bilinear(town_m, VX, VZ)
lake = C['lake'] > 0.5; sea = C['water'] & ~lake
d_sea = bilinear((distance_transform_edt(~sea) * CELL).astype(np.float32), VX, VZ)
d_lake = bilinear((distance_transform_edt(~lake) * CELL).astype(np.float32), VX, VZ)
ok = free[oi, oj] & (sl < np.where(fo > 0.35, 42, 33)) & (hh > 1.2) & (wet < 0.08) & (snow < 0.3)   # pines grow on steep hillsides too
dens = np.zeros_like(fo); species = np.full(VX.shape, -1, np.int32)
pick = vrng.random(VX.shape)
def choose(mask, weights):
    names = [n for n in weights if n in VID]; w = np.cumsum([weights[n] for n in names]); w /= w[-1]
    idx = np.searchsorted(w, pick[mask]); species[mask] = np.array([VID[n] for n in names])[np.minimum(idx, len(names) - 1)]
woods = (fo > 0.35) & (twn < 0.3) & (ash < 0.5)
dens[woods] = np.minimum(fo * (0.07 + 0.62 * clump ** 2) * WOODS_MORE, 0.95)[woods]
high, mid_, low = woods & (hh > 380), woods & (hh > 150) & (hh <= 380), woods & (hh <= 150)
choose(high, {'pine': 0.6, 'spruce': 0.34, 'bush': 0.06})
choose(mid_, {'pine': 0.45, 'broadleaf': 0.28, 'spruce': 0.1, 'bush': 0.14, 'fig': 0.03})
choose(low, {'broadleaf': 0.42, 'pine': 0.2, 'fig': 0.1, 'bush': 0.24, 'palm_fan': 0.04})
openl = ~woods & (fa < 0.35) & (twn < 0.3) & (ash < 0.5)
dens[openl] = ((0.01 + 0.13 * clump ** 3) * OPEN_MORE)[openl]
choose(openl, {'broadleaf': 0.3, 'bush': 0.3, 'fig': 0.08, 'yucca': 0.1, 'yucca_tall': 0.06, 'cactus_column': 0.07, 'maguey': 0.09})
fields = ~woods & (fa >= 0.35) & (twn < 0.3)
dens[fields] = (0.004 + 0.03 * (fine[fields] > 0.93)) * OPEN_MORE      # lone trees and a few bushes by the field edges
choose(fields, {'broadleaf': 0.55, 'bush': 0.3, 'fig': 0.15})
yards = (twn >= 0.3)
# the yards and patios inside the blocks: deep in a block (far from the streets) more trees, as in the real towns
deep_ = ROAD_D[ia, ja] > 14.0
dens[yards] = np.where(deep_[yards], YARD_DENS[1], YARD_DENS[0])
choose(yards, {'fig': 0.3, 'broadleaf': 0.28, 'palm_fan': 0.22, 'bush': 0.15, 'palm_coco': 0.05})
shore = (d_lake < 50) & (hh < LAKE + 10) & ~yards
dens[shore] = np.maximum(dens[shore], 0.08); choose(shore, {'broadleaf': 0.7, 'bush': 0.3})
coast = (d_sea < 140) & (hh < 25) & ~woods
dens[coast] = np.maximum(dens[coast], 0.05 * (1 - d_sea[coast] / 140) + 0.01)
choose(coast, {'palm_coco': 0.6, 'palm_fan': 0.25, 'bush': 0.15})
volcano = (ash >= 0.5) & (ash < 0.8)
dens[volcano] = 0.01; choose(volcano, {'spruce': 0.7, 'yucca': 0.3})
keep = ok & (species >= 0) & (vrng.random(VX.shape) < dens)
# magueys in rows: some fields are agave fields, rows 3.4 m apart, plants 2.6 m apart, each field its own direction
PARCEL = 120.0
mag = []
for pz in np.arange(AREA['z0'], AREA['z0'] + AREA['size'], PARCEL):
    for px in np.arange(AREA['x0'], AREA['x0'] + AREA['size'], PARCEL):
        cx, cz = px + PARCEL / 2, pz + PARCEL / 2
        if float(bilinear(farm_m, cx, cz)) < 0.5 or float(bilinear(town_m, cx, cz)) > 0.2 or vrng.random() > 0.4: continue
        a = vrng.uniform(0, math.pi); ca, sa = math.cos(a), math.sin(a)
        u, v = np.meshgrid(np.arange(-PARCEL / 2, PARCEL / 2, 3.4), np.arange(-PARCEL / 2, PARCEL / 2, 2.6))
        x = cx + u * ca - v * sa + vrng.uniform(-0.25, 0.25, u.shape); z = cz + u * sa + v * ca + vrng.uniform(-0.25, 0.25, u.shape)
        inn = (x > AREA['x0'] + 2) & (x < AREA['x0'] + AREA['size'] - 2) & (z > AREA['z0'] + 2) & (z < AREA['z0'] + AREA['size'] - 2)
        x, z = x[inn], z[inn]
        o_i = ((z - AREA['z0']) / OCC_RES).astype(int); o_j = ((x - AREA['x0']) / OCC_RES).astype(int)
        good = free[o_i, o_j] & (bilinear(farm_m, x, z) > 0.4) & (slope[((z - AREA['z0']) / AREA['spacing']).astype(int), ((x - AREA['x0']) / AREA['spacing']).astype(int)] < 15)
        mag += [(x_, z_) for x_, z_ in zip(x[good], z[good])]
mag = np.array(mag) if mag else np.zeros((0, 2))
rec = [np.column_stack([species[keep], VX[keep], VZ[keep]])]
if len(mag): rec.append(np.column_stack([np.full(len(mag), VID['maguey']), mag[:, 0], mag[:, 1]]))
rec = np.vstack(rec).astype(np.float64)
GG = game_ground()                                                   # the ground as the game has it (lowered beside roads)
def game_h(x, z):
    fx = np.clip((np.asarray(x, np.float64) - AREA['x0']) / AREA['spacing'], 0, NA - 1.0001)
    fz = np.clip((np.asarray(z, np.float64) - AREA['z0']) / AREA['spacing'], 0, NA - 1.0001)
    ix, iz = fx.astype(int), fz.astype(int); tx, tz = fx - ix, fz - iz
    return (GG[iz, ix] * (1 - tx) + GG[iz, ix + 1] * tx) * (1 - tz) + (GG[iz + 1, ix] * (1 - tx) + GG[iz + 1, ix + 1] * tx) * tz
ys = game_h(rec[:, 1], rec[:, 2]) - 0.08
yaw = vrng.uniform(0, 2 * math.pi, len(rec))
big = np.isin(rec[:, 0], [VID[n] for n in ('pine', 'spruce', 'broadleaf', 'palm_coco', 'palm_fan') if n in VID])
scl = np.where(big, vrng.uniform(0.72, 1.3, len(rec)), vrng.uniform(0.8, 1.2, len(rec)))
veg = np.column_stack([rec[:, 0], rec[:, 1], ys, rec[:, 2], yaw, scl]).astype('<f4')
if STREET_TREES:
    st = np.array([(VID[n], x, z, sc_) for n, x, z, sc_ in STREET_TREES if n in VID], np.float64)
    st_y = np.array([ground_at(x_, z_) for x_, z_ in st[:, 1:3]]) - 0.05     # on the sidewalk (or the ground where it is cut)
    veg = np.vstack([veg, np.column_stack([st[:, 0], st[:, 1], st_y, st[:, 2], vrng.uniform(0, 2 * math.pi, len(st)), st[:, 3]]).astype('<f4')])
    log('street trees', len(st))
veg = veg[np.lexsort((veg[:, 1], veg[:, 3]))]                           # rows of the area together: Godot reads it chunk by chunk
veg.tofile(os.path.join(OUT, 'veg_a.bin'))
log('vegetation', len(veg), {n: int((veg[:, 0] == i).sum()) for i, n in enumerate(VNAMES)}, 'agave rows', len(mag))
# ---------------------------------------------------------------- the people's way along the sidewalks
# The middle of each sidewalk, moved to one side around what stands on it (a lamp post, a tree, a café table, a
# cart, a bench) so nobody walks through it: of a few lines across the sidewalk (and, where it is blocked from
# curb to wall, a step down into the street beside the curb), the one that keeps WALK_CLEAR metres from every
# prop, tree and building and moves sideways the least. Where nothing gets by, the way ends there ("closed":
# people turn around instead of crossing to the next piece). Each point lies on the top of the sidewalk.
WALK_CLEAR = 0.4                     # metres from a person's middle to the nearest thing (body radius ~0.3)
WALK_OFFS = [(0.0, 0.0), (-0.3, 0.15), (0.3, 0.15), (-0.6, 0.3), (0.6, 0.3), (-0.85, 0.45), (0.85, 0.45), (-1.6, 3.0), (-1.95, 3.5)]   # (metres to the building side, cost)
WALK_CELL = 2.0
_obst = {}
def _obst_add(shape, x, z, ext):
    for i in range(int((x - ext - WALK_CLEAR) // WALK_CELL), int((x + ext + WALK_CLEAR) // WALK_CELL) + 1):
        for j in range(int((z - ext - WALK_CLEAR) // WALK_CELL), int((z + ext + WALK_CLEAR) // WALK_CELL) + 1):
            _obst.setdefault((i, j), []).append(shape)
for lst in (props, buildings):
    for e in lst:
        kit_ = MODELS[e[0]][1]; role_ = kit_[5:] if kit_.startswith('prop_') else kit_
        if role_ in POLE_ROLES or kit_ == 'roads':
            r_ = 0.12 if role_ == 'umbrella' else (0.3 if role_ in ('tree', 'tree_plaza', 'planter_tree') else 0.22)
            _obst_add(('c', e[1], e[3], r_, role_), e[1], e[3], r_)
        else:
            mn_, mx_ = MODELS[e[0]][2], MODELS[e[0]][3]
            rc_ = _rect(e[1], e[3], e[4], mn_, mx_, e[5], shrink=0.0)
            _obst_add(('r',) + rc_ + (role_,), e[1], e[3], max(abs(rc_[4]), abs(rc_[5]), abs(rc_[6]), abs(rc_[7])))
for n_, x_, z_, sc_ in STREET_TREES:
    _obst_add(('c', x_, z_, 0.3, 'street tree'), x_, z_, 0.3)
WALK_BLOCKERS = collections.Counter()
def walk_free(x, z, why=False):
    """Nothing within WALK_CLEAR of x, z."""
    for s_ in _obst.get((int(x // WALK_CELL), int(z // WALK_CELL)), ()):
        if s_[0] == 'c':
            if (x - s_[1]) ** 2 + (z - s_[2]) ** 2 < (s_[3] + WALK_CLEAR) ** 2:
                if why: WALK_BLOCKERS[s_[-1]] += 1
                return False
        else:
            dx, dz = x - s_[1], z - s_[2]; u = dx * s_[3] - dz * s_[4]; v = dx * s_[4] + dz * s_[3]
            du = max(s_[5] - u, 0.0, u - s_[6]); dv = max(s_[7] - v, 0.0, v - s_[8])
            if du * du + dv * dv < WALK_CLEAR * WALK_CLEAR:
                if why: WALK_BLOCKERS[s_[-1]] += 1
                return False
    return True
raw_walks = walkways; walkways = []; walkway_ends = []; walk_stats = collections.Counter()
for W_ in raw_walks:
    K_ = len(WALK_OFFS); INF_ = float('inf')
    pos_ = [[(x + nx * o, z + nz * o) for o, _ in WALK_OFFS] for x, z, nx, nz in W_]
    node_ = [[c if walk_free(*pos_[i][k], why=(k == 0)) else INF_ for k, (_, c) in enumerate(WALK_OFFS)] for i in range(len(W_))]
    pieces = []; i = 0
    while i < len(W_):
        if all(c == INF_ for c in node_[i]): walk_stats['points blocked'] += 1; i += 1; continue
        start = i; cost = list(node_[i]); back = [[-1] * K_]
        i += 1
        while i < len(W_):
            nc = [INF_] * K_; nb = [-1] * K_
            for k in range(K_):
                if node_[i][k] == INF_: continue
                for k2 in range(K_):
                    if cost[k2] == INF_ or abs(WALK_OFFS[k][0] - WALK_OFFS[k2][0]) > 1.3: continue
                    c_ = cost[k2] + node_[i][k] + 1.2 * abs(WALK_OFFS[k][0] - WALK_OFFS[k2][0])
                    if c_ >= nc[k]: continue
                    (ax, az), (bx, bz) = pos_[i - 1][k2], pos_[i][k]
                    if all(walk_free(ax + (bx - ax) * f, az + (bz - az) * f) for f in (0.2, 0.4, 0.6, 0.8)):
                        nc[k] = c_; nb[k] = k2
            if all(c == INF_ for c in nc): walk_stats['ways cut where nothing gets by'] += 1; break
            cost = nc; back.append(nb); i += 1
        k = min(range(K_), key=lambda k_: cost[k_]); ks = []
        for b_ in reversed(back):
            ks.append(k); k = b_[k]
        ks.reverse()
        pieces.append((start, ks, start > 0, i < len(W_)))
    for start, ks, cut_start, cut_end in pieces:
        if len(ks) < 3: continue
        pts_ = []
        for j, k in enumerate(ks):
            if j in (0, len(ks) - 1) or j % 2 == 0 or ks[j - 1] != k or ks[j + 1] != k:
                x_, z_ = pos_[start + j][k]
                pts_.append([round(x_, 2), round(ground_at(x_, z_), 2), round(z_, 2)])
                walk_stats['points moved aside' if WALK_OFFS[k][0] != 0.0 else 'points'] += 1
                if WALK_OFFS[k][0] < -1.0: walk_stats['points stepping into the street'] += 1
        if len(pts_) < 3: continue
        walkways.append(pts_); walkway_ends.append([0 if cut_start else 1, 0 if cut_end else 1])
log('walkways', len(raw_walks), '->', len(walkways), dict(walk_stats), 'the middle line blocked by', dict(WALK_BLOCKERS.most_common(12)))
# ---------------------------------------------------------------- buildings down onto the final ground
# A building was placed by the terrain at its four corners, but the ground under it changed afterwards (the carve
# beside the sidewalks, a neighbour's terrace, the roads written last), and a dip between two corners never
# counted: some stood up to 2 m in the air. Now each one is measured along its whole outline (every ~1 m) on what
# the game really has there and goes down until no side floats. In Godot a stone plinth under every building
# (`TownModels.foundation_depth`) also covers the far terrain, which is coarser.
BUILDING_SINK = 0.15                                              # metres into the ground at the lowest point
n_low, worst_low, n_buried = 0, 0.0, 0
for e in buildings:
    path_, kit_, mn_, mx_ = MODELS[e[0]]
    sc_ = e[5]; cy_, sy_ = math.cos(e[4]), math.sin(e[4])
    nx_, nz_ = max(2, int((mx_[0] - mn_[0]) * sc_)), max(2, int((mx_[2] - mn_[2]) * sc_))
    us = [(mn_[0] + (mx_[0] - mn_[0]) * a / nx_, z_) for a in range(nx_ + 1) for z_ in (mn_[2], mx_[2])] + \
         [(x_, mn_[2] + (mx_[2] - mn_[2]) * b / nz_) for b in range(1, nz_) for x_ in (mn_[0], mx_[0])]
    gs = [ground_at(e[1] + (u_ * cy_ + v_ * sy_) * sc_, e[3] + (-u_ * sy_ + v_ * cy_) * sc_) for u_, v_ in us]
    base = e[2] + mn_[1] * sc_
    want = min(gs) - BUILDING_SINK
    if want < base - 0.01:
        n_low += 1; worst_low = max(worst_low, base - want)
        e[2] = round(e[2] - (base - want), 2)
        if max(gs) - want > 4.0: n_buried += 1
log('buildings lowered onto the ground under their outline', n_low, 'most', round(worst_low, 2), 'm; buried over 4 m on the high side', n_buried)
log('buildings', len(buildings), 'props', len(props), 'walkways', len(walkways))
models_out =[dict(path=m[0], kit=m[1], min=[round(v, 3) for v in m[2]], max=[round(v, 3) for v in m[3]], **MODEL_EXTRA.get(k, {})) for k, m in enumerate(MODELS)]
json.dump(dict(area=AREA, vertices=NA, textures=TEXTURES, lake_level=LAKE, chunk=CHUNK, models=models_out, buildings=buildings, props=props, walkways=walkways, walkway_ends=walkway_ends,
               setpieces=[dict(name=e['name'], path=e['path'], x=e['x'], y=e['y'], z=e['z'], yaw=e['yaw']) for e in SETPIECES],
               ground_chunks=[[cx, cz, round(float(HA[cz * 128:cz * 128 + 129, cx * 128:cx * 128 + 129].min()), 2), round(float(HA[cz * 128:cz * 128 + 129, cx * 128:cx * 128 + 129].max()), 2)]
                              for cz in range(int(math.ceil((NA - 1) / 128))) for cx in range(int(math.ceil((NA - 1) / 128)))],
               spawn=SPAWN,
               vegetation=dict(library='res://assets/models/vegetation/library.json', file='veg_a.bin', count=int(len(veg)), stride=6),
               meshes=index), open(os.path.join(OUT, 'area_a.json'), 'w'), indent=1)
log('meshes', len(index), 'blocks', round(len(blob) / 1e6, 1), 'MB')
