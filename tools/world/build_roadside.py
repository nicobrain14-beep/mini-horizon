"""What stands beside the roads (scripts/world/roadside.gd): guardrails over the drops, chevrons and warnings at the
bends, speed limits, green boards with the next towns and their distance, posts with reflectors, shrines, boulders on
the rocky slopes; and the landmarks with their own ground: petrol stations, the lighthouse, the radio mast, wind
turbines and ranch windmills. Writes assets/world/godot/roadside.json.
Run after build_festival.py (it flattens the ground of the petrol stations once) and before build_grass_mask.py."""
import heapq, json, math, os
import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world'); G = os.path.join(W, 'godot')
A = json.load(open(os.path.join(G, 'area_a.json'))); n, ar = A['vertices'], A['area']; sp = ar['spacing']
X0, Z0 = ar['x0'], ar['z0']; X1, Z1 = X0 + (n - 1) * sp, Z0 + (n - 1) * sp
h = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n).copy()
ctl = np.fromfile(os.path.join(G, 'control_a.bin'), '<u4').reshape(n, n).copy()
free = np.asarray(Image.open(os.path.join(G, 'grass_mask.bin'))).astype(float) / 4          # metres to the nearest road, wall or water
world = json.load(open(os.path.join(W, 'world.json'))); roads = json.load(open(os.path.join(W, 'roads.json')))
R, GR = roads['roads'], roads['graph']
rng = np.random.default_rng(12)
TOWNS = [(p['name'], p['x'], p['z']) for p in world['places'] if p['id'] in
         ('ciudad', 'colonial') or p['name'].upper() in ('TLACOTAL', 'PUERTO CHICO', 'LOS MAGUEYES')]
cities = {c: v for c, v in world['cities'].items()}
MARGIN = 45.0                                               # nothing at the closed ends of the area


def sample(img, x, z):
    fx, fz = min(max((x - X0) / sp, 0), n - 1.001), min(max((z - Z0) / sp, 0), n - 1.001)
    a, b = int(fz), int(fx); u, w = fx - b, fz - a
    return float((img[a, b] * (1 - u) + img[a, b + 1] * u) * (1 - w) + (img[a + 1, b] * (1 - u) + img[a + 1, b + 1] * u) * w)


ground = lambda x, z: sample(h, x, z)
inside = lambda x, z, m=MARGIN: X0 + m < x < X1 - m and Z0 + m < z < Z1 - m
in_town = lambda x, z, k=1.0: any(math.hypot(x - c['x'], z - c['z']) < c['r'] * k for c in cities.values())
sx0, sz0, sx1, sz1 = A['festival_site']['rect']
at_festival = lambda x, z, m=12: sx0 - m < x < sx1 + m and sz0 - m < z < sz1 + m
OUT = {k: [] for k in ('guardrail', 'delineator', 'shrine', 'boulder_a', 'boulder_b', 'boulder_c', 'sign_board', 'sign_name', 'sign_chevron_l', 'sign_chevron_r',
                       'sign_curve_l', 'sign_curve_r', 'sign_speed_40', 'sign_speed_80', 'sign_speed_110')}
taken = []                                                  # signs keep their distance from each other


def put(kind, x, y, z, yaw, extra=None, gap=0.0):
    if gap and any(abs(x - a) < gap and abs(z - b) < gap for a, b in taken): return False
    if gap: taken.append((x, z))
    OUT[kind].append([round(x, 2), round(y, 2), round(z, 2), round(yaw, 4)] + (extra or []))
    return True


def resample(P, step):
    P = np.array(P, float); d = np.hypot(np.diff(P[:, 0]), np.diff(P[:, 2])); s = np.concatenate([[0], np.cumsum(d)])
    if s[-1] < step * 3: return None
    k = int(s[-1] / step); t = np.linspace(0, s[-1], k + 1)
    return np.stack([np.interp(t, s, P[:, i]) for i in range(3)], 1), t, np.interp(t, s, np.arange(len(P)))


def runs(m, least):
    out, i = [], 0
    while i < len(m):
        if m[i]:
            j = i
            while j < len(m) and m[j]: j += 1
            if j - i >= least: out.append((i, j))
            i = j
        else: i += 1
    return out


