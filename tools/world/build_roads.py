"""Road network for Valle Alto (run after build_world.py: python3 tools/world/build_roads.py).

- Highways, the metropolis ring road, mountain roads, dirt tracks and farm spurs are routed with A*
  over a 16 m cost grid (slope, water, river crossings), so they wind through the land like real roads.
- City streets follow a tensor field (Chen et al. 2008): a colonial damero at the centre, colonias with
  their own grid directions, streets along the shore and along hill contours, all blended, so nothing repeats.
- The terrain is flattened under every road with soft embankments.
- The network is saved as a graph (junction nodes + edges) for the GPS (AStar3D in Godot).
- Races, challenges, missions and collectibles are spread over the whole state.

Reads assets/world/cache.npz + world.json. Writes assets/world/roads.json, events.json and
height_roads.bin (float32, carved terrain).
"""
import heapq, json, math, os, time
import numpy as np
from scipy.spatial import cKDTree

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
T0 = time.time()
def log(*a): print(f'[{time.time() - T0:5.1f}s]', *a, flush=True)

D = json.load(open(os.path.join(W, 'world.json')))
C = np.load(os.path.join(W, 'cache.npz'))
SIZE, N = D['size'], D['n']; CELL = SIZE / (N - 1)
h = C['h'].astype(np.float32); water = C['water']; dist_r = C['dist_r']
xs = np.linspace(-SIZE / 2, SIZE / 2, N).astype(np.float32)
X, Z = np.meshgrid(xs, xs)
rng = np.random.default_rng(42)

def sample(px, pz, grid):
    fx = np.clip((np.asarray(px, float) + SIZE / 2) / CELL, 0, N - 1.001); fz = np.clip((np.asarray(pz, float) + SIZE / 2) / CELL, 0, N - 1.001)
    ix, iz = fx.astype(int), fz.astype(int); tx, tz = fx - ix, fz - iz
    g = grid.astype(np.float32) if grid.dtype != np.float32 else grid
    a = g[iz, ix] * (1 - tx) + g[iz, ix + 1] * tx; b = g[iz + 1, ix] * (1 - tx) + g[iz + 1, ix + 1] * tx
    return a * (1 - tz) + b * tz

def chaikin(pts, it=3):
    p = np.asarray(pts, float)
    for _ in range(it):
        q = 0.75 * p[:-1] + 0.25 * p[1:]; r = 0.25 * p[:-1] + 0.75 * p[1:]
        p = np.vstack([p[0], np.column_stack([q, r]).reshape(-1, 2), p[-1]])
    return p

def resample(pts, step=4.0):
    pts = np.asarray(pts, float)
    if len(pts) < 2: return pts
    d = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    if d[-1] < step: return pts[[0, -1]]
    s = np.append(np.arange(0, d[-1], step), d[-1])
    return np.column_stack([np.interp(s, d, pts[:, 0]), np.interp(s, d, pts[:, 1])])

# ---------------------------------------------------------------- A* cost grid
G = 16.0; GN = int(SIZE / G) + 1
gx = np.linspace(-SIZE / 2, SIZE / 2, GN)
GX, GZ = np.meshgrid(gx, gx)
gh = sample(GX.ravel(), GZ.ravel(), h).reshape(GN, GN)
river_g = sample(GX.ravel(), GZ.ravel(), (dist_r < 6).astype(np.float32)).reshape(GN, GN) > 0.3
wet = sample(GX.ravel(), GZ.ravel(), water.astype(np.float32)).reshape(GN, GN) > 0.35
blocked = wet & ~river_g                                            # sea and lake: never; rivers: bridges
used = np.zeros((GN, GN), bool)
urban_g = sample(GX.ravel(), GZ.ravel(), (C['metro'].astype(np.float32) + C['colonial'].astype(np.float32) + C['mini'].astype(np.float32))).reshape(GN, GN) > 0.2
def dilate(m, r):
    o = m.copy()
    for _ in range(r):
        n = o.copy(); n[1:] |= o[:-1]; n[:-1] |= o[1:]; n[:, 1:] |= o[:, :-1]; n[:, :-1] |= o[:, 1:]; o = n
    return o
NB = [(-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0), (-1, -1, 1.414), (-1, 1, 1.414), (1, -1, 1.414), (1, 1, 1.414),
      (-2, -1, 2.236), (-2, 1, 2.236), (2, -1, 2.236), (2, 1, 2.236), (-1, -2, 2.236), (1, -2, 2.236), (-1, 2, 2.236), (1, 2, 2.236)]

def gcell(p): return int(round((p[1] + SIZE / 2) / G)), int(round((p[0] + SIZE / 2) / G))

