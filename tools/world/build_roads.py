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
ghost = np.zeros((GN, GN), bool)                                    # cells of a guide route: cheap to follow, but no road
urban_g = sample(GX.ravel(), GZ.ravel(), (C['metro'].astype(np.float32) + C['colonial'].astype(np.float32) + C['mini'].astype(np.float32))).reshape(GN, GN) > 0.2
def dilate(m, r):
    o = m.copy()
    for _ in range(r):
        n = o.copy(); n[1:] |= o[:-1]; n[:-1] |= o[1:]; n[:, 1:] |= o[:, :-1]; n[:, :-1] |= o[:, 1:]; o = n
    return o
NB = [(-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0), (-1, -1, 1.414), (-1, 1, 1.414), (1, -1, 1.414), (1, 1, 1.414),
      (-2, -1, 2.236), (-2, 1, 2.236), (2, -1, 2.236), (2, 1, 2.236), (-1, -2, 2.236), (1, -2, 2.236), (-1, 2, 2.236), (1, 2, 2.236)]

def gcell(p): return int(round((p[1] + SIZE / 2) / G)), int(round((p[0] + SIZE / 2) / G))

def astar(a, b, max_grade, reuse=0.5, margin=1600.0, mark=None):
    sz, sx = gcell(a); tz, tx = gcell(b)
    z0 = max(min(sz, tz) - int(margin / G), 1); z1 = min(max(sz, tz) + int(margin / G), GN - 2)
    x0 = max(min(sx, tx) - int(margin / G), 1); x1 = min(max(sx, tx) + int(margin / G), GN - 2)
    W_, H_ = x1 - x0 + 1, z1 - z0 + 1
    dist = np.full(H_ * W_, np.inf); prev = np.full(H_ * W_, -1, np.int64)
    s = (sz - z0) * W_ + (sx - x0); t = (tz - z0) * W_ + (tx - x0)
    dist[s] = 0; pq = [(0.0, s)]
    taken = used | ghost
    near = dilate(taken, 5) & ~taken & ~urban_g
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
            if taken[nz, nx]: step *= reuse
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
    own = used if mark is None else (used | mark)                    # a guide route also meets its own earlier legs
    shared = [bool(own[gcell((x, z))]) for x, z in path]
    for x, z in path: (used if mark is None else mark)[gcell((x, z))] = True
    return [a] + path[1:-1] + [b], shared

KIND = {  # half width, max grade, smoothing (point stride, chaikin passes)
    'hwy': (8.0, 0.05, 5, 5), 'ring': (7.5, 0.05, 4, 5), 'avenue': (6.5, 0.07, 3, 4), 'road': (5.0, 0.09, 3, 4),
    'street': (4.0, 0.13, 1, 2), 'calle': (5.0, 0.11, 1, 2), 'dirt': (3.8, 0.15, 3, 4)}
roads = []
def add_route(rid, kind, way, name='', guide=False):
    """Routes through the waypoints; a leg that cannot be routed splits the road instead of jumping. A guide route
    (`guide`) only marks its cells in `ghost` (routes after it follow them as if it were there) and is dropped later."""
    way = [land_pt(p) for p in way]
    pieces, pts, snap = [], [], []
    existing = np.vstack([r['pts2'] for r in roads if not r.get('guide')] or [np.zeros((0, 2))])
    def close(join_end):
        if len(pts) > 4: pieces.append(list(pts)); snap.append((pts_start_join[0], join_end))
    pts_start_join = [False]
    for a, b in zip(way[:-1], way[1:]):
        res = astar(a, b, KIND[kind][1] * 1.5, mark=ghost if guide else None)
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
        r = dict(id=rid if k == 0 else f'{rid}_{k}', kind=kind, name=name, pts2=rs, guide=guide); roads.append(r); made.append(r)
    # a piece that starts or ends where the route ran over one of its own earlier pieces is carried on to that piece
    # (only other roads were snapped to: the Costera del Sur, which loops back over itself, was left 34 m short of itself)
    for k, r in enumerate(made):
        for end, flag in ((0, snap[k][0]), (-1, snap[k][1])):
            if not flag: continue
            a = r['pts2'][end]
            if len(existing) and np.hypot(existing[:, 0] - a[0], existing[:, 1] - a[1]).min() < 7.0: continue
            own = [o['pts2'] for o in made if o is not r]
            if not own: continue
            O = np.vstack(own); d = np.hypot(O[:, 0] - a[0], O[:, 1] - a[1]); j = int(np.argmin(d))
            if not 7.0 <= d[j] < 40.0: continue
            m_ = max(int(math.ceil(d[j] / 4.0)), 1)
            seg = np.array([a + (O[j] - a) * t / m_ for t in range(1, m_ + 1)])
            r['pts2'] = np.vstack([seg[::-1], r['pts2']]) if end == 0 else np.vstack([r['pts2'], seg])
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
# the ring road of Ciudad Alta: points around the centre, skipping the bay. A point that falls on high ground (the
# volcano's flank west of the city is 300-500 m up, the city ~30 m) is pulled in towards the centre until it is no
# more than RING_RISE above the city: before, the ring climbed the volcano in switchbacks and a spiral, and the legs
# to and from those points left three arcs of ring road that ended in the fields. That first ring is still routed here,
# as a guide only (the roads after it follow its cells as before, so they and the towns keep their shape); the real
# ring is routed once the main network is done.
RING_RISE = 60.0
def ring_points(pull):
    mx, mz = cxz('ciudad'); ring = []; ring_h = float(sample(mx, mz, h))
    for a in np.linspace(0, 2 * np.pi, 16, endpoint=False):
        for sc in (np.arange(1.0, 0.44, -0.05) if pull else (1.0,)):
            p = (mx + 1350 * sc * math.cos(a), mz + 1100 * sc * math.sin(a))
            if not pull or sample(p[0], p[1], h) <= ring_h + RING_RISE: break
        else: continue
        if sample(p[0], p[1], water.astype(np.float32)) < 0.2 and abs(p[0]) < 3900 and abs(p[1]) < 3900: ring.append((a, p))
    ring.sort(); rp = [p for _, p in ring]
    gaps = [i for i in range(len(ring)) if (ring[(i + 1) % len(ring)][0] - ring[i][0]) % (2 * np.pi) > 0.6]
    start = (gaps[0] + 1) % len(rp) if gaps else 0
    return rp[start:] + rp[:start]