# ---------------------------------------------------------------- where each road leads: the towns ahead
N = GR['nodes']; adj = [[] for _ in N]
for e in GR['edges']:
    adj[e[0]].append((e[1], e[5])); adj[e[1]].append((e[0], e[5]))
def dijkstra(src):
    D = np.full(len(N), 1e9); D[src] = 0; q = [(0.0, src)]
    while q:
        d, i = heapq.heappop(q)
        if d > D[i]: continue
        for j, L in adj[i]:
            if d + L < D[j]: D[j] = d + L; heapq.heappush(q, (d + L, j))
    return D
NP = np.array(N, float)
town_d = {t[0]: dijkstra(int(np.argmin(np.hypot(NP[:, 0] - t[1], NP[:, 2] - t[2])))) for t in TOWNS}
edges_of = {}
for e in GR['edges']: edges_of.setdefault(e[2], []).append(e)


def ahead(ri, idx, sg):
    """The towns reached soonest by going on along road ri (point idx, direction sg): [(name, km)]."""
    for a, b, r, i0, i1, L in edges_of.get(ri, []):
        if min(i0, i1) <= idx <= max(i0, i1):
            to, frm = (b, a) if (i1 > i0) == (sg > 0) else (a, b)
            f = abs(idx - i0) / max(abs(i1 - i0), 1); left = L * (1 - f if to == b else f)
            out = [(t, (D[to] + left) / 1000) for t, D in town_d.items() if D[to] < D[frm] and D[to] < 1e8]
            return sorted(out, key=lambda q: q[1])
    return []