def astar(a, b, max_grade, reuse=0.5, margin=1600.0):
    sz, sx = gcell(a); tz, tx = gcell(b)
    z0 = max(min(sz, tz) - int(margin / G), 1); z1 = min(max(sz, tz) + int(margin / G), GN - 2)
    x0 = max(min(sx, tx) - int(margin / G), 1); x1 = min(max(sx, tx) + int(margin / G), GN - 2)
    W_, H_ = x1 - x0 + 1, z1 - z0 + 1
    dist = np.full(H_ * W_, np.inf); prev = np.full(H_ * W_, -1, np.int64)
    s = (sz - z0) * W_ + (sx - x0); t = (tz - z0) * W_ + (tx - x0)
    dist[s] = 0; pq = [(0.0, s)]
    near = dilate(used, 5) & ~used & ~urban_g
    while pq:
        f, cur = heapq.heappop(pq)
        if cur == t: break
        cz, cx = divmod(cur, W_); d0 = dist[cur]; zg, xg = cz + z0, cx + x0
        if f - math.hypot(tz - zg, tx - xg) * G > d0 + 1e-6: continue
        for dz, dx, c in NB:
            nz, nx = zg + dz, xg + dx
            if nz < z0 or nz > z1 or nx < x0 or nx > x1 or blocked[nz, nx]: continue
            if c > 2 and (blocked[zg + (dz // 2 if abs(dz) == 2 else dz), xg + (dx // 2 if abs(dx) == 2 else dx)]): continue
            run = G * c; grade = abs(gh[nz, nx] - gh[zg, xg]) / run
            step = run * (1 + 7 * (grade / max_grade) ** 2)
            if grade > max_grade * 1.6: step *= 12
            if river_g[nz, nx]: step += 260
            if used[nz, nx]: step *= reuse
            elif near[nz, nx]: step *= 2.0
            nd = d0 + step; ni = (nz - z0) * W_ + (nx - x0)
            if nd < dist[ni]:
                dist[ni] = nd; prev[ni] = cur
                heapq.heappush(pq, (nd + math.hypot(tz - nz, tx - nx) * G, ni))
    path = []; cur = t
    while cur >= 0:
        cz, cx = divmod(cur, W_); path.append((gx[cx + x0], gx[cz + z0])); cur = prev[cur]
    path = path[::-1]
    if len(path) < 2 or path[0] != (gx[sx], gx[sz]): return None
    shared = [bool(used[gcell((x, z))]) for x, z in path]
    for x, z in path: used[gcell((x, z))] = True
    return [a] + path[1:-1] + [b], shared

KIND = {  # half width, max grade, smoothing (point stride, chaikin passes)
    'hwy': (8.0, 0.05, 5, 5), 'ring': (7.5, 0.05, 4, 5), 'avenue': (6.5, 0.07, 3, 4), 'road': (5.0, 0.09, 3, 4),
    'street': (4.0, 0.13, 1, 2), 'calle': (5.0, 0.11, 1, 2), 'dirt': (3.8, 0.15, 3, 4)}
roads = []
def add_route(rid, kind, way, name=''):
    """Routes through the waypoints; a leg that cannot be routed splits the road instead of jumping."""
    way = [land_pt(p) for p in way]
    pieces, pts, snap = [], [], []
    existing = np.vstack([r['pts2'] for r in roads]) if roads else np.zeros((0, 2))
    def close(join_end):
        if len(pts) > 4: pieces.append(list(pts)); snap.append((pts_start_join[0], join_end))
    pts_start_join = [False]
    for a, b in zip(way[:-1], way[1:]):
        res = astar(a, b, KIND[kind][1] * 1.5)
        if res is None:
            log('  no route', rid, a, b)
            close(False); pts = []; pts_start_join[0] = False; continue
        p, sh = res
        for i, (q, was) in enumerate(zip(p, sh)):
            if pts and i == 0: continue                          # the leg starts where the last one ended
            if was and 0 < i < len(p) - 1:                       # on an existing road: end the stretch there
                if pts:
                    pts.append(q); close(True); pts = []
                pts_start_join[0] = True; last_shared = q
                continue
            if not pts and pts_start_join[0]: pts.append(last_shared)
            if not pts: pts_start_join[0] = False
            pts.append(q)
    close(False)
    def snap_to(pt):
        if not len(existing): return pt
        d = np.hypot(existing[:, 0] - pt[0], existing[:, 1] - pt[1]); i = int(np.argmin(d))
        return tuple(existing[i]) if d[i] < 40 else pt
    for k_, (sj, ej) in enumerate(snap):
        if sj: pieces[k_][0] = snap_to(pieces[k_][0])
        if ej: pieces[k_][-1] = snap_to(pieces[k_][-1])
    made = []
    for k, pts in enumerate(pieces):
        rs = smooth_in_corridor(np.array(pts, float), *CORRIDOR[kind], hw=KIND[kind][0])
        r = dict(id=rid if k == 0 else f'{rid}_{k}', kind=kind, name=name, pts2=rs); roads.append(r); made.append(r)
    return made

# how far (m) a smoothed route may move away from its A* path, and how much it is smoothed (iterations)
CORRIDOR = {'hwy': (22.0, 700), 'ring': (20.0, 600), 'avenue': (12.0, 300), 'road': (11.0, 300), 'dirt': (8.0, 220)}
def smooth_in_corridor(pts, corridor, iters, hw=5.0):
    """Smooths a grid route without leaving a corridor around it. The A* route climbs slopes in switchbacks; a
    plain moving average cut straight across them, so the road went straight up the hill (a wall). Here every
    point may move at most `corridor` metres from where A* put it: zigzags of the grid go, hairpins stay.
    - Loops that do not climb (a route that goes out to a waypoint and comes back the same way) are cut off.
    - The two legs of each hairpin are pushed apart until there are `2 hw + 10` m between their centres (on the
      16 m grid they could run side by side, one several metres above the other, with a wall between them)."""
    minsep = 2 * hw + 10.0
    def loops(p):
        pairs = cKDTree(p).query_pairs(minsep, output_type='ndarray')
        if not len(pairs): return pairs, pairs
        pairs = pairs[np.abs(pairs[:, 0] - pairs[:, 1]) * 4.0 > 1.7 * minsep]          # not the turn itself
        hp = sample(p[pairs[:, 0], 0], p[pairs[:, 0], 1], h) - sample(p[pairs[:, 1], 0], p[pairs[:, 1], 1], h)
        climbs = np.abs(hp) > 0.04 * np.abs(pairs[:, 0] - pairs[:, 1]) * 4.0
        return pairs[~climbs], pairs[climbs]
    o = resample(pts, 4.0)
    for _ in range(50):                                                                   # cut the loops that do not climb
        flat, _ = loops(o)
        if not len(flat): break
        a, b = np.sort(flat[np.argmax(np.abs(flat[:, 0] - flat[:, 1]))])
        o = resample(np.vstack([o[:a + 1], o[b:]]), 4.0)
    p = o.copy()
    for _ in range(iters):
        p[1:-1] += 0.5 * (0.5 * (p[:-2] + p[2:]) - p[1:-1])
        d = p - o; L = np.hypot(d[:, 0], d[:, 1])
        p = o + d * np.minimum(1.0, corridor / np.maximum(L, 1e-9))[:, None]
    for _ in range(80):                                                                   # hairpins: legs apart
        _, pairs = loops(p)
        if not len(pairs): break
        a, b = pairs[:, 0], pairs[:, 1]; v = p[a] - p[b]; L = np.maximum(np.hypot(v[:, 0], v[:, 1]), 1e-6)
        u = v / L[:, None] * ((minsep - L) * 0.3)[:, None]
        disp = np.zeros_like(p); np.add.at(disp, a, u); np.add.at(disp, b, -u); disp[0] = disp[-1] = 0
        p += disp
        p[1:-1] += 0.5 * (0.5 * (p[:-2] + p[2:]) - p[1:-1])
    return resample(p, 4.0)

PL = {p['id']: (p['x'], p['z']) for p in D['places']}
CITIES = D['cities']
WATERF = water.astype(np.float32)
def land_pt(p, reach=1200):
    """The closest point on dry land (waypoints that fall in the sea or the lake are moved ashore)."""
    if sample(p[0], p[1], WATERF) < 0.05 and abs(p[0]) < 3950 and abs(p[1]) < 3950: return p
    for r in range(40, reach, 40):
        for a in np.linspace(0, 2 * np.pi, 24, endpoint=False):
            q = (p[0] + r * math.cos(a), p[1] + r * math.sin(a))
            if sample(q[0], q[1], WATERF) < 0.05 and abs(q[0]) < 3950 and abs(q[1]) < 3950: return q
    return p
# the real centre of the metropolis: the middle of its built-up land (the bay eats the east side)
_mm = C['metro'].astype(np.float32) * (~water)
CITIES['ciudad']['x'] = float((_mm * X).sum() / _mm.sum()); CITIES['ciudad']['z'] = float((_mm * Z).sum() / _mm.sum())
def cxz(k): return land_pt((CITIES[k]['x'], CITIES[k]['z']))
def off(p, dx, dz): return (p[0] + dx, p[1] + dz)

# ---------------------------------------------------------------- main network
log('routing highways')
FEST = PL['festival']
add_route('autopista_valle', 'hwy', [off(cxz('san_lucero'), 250, -120), FEST, off(cxz('ciudad'), -700, -200)], 'Autopista del Valle')
add_route('autopista_costa', 'hwy', [off(cxz('puerto_chico'), 160, -60), off(cxz('san_lucero'), -300, 120)], 'Autopista de la Costa')
add_route('autopista_norte', 'hwy', [off(cxz('ciudad'), -250, -750), off(cxz('los_magueyes'), 220, 120), (900, -2400)], 'Autopista del Norte')
# the ring road of Ciudad Alta: points around the centre, skipping the bay
mx, mz = cxz('ciudad'); ring = []
for a in np.linspace(0, 2 * np.pi, 16, endpoint=False):
    p = (mx + 1350 * math.cos(a), mz + 1100 * math.sin(a))
    if sample(p[0], p[1], water.astype(np.float32)) < 0.2 and abs(p[0]) < 3900 and abs(p[1]) < 3900: ring.append((a, p))
ring.sort(); rp = [p for _, p in ring]
gaps = [i for i in range(len(ring)) if (ring[(i + 1) % len(ring)][0] - ring[i][0]) % (2 * np.pi) > 0.6]
start = (gaps[0] + 1) % len(rp) if gaps else 0
rp = rp[start:] + rp[:start]
add_route('periferico', 'ring', rp, 'Periférico')
log('routing roads')
ROADS = [
    ('carretera_lago', 'road', [FEST, off(PL['tlacotal'], 140, 60)], 'Carretera del Lago'),
    ('ribera_norte', 'road', [off(PL['tlacotal'], 60, -160), (-1900, -1500), (-2650, -1300), (-2750, -400)], 'Ribera Norte'),
    ('ribera_sur', 'road', [(-2750, -400), (-2500, 650), (-1650, 600), off(PL['tlacotal'], 80, 120)], 'Ribera Sur'),
    ('sierra', 'road', [off(PL['tlacotal'], 0, -200), PL['montana'], (-1500, -3150)], 'Carretera de la Sierra'),
    ('mirador', 'road', [PL['montana'], (-2650, -3500)], 'Subida al Mirador'),
    ('meseta', 'road', [PL['montana'], (-600, -2500), (400, -2900), (900, -2400)], 'Cruce de la Meseta'),
    ('barranca_borde', 'road', [off(PL['los_magueyes'], 200, -200), (2000, -2900), (2700, -3500)], 'Camino de la Barranca'),
    ('volcan', 'road', [off(cxz('san_lucero'), 450, 150), (-200, 2300), (200, 1950)], 'Subida al Volcán'),
    ('costera_sur', 'road', [off(cxz('puerto_chico'), 200, 220), (-1400, 2650), (-300, 2700), (900, 2950), (2000, 2250), off(cxz('ciudad'), 100, 760)], 'Costera del Sur'),
    ('punta_azul', 'road', [(2000, 2250), (2750, 3000), (2950, 3350)], 'Carretera de Punta Azul'),
    ('valle_norte', 'road', [FEST, (300, -900), off(PL['los_magueyes'], -150, 80)], 'Camino del Llano'),
    ('san_lucero_lago', 'road', [off(cxz('san_lucero'), 0, -350), (-1700, 100), off(PL['tlacotal'], 40, 200)], 'Camino Viejo'),
]
for rid, kind, way, name in ROADS: add_route(rid, kind, way, name)
log('routing dirt tracks')
DIRT = [
    ('antena', [(400, -2900), (450, -3500)], 'Subida a la Antena'), ('crater', [(200, 1950), (560, 1520)], 'Brecha del Cráter'),
    ('rally_bosque', [(-1500, -3150), (-900, -3700), (-300, -3300)], 'Brecha del Bosque'),
    ('playa_oeste', [off(cxz('puerto_chico'), -60, 300), (-2900, 1300), (-2950, 600)], 'Brecha de la Playa'),
    ('rio', [(300, -900), (1100, -400), (1500, 300)], 'Brecha del Río'), ('ceniza', [(-200, 2300), (900, 2500), (1500, 1900)], 'Ruta de la Ceniza'),
]
for rid, way, name in DIRT: add_route(rid, 'dirt', way, name)
# hamlets (rancherías) scattered over the state, then each place is linked to its nearest neighbours
GSLOPE = np.degrees(np.arctan(np.hypot(*np.gradient(gh, G))))
urban = (C['metro'].astype(np.float32) + C['colonial'].astype(np.float32) + C['mini'].astype(np.float32))
towns = [cxz(k) for k in CITIES] + [FEST]
hamlets = []
for _ in range(6000):
    if len(hamlets) >= 16: break
    q = (rng.uniform(-3700, 3700), rng.uniform(-3700, 3700))
    zi, xi = gcell(q)
    if blocked[zi, xi] or wet[zi, xi] or GSLOPE[zi, xi] > 14 or sample(q[0], q[1], urban) > 0.1: continue
    if sample(q[0], q[1], h) > 950: continue
    if min(math.hypot(q[0] - t[0], q[1] - t[1]) for t in towns + hamlets) < 1100: continue
    hamlets.append(q)
log('hamlets', len(hamlets))
nodes_ = towns + hamlets + [(-2650, -3500), (450, -3500), (560, 1520), (2700, -3500), (2950, 3350)]
links = set()
for i, a in enumerate(nodes_):
    d = sorted(((math.hypot(a[0] - b[0], a[1] - b[1]), j) for j, b in enumerate(nodes_) if j != i))
    for dist_, j in d[:2]:
        if dist_ < 2600: links.add((min(i, j), max(i, j)))
nt = len(towns)
for li, (i, j) in enumerate(sorted(links)):
    kind = 'road' if (i < nt or j < nt or rng.random() < 0.6) and j < len(towns) + len(hamlets) else 'dirt'
    add_route(f'link{li}', kind, [nodes_[i], nodes_[j]])
log('links', len(links))
# farm, forest and scenic spurs from existing roads: mostly dirt (orange on the map), some paved
spurs = 0; tries = 0
used_before = used.copy()
while spurs < 45 and tries < 900:
    tries += 1
    r = roads[rng.integers(len(roads))]
    if r['kind'] in ('hwy', 'ring'): continue
    p = r['pts2'][rng.integers(len(r['pts2']))]; ang = rng.random() * 6.283; dd = 400 + rng.random() * 700
    q = (p[0] + math.cos(ang) * dd, p[1] + math.sin(ang) * dd)
    if abs(q[0]) > 3850 or abs(q[1]) > 3850 or sample(q[0], q[1], WATERF) > 0.1: continue
    if sample(q[0], q[1], C['metro'].astype(np.float32)) > 0.3: continue
    r_new = add_route(f'brecha{spurs}', 'dirt', [tuple(p), q])
    if not r_new:
        used[:] = used_before; continue
    # drop spurs that mostly run alongside an existing road
    near = 0; P2 = np.vstack([r_['pts2'] for r_ in r_new])[::4]
    for x, z in P2:
        zi, xi = gcell((x, z))
        if used_before[max(zi - 2, 0):zi + 3, max(xi - 2, 0):xi + 3].any(): near += 1
    if near > 0.3 * len(P2):
        for r_ in r_new: roads.remove(r_)
        used[:] = used_before; continue
    used_before[:] = used
    spurs += 1
log('main network', len(roads), 'roads')

# ---------------------------------------------------------------- city streets from a tensor field
# Streets follow a field of directions, as in "Interactive Procedural Street Modeling" (Chen, Esch, Wonka,
# Müller, Zhang; SIGGRAPH 2008). The field blends what shapes real Mexican cities:
# - the centro: a colonial damero (square blocks, one orientation) around the plaza;
# - colonias: each its own grid orientation and block shape (often long rectangles), blending smoothly
#   into the next, so no two parts of a city repeat;
# - the bay: streets run along the shore (malecón) and down to it;
# - hills: streets follow the contour lines, narrow and winding ("plato roto"), some without exit;
# - the big roads: nearby streets run along and across them.
# Streets are traced as evenly spaced streamlines of the field: arterials first (wide spacing), then local
# streets seeded on them, so every street starts on another one. Ends that stop near another street are
# joined to it, so the network is connected; very short leftovers are dropped.
N1 = C['n1'].astype(np.float32); N2 = C['n2'].astype(np.float32)
DISTRICTS = []
def ribbon(mask, center, r_in, r_out, width=18):
    """Towns grow along their roads: a band either side of the main roads, fading out with distance from the centre."""
    g = np.zeros((N, N), bool)
    for rd in roads:
        if rd['kind'] not in ('road', 'hwy', 'ring', 'avenue'): continue
        p = rd['pts2']; p = p[np.hypot(p[:, 0] - center[0], p[:, 1] - center[1]) < r_out]
        if len(p): g[np.clip(((p[:, 1] + SIZE / 2) / CELL).astype(int), 0, N - 1), np.clip(((p[:, 0] + SIZE / 2) / CELL).astype(int), 0, N - 1)] = True
    d = np.hypot(X - center[0], Z - center[1])
    fade = np.clip((r_out - d) / (r_out - r_in), 0, 1) * (0.55 + 0.45 * N1)
    return np.maximum(mask, dilate(g, width).astype(np.float32) * fade * (1 - WATERF))

def _box(a, r):
    for ax in (0, 1):
        c = np.cumsum(np.pad(a, [(r + 1, r) if i == ax else (0, 0) for i in range(2)], mode='edge'), axis=ax)
        a = (np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)
    return a

def tensor_streets(cid, mask, center, radius, n_colonias, block, damero, organic, art_kind='calle', kind='street'):
    """Grows the streets of one city. block: (min, max) local street spacing in metres; damero: weight of
    the square grid at the centre; organic: how much hills and noise bend the streets."""
    FC = 10.0                                                   # field cell (m)
    x0, z0 = max(center[0] - radius * 1.35, -3990), max(center[1] - radius * 1.35, -3990)
    x1, z1 = min(center[0] + radius * 1.35, 3990), min(center[1] + radius * 1.35, 3990)
    gxs = np.arange(x0, x1, FC); gzs = np.arange(z0, z1, FC); GXc, GZc = np.meshgrid(gxs, gzs)
    fh, fw = GXc.shape
    T00 = np.zeros((fh, fw)); T01 = np.zeros((fh, fw))
    def add(theta, w):
        nonlocal T00, T01
        T00 = T00 + w * np.cos(2 * theta); T01 = T01 + w * np.sin(2 * theta)
    # colonias: one grid each (seed 0 is the centro, a damero)
    seeds = [center]
    for _ in range(6000):
        if len(seeds) >= n_colonias: break
        a = rng.random() * 6.283; rr = radius * 1.1 * math.sqrt(rng.random())
        p = (center[0] + rr * math.cos(a), center[1] + rr * math.sin(a))
        if sample(p[0], p[1], mask) < 0.5 or sample(p[0], p[1], WATERF) > 0.1: continue
        if min(math.hypot(p[0] - s[0], p[1] - s[1]) for s in seeds) < radius / math.sqrt(n_colonias) * 0.85: continue
        seeds.append(p)
    spread = radius / math.sqrt(n_colonias)
    for k, (sx, sz) in enumerate(seeds):
        DISTRICTS.append(dict(city=cid, i=k, x=round(float(sx), 1), z=round(float(sz), 1)))
        th = rng.random() * math.pi
        d2 = (GXc - sx) ** 2 + (GZc - sz) ** 2
        add(th, (damero if k == 0 else 1.0) * np.exp(-d2 / (2 * (spread * (1.1 if k == 0 else 0.75)) ** 2)))
    # the shore: along it (and so also straight down to it)
    wf = _box(_box(sample(GXc.ravel(), GZc.ravel(), WATERF).reshape(fh, fw), 6), 6)
    gz_, gx_ = np.gradient(wf)
    add(np.arctan2(gz_, gx_) + np.pi / 2, 1.6 * np.clip(4 * wf * (1 - wf), 0, 1))
    # hills: along the contour lines
    hh = _box(_box(sample(GXc.ravel(), GZc.ravel(), h).reshape(fh, fw), 2), 2)
    gz_, gx_ = np.gradient(hh, FC)
    slope = np.hypot(gx_, gz_)
    add(np.arctan2(gz_, gx_) + np.pi / 2, organic * 2.2 * np.clip((slope - 0.03) / 0.08, 0, 1))
    # the big roads: along and across them
    Tr0 = np.zeros((fh, fw)); Tr1 = np.zeros((fh, fw))
    for rd in roads:
        if rd['kind'] not in ('hwy', 'ring', 'road', 'avenue'): continue
        P = rd['pts2']
        for i in range(2, len(P) - 2, 5):
            x, z = P[i]
            if not (x0 <= x < x1 and z0 <= z < z1): continue
            t = P[i + 1] - P[i - 1]; th = math.atan2(t[1], t[0])
            ci, cj = int((z - z0) / FC), int((x - x0) / FC); R_ = 14
            a0, a1, b0, b1 = max(ci - R_, 0), min(ci + R_ + 1, fh), max(cj - R_, 0), min(cj + R_ + 1, fw)
            w = np.exp(-((GXc[a0:a1, b0:b1] - x) ** 2 + (GZc[a0:a1, b0:b1] - z) ** 2) / (2 * 55.0 ** 2))
            Tr0[a0:a1, b0:b1] += w * math.cos(2 * th); Tr1[a0:a1, b0:b1] += w * math.sin(2 * th)
    rn = np.maximum(np.hypot(Tr0, Tr1), 1e-6); rw = np.clip(np.hypot(Tr0, Tr1), 0, 1) * 1.4
    T00 += Tr0 / rn * rw; T01 += Tr1 / rn * rw
    # a gentle twist away from the centre (old towns are never perfectly straight)
    periph = np.clip(np.hypot(GXc - center[0], GZc - center[1]) / radius, 0, 1.3)
    twist = (sample(GXc.ravel(), GZc.ravel(), N1).reshape(fh, fw) - 0.5) * (0.25 + 0.9 * organic * periph)
    c2, s2 = np.cos(2 * twist), np.sin(2 * twist)
    T00, T01 = T00 * c2 - T01 * s2, T00 * s2 + T01 * c2
    T00, T01 = _box(T00, 2), _box(T01, 2)
    ANG = 0.5 * np.arctan2(T01, T00)
    # spacing: denser at the centre, wider and varied outside; blocks longer in one direction in colonias
    nz2 = sample(GXc.ravel(), GZc.ravel(), N2).reshape(fh, fw)
    DSEP = (block[0] + (block[1] - block[0]) * np.clip(periph * 0.8 + 0.4 * (nz2 - 0.5), 0, 1))
    ASPECT = 1.0 + np.clip((periph - 0.15) * 1.2, 0, 0.9) * (0.4 + 0.6 * nz2)
    def fval(arr, x, z):
        i = min(max(int((z - z0) / FC), 0), fh - 1); j = min(max(int((x - x0) / FC), 0), fw - 1); return arr[i, j]
    def fdir(x, z, fam):
        a = fval(ANG, x, z) + (0.0 if fam == 0 else math.pi / 2); return math.cos(a), math.sin(a)
    def spacing(x, z, fam, art):
        d = fval(DSEP, x, z) * (fval(ASPECT, x, z) if fam == 0 else 1.0)
        return d * (4.2 if art else 1.0)
    def inside(x, z):
        if not (x0 + 20 < x < x1 - 20 and z0 + 20 < z < z1 - 20): return False
        rag = 0.35 + 0.5 * float(sample(x, z, N1))
        return sample(x, z, mask) > rag and sample(x, z, WATERF) < 0.08
    HC = 30.0
    hashes = ({}, {})                                            # points of finished streets, per family
    def near(hsh, x, z, r):
        kx, kz = int(x // HC), int(z // HC); n = int(r // HC) + 1; r2 = r * r
        for i in range(-n, n + 1):
            for j in range(-n, n + 1):
                for (qx, qz) in hsh.get((kx + i, kz + j), ()):
                    if (qx - x) ** 2 + (qz - z) ** 2 < r2: return True
        return False
    def put(hsh, pts):
        for x, z in pts: hsh.setdefault((int(x // HC), int(z // HC)), []).append((x, z))
    STEP = 8.0
    def trace(sx, sz, fam, art):
        halves = []
        for sign in (1, -1):
            x, z = sx, sz; dx, dz = fdir(x, z, fam); dx *= sign; dz *= sign; line = []; own = {}
            for _ in range(500):
                ax, az = fdir(x, z, fam)
                if ax * dx + az * dz < 0: ax, az = -ax, -az
                mx, mz = x + ax * STEP * 0.5, z + az * STEP * 0.5
                bx, bz = fdir(mx, mz, fam)
                if bx * ax + bz * az < 0: bx, bz = -bx, -bz
                nx_, nz_ = x + bx * STEP, z + bz * STEP
                if not inside(nx_, nz_): break
                if near(hashes[fam], nx_, nz_, 0.5 * spacing(nx_, nz_, fam, art)): break
                if len(line) > 6 and near(own, nx_, nz_, STEP * 1.5): break        # no spirals
                if line: put(own, [line[-3]] if len(line) >= 3 else [])
                line.append((nx_, nz_)); x, z, dx, dz = nx_, nz_, bx, bz
            halves.append(line)
        return halves[1][::-1] + [(sx, sz)] + halves[0]
    lines = []                                                   # (points, family, arterial)
    queue = [(center[0], center[1], 0, True), (center[0], center[1], 1, True)]
    for s in seeds[1:]: queue += [(s[0], s[1], 0, True), (s[0], s[1], 1, True)]
    for art in (True, False):
        if not art:                                              # local streets start on the arterials
            for P, fam, a in lines:
                for i in range(0, len(P), 6): queue.append((P[i][0], P[i][1], 1 - fam, False))
            queue += [(s[0], s[1], f, False) for s in seeds for f in (0, 1)]
        qi = 0
        while qi < len(queue) and len(lines) < 6000:
            sx, sz, fam, a = queue[qi]; qi += 1
            if a != art or not inside(sx, sz): continue
            if near(hashes[fam], sx, sz, 0.85 * spacing(sx, sz, fam, art)): continue
            P = trace(sx, sz, fam, art)
            if len(P) < 5: continue
            put(hashes[fam], P); lines.append((P, fam, art))
            for i in range(0, len(P), 3):                       # neighbours: parallel streets one block away
                x, z = P[i]; j = min(i + 1, len(P) - 1); k = max(i - 1, 0)
                tx, tz = P[j][0] - P[k][0], P[j][1] - P[k][1]; tl = math.hypot(tx, tz) or 1.0
                d = spacing(x, z, fam, art)
                for sgn in (1, -1):
                    queue.append((x - tz / tl * d * sgn, z + tx / tl * d * sgn, fam, art))
                if i % 12 == 0: queue.append((x, z, 1 - fam, art))     # and a cross street from here
    # join ends that stop just short of another street (T-junctions); include the main roads as targets
    allh = {}
    for li, (P, fam, a) in enumerate(lines):
        for x, z in P[::2]: allh.setdefault((int(x // HC), int(z // HC)), []).append((x, z, li))
    for rd in roads:
        if rd['kind'] in ('hwy', 'ring', 'road', 'avenue', 'dirt'):
            for x, z in rd['pts2'][::2]: allh.setdefault((int(x // HC), int(z // HC)), []).append((float(x), float(z), -1))
    joined = 0
    for li, (P, fam, a) in enumerate(lines):
        for end in (0, 1):
            Q = P if end else P[::-1]
            if len(Q) < 3: continue
            ex, ez = Q[-1]; dx, dz = ex - Q[-3][0], ez - Q[-3][1]; dl = math.hypot(dx, dz) or 1.0; dx, dz = dx / dl, dz / dl
            reach = 0.75 * spacing(ex, ez, fam, False)
            best = None; kx, kz = int(ex // HC), int(ez // HC)
            for i in range(-3, 4):
                for j in range(-3, 4):
                    for (qx, qz, lj) in allh.get((kx + i, kz + j), ()):
                        if lj == li: continue
                        vx, vz = qx - ex, qz - ez; dd = math.hypot(vx, vz)
                        if 2.0 < dd < reach and (vx * dx + vz * dz) / dd > 0.45 and (best is None or dd < best[0]): best = (dd, qx, qz)
            if best is not None:
                n_ = max(int(best[0] // STEP), 1)
                ext = [(ex + (best[1] - ex) * t / n_, ez + (best[2] - ez) * t / n_) for t in range(1, n_ + 1)]
                Q = Q + ext; joined += 1
            P = Q if end else Q[::-1]
        lines[li] = (P, fam, a)
    made = 0
    for P, fam, a in lines:
        P = np.array(P)
        if len(P) < 3 or float(np.sum(np.hypot(*np.diff(P, axis=0).T))) < (60 if a else 100): continue   # no stubs
        roads.append(dict(id=f'{cid}_{made}', kind=art_kind if a else kind, name='', pts2=resample(P, 4.0))); made += 1
    return made, len(seeds), joined

# radial avenues of Ciudad Alta (centre to the ring road) first: the city's streets align with them
for i, p in enumerate(rp[::2]):
    add_route(f'avenida{i}', 'avenue', [off(cxz('ciudad'), 40, 30), p], ['Av. Juárez', 'Av. del Puerto', 'Av. de la Sierra', 'Av. Reforma', 'Av. Volcán', 'Av. Hidalgo', 'Av. Morelos', 'Av. Libertad'][i % 8])
log('city streets')
metro_m = C['metro'].astype(np.float32); col_m = C['colonial'].astype(np.float32); mini_m = C['mini'].astype(np.float32)
print('  ciudad', tensor_streets('ciudad', metro_m, cxz('ciudad'), 1600, 26, (78, 120), 2.2, 0.6), flush=True)
print('  san_lucero', tensor_streets('san_lucero', col_m, cxz('san_lucero'), 800, 9, (72, 100), 3.0, 1.0), flush=True)
for m in ('tlacotal', 'puerto_chico', 'los_magueyes'):
    print('  ', m, tensor_streets(m, ribbon(mini_m, cxz(m), CITIES[m]['r'] * 0.8, CITIES[m]['r'] * 2.2), cxz(m), CITIES[m]['r'] * 1.6, 3, (66, 96), 2.5, 1.0), flush=True)
log('streets done, total roads', len(roads))
# loose ends: a road piece that stops a little short of another road (where two routes merged) is joined to it
HJ0 = {}
for ri, r in enumerate(roads):
    for pi, (x, z) in enumerate(r['pts2'][::2]): HJ0.setdefault((int(x // 40), int(z // 40)), []).append((ri, float(x), float(z)))
def nearest_other(x, z, ri, reach):
    best = None; kx, kz = int(x // 40), int(z // 40); n = int(reach // 40) + 1
    for i in range(-n, n + 1):
        for j in range(-n, n + 1):
            for (rj, qx, qz) in HJ0.get((kx + i, kz + j), ()):
                if rj == ri: continue
                d = math.hypot(qx - x, qz - z)
                if d < reach and (best is None or d < best[0]): best = (d, qx, qz)
    return best
fixed = 0
for ri, r in enumerate(roads):
    if r['kind'] not in ('hwy', 'ring', 'road', 'avenue', 'dirt'): continue
    P = r['pts2']
    for end in (0, 1):
        x, z = (P[-1] if end else P[0])
        b = nearest_other(x, z, ri, 120.0)
        if b is None or b[0] < 8.0: continue
        n_ = max(int(b[0] // 4.0), 1)
        ext = np.array([(x + (b[1] - x) * t / n_, z + (b[2] - z) * t / n_) for t in range(1, n_ + 1)])
        # only where the straight joint can be driven: not down a cliff (it made walls) and not through water
        hh = sample(np.r_[x, ext[:, 0]], np.r_[z, ext[:, 1]], h)
        if abs(hh[-1] - hh[0]) > 0.14 * b[0] or np.abs(np.diff(hh)).max() > 4.0 * 0.3 or (sample(ext[:, 0], ext[:, 1], WATERF) > 0.2).any():
            continue
        P = np.vstack([P, ext]) if end else np.vstack([ext[::-1], P])
        fixed += 1
    r['pts2'] = P
log('joined loose road ends', fixed)

# ---------------------------------------------------------------- profiles (heights) with crossings pinned, then carving
PIN = {}
def pin_key(x, z): return (int(x // 8), int(z // 8))
def pin_get(x, z):
    best, bd = None, 9.0
    kx, kz = pin_key(x, z)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for (px, pz, py) in PIN.get((kx + i, kz + j), ()):
                d = math.hypot(px - x, pz - z)
                if d < bd: bd, best = d, py
    return best
order = ['hwy', 'ring', 'avenue', 'road', 'calle', 'street', 'dirt']
roads.sort(key=lambda r: order.index(r['kind']))
# The steepest grade each kind of road has on the ground. A town street may not sit in a cutting or on a bank
# deeper than STREET_CUT (houses line it): where it would, the street ends instead of climbing the hill as a wall.
GRADE = {'hwy': 0.06, 'ring': 0.06, 'avenue': 0.08, 'road': 0.10, 'calle': 0.14, 'street': 0.18, 'dirt': 0.16}
# where the land itself climbs faster along the route (a road up a mountain), the road may climb up to this, so it
# does not end up in a trench a hundred metres deep
GRADE_MAX = {'hwy': 0.10, 'ring': 0.12, 'avenue': 0.12, 'road': 0.15, 'calle': 0.16, 'street': 0.20, 'dirt': 0.24}
STREET_CUT = 3.5
STREET_MIN = 40.0                                        # shorter street pieces are dropped (m)
RIVER = (dist_r < 4).astype(np.float32)
LAKEF = C['lake'].astype(np.float32)


def lipschitz(v, seg, g, upper):
    """The profile nearest v that never climbs faster than g: upper=True is the highest one under v (it cuts the
    crests), upper=False the lowest one over v (it fills the dips). +-inf in v means no limit there."""
    v = [float(a) for a in v]; s = [float(a) for a in np.broadcast_to(g, np.shape(seg)) * seg]    # g: per segment
    if upper:
        for i in range(1, len(v)): v[i] = min(v[i], v[i - 1] + s[i - 1])
        for i in range(len(v) - 2, -1, -1): v[i] = min(v[i], v[i + 1] + s[i])
    else:
        for i in range(1, len(v)): v[i] = max(v[i], v[i - 1] - s[i - 1])
        for i in range(len(v) - 2, -1, -1): v[i] = max(v[i], v[i + 1] - s[i])
    return np.array(v)


def soften(v, k=2):
    pad = np.concatenate([np.full(k, v[0]), v, np.full(k, v[-1])])
    return np.convolve(pad, np.ones(2 * k + 1) / (2 * k + 1), 'same')[k:-k]


def profile(pts, kind):
    """Heights along a road: as close to the ground as the grade allows, half cutting and half filling (the
    average of the cut-only and fill-only profiles stays within the grade). Crossings with roads done before are
    pinned to their heights, with ramps at 1.5x the grade; bridges stay 4 m over the river with ramps up to them."""
    t = np.maximum(sample(pts[:, 0], pts[:, 1], h), 1.5)
    ts = soften(t)                                       # bumps shorter than ~20 m are not the road's business
    seg = np.maximum(np.hypot(*np.diff(pts, axis=0).T), 0.1)
    # the grade the land needs along the route (over ~160 m, widened by ~240 m), between the kind's usual and maximum
    big = soften(t, 20) if len(t) > 45 else ts
    need = np.abs(np.diff(big)) / seg
    need = np.array([need[max(i - 30, 0):i + 30].max() for i in range(len(need))]) if len(need) else need
    g = np.clip(need * 1.15, GRADE[kind], GRADE_MAX[kind])
    prof = 0.5 * (lipschitz(ts, seg, g, True) + lipschitz(ts, seg, g, False))
    river = sample(pts[:, 0], pts[:, 1], RIVER) > 0.3
    wet = sample(pts[:, 0], pts[:, 1], WATERF) > 0.3
    br = river | wet                                     # over water the road is a deck, never a dam in the water
    if br.any():
        lake = sample(pts[:, 0], pts[:, 1], LAKEF) > 0.3
        deck = np.where(river, t + 4.0, np.where(lake, D['lake']['level'] + 1.2, 1.2))
        prof = np.maximum(prof, lipschitz(np.where(br, deck, -np.inf), seg, g, False))
    pinned = [pin_get(x, z) for x, z in pts]
    pmask = np.array([v is not None for v in pinned])
    lo = hi = clash = None
    if pmask.any():
        pv = np.array([v if v is not None else 0.0 for v in pinned])
        g2 = np.maximum(g, 0.08) * 1.5
        hi = lipschitz(np.where(pmask, pv, np.inf), seg, g2, True)
        lo = lipschitz(np.where(pmask, pv, -np.inf), seg, g2, False)
        clash = lo > hi                                  # two crossings too close for their heights: meet halfway
        prof = np.where(clash, 0.5 * (lo + hi), np.clip(prof, lo, hi))
    prof = soften(prof)                                  # crests and dips round off over ~20 m
    if pmask.any():
        prof = np.where(clash, prof, np.clip(prof, lo, hi))
    return prof, t, br


def finish(r, prof, br):
    pts = r['pts2']
    for (x, z), y in zip(pts, prof):
        PIN.setdefault(pin_key(x, z), []).append((x, z, float(y)))
    r['pts'] = np.round(np.column_stack([pts[:, 0], prof, pts[:, 1]]), 2)
    r['hw'] = KIND[r['kind']][0]; r['bridge'] = br
    done.append(r)


done = []; cut_streets = 0; dropped_m = 0.0; deep = []
for r in roads:
    pts = r['pts2']
    if len(pts) < 2: continue
    prof, t, br = profile(pts, r['kind'])
    if r['kind'] in ('street', 'calle'):
        bad = np.abs(prof - t) > STREET_CUT
        if bad.any():
            cut_streets += 1; dropped_m += 4.0 * float(bad.sum())
            runs, cur = [], []
            for i, b in enumerate(bad):
                if not b: cur.append(i)
                elif cur: runs.append(cur); cur = []
            if cur: runs.append(cur)
            n = 0
            for run in runs:
                if len(run) * 4.0 < STREET_MIN: continue
                piece = dict(r, id=r['id'] if n == 0 else f"{r['id']}s{n}", pts2=pts[run])
                pp, _, pb = profile(piece['pts2'], r['kind'])
                finish(piece, pp, pb); n += 1
            continue
    if r['kind'] not in ('street', 'calle') and np.abs(prof - t)[~br].max(initial=0) > 25.0:
        deep.append((r['id'], round(float(np.abs(prof - t)[~br].max()), 1)))
    finish(r, prof, br)
roads[:] = done
if deep: log('roads with cuttings or banks over 25 m:', deep)
# where a road passes over another one (or over itself, in a climbing loop) with no junction there, the upper one is
# a bridge: its deck keeps its height and the ground is cut for the lower one only (before, the two heights fought
# over the same ground and made a wall across both roads)
_pt = np.vstack([np.column_stack([r['pts'][:, [0, 2]], np.full(len(r['pts']), k), np.arange(len(r['pts']))]) for k, r in enumerate(roads)])
_pairs = cKDTree(_pt[:, :2]).query_pairs(2 * max(v[0] for v in KIND.values()) + 2.0, output_type='ndarray')
over = 0
for a, b in _pairs:
    ra, ia, rb, ib = int(_pt[a, 2]), int(_pt[a, 3]), int(_pt[b, 2]), int(_pt[b, 3])
    if ra == rb and abs(ia - ib) * 4.0 < 60.0: continue
    A_, B_ = roads[ra], roads[rb]
    if math.hypot(*(_pt[a, :2] - _pt[b, :2])) > A_['hw'] + B_['hw'] + 2.0: continue
    dy = A_['pts'][ia][1] - B_['pts'][ib][1]
    if abs(dy) < 4.0: continue
    up, iu = (A_, ia) if dy > 0 else (B_, ib)
    up['bridge'][max(iu - 3, 0):iu + 4] = True; over += 1
log('overpasses (upper road made a bridge):', over, 'points')
log('profiles; streets cut where they would climb as a wall:', cut_streets, 'streets, %.1f km dropped' % (dropped_m / 1000))
# the ground follows the roads: cuttings and embankments as wide as they are deep (about 32 degrees), so a road
# that runs through a hill has sloped sides instead of walls, and a road on a bank has a slope down to the field
best_d = np.full(h.shape, 1e9, np.float32); best_h = np.zeros_like(h)
for r in roads:
    hw = r['hw']; R = hw + 46; P = r['pts']; B = r['bridge']
    for i in range(len(P) - 1):
        if B[i] and B[i + 1]: continue
        (x0, y0, z0), (x1, y1, z1) = P[i], P[i + 1]
        i0, i1 = max(int((min(z0, z1) - R + SIZE / 2) / CELL), 0), min(int((max(z0, z1) + R + SIZE / 2) / CELL) + 1, N - 1)
        j0, j1 = max(int((min(x0, x1) - R + SIZE / 2) / CELL), 0), min(int((max(x0, x1) + R + SIZE / 2) / CELL) + 1, N - 1)
        if i0 > i1 or j0 > j1: continue
        sub = (slice(i0, i1 + 1), slice(j0, j1 + 1)); vx, vz = x1 - x0, z1 - z0; L2 = max(vx * vx + vz * vz, 1e-6)
        tt = np.clip(((X[sub] - x0) * vx + (Z[sub] - z0) * vz) / L2, 0, 1)
        d = np.hypot(X[sub] - (x0 + tt * vx), Z[sub] - (z0 + tt * vz)) - hw
        b = d < best_d[sub]; best_d[sub] = np.where(b, d, best_d[sub]); best_h[sub] = np.where(b, y0 + tt * (y1 - y0), best_h[sub])
delta = best_h - 0.15 - h
band = np.clip(5.0 + 1.6 * np.abs(delta), 8.0, 45.0)
x_ = np.clip((best_d - 1.0) / band, 0, 1)
w = 1 - x_ ** 2 * (3 - 2 * x_)
h2 = h + delta * w * (~water | (best_d < 1.5))         # under the road itself even at the water's edge
h2.astype('<f4').tofile(os.path.join(W, 'height_roads.bin'))
log('carved')

# ---------------------------------------------------------------- graph: junctions and edges
HJ = {}
for ri, r in enumerate(roads):
    for pi, (x, y, z) in enumerate(r['pts']):
        HJ.setdefault((int(x // 6), int(z // 6)), []).append((ri, pi, x, z))
junction = [set() for _ in roads]
for ri, r in enumerate(roads):
    for pi, (x, y, z) in enumerate(r['pts']):
        kx, kz = int(x // 6), int(z // 6)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for (rj, pj, qx, qz) in HJ.get((kx + i, kz + j), ()):
                    if rj != ri and math.hypot(qx - x, qz - z) < 7.0:
                        junction[ri].add(pi); break
# a road that ends a few metres short of another (smoothing moves lines a little) gets a connector to it,
# so the GPS can always get from one to the other
connectors = []
for ri, r in enumerate(roads):
    P = r['pts']
    for end in (0, len(P) - 1):
        if end in junction[ri]: continue
        x, _, z = P[end]; kx, kz = int(x // 6), int(z // 6); best = None
        for i in range(-8, 9):
            for j in range(-8, 9):
                for (rj, pj, qx, qz) in HJ.get((kx + i, kz + j), ()):
                    d = math.hypot(qx - x, qz - z)
                    if rj != ri and d < 45.0 and (best is None or d < best[0]): best = (d, rj, pj)
        if best is not None:
            junction[ri].add(end); junction[best[1]].add(best[2]); connectors.append((ri, end, best[1], best[2], best[0]))
nodes = []; NH = {}
def node_at(x, y, z):
    kx, kz = int(x // 12), int(z // 12)
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for ni in NH.get((kx + i, kz + j), ()):
                if math.hypot(nodes[ni][0] - x, nodes[ni][2] - z) < 12: return ni
    nodes.append((round(float(x), 1), round(float(y), 1), round(float(z), 1))); NH.setdefault((kx, kz), []).append(len(nodes) - 1); return len(nodes) - 1
edges = []
for ri, r in enumerate(roads):
    P = r['pts']; js = sorted(junction[ri] | {0, len(P) - 1})
    # collapse runs of junction points into one
    keep = [js[0]] + [b for a, b in zip(js[:-1], js[1:]) if b - a > 3]
    if keep[-1] != len(P) - 1: keep.append(len(P) - 1)
    for a, b in zip(keep[:-1], keep[1:]):
        na, nb = node_at(*P[a]), node_at(*P[b])
        if na == nb: continue
        L = float(np.sum(np.hypot(*np.diff(P[a:b + 1, [0, 2]], axis=0).T)))
        edges.append([na, nb, ri, int(a), int(b), round(L, 1)])
for ri, end, rj, pj, d in connectors:                      # road index -1: a straight connector between the two nodes
    na, nb = node_at(*roads[ri]['pts'][end]), node_at(*roads[rj]['pts'][pj])
    if na != nb: edges.append([na, nb, -1, 0, 0, round(float(d), 1)])
log('graph', len(nodes), 'nodes', len(edges), 'edges', len(connectors), 'connectors')

# ---------------------------------------------------------------- events spread over the state
def road_by(rid): return next((r for r in roads if r['id'] == rid), None)
def at(rid, t):
    if road_by(rid) is None: return None
    P = road_by(rid)['pts']; i = int(np.clip(t, 0, 1) * (len(P) - 1)); return [round(float(P[i][0]), 1), round(float(P[i][1]), 1), round(float(P[i][2]), 1)]
def curvy_spot(rid):
    if road_by(rid) is None: return 0.5
    P = road_by(rid)['pts'][:, [0, 2]]
    if len(P) < 60: return 0.5
    ang = np.unwrap(np.arctan2(*np.diff(P, axis=0).T[::-1]))
    curv = np.abs(np.convolve(np.diff(ang), np.ones(25), 'same'))
    return float(np.argmax(curv) / len(P))
def straight_spot(rid):
    if road_by(rid) is None: return 0.5
    P = road_by(rid)['pts'][:, [0, 2]]
    ang = np.unwrap(np.arctan2(*np.diff(P, axis=0).T[::-1]))
    curv = np.abs(np.convolve(np.diff(ang), np.ones(40), 'same'))
    return float(np.argmin(curv[20:-20]) + 20) / len(P) if len(curv) > 60 else 0.5
EV = []
def ev(eid, kind, name, pos, **kw):
    if pos is None: log('  skipped event', eid); return
    EV.append(dict(id=eid, type=kind, name=name, pos=pos, **kw))
ev('festival', 'festival', 'Festival Horizonte', [FEST[0], round(float(sample(*FEST, h)), 1), FEST[1]])
ev('primer_dia', 'historia', 'El Primer Día', at('autopista_valle', 0.47), idea=51)
ev('entrega_urgente', 'historia', 'Entrega Urgente', at('autopista_valle', 0.1), idea=52, goal='Lleva el paquete de San Lucero a Ciudad Alta sin dañarlo')
ev('taxi', 'historia', 'Taxi de Ciudad Alta', at('avenida0', 0.3), idea=53)
ev('llega_tiempo', 'historia', 'Llega a Tiempo', at('carretera_lago', 0.9), idea=58, goal='Llega de Tlacotal a la boda en Puerto Chico antes de que empiece')
ev('mecanico', 'historia', 'El Mecánico', at('valle_norte', 0.85), idea=54)
ev('sprint_sierra', 'asfalto', 'Sprint de la Sierra', at('mirador', 0.0), idea=2, route='mirador')
ev('bajada_mirador', 'asfalto', 'Bajada del Mirador', at('mirador', 1.0), idea=3, route='mirador', reverse=True)
ev('autopista_fondo', 'asfalto', 'Autopista a Fondo', at('autopista_norte', 0.2), idea=4, route='autopista_norte')
ev('circuito_lucero', 'asfalto', 'Circuito de San Lucero', at('san_lucero_lago', 0.05), idea=1)
ev('periferico', 'asfalto', 'Vuelta al Periférico', at('periferico', 0.1), idea=8, route='periferico')
ev('costera', 'asfalto', 'Sprint de la Costa', at('costera_sur', 0.05), idea=47, route='costera_sur')
ev('rally_bosque', 'tierra', 'Rally del Bosque', at('rally_bosque', 0.0), idea=13, route='rally_bosque')
ev('brecha_rio', 'tierra', 'Brecha del Río', at('rio', 0.0), idea=14, route='rio')
ev('subida_antena', 'tierra', 'Subida a la Antena', at('antena', 0.0), idea=18, route='antena')
ev('ruta_ceniza', 'tierra', 'Escape del Volcán', at('ceniza', 0.0), idea=41, route='ceniza')
ev('playa', 'tierra', 'Carrera de la Playa', at('playa_oeste', 0.0), idea=78, route='playa_oeste')
ev('magueyes', 'tierra', 'Ruta de los Magueyes', at('brecha0', 0.0), idea=75)
ev('barranca', 'tierra', 'La Barranca', at('barranca_borde', 0.2), idea=76, route='barranca_borde')
ev('cumbre', 'desafio', 'Escalera al Cielo', at('volcan', 0.0), idea=31, route='volcan')
for i, rid in enumerate(['autopista_valle', 'autopista_norte', 'costera_sur']):
    ev(f'radar{i}', 'desafio', 'Radar de Velocidad', at(rid, straight_spot(rid)), idea=23)
for i, rid in enumerate(['sierra', 'volcan', 'meseta']):
    ev(f'derrape{i}', 'desafio', 'Zona de Derrape', at(rid, curvy_spot(rid)), idea=26)
for i, rid in enumerate(['autopista_costa', 'ribera_norte']):
    ev(f'zona_vel{i}', 'desafio', 'Zona de Velocidad', at(rid, 0.5), idea=24)
for i, rid in enumerate(['crater', 'playa_oeste']):
    ev(f'salto{i}', 'desafio', 'Salto Largo', at(rid, 0.6), idea=25)
ev('cometa', 'especial', 'El Cometa', at('punta_azul', 1.0), idea=38)
ev('leyenda', 'especial', 'Carrera de Leyenda', at('ribera_sur', 0.5), idea=40)
hi = [('mirador_sierra', (-2650, -3500)), ('mirador_volcan', (560, 1520)), ('mirador_antena', (450, -3500)), ('mirador_punta', (2950, 3350))]
for eid, p in hi: ev(eid, 'exploracion', 'Mirador', [p[0], round(float(sample(*p, h)), 1), p[1]], idea=45)
dirt = [r for r in roads if r['kind'] == 'dirt']
for i in range(12):
    r = dirt[rng.integers(len(dirt))]; P = r['pts'][rng.integers(len(r['pts']))]
    ev(f'letrero{i}', 'exploracion', 'Letrero de Bonus', [round(float(P[0]), 1), round(float(P[1]), 1), round(float(P[2]), 1)], idea=44)
for i in range(3):
    r = dirt[rng.integers(len(dirt))]; P = r['pts'][-1]
    ev(f'granero{i}', 'exploracion', 'Granero Olvidado', [round(float(P[0]), 1), round(float(P[1]), 1), round(float(P[2]), 1)], idea=43)
# what each event is about (ideas from CLAUDE.md), difficulty 1-3 and reward in credits
INFO = {
    51: ('Tutorial de manejo: acelera, frena para girar y aprende a derrapar.', 1, 5000),
    52: ('Lleva el paquete de San Lucero a Ciudad Alta sin dañarlo.', 2, 12000),
    53: ('Lleva pasajeros por Ciudad Alta sin chocar: cada golpe baja la propina.', 2, 10000),
    54: ('Lupe necesita piezas para su taller. Búscalas por todo el estado.', 1, 8000),
    58: ('Llega de Tlacotal a la boda en Puerto Chico antes de que empiece.', 3, 15000),
    1: ('Tres vueltas por las calles empedradas de San Lucero, entre casas de colores.', 2, 9000),
    2: ('De la base de la sierra hasta el mirador, subiendo curva tras curva.', 2, 9000),
    3: ('El mismo camino del mirador, cuesta abajo y con curvas cerradas.', 3, 11000),
    4: ('Una recta larga en la autopista: gana el que llegue más rápido.', 1, 7000),
    8: ('Una vuelta completa al Periférico de Ciudad Alta.', 2, 10000),
    47: ('La costera del sur, entre playas y acantilados.', 2, 9000),
    13: ('Tierra suelta entre pinos, con saltos y curvas ciegas.', 2, 9000),
    14: ('Una brecha que cruza el río varias veces.', 2, 9000),
    18: ('Terracería empinada hasta la antena, en la cima de la meseta.', 3, 11000),
    41: ('Baja del volcán por la ruta de la ceniza.', 3, 12000),
    78: ('Carrera sobre la arena de las playas del poniente.', 2, 9000),
    75: ('Tierra entre campos de maguey y ranchos.', 1, 7000),
    76: ('Un camino de tierra junto al precipicio de la barranca.', 3, 12000),
    31: ('Sube el volcán en menos de tres minutos.', 3, 8000),
    23: ('Pasa por el radar a la mayor velocidad posible.', 1, 3000),
    24: ('Mantén la mayor velocidad promedio en todo el tramo.', 2, 4000),
    25: ('Salta lo más lejos que puedas.', 2, 4000),
    26: ('Encadena derrapes en las curvas para sumar puntos.', 2, 4000),
    38: ('Persigue una luz que cruza el cielo hasta donde cae.', 3, 25000),
    40: ('Un rival famoso y muy rápido te reta en la ribera del lago.', 3, 30000),
    45: ('Llega a uno de los puntos más altos del estado.', 1, 2000),
    44: ('Rompe el letrero para ganar puntos de experiencia.', 1, 1000),
    43: ('Un carro abandonado espera dentro del granero.', 1, 5000),
}
GIVERS = {'primer_dia': ('Mariana', 'M'), 'mecanico': ('Lupe', 'L'), 'entrega_urgente': ('Don Chema', 'C'),
          'taxi': ('Don Chema', 'C'), 'llega_tiempo': ('Mariana', 'M')}
CHAIN = ['primer_dia', 'mecanico', 'entrega_urgente', 'taxi', 'llega_tiempo']           # story missions unlock in this order
NAMES = {e['id']: e['name'] for e in EV}
for e in EV:
    if e.get('idea') in INFO:
        d, diff, rew = INFO[e['idea']]; e['desc'] = e.get('goal', d); e['difficulty'] = diff; e['reward'] = rew
    if e['type'] == 'festival': e['desc'] = 'Tu base: el corazón del festival. Desde aquí empiezan las misiones.'
    if e.get('route') and road_by(e['route']) is not None:
        e['length'] = round(sum(float(np.sum(np.hypot(*np.diff(r['pts'][:, [0, 2]], axis=0).T))) for r in roads
                                if r['id'] == e['route'] or r['id'].startswith(e['route'] + '_')))
    if e['id'] in GIVERS: e['giver'], e['letter'] = GIVERS[e['id']]
    e['status'] = 'available'
    if e['id'] in CHAIN and CHAIN.index(e['id']) > 0:
        e['status'] = 'locked'; e['requires'] = 'Completa «%s»' % NAMES[CHAIN[CHAIN.index(e['id']) - 1]]
    if e['id'] == 'leyenda': e['status'] = 'locked'; e['requires'] = 'Gana 3 carreras de asfalto'
    if e['id'] == 'cometa': e['status'] = 'locked'; e['requires'] = 'Completa la historia'
log('events', len(EV))

out_roads = [dict(id=r['id'], kind=r['kind'], name=r['name'], hw=r['hw'], pts=r['pts'].tolist(),
                  bridge=[int(i) for i in np.nonzero(r['bridge'])[0]]) for r in roads]
json.dump(dict(roads=out_roads, graph=dict(nodes=nodes, edges=edges), districts=DISTRICTS), open(os.path.join(W, 'roads.json'), 'w'), separators=(',', ':'))
json.dump(dict(events=EV), open(os.path.join(W, 'events.json'), 'w'), ensure_ascii=False, indent=1)
log('done', len(roads), 'roads,', sum(len(r['pts']) for r in out_roads), 'points')