add_route('periferico', 'ring', ring_points(False), 'Periférico', guide=True)
# its legs up the volcano are not a guide: the real ring keeps off them, and the roads that followed them there copied
# the tangle of loops the first ring climbed in (or, eased, climbed the flank straight in a cutting 60 m deep)
ghost &= gh <= float(sample(*cxz('ciudad'), h)) + RING_RISE + 20.0
log('routing roads')
ROADS = [
    ('carretera_lago', 'road', [FEST, off(PL['tlacotal'], 140, 60)], 'Carretera del Lago'),
    ('ribera_norte', 'road', [off(PL['tlacotal'], 60, -160), (-1900, -1500), (-2650, -1300), (-2750, -400)], 'Ribera Norte'),
    ('ribera_sur', 'road', [(-2750, -400), (-2500, 650), (-1650, 600), off(PL['tlacotal'], 80, 120)], 'Ribera Sur'),
    ('sierra', 'road', [off(PL['tlacotal'], 0, -200), PL['montana'], (-1500, -3150)], 'Carretera de la Sierra'),
    ('mirador', 'road', [PL['montana'], (-2650, -3500)], 'Subida al Mirador'),
    ('meseta', 'road', [PL['montana'], (-600, -2500), (400, -2900), (900, -2400)], 'Cruce de la Meseta'),
    ('barranca_borde', 'road', [off(PL['los_magueyes'], 200, -200), (2000, -2900), (2700, -3500)], 'Camino de la Barranca'),
    # (-759, 805): it leaves San Lucero for the autopista as it always did (the town's streets follow it), then climbs
    ('volcan', 'road', [off(cxz('san_lucero'), 450, 150), (-759, 805), (-200, 2300), (200, 1950)], 'Subida al Volcán'),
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
    ('rio', [(300, -900), (1100, -400), (1500, 300)], 'Brecha del Río'),
    # la Ceniza runs across the volcano's southern slope (points on the way: else the route went round the whole
    # volcano on other roads, which cost less than crossing the slope, and only its last 700 m were left). The
    # points between x 250 and 450 climb steadily up the slope (451 m to 490 m): one point in the gully at (340,
    # 2340) made it drop to 426 m and climb back in a full spiral over itself, a 5.5 m hairpin the cars could not take
    ('ceniza', [(-200, 2300), (400, 2316), (790, 2520), (1500, 1900)], 'Ruta de la Ceniza'),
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
        if (used_before | ghost)[max(zi - 2, 0):zi + 3, max(xi - 2, 0):xi + 3].any(): near += 1
    if near > 0.3 * len(P2):
        for r_ in r_new: roads.remove(r_)
        used[:] = used_before; continue
    used_before[:] = used
    spurs += 1
roads[:] = [r for r in roads if not r['guide']]
rp = ring_points(True)
add_route('periferico', 'ring', rp, 'Periférico')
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
# The towns are drawn from a random generator of their own, started where the shared one stood when they were first
# drawn: the main network before them draws from the shared one a varying number of times (the farm spurs retry until
# 45 fit), so any change there (the ring road kept off the volcano) redrew every town's streets and houses.
rng = np.random.default_rng()
rng.bit_generator.state = {'bit_generator': 'PCG64', 'has_uint32': 0, 'uinteger': 0,
                           'state': {'state': 142060134529907427381553271378595378977, 'inc': 332724090758049132448979897138935081983}}
metro_m = C['metro'].astype(np.float32); col_m = C['colonial'].astype(np.float32); mini_m = C['mini'].astype(np.float32)
print('  ciudad', tensor_streets('ciudad', metro_m, cxz('ciudad'), 1600, 26, (78, 120), 2.2, 0.6), flush=True)
print('  san_lucero', tensor_streets('san_lucero', col_m, cxz('san_lucero'), 800, 9, (72, 100), 3.0, 1.0), flush=True)
for m in ('tlacotal', 'puerto_chico', 'los_magueyes'):
    print('  ', m, tensor_streets(m, ribbon(mini_m, cxz(m), CITIES[m]['r'] * 0.8, CITIES[m]['r'] * 2.2), cxz(m), CITIES[m]['r'] * 1.6, 3, (66, 96), 2.5, 1.0), flush=True)
log('streets done, total roads', len(roads))

# loose ends: a road piece that stops a little short of another road (where two routes merged) is joined to it, when
# that road is ahead of the end (one beside or behind it was joined with a stub that ran back over the road)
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
        o_ = (P[-1] - P[-2]) if end else (P[0] - P[1])          # a road behind or beside the end: no (it retraced the road)
        if (o_[0] * (b[1] - x) + o_[1] * (b[2] - z)) / (max(math.hypot(*o_), 1e-9) * b[0]) < 0.25: continue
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

# ---------------------------------------------------------------- roads that run along each other
# Two roads that share a corridor for a while (a town street traced along a main road, the streets of two towns
# that meet, a road whose end runs on along another) look like one wide road painted twice: two surfaces, two
# centre lines, cobbles beside asphalt, or two roads side by side with no room between them for a sidewalk. Where
# two roads overlap or nearly touch running the same way for DUP_MIN metres or more,
# one of them gives way there: a road that ends along the other loses that end; otherwise the lower class (in one
# class, the shorter road) is cut there. Each cut end joins the other road at a slant, like a Y junction, so the
# network stays connected.
DUP_MIN = 14.0                     # metres of shared corridor that count (shorter: a crossing or a merge)
DUP_GAP = 3.0                      # metres: edges closer than this (or overlapping): sharing the corridor
DUP_ANGLE = 30.0                   # degrees: running the same way
JOIN_AHEAD = 8.0                   # metres: a cut end joins the other road this far on, at a slant
PIECE_MIN = {'street': 40.0, 'calle': 40.0}                 # shorter pieces left after a cut are dropped (others: 24 m)
PRIO_R = {'dirt': 0, 'street': 1, 'calle': 2, 'road': 3, 'avenue': 4, 'ring': 5, 'hwy': 6}   # = the order heights are set in
def _tang(P):
    if len(P) < 2: return np.zeros_like(P)
    t = np.gradient(P, axis=0); return t / (np.linalg.norm(t, axis=1, keepdims=True) + 1e-9)
def _plen(P): return float(np.sum(np.hypot(*np.diff(P, axis=0).T))) if len(P) > 1 else 0.0
def _ahead(P, i, dist, sign):
    """The point `dist` metres along the polyline P from its point i, forwards (sign 1) or backwards (-1)."""
    left = dist; k = i
    while 0 <= k + sign < len(P):
        seg = P[k + sign] - P[k]; L = float(np.hypot(*seg))
        if L >= left: return P[k] + seg * (left / max(L, 1e-9))
        left -= L; k += sign
    return P[k]
def dedupe_corridors():
    offs = np.cumsum([0] + [len(r['pts2']) for r in roads])
    allp = np.vstack([r['pts2'] for r in roads]); own = np.repeat(np.arange(len(roads)), np.diff(offs))
    allt = np.vstack([_tang(r['pts2']) for r in roads]); tree = cKDTree(allp)
    maxhw = max(v[0] for v in KIND.values()); cosmax = math.cos(math.radians(DUP_ANGLE))
    near = {}                                                   # (a, b) -> {point of a: nearest point of b}
    for a, r in enumerate(roads):
        ha = KIND[r['kind']][0]; P = r['pts2']; T = allt[offs[a]:offs[a + 1]]
        for i, js in enumerate(tree.query_ball_point(P, ha + maxhw)):
            for j in js:
                b = int(own[j])
                if b == a: continue
                d = float(np.hypot(*(allp[j] - P[i])))
                if d > ha + KIND[roads[b]['kind']][0] + DUP_GAP or abs(float(np.dot(T[i], allt[j]))) < cosmax: continue
                m = near.setdefault((a, b), {})
                if i not in m or d < m[i][1]: m[i] = (j - offs[b], d)
    cuts = {}                                                   # road -> [(first, last, other road)]
    for (a, b), m in near.items():
        idx = sorted(m); runs = [[idx[0]]]
        for i in idx[1:]:
            if i - runs[-1][-1] <= 2: runs[-1].append(i)
            else: runs.append([i])
        na, nb = len(roads[a]['pts2']), len(roads[b]['pts2'])
        for run in runs:
            if _plen(roads[a]['pts2'][run[0]:run[-1] + 1]) < DUP_MIN: continue
            bi = [m[i][0] for i in run]
            end_a = run[0] <= 4 or run[-1] >= na - 5                  # within 16 m of the road's end
            end_b = min(bi) <= 4 or max(bi) >= nb - 5
            if end_a != end_b: victim = a if end_a else b
            else:
                ka = (PRIO_R[roads[a]['kind']], _plen(roads[a]['pts2']), a); kb = (PRIO_R[roads[b]['kind']], _plen(roads[b]['pts2']), b)
                victim = a if ka < kb else b
            if victim == a: cuts.setdefault(a, []).append((run[0], run[-1], b))
    out = []; n_cut = 0; dropped = 0
    for k, r in enumerate(roads):
        if k not in cuts: out.append(r); continue
        P = r['pts2']; n = len(P)
        cs = sorted(cuts[k]); merged = [list(cs[0])]
        for c in cs[1:]:
            if c[0] <= merged[-1][1] + 2: merged[-1][1] = max(merged[-1][1], c[1])
            else: merged.append(list(c))
        n_cut += len(merged)
        # the pieces between the cuts, each with the road it joins at either end (None: the road's own end)
        pieces, start, join_before = [], 0, None
        for c0, c1, other in merged:
            if c0 - 1 >= start: pieces.append((start, c0 - 1, join_before, other))
            start, join_before = c1 + 1, other
        if start <= n - 1: pieces.append((start, n - 1, join_before, None))
        made = 0
        for s, e, jb, ja in pieces:
            Q = [tuple(p) for p in P[s:e + 1]]
            for side, other in (('before', jb), ('after', ja)):
                if other is None: continue
                O = roads[other]['pts2']; end_pt = np.array(Q[0] if side == 'before' else Q[-1])
                toward = P[max(s - 1, 0)] if side == 'before' else P[min(e + 1, n - 1)]       # into the cut part
                q = int(np.argmin(np.hypot(O[:, 0] - end_pt[0], O[:, 1] - end_pt[1])))
                sign = 1 if float(np.dot(toward - end_pt, _tang(O)[q])) >= 0 else -1
                J = _ahead(O, q, max(JOIN_AHEAD, float(np.hypot(*(O[q] - end_pt)))), sign)
                # the other road ends right there (one road carries on where the other stops): meet at its end
                for oe in (O[0], O[-1]):
                    if float(np.hypot(*(oe - end_pt))) < 2.0 * JOIN_AHEAD + KIND[r['kind']][0] and float(np.dot(oe - end_pt, toward - end_pt)) >= 0:
                        J = oe
                L = float(np.hypot(*(J - end_pt))); m_ = max(int(round(L / 4.0)), 1)
                seg = [tuple(end_pt + (J - end_pt) * t / m_) for t in range(1, m_ + 1)]
                Q = (seg[::-1] + Q) if side == 'before' else (Q + seg)
            Q = np.array(Q)
            if len(Q) < 3 or _plen(Q) < PIECE_MIN.get(r['kind'], 24.0): dropped += 1; continue
            out.append(dict(r, id=r['id'] if made == 0 else f"{r['id']}_t{made}", pts2=resample(Q, 4.0))); made += 1
        if made == 0: GONE[r['id']] = P                         # all of it ran along other roads (events fall back)
    roads[:] = out
    return n_cut, dropped
GONE = {}
for _pass in range(2):
    n_cut, n_drop = dedupe_corridors()
    log('roads sharing a corridor: cut %d stretches, dropped %d short pieces' % (n_cut, n_drop))
    if not n_cut: break

# ---------------------------------------------------------------- bends a car can take
# The steepest grade each kind of road has on the ground. A town street may not sit in a cutting or on a bank
# deeper than STREET_CUT (houses line it): where it would, the street ends instead of climbing the hill as a wall.
GRADE = {'hwy': 0.06, 'ring': 0.06, 'avenue': 0.08, 'road': 0.10, 'calle': 0.14, 'street': 0.18, 'dirt': 0.16}
# where the land itself climbs faster along the route (a road up a mountain), the road may climb up to this, so it
# does not end up in a trench a hundred metres deep
GRADE_MAX = {'hwy': 0.10, 'ring': 0.12, 'avenue': 0.12, 'road': 0.15, 'calle': 0.16, 'street': 0.20, 'dirt': 0.24}
# A bend tighter than a road's half width folds the road's ribbon over itself: its inner edge runs backwards and the
# two sides of the bend overlap at different heights (a step across the road; the switchback on the Costera del Sur
# bridge had one of 1.6 m). A road that doubles back on itself (a stub retraced where a street was joined to a road
# behind it) is worse. So every road is eased to at least BEND_MIN metres of radius on its centre line: repeated
# points go; the road is split where it doubles back (a side that only runs back over the other, or a leftover stub
# under BEND_STUB metres, is dropped); the stretch around every bend that is still too tight is smoothed just enough
# (moving at most BEND_MOVE metres off its old line; the road's ends stay put); a bend that still cannot be eased within
# BEND_END points of an end cuts that end off there; and a road end that touched a road the easing moved is drawn
# back on to it.
BEND_MIN = {k: 1.5 * v[0] + 2.0 for k, v in KIND.items()}  # metres: the inner edge of the bend has >= hw / 2 + 2 m
BEND_MIN.update(hwy=20.0, ring=20.0)                         # fast roads: wider
BEND_MOVE = {'hwy': 20.0, 'ring': 20.0, 'avenue': 12.0}      # others: 8 m
BEND_BACK = 135.0                  # degrees between two segments: the road doubles back there
BEND_STUB = 12.0
BEND_END = 10                      # points (40 m): a bend this close to an end that cannot be eased cuts the end off
def _radii(P):
    """The radius of the circle through each interior point and its two neighbours (len(P) - 2 values)."""
    a, b, c = P[:-2], P[1:-1], P[2:]
    ab = np.hypot(*(b - a).T); bc = np.hypot(*(c - b).T); ca = np.hypot(*(a - c).T)
    cr = np.abs((b - a)[:, 0] * (c - a)[:, 1] - (b - a)[:, 1] * (c - a)[:, 0])
    return ab * bc * ca / np.maximum(2 * cr, 1e-9)
def _turns(P):
    """The turn (degrees) at each interior point."""
    u = np.diff(P, axis=0); u /= np.maximum(np.hypot(*u.T), 1e-9)[:, None]
    return np.degrees(np.arccos(np.clip((u[:-1] * u[1:]).sum(1), -1.0, 1.0)))
def _smooth_window(W0, sig):
    """W0 smoothed with a Gaussian of `sig` points, blended in from its two ends (which stay put)."""
    k = int(3 * sig) + 1
    w = np.exp(-0.5 * (np.arange(-k, k + 1) / sig) ** 2); w /= w.sum()
    Pp = np.pad(W0, ((k, k), (0, 0)), mode='reflect', reflect_type='odd')
    Sm = np.column_stack([np.convolve(Pp[:, 0], w, 'valid'), np.convolve(Pp[:, 1], w, 'valid')])
    i = np.arange(len(W0)); wt = np.clip(np.minimum(i, len(W0) - 1 - i) / max(k, 1), 0.0, 1.0)
    wt = wt * wt * (3 - 2 * wt)
    return resample(W0 + wt[:, None] * (Sm - W0), 4.0)
def _ease_windows(Q, rmin, cap, gmax=None, margin=18):
    """Each stretch of Q with bends under rmin, with `margin` points either side, is smoothed just enough (a wider
    Gaussian each try, from the unsmoothed stretch) for its bends to reach rmin; never moving more than `cap` metres off
    the old line (then the widest smoothing that stays within it is kept), nor shortening a stretch that climbs so much
    that it would get steeper than `gmax` allows (its wiggles are the length the road climbs with: straightened, the
    road sank into a cutting tens of metres deep)."""
    for _ in range(6):
        R = np.r_[np.inf, _radii(Q), np.inf]; bad = np.nonzero(R < rmin)[0]
        if not len(bad): break
        runs = [[bad[0], bad[0]]]
        for i in bad[1:]:
            if i - runs[-1][1] <= 2 * margin: runs[-1][1] = i
            else: runs.append([i, i])
        changed = False
        for a, b in reversed(runs):
            lo, hi = max(a - margin, 0), min(b + margin, len(Q) - 1)
            W0 = Q[lo:hi + 1]
            if len(W0) < 5: continue
            tree = cKDTree(resample(W0, 0.5)); best = None
            for sig in np.arange(1.0, 12.01, 0.5):
                W = _smooth_window(W0, sig)
                # both ways: the new line near the old one, and the old one near the new (else a serpentine collapsed
                # into a straight climb that still ran near some leg of it, and the road lost the length it climbs with)
                if max(tree.query(W)[0].max(), cKDTree(resample(W, 0.5)).query(W0)[0].max()) > cap: break
                if gmax is not None:
                    lw, lw0 = _plen(W), _plen(W0)
                    climb = abs(float(sample(W0[-1][0], W0[-1][1], h)) - float(sample(W0[0][0], W0[0][1], h)))
                    if lw < 0.97 * lw0 and climb > 0.85 * gmax * lw: break
                best = W
                if _radii(W).min() >= rmin: break
            if best is not None and len(best) >= 2:
                Q = np.vstack([Q[:lo], best, Q[hi + 1:]]); changed = True
        Q = resample(Q, 4.0)
        if not changed: break
    return Q
def ease_bends(P, kind):
    """The road P (n x 2) as one or more pieces with no bend tighter than BEND_MIN[kind] (where that can be done)."""
    rmin = BEND_MIN[kind]
    P = np.asarray(P, float)
    P = P[np.r_[True, np.hypot(*np.diff(P, axis=0).T) > 0.5]]
    if len(P) < 3: return [P]
    back = np.nonzero(_turns(P) > BEND_BACK)[0] + 1
    pieces = []; s0 = 0
    for i in list(back) + [len(P) - 1]:
        if i > s0: pieces.append(P[s0:i + 1])
        s0 = i
    # where the road doubles back, the shorter side that just runs back over the other is dropped; a hairpin whose two
    # sides part (a switchback) stays one road and is only eased (split, its pieces lost the length they climbed with)
    for k in range(len(pieces) - 1):
        A_, B_ = pieces[k], pieces[k + 1]
        if not len(A_) or not len(B_): continue
        short, other = (k, B_) if _plen(A_) <= _plen(B_) else (k + 1, A_)
        d = cKDTree(resample(other, 1.0)).query(resample(pieces[short], 2.0))[0]
        if np.median(d) < KIND[kind][0] + 1.0: pieces[short] = P[:0]
    joined = []
    for Q in pieces:
        if joined and len(Q) and len(joined[-1]) and np.allclose(joined[-1][-1], Q[0]): joined[-1] = np.vstack([joined[-1], Q[1:]])
        else: joined.append(Q)
    pieces = joined
    out = []
    for Q in pieces:
        if len(Q) < 2 or _plen(Q) < BEND_STUB: continue
        Q = _ease_windows(resample(Q, 4.0), rmin, BEND_MOVE.get(kind, 8.0), GRADE_MAX[kind])
        if len(Q) < 3: out.append(Q); continue
        # a hook left at an end (a bend still too tight in its last 40 m): the end is cut off at that bend
        R = np.r_[np.inf, _radii(Q), np.inf]
        a, b = 0, len(Q) - 1; e_ = min(BEND_END, len(Q) // 3)
        head = np.nonzero(R[1:e_ + 1] < 0.7 * rmin)[0]
        if len(head): a = int(head[-1]) + 1
        tail = np.nonzero(R[len(Q) - 1 - e_:-1] < 0.7 * rmin)[0]
        if len(tail): b = len(Q) - 1 - e_ + int(tail[0])
        Q = Q[a:b + 1]
        if len(Q) >= 2 and _plen(Q) >= BEND_STUB: out.append(resample(Q, 4.0))
    return out
# a road end that touched another road before the easing is carried on to it again if the easing moved that road away
_own = np.concatenate([np.full(len(r['pts2']), k) for k, r in enumerate(roads)])
_tree = cKDTree(np.vstack([r['pts2'] for r in roads])); _maxhw = max(v[0] for v in KIND.values())
_touch = []                                                 # (road id, end, other road id, distance before)
for k, r in enumerate(roads):
    for end in (0, -1):
        p = r['pts2'][end]; best = None
        for j in _tree.query_ball_point(p, _maxhw + 1.0):
            o = int(_own[j])
            if o == k: continue
            d = float(np.hypot(*(_tree.data[j] - p)))
            if d <= KIND[roads[o]['kind']][0] + 1.0 and (best is None or d < best[1]): best = (o, d)
        if best: _touch.append((r['id'], end, roads[best[0]]['id'], best[1]))
_eased = []; n_split = n_gone = 0
for r in roads:
    ps = ease_bends(r['pts2'], r['kind'])
    if not ps: GONE[r['id']] = r['pts2']; n_gone += 1; continue
    n_split += len(ps) - 1
    for k, Q in enumerate(ps): _eased.append(dict(r, id=r['id'] if k == 0 else f"{r['id']}_b{k}", pts2=Q, _of=r['id'], _k=k, _n=len(ps)))
roads[:] = _eased
_by = {}
for r in roads: _by.setdefault(r['_of'], []).append(r)
n_rejoin = 0
for rid, end, oid, d0 in _touch:
    mine = [r for r in _by.get(rid, []) if r['_k'] == (0 if end == 0 else r['_n'] - 1)]
    if not mine or oid not in _by: continue
    r = mine[0]; p = r['pts2'][end]
    O = np.vstack([resample(o['pts2'], 1.0) for o in _by[oid]])
    j = int(np.argmin(np.hypot(O[:, 0] - p[0], O[:, 1] - p[1]))); d = float(np.hypot(*(O[j] - p)))
    if d <= d0 + 1.0 or d > 30.0: continue
    # the end is drawn over to the other road, the pull fading out along the last ~40 m (no kink where it bends)
    Q = r['pts2'].copy(); n_ = len(Q); m_ = min(n_ - 1, 10)
    t = np.clip(np.arange(n_) - (n_ - 1 - m_), 0, m_) / m_ if end == -1 else np.clip(m_ - np.arange(n_), 0, m_) / m_
    Q += (t * t * (3 - 2 * t))[:, None] * (O[j] - p)
    r['pts2'] = resample(Q, 4.0); n_rejoin += 1
for r in roads:
    for k_ in ('_of', '_k', '_n'): r.pop(k_)
log('bends eased to a drivable radius; roads split where they doubled back:', n_split, 'dropped:', n_gone, 'ends carried back on to a road the easing moved:', n_rejoin)

# ---------------------------------------------------------------- profiles (heights) with crossings pinned, then carving
PIN = {}
def pin_key(x, z): return (int(x // 8), int(z // 8))
def pin_get(x, z, own_hw=0.0):
    """The height a road must have at (x, z) because of the roads done before: where its surface (`own_hw` either
    side) reaches another road's surface, that road's height (the highest class there wins: a street that meets a
    highway comes up to the highway, not the other way round); near one (9 m), the nearest one's. Counting the
    road's own width matters where it meets the other at a slant: its centre is still off the highway while its edge
    already lies on it, and that edge sat lower than the highway there (a step of up to 1.5 m)."""
    best, bd, on = None, 9.0, None
    kx, kz = pin_key(x, z)
    # two cells (16 m) round: a road leaving a highway at a slant still overlaps it 13.5 m from its centre (with one
    # cell, 8-16 m, the overlap's far part went unpinned and the side road rose 0.7-0.9 m over the highway's edge)
    for i in (-2, -1, 0, 1, 2):
        for j in (-2, -1, 0, 1, 2):
            for (px, pz, py, pp, phw, qx, qz, qy) in PIN.get((kx + i, kz + j), ()):
                # on the stretch to the road's next point, at the height there (the nearest point's height was up to
                # 0.2 m off on a highway climbing at 10 %: a lip where a side road met it at a slant)
                vx, vz = qx - px, qz - pz; L2 = vx * vx + vz * vz
                t = min(max(((x - px) * vx + (z - pz) * vz) / L2, 0.0), 1.0) if L2 > 1e-9 else 0.0
                d = math.hypot(px + t * vx - x, pz + t * vz - z); y_ = py + t * (qy - py)
                if d < bd: bd, best = d, y_
                if d < phw + own_hw + 0.5 and (on is None or (pp, -d) > (on[0], -on[1])): on = (pp, d, y_)
    return on[2] if on is not None else best
order = ['hwy', 'ring', 'avenue', 'road', 'calle', 'street', 'dirt']
# within a kind, the roads that reach the playable area (the part of the world built in Godot) go first: a road outside
# that comes down a cliff no longer sets the height where it meets one inside (Ribera Norte entered the area on a bank
# 60-130 m high, ramping down from the end of the road above it)
PLAY = (-2600.0, -1200.0, 1400.0, 2800.0)               # x0, z0, x1, z1 (as tools/world/build_godot_world.py)
def _in_play(P): return bool(((P[:, 0] > PLAY[0]) & (P[:, 0] < PLAY[2]) & (P[:, 1] > PLAY[1]) & (P[:, 1] < PLAY[3])).any())
roads.sort(key=lambda r: (order.index(r['kind']), not _in_play(r['pts2'])))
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


VCURVE = {'hwy': 160, 'ring': 120, 'avenue': 64, 'road': 96, 'dirt': 40}     # metres; streets and calles follow the town's ground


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
    # in a hairpin (a bend under 2.5 half widths) the inner edge is much shorter than the centre line, so it climbs
    # much steeper: there the road climbs a little less, as real hairpins do (else the edge creased where the bend
    # began). Only there: done in every bend, mountain roads lost so much climb they sank into cuttings 30-60 m deep
    if len(pts) > 2:
        rb = np.r_[np.inf, _radii(pts), np.inf]
        fb = np.clip(1.4 - KIND[kind][0] / np.maximum(rb, 1e-6), 0.6, 1.0)
        g = g * np.minimum(fb[:-1], fb[1:])
    prof = 0.5 * (lipschitz(ts, seg, g, True) + lipschitz(ts, seg, g, False))
    river = sample(pts[:, 0], pts[:, 1], RIVER) > 0.3
    wet = sample(pts[:, 0], pts[:, 1], WATERF) > 0.3
    br = river | wet                                     # over water the road is a deck, never a dam in the water
    if br.any():
        lake = sample(pts[:, 0], pts[:, 1], LAKEF) > 0.3
        deck = lipschitz(np.where(br, np.where(river, t + 4.0, np.where(lake, D['lake']['level'] + 1.2, 1.2)), -np.inf), seg, g, False)
        prof = np.maximum(prof, deck)
    # vertical curves: on the faster roads the rises and dips round off over VCURVE metres (two box filters), so the
    # cars do not go light over every crest (rolling ground made 1.8 m waves every ~70 m: at 100 km/h the cars left
    # the road). The grade limit still holds (an average of points within it stays within it)
    k = VCURVE.get(kind, 0) // 16
    if k and len(prof) > 4 * k:
        prof = soften(soften(prof, k), k)
        if br.any(): prof = np.maximum(prof, deck)
    pinned = [pin_get(x, z, KIND[kind][0]) for x, z in pts]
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
    for k, ((x, z), y) in enumerate(zip(pts, prof)):
        k2 = min(k + 1, len(pts) - 1)
        PIN.setdefault(pin_key(x, z), []).append((x, z, float(y), PRIO_R[r['kind']], KIND[r['kind']][0],
                                                  float(pts[k2][0]), float(pts[k2][1]), float(prof[k2])))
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
# A road that stops a little short of another one (a street cut where it would climb as a wall, a line smoothed
# away from the road it met) is carried on to it with real pavement when the joint can be driven: no steeper than
# the road's kind allows, never in a cutting or on a bank deeper than STREET_CUT (streets) or GAP_CUT (others),
# not over water, not onto a bridge and not across a third road. Before, only the GPS joined them (a straight
# line over the grass); the ones that cannot be paved still are. Nor where the joint would be a hook (the other road
# beside or behind the end: it bent back sharply and made a stub that retraced the road).
GAP_REACH = 45.0                   # metres: the farthest a road end is carried on
GAP_CUT = 6.0
def close_gaps():
    allp = np.vstack([r['pts'][:, [0, 2]] for r in roads]); own = np.concatenate([np.full(len(r['pts']), k) for k, r in enumerate(roads)])
    idx = np.concatenate([np.arange(len(r['pts'])) for r in roads]); tree = cKDTree(allp)
    made = tried = 0; joined_ends = set()                       # ends another road was carried on to
    for ri, r in enumerate(roads):
        for end in (0, -1):
            P = r['pts']
            if len(P) < 3 or (ri, end) in joined_ends: continue
            A = P[end]
            near = [j for j in tree.query_ball_point(A[[0, 2]], 7.0) if own[j] != ri]
            if near: continue                                   # already meets a road there
            cand = [j for j in tree.query_ball_point(A[[0, 2]], GAP_REACH) if own[j] != ri]
            if not cand: continue
            out = A[[0, 2]] - P[1 if end == 0 else -2][[0, 2]]; out /= np.linalg.norm(out) + 1e-9
            # the point to aim for: near, and ahead of the road's end rather than beside it (a gentle curve on)
            def _score(j):
                v = allp[j] - A[[0, 2]]; d = float(np.hypot(*v)); c = float(np.dot(v, out)) / max(d, 1e-9)
                return d * (1.0 + 2.0 * (1.0 - c)) if c > 0.25 else 1e9
            j = min(cand, key=_score)
            if _score(j) >= 1e9: WHY['behind'] = WHY.get('behind', 0) + 1; continue
            rj, pj = int(own[j]), int(idx[j]); B = roads[rj]['pts'][pj]
            if roads[rj]['bridge'][pj]: WHY['bridge'] = WHY.get('bridge', 0) + 1; continue
            tried += 1
            d = float(np.hypot(*(B[[0, 2]] - A[[0, 2]]))); n_ = max(int(math.ceil(d / 4.0)), 2)
            t = np.linspace(0, 1, n_ + 1)[1:]
            c = A[[0, 2]] + out * d * 0.4                        # a gentle curve on from the road's own direction
            Q = ((1 - t) ** 2)[:, None] * A[[0, 2]] + (2 * (1 - t) * t)[:, None] * c + (t ** 2)[:, None] * B[[0, 2]]
            s = t * t * (3 - 2 * t); y = A[1] + (B[1] - A[1]) * s
            if _radii(np.vstack([P[1 if end == 0 else -2][[0, 2]], A[[0, 2]], Q])).min() < 0.8 * BEND_MIN[r['kind']]:
                WHY['bend'] = WHY.get('bend', 0) + 1; continue           # the other road is beside or behind: a hook
            seg = np.hypot(*np.diff(np.vstack([A[[0, 2]], Q]), axis=0).T)
            if (np.abs(np.diff(np.r_[A[1], y])) / np.maximum(seg, 0.1)).max() > GRADE_MAX[r['kind']] * 1.1: WHY['grade'] = WHY.get('grade', 0) + 1; continue
            ground = sample(Q[:, 0], Q[:, 1], h)
            if np.abs(ground - y).max() > (STREET_CUT if r['kind'] in ('street', 'calle') else GAP_CUT): WHY['cut'] = WHY.get('cut', 0) + 1; continue
            if (sample(Q[:, 0], Q[:, 1], WATERF) > 0.2).any(): WHY['water'] = WHY.get('water', 0) + 1; continue
            hit = False                                         # a third road (or this one) in the way
            for k, q in enumerate(Q[:-1]):
                for jj in tree.query_ball_point(q, r['hw'] + 2.0):
                    if own[jj] == rj and abs(int(idx[jj]) - pj) <= 4: continue
                    if own[jj] == ri and (idx[jj] <= 3 if end == 0 else idx[jj] >= len(P) - 4): continue
                    hit = True; break
                if hit: break
            if hit: WHY['road in the way'] = WHY.get('road in the way', 0) + 1; continue
            new = np.column_stack([Q[:, 0], y, Q[:, 1]]).round(2)
            br = np.asarray(r['bridge'], bool)
            if end == 0: r['pts'] = np.vstack([new[::-1], P]); r['bridge'] = np.r_[np.zeros(len(new), bool), br]
            else: r['pts'] = np.vstack([P, new]); r['bridge'] = np.r_[br, np.zeros(len(new), bool)]
            made += 1
            if pj == 0: joined_ends.add((rj, 0))
            if pj == len(roads[rj]['pts']) - 1: joined_ends.add((rj, -1))
    return made, tried
WHY = {}
log('road ends carried on to the road they stop short of: %d of %d' % close_gaps(), 'not:', WHY)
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
# On a road's surface the ground takes that road's height; where two surfaces overlap (a junction) the higher class
# wins, so a highway keeps its own level where a street joins it (before, the nearer centre line won and the edge of
# the highway sank to the street, a dent half a metre deep). Off the roads the nearest one wins.
best_d = np.full(h.shape, 1e9, np.float32); best_h = np.zeros_like(h); best_k = np.full(h.shape, 1e9, np.float32)
for r in roads:
    hw = r['hw']; R = hw + 46; P = r['pts']; B = r['bridge']; rank = PRIO_R[r['kind']]
    for i in range(len(P) - 1):
        if B[i] and B[i + 1]: continue
        (x0, y0, z0), (x1, y1, z1) = P[i], P[i + 1]
        i0, i1 = max(int((min(z0, z1) - R + SIZE / 2) / CELL), 0), min(int((max(z0, z1) + R + SIZE / 2) / CELL) + 1, N - 1)
        j0, j1 = max(int((min(x0, x1) - R + SIZE / 2) / CELL), 0), min(int((max(x0, x1) + R + SIZE / 2) / CELL) + 1, N - 1)
        if i0 > i1 or j0 > j1: continue
        sub = (slice(i0, i1 + 1), slice(j0, j1 + 1)); vx, vz = x1 - x0, z1 - z0; L2 = max(vx * vx + vz * vz, 1e-6)
        tt = np.clip(((X[sub] - x0) * vx + (Z[sub] - z0) * vz) / L2, 0, 1)
        d = np.hypot(X[sub] - (x0 + tt * vx), Z[sub] - (z0 + tt * vz)) - hw
        k = np.where(d < 0.5, d - 100.0 * rank, d)                    # on the surface: by class first
        b = k < best_k[sub]
        best_k[sub] = np.where(b, k, best_k[sub]); best_d[sub] = np.where(b, d, best_d[sub]); best_h[sub] = np.where(b, y0 + tt * (y1 - y0), best_h[sub])
delta = best_h - 0.15 - h
band = np.clip(5.0 + 1.6 * np.abs(delta), 8.0, 45.0)
x_ = np.clip((best_d - 1.0) / band, 0, 1)
w = 1 - x_ ** 2 * (3 - 2 * x_)
h2 = h + delta * w * (~water | (best_d < 1.5))         # under the road itself even at the water's edge
h2.astype('<f4').tofile(os.path.join(W, 'height_roads.bin'))
log('carved')

# ---------------------------------------------------------------- main roads inside the towns are town streets
# The roads between the towns start at each town's centre, and they and the dirt tracks crossed the towns' blocks as
# country roads: no sidewalks, no houses along them, a gravel strip between the facades, triangles of grass where
# they cut the street grid at a slant. Inside a town (its mask) they are town streets now: a road becomes a calle
# (sidewalks, facades, lamps; cobbles in San Lucero), a dirt track a street. Only the kind changes, after the heights
# and the carving: the line, the heights and the junctions stay as they were (the races and the GPS keep their roads).
# A road is split where it enters and leaves a town; runs shorter than TOWN_RUN keep the kind around them; the
# longest piece keeps the road's id (the races and the events name roads by id).
TOWN_IN = 0.5                      # town mask (metro, colonial, pueblo) over this: inside a town
TOWN_RUN = 60.0                    # metres
TOWN_KIND = {'road': 'calle', 'dirt': 'street'}
TOWN_KEEP = {'rio', 'playa_oeste', 'rally_bosque', 'antena', 'ceniza', 'brecha0', 'crater', 'barranca_borde'}   # dirt event routes stay as they are
ROAD_ORIG = {}                     # road id -> (kind, points) before the towns took their pieces: events keep their places
def town_streets():
    town = np.clip(urban, 0, 1); out = []; n_conv = 0; m_conv = 0.0; ids = {r['id'] for r in roads}
    for r in roads:
        ROAD_ORIG[r['id']] = (r['kind'], r['pts'].copy())
        if r['kind'] not in TOWN_KIND or r['id'] in TOWN_KEEP: out.append(r); continue
        P = r['pts']; n = len(P)
        inn = sample(P[:, 0], P[:, 2], town) > TOWN_IN
        seg = np.r_[0.0, np.cumsum(np.hypot(*np.diff(P[:, [0, 2]], axis=0).T))]
        while True:                                     # the shortest run under TOWN_RUN takes its neighbours' kind
            cuts = [0] + [i for i in range(1, n) if inn[i] != inn[i - 1]] + [n]
            runs = [(a, b) for a, b in zip(cuts[:-1], cuts[1:])]
            short = [(seg[min(b, n - 1)] - seg[a], a, b) for a, b in runs if seg[min(b, n - 1)] - seg[a] < TOWN_RUN]
            if len(runs) == 1 or not short: break
            _, a, b = min(short); inn[a:b] = ~inn[a:b]
        if not inn.any(): out.append(r); continue
        if inn.all():
            r['kind'] = TOWN_KIND[r['kind']]; out.append(r); n_conv += 1; m_conv += seg[-1]; continue
        out_runs = [k for k in range(len(runs)) if not inn[runs[k][0]]] or list(range(len(runs)))
        longest = max(out_runs, key=lambda k: seg[min(runs[k][1], n - 1)] - seg[runs[k][0]])
        for k, (a, b) in enumerate(runs):
            b = min(b + 1, n)                           # the pieces share the point where the kind changes
            piece = {key: (val[a:b] if isinstance(val, np.ndarray) and len(val) == n else val) for key, val in r.items()}
            if k == longest: piece['id'] = r['id']
            else:
                q = k
                while f"{r['id']}_town{q}" in ids: q += 1
                piece['id'] = f"{r['id']}_town{q}"; ids.add(piece['id'])
            if inn[a]:
                piece['kind'] = TOWN_KIND[r['kind']]; n_conv += 1; m_conv += seg[b - 1] - seg[a]
            out.append(piece)
    roads[:] = out
    return n_conv, m_conv
_n, _m = town_streets()
log('roads and dirt tracks inside the towns made town streets: %d pieces, %.1f km' % (_n, _m / 1000))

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
# road index -1: a straight connector between the two nodes (no pavement). Its cost: its length when it is short
# (the two roads all but touch), else CONNECTOR_COST times it, so the GPS sends a car over the grass only where there
# is no other way (the length shown to the player comes from the points, not from this)
CONNECTOR_SHORT = 8.0; CONNECTOR_COST = 20.0
for ri, end, rj, pj, d in connectors:
    na, nb = node_at(*roads[ri]['pts'][end]), node_at(*roads[rj]['pts'][pj])
    if na != nb: edges.append([na, nb, -1, 0, 0, round(float(d) if d <= CONNECTOR_SHORT else float(d) * CONNECTOR_COST, 1)])
log('graph', len(nodes), 'nodes', len(edges), 'edges', len(connectors), 'connectors')

# ---------------------------------------------------------------- events spread over the state
def road_by(rid):
    if rid in ROAD_ORIG: return dict(id=rid, kind=ROAD_ORIG[rid][0], pts=ROAD_ORIG[rid][1])
    return next((r for r in roads if r['id'] == rid), None)
def at(rid, t):
    if road_by(rid) is None and rid in GONE:                    # a stub that ran along other roads (dedupe_corridors)
        P = GONE[rid]; i = int(np.clip(t, 0, 1) * (len(P) - 1))
        return [round(float(P[i][0]), 1), round(float(sample(P[i][0], P[i][1], h)), 1), round(float(P[i][1]), 1)]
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
dirt = [dict(id=k, pts=v[1]) for k, v in ROAD_ORIG.items() if v[0] == 'dirt']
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