SPEED = {'hwy': 110, 'ring': 80, 'road': 80}
counts = {}
for ri, r in enumerate(R):
    kind, hw = r['kind'], r['hw']
    if kind not in ('hwy', 'ring', 'road', 'dirt', 'avenue'): continue
    q = resample(r['pts'], 4.0)
    if q is None: continue
    P, S, I = q; m = len(P)
    T = np.gradient(P, axis=0); T /= np.maximum(np.hypot(T[:, 0], T[:, 2]), 1e-6)[:, None]
    head = np.unwrap(np.arctan2(T[:, 0], T[:, 2])); turn = nd.gaussian_filter1d(np.gradient(head), 1.6) / 4.0    # 1/radius; + = left
    br = set(r['bridge']); bridge = np.array([any(int(i) + k in br for k in (-1, 0, 1, 2)) for i in I])
    ok = np.array([inside(p[0], p[2]) and not in_town(p[0], p[2], 0.8) and not at_festival(p[0], p[2]) for p in P]) & ~bridge
    rail = {}
    for sd in (-1, 1):                                      # +1: the right-hand side going along the road
        nx, nz = -T[:, 2] * sd, T[:, 0] * sd
        off = hw + 0.75
        E = np.stack([P[:, 0] + nx * off, P[:, 2] + nz * off], 1)
        clear = np.array([sample(free, *e) for e in E]) > 0.25
        fall = np.array([max(p[1] - ground(p[0] + a * (hw + 5), p[2] + b * (hw + 5)), (p[1] - ground(p[0] + a * (hw + 10), p[2] + b * (hw + 10))) * 0.62) for p, a, b in zip(P, nx, nz)])
        need = np.zeros(m, bool)
        if kind in ('hwy', 'ring', 'road'):
            need = nd.binary_closing((fall > 2.1) & ok, iterations=4) & ok & clear
            need = nd.binary_dilation(need, iterations=2) & ok & clear
        rail[sd] = np.zeros(m, bool)
        for i, j in runs(need, 6):
            rail[sd][i:j] = True
            for a in range(i, j - 1):
                p0, p1 = E[a], E[a + 1]
                y0 = max(ground(*p0), P[a][1] - 0.35); y1 = max(ground(*p1), P[a + 1][1] - 0.35)
                L = math.hypot(*(p1 - p0))
                yaw = math.atan2(-(p1[1] - p0[1]) * -sd, (p1[0] - p0[0]) * -sd)              # the model's +z looks at the road
                put('guardrail', (p0[0] + p1[0]) / 2, (y0 + y1) / 2, (p0[1] + p1[1]) / 2, yaw, [round((y1 - y0) / L * -sd, 4), round(L / 4.0, 3)])
        if kind in ('hwy', 'ring', 'road'):                 # posts with reflectors where there is no rail
            for a in range(4, m - 4, 9):
                if ok[a] and clear[a] and not rail[sd][max(a - 1, 0):a + 2].any() and sample(free, *E[a]) > 0.45:
                    put('delineator', E[a][0], ground(*E[a]), E[a][1], math.atan2(T[a][0], T[a][2]))
    # bends: chevrons on the outside, a warning before them, for both ways
    if kind in ('hwy', 'ring', 'road'):
        tight = np.abs(turn) > 1 / 62.0
        for i, j in runs(tight & ok, 4):
            ang = abs(head[j - 1] - head[i])
            if ang < math.radians(38): continue
            sg = 1 if turn[i:j].mean() > 0 else -1          # +1: turns left going along
            out = sg                                        # its outside is then on the right (+1)
            step = 2 if ang / (j - i) / 4 > 1 / 32 else 3
            for a in range(i + 1, j, step):
                nx, nz = -T[a][2] * out, T[a][0] * out
                x, z = P[a][0] + nx * (hw + 1.7), P[a][2] + nz * (hw + 1.7)
                if sample(free, x, z) < 1.0: continue
                y = max(ground(x, z), P[a][1] - 0.9)
                yaw = math.atan2(-T[a][0], -T[a][2])         # facing who comes along the road
                put('sign_chevron_l' if sg > 0 else 'sign_chevron_r', x, y, z, yaw + sg * 0.35)
                if (a - i) // step % 2: continue
                # the ones for the other way stand 4 m on, on their own posts (back to back they cut through each other)
                a = min(a + 1, m - 1); nx, nz = -T[a][2] * out, T[a][0] * out
                x, z = P[a][0] + nx * (hw + 1.7), P[a][2] + nz * (hw + 1.7)
                if sample(free, x, z) < 1.0: continue
                put('sign_chevron_r' if sg > 0 else 'sign_chevron_l', x, max(ground(x, z), P[a][1] - 0.9), z, math.atan2(T[a][0], T[a][2]) - sg * 0.35)
            for b, way in ((i - 17, 1), (j + 17, -1)):
                if not (0 <= b < m) or not ok[b]: continue
                nx, nz = -T[b][2] * way, T[b][0] * way
                x, z = P[b][0] + nx * (hw + 1.9), P[b][2] + nz * (hw + 1.9)
                if sample(free, x, z) < 1.2: continue
                left = (sg > 0) == (way > 0)
                put('sign_curve_l' if left else 'sign_curve_r', x, ground(x, z), z, math.atan2(-T[b][0] * way, -T[b][2] * way), gap=26)
        # speed limits and direction boards, on the right of each way
        for way in (1, -1):
            last_v, last_b = -1e9, -600.0
            order = range(6, m - 6) if way > 0 else range(m - 7, 5, -1)
            for a in order:
                s = S[a] if way > 0 else S[-1] - S[a]
                if not ok[a] or abs(turn[a]) > 1 / 160.0: continue
                nx, nz = -T[a][2] * way, T[a][0] * way
                yaw = math.atan2(-T[a][0] * way, -T[a][2] * way)
                if s - last_v > 1300:
                    x, z = P[a][0] + nx * (hw + 1.9), P[a][2] + nz * (hw + 1.9)
                    if sample(free, x, z) > 1.3 and abs(ground(x, z) - P[a][1]) < 1.2 and put('sign_speed_%d' % SPEED[kind], x, ground(x, z), z, yaw, gap=26): last_v = s
                elif s - last_b > 1500:
                    x, z = P[a][0] + nx * (hw + 4.4), P[a][2] + nz * (hw + 4.4)
                    t = [q for q in ahead(ri, int(I[a]), way) if q[1] > 0.5][:2]
                    if t and sample(free, x, z) > 3.4 and abs(ground(x, z) - P[a][1]) < 1.6 and \
                            put('sign_board', x, ground(x, z), z, yaw - 0.06 * 1, [[[q[0], round(q[1], 1) if q[1] < 9.5 else round(q[1])] for q in t]], gap=30): last_b = s
    # a town's name and its limit where a road comes in
    if kind in ('hwy', 'ring', 'road', 'dirt'):
        for name, tx, tz in TOWNS:
            c = min(cities.values(), key=lambda c: math.hypot(c['x'] - tx, c['z'] - tz)); rad = c['r'] * 0.88
            d = np.hypot(P[:, 0] - c['x'], P[:, 2] - c['z']); near = d.min()
            if near > c['r'] * 1.3: continue
            d = d - max(rad, near + 45.0)                    # the streets begin here, or the road ends short of them
            for a in np.nonzero(np.diff(np.sign(d)))[0]:
                way = 1 if d[a + 1] < d[a] else -1
                for b in range(a, a - way * 12, -way):       # back up until there is room
                    if not (2 < b < m - 2) or not inside(P[b][0], P[b][2]) or bridge[b]: break
                    nx, nz = -T[b][2] * way, T[b][0] * way
                    x, z = P[b][0] + nx * (hw + 2.9), P[b][2] + nz * (hw + 2.9)
                    if sample(free, x, z) < 1.9 or abs(ground(x, z) - P[b][1]) > 1.3: continue
                    yaw = math.atan2(-T[b][0] * way, -T[b][2] * way)
                    if put('sign_name', x, ground(x, z), z, yaw, [name], gap=40):
                        x2, z2 = x + T[b][0] * way * 9 - nx * 1.0, z + T[b][2] * way * 9 - nz * 1.0
                        if sample(free, x2, z2) > 1.0: put('sign_speed_40', x2, ground(x2, z2), z2, yaw)
                    break
    # shrines by the country roads
    if kind in ('road', 'dirt'):
        for a in range(60, m - 20, 260):
            a += int(rng.integers(0, 120))
            if a >= m - 8 or not ok[a]: continue
            for sd in (1, -1):
                nx, nz = -T[a][2] * sd, T[a][0] * sd; o = hw + 3.2
                x, z = P[a][0] + nx * o, P[a][2] + nz * o
                g = [ground(x + u, z + v) for u in (-0.8, 0.8) for v in (-0.8, 0.8)]
                if sample(free, x, z) > 2.2 and max(g) - min(g) < 0.5 and abs(np.mean(g) - P[a][1]) < 1.3:
                    if put('shrine', x, min(g) - 0.02, z, math.atan2(-nx, -nz), gap=60): break

# ---------------------------------------------------------------- boulders on rock, ash and dry slopes
tex = A['textures']; base = (ctl >> 27) & 31; over = (ctl >> 22) & 31; bl = ((ctl >> 14) & 255) / 255
gz, gx = np.gradient(h, sp); slope = np.hypot(gx, gz)
stony = {'rock': 1.0, 'ash': 0.5, 'dry': 0.16, 'gravel': 0.5, 'forest': 0.1, 'grass': 0.03, 'sand': 0.05}
w = np.zeros((n, n), np.float32)
for t, k in stony.items():
    i = tex.index(t); w += k * ((base == i) * (1 - bl) + (over == i) * bl)
patch = nd.gaussian_filter(rng.standard_normal((n, n)).astype(np.float32), 9); patch /= patch.std()
w *= np.clip(0.35 + patch * 0.6, 0, 2) * np.clip(slope * 3, 0.25, 1.3) * (slope < 1.1) * (free > 3.2) * (h > 1.0)
b = int(MARGIN / sp); w[:b] = 0; w[-b:] = 0; w[:, :b] = 0; w[:, -b:] = 0
w[int((sz0 - 10 - Z0) / sp):int((sz1 + 10 - Z0) / sp), int((sx0 - 10 - X0) / sp):int((sx1 + 10 - X0) / sp)] = 0
pick = rng.choice(n * n, 5200, replace=False, p=(w / w.sum()).ravel())
for c in pick:
    i, j = divmod(int(c), n); x, z = X0 + (j + rng.random() - .5) * sp, Z0 + (i + rng.random() - .5) * sp
    s = 0.35 + 1.5 * rng.random() ** 2.6 + (1.6 * rng.random() if rng.random() < 0.05 else 0)
    if sample(free, x, z) < s * 1.3 + 2.0: continue
    put('boulder_' + 'abc'[int(rng.integers(3))], x, ground(x, z) - 0.18 * s, z, rng.random() * 6.283, [round(s, 2)])

# ---------------------------------------------------------------- landmarks
marks = A.get('roadside_marks')
if not marks:
    marks = []
    # petrol stations: the flattest 36 x 26 m beside a main road, far from each other
    cand = []
    for r in R:
        if r['kind'] not in ('hwy', 'road'): continue
        q = resample(r['pts'], 8.0)
        if q is None: continue
        P, S, I = q; T = np.gradient(P, axis=0); T /= np.maximum(np.hypot(T[:, 0], T[:, 2]), 1e-6)[:, None]
        hd = np.unwrap(np.arctan2(T[:, 0], T[:, 2]))
        for a in range(6, len(P) - 6, 2):
            p, t = P[a], T[a]
            if not inside(p[0], p[2], 120) or in_town(p[0], p[2], 0.85) or at_festival(p[0], p[2], 180): continue
            if abs(hd[a + 4] - hd[a - 4]) > 0.14 or abs(P[a + 3][1] - P[a - 3][1]) > 1.7: continue
            for sd in (1, -1):
                nx, nz = -t[2] * sd, t[0] * sd; o = r['hw'] + 12.5
                cx, cz = p[0] + nx * o, p[2] + nz * o
                pts = [(cx + t[0] * u + nx * v, cz + t[2] * u + nz * v) for u in np.linspace(-18, 18, 7) for v in np.linspace(-9, 13, 5)]
                if min(sample(free, *k) for k in pts) < 1.6: continue
                g = np.array([ground(*k) for k in pts]); lv = p[1] - 0.12
                cost = np.abs(g - lv).max()
                if cost < 3.2: cand.append((cost, cx, lv, cz, math.atan2(-nx, -nz), r['name']))
    cand.sort(key=lambda c: c[0])
    for c in cand:
        if sum(1 for k in marks if k['model'] == 'gas_station') == 4: break
        if any(math.hypot(c[1] - k['x'], c[3] - k['z']) < 1100 for k in marks): continue
        marks.append(dict(model='gas_station', x=round(c[1], 2), y=round(c[2], 2), z=round(c[3], 2), yaw=round(c[4], 4), road=c[5], cut=round(float(c[0]), 2)))
    XX, ZZ = np.meshgrid(X0 + np.arange(n) * sp, Z0 + np.arange(n) * sp)
    for k in marks:                                         # their ground: flat, joined softly; the road keeps its own
        c, s = math.cos(k['yaw']), math.sin(k['yaw'])
        U = (XX - k['x']) * c - (ZZ - k['z']) * s; V = (XX - k['x']) * s + (ZZ - k['z']) * c
        D = np.hypot(np.maximum(np.abs(U) - 17.5, 0), np.maximum(np.abs(V) - 12.5, 0))
        t = np.clip(D / 16, 0, 1); q = 1 - t * t * (3 - 2 * t); e = np.clip((free - 0.4) / 2.0, 0, 1); q *= e
        h = (h * (1 - q) + (k['y'] - 0.04) * q).astype(np.float32)
        core = (D < 2.5) & (free > 0.8); g_, d_ = tex.index('gravel'), tex.index('dry')
        ctl[core] = (ctl[core] & 0x3FFF) | np.uint32((g_ << 27) | (d_ << 22) | (110 << 14))
    v = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, A['vegetation']['stride'])
    keep = np.ones(len(v), bool)
    for k in marks:
        c, s = math.cos(k['yaw']), math.sin(k['yaw']); du, dv = v[:, 1] - k['x'], v[:, 3] - k['z']
        keep &= ~((np.abs(du * c - dv * s) < 21) & (np.abs(du * s + dv * c) < 17))
        ring = np.nonzero(keep & (np.hypot(du, dv) < 45))[0]
        for i in ring: v[i, 2] = ground(v[i, 1], v[i, 3]) - 0.05
    print('petrol stations', [(k['road'], k['cut']) for k in marks], 'plants removed', int((~keep).sum()))
    v = v[keep]; v.astype('<f4').tofile(os.path.join(G, 'veg_a.bin')); A['vegetation']['count'] = len(v)
    # things that need no flat ground: on hills and on the shore
    def best(score, model, count, gap, **kw):
        s = score.copy(); got = 0
        s[:b * 2] = -1e9; s[-b * 2:] = -1e9; s[:, :b * 2] = -1e9; s[:, -b * 2:] = -1e9
        for _ in range(count):
            i, j = np.unravel_index(int(np.argmax(s)), s.shape)
            if s[i, j] < -1e8: break
            x, z = X0 + j * sp, Z0 + i * sp; got += 1
            marks.append(dict(model=model, x=x, y=round(float(h[i, j]) - 0.15, 2), z=z, yaw=round(kw.get('yaw', rng.random() * 6.283), 4)))
            s[max(i - int(gap / sp), 0):i + int(gap / sp), max(j - int(gap / sp), 0):j + int(gap / sp)] = -1e9
        return got
    open_ = np.where((free > 16) & (slope < 0.32), 0.0, -1e9)
    big = nd.uniform_filter(h, 401); prom = nd.uniform_filter(h, 25) - big          # hilltops
    fest = np.hypot(XX - A['festival_site']['centre'][0], ZZ - A['festival_site']['centre'][1])
    best(open_ + np.where((h < 420) & (fest > 500) & (fest < 1700), prom, -1e9), 'turbine', 6, 150, yaw=2.4)
    best(np.where((free > 9) & (slope < 0.45) & (h < 520) & (h > 200) & (XX > -900), prom, -1e9), 'radio_mast', 1, 400)
    farm = nd.uniform_filter(((base == tex.index('farm')) | (base == tex.index('dry'))).astype(np.float32), 31)
    road_near = np.exp(-((free - 28) / 14.0) ** 2)
    best(np.where((free > 9) & (slope < 0.08), farm + road_near, -1e9), 'windpump', 8, 420)
    sea = nd.distance_transform_edt(~((h < -0.5) & (big < 60))) * sp
    flat = np.where((slope < 0.35) & (free > 7) & (h > 2.5) & (h < 40), 0.0, -1e9)
    if (sea < 200).any(): best(flat - np.abs(sea - 34) - slope * 30 + h * 0.5, 'lighthouse', 1, 400)
    for e in A['ground_chunks']:
        B = h[int(e[1]) * 128:min((int(e[1]) + 1) * 128 + 1, n), int(e[0]) * 128:min((int(e[0]) + 1) * 128 + 1, n)]
        if B.size: e[2] = round(min(float(e[2]), float(B.min())), 2); e[3] = round(max(float(e[3]), float(B.max())), 2)
    A['roadside_marks'] = marks
    h.astype('<f4').tofile(os.path.join(G, 'height_a.bin')); ctl.astype('<u4').tofile(os.path.join(G, 'control_a.bin'))
    json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
clear_of = lambda k, x, z: math.hypot(x - k['x'], z - k['z']) > (26 if k['model'] == 'gas_station' else 9)
for kind in OUT: OUT[kind] = [p for p in OUT[kind] if all(clear_of(k, p[0], p[2]) for k in marks)]
OUT['landmarks'] = marks
with open(os.path.join(G, 'roadside.json'), 'w') as f:
    f.write('{\n' + ',\n'.join('"%s": %s' % (k, json.dumps(v, separators=(',', ':'), ensure_ascii=False)) for k, v in OUT.items()) + '\n}\n')
print({k: len(v) for k, v in OUT.items()}, os.path.getsize(os.path.join(G, 'roadside.json')) // 1024, 'KB')
for k in marks: print(k)
print([q[4] for q in OUT['sign_board']][:14])

# ---------------------------------------------------------------- the few plants left on a road go
from scipy.spatial import cKDTree
vf = os.path.join(G, A['vegetation']['file']); k = A['vegetation']['stride']
v = np.fromfile(vf, '<f4').reshape(-1, k)
P = np.concatenate([np.column_stack([np.array(r['pts'], float), np.full(len(r['pts']), r['hw'])]) for r in R])
d, i = cKDTree(P[:, [0, 2]]).query(v[:, [1, 3]], k=4)
on = np.where(np.abs(P[i][:, :, 1] - v[:, [2]]) < 4, P[i][:, :, 3] - d, -99).max(1) > -0.3
if on.any():
    v[~on].tofile(vf); A['vegetation']['count'] = int((~on).sum())
    if 'wild' in A['vegetation']: A['vegetation']['wild'] = int((~on[:A['vegetation']['wild']]).sum())      # (plant_roadsides.py counts on it)
    json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
print('plants taken off the roads', int(on.sum()))
