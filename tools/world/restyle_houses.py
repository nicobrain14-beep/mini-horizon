"""Swaps the European and American houses of the towns for the game's own Mexican ones (tools/buildings/build_casas.py),
each for one of the same size in the same place, so walls, sidewalks and everything around them stay as they are.
Which one: by the place (San Lucero colonial, the villages whitewashed with tiles, the outskirts of the city self-built)
and never the same as its neighbours. Run after build_godot_world.py (and again after build_casas.py); it can be repeated.

    python3 tools/world/restyle_houses.py
"""
import json, math, os, zlib
import numpy as np
from scipy.spatial import cKDTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
AREA = os.path.join(ROOT, 'assets', 'world', 'godot', 'area_a.json')
CASAS = os.path.join(ROOT, 'assets', 'models', 'casas', 'casas.json')
DIR = 'res://assets/models/casas/'
LUCERO, LUCERO_R, CITY_X = (-1700.0, 1450.0), 950.0, 200.0


def taste(style, k, x, z, u):
    """How well a style suits the place (0..1)."""
    if style == 'plaza': return 1.0                            # church, chapels and town halls: one model each
    d = math.hypot(x - LUCERO[0], z - LUCERO[1])
    if d < LUCERO_R:
        old = max(0.0, 1.0 - d / 620.0)                       # the old town in the middle, newer houses around it
        return dict(colonial=.9, tejado=.55 - .25 * old, popular=.75 - .7 * old, villa=.5)[style]
    if x > CITY_X:
        return dict(colonial=.55, tejado=.2, popular=.9, villa=.6)[style]
    return dict(colonial=.5, tejado=1.0, popular=.3, villa=.7)[style]


def clear_roads(A, slack=.5, reach=7.0):
    """Moves back the houses that stand on the asphalt; one with no room behind it goes away."""
    M, B = A['models'], A['buildings']
    P, W = [], []
    for r in json.load(open(os.path.join(ROOT, 'assets', 'world', 'roads.json')))['roads']:
        q = np.array(r['pts'], float)
        for a, b in zip(q, q[1:]):
            n = max(1, int(np.linalg.norm(b - a)))
            P += [a + (b - a) * t / n for t in range(n)]; W += [r['hw']] * n
    P, W = np.array(P), np.array(W); T = cKDTree(P[:, [0, 2]])
    at = np.array([[b[1], b[3]] for b in B]); H = cKDTree(at)

    def into(b):                                               # how far it reaches into the worst road, and the way out
        m = M[int(b[0])]; s, c, sn = b[5], math.cos(b[4]), math.sin(b[4])
        near = T.query_ball_point((b[1], b[3]), max(m['max'][0] - m['min'][0], m['max'][2] - m['min'][2]) * s + 10)
        if not near: return -9, None
        d = P[near] - np.array(b[1:4])
        lx, lz = (d[:, 0] * c - d[:, 2] * sn) / s, (d[:, 0] * sn + d[:, 2] * c) / s
        ox = np.maximum(np.maximum(m['min'][0] - lx, lx - m['max'][0]), 0) * s; oz = np.maximum(np.maximum(m['min'][2] - lz, lz - m['max'][2]), 0) * s
        v = W[near] - np.hypot(ox, oz); v[np.abs(d[:, 1]) > 9] = -9
        j = int(np.argmax(v)); w = np.array([b[1], b[3]]) - P[near[j]][[0, 2]]
        return float(v[j]), w / max(np.linalg.norm(w), .01)

    def corners(b, x, z, shrink=.6):
        m = M[int(b[0])]; c, sn, s = math.cos(b[4]), math.sin(b[4]), b[5]
        x0, x1, z0, z1 = m['min'][0] * s + shrink, m['max'][0] * s - shrink, m['min'][2] * s + shrink, m['max'][2] * s - shrink
        return np.array([[x + u * c + v * sn, z - u * sn + v * c] for u, v in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))])

    def cross(p, q):                                           # two rectangles overlap (separating axes)
        for r in (p, q):
            for k in range(2):
                e = r[k + 1] - r[k]; a, b = p @ e, q @ e
                if a.max() < b.min() or b.max() < a.min(): return False
        return True

    gone, moved = set(), 0
    for i, b in enumerate(B):
        v, w = into(b)
        if v <= .3: continue
        x, z, t = b[1], b[3], list(b)
        for _ in range(6):
            t[1] += w[0] * (v + slack); t[3] += w[1] * (v + slack)
            v, w = into(t)
            if v <= .3: break
        me = corners(t, t[1], t[3])
        hits = [j for j in H.query_ball_point((t[1], t[3]), 45) if j != i and j not in gone and cross(me, corners(B[j], B[j][1], B[j][3])) and not cross(corners(b, x, z), corners(B[j], B[j][1], B[j][3]))]
        if v > .3 or math.hypot(t[1] - x, t[3] - z) > reach or hits: gone.add(i)
        else: b[1], b[3] = round(t[1], 2), round(t[3], 2); moved += 1
    A['buildings'] = [b for i, b in enumerate(B) if i not in gone]
    print(f'[houses] off the asphalt: {moved} moved back, {len(gone)} without room removed')


KIOSK = (-1656.8, 1368.1)
# benches facing it (the jacarandas are planted by plant_roadsides.py): kind, x, y, z, yaw (heights measured in the game: tools/_plaza_spots.gd)
PLAZA_THINGS = [
    ('bench', -1656.8, 68.82, 1388.6, -3.093),
    ('bench', -1671.3, 68.2, 1382.6, 2.392),
    ('bench', -1664.65, 68.34, 1387.04, 2.795),
    ('bench', -1638.61, 70.21, 1357.6, -1.07),
]
KIOSK_AT = (-1657.8, 70.1, 1368.1)                            # on the sloping square its base clears the high side


def open_plaza(A, houses=20.0, clutter=19.0):
    """The square of San Lucero stays open around its kiosk: no house, parked car or shop shelf in it (you can drift around it)."""
    M = A['models']

    def gap(b):
        m = M[int(b[0])]; dx, dz = KIOSK[0] - b[1], KIOSK[1] - b[3]; c, s = math.cos(b[4]), math.sin(b[4])
        lx, lz = (dx * c - dz * s) / b[5], (dx * s + dz * c) / b[5]
        return math.hypot(max(m['min'][0] - lx, lx - m['max'][0], 0), max(m['min'][2] - lz, lz - m['max'][2], 0)) * b[5]

    n, k = len(A['buildings']), len(A['props'])
    for b in A['buildings']:
        if 'quiosco' in M[int(b[0])]['path']: b[1:4] = KIOSK_AT
    A['buildings'] = [b for b in A['buildings'] if M[int(b[0])].get('style') == 'plaza' or math.hypot(b[1] - KIOSK[0], b[3] - KIOSK[1]) > 60 or gap(b) > houses]
    ours = {(round(t[1], 1), round(t[3], 1)) for t in PLAZA_THINGS} | {(-1662.1, 1387.9), (-1667.0, 1385.8), (-1667.1, 1385.8), (-1667.0, 1385.9), (-1661.3, 1385.0), (-1669.2, 1380.5), (-1665.5, 1383.3), (-1665.6, 1383.3), (-1662.2, 1388.4), (-1667.3, 1386.3), (-1675.0, 1378.6), (-1636.5, 1362.7)}
    A['props'] = [q for q in A['props'] if math.hypot(q[1] - KIOSK[0], q[3] - KIOSK[1]) > (clutter if M[int(q[0])]['kit'] not in ('prop_lamp', 'prop_traffic_light') else 15.0) + 4 * (M[int(q[0])]['kit'] == 'prop_car')
                  and (round(q[1], 1), round(q[3], 1)) not in ours]
    find = lambda kit, i=0: [j for j, m in enumerate(M) if m['kit'] == kit][i]
    for kind, x, y, z, yaw in PLAZA_THINGS:
        A['props'].append([find('prop_bench'), x, y, z, yaw, 1.0])
    print(f'[houses] the square: {n - len(A["buildings"])} houses and {k + len(PLAZA_THINGS) - len(A["props"])} things cleared, {len(PLAZA_THINGS)} benches set')


def squares(A, per_square=11):
    """Where groups of friends stand talking in front of the churches and town halls and around the kiosk: A['meeting'] =
    [x, y, z, yaw] per person, off the roads, clear of houses and things (NpcPlaces puts people there now and then)."""
    M, rng = A['models'], np.random.default_rng(7)
    P, W = [], []
    for r in json.load(open(os.path.join(ROOT, 'assets', 'world', 'roads.json')))['roads']:
        q = np.array(r['pts'], float)
        for a, b in zip(q, q[1:]):
            n = max(1, int(np.linalg.norm(b - a) / 2))
            P += [a + (b - a) * t / n for t in range(n)]; W += [r['hw']] * n
    P, W = np.array(P), np.array(W); T = cKDTree(P[:, [0, 2]])

    def gap(b, x, z):
        m = M[int(b[0])]; dx, dz = x - b[1], z - b[3]; c, s = math.cos(b[4]), math.sin(b[4])
        lx, lz = (dx * c - dz * s) / b[5], (dx * s + dz * c) / b[5]
        return math.hypot(max(m['min'][0] - lx, lx - m['max'][0], 0), max(m['min'][2] - lz, lz - m['max'][2], 0)) * b[5]

    out, middles = [], []
    for b in [b for b in A['buildings'] if M[int(b[0])].get('style') == 'plaza']:
        m = M[int(b[0])]; kiosk = 'quiosco' in m['path']; c, s = math.cos(b[4]), math.sin(b[4])
        near = [q for q in A['buildings'] + A['props'] if math.hypot(q[1] - b[1], q[3] - b[3]) < 75]
        got = 0
        for _ in range(400):
            if got == per_square: break
            if kiosk:
                a, r = rng.uniform(0, math.tau), rng.uniform(17, 30); x, z = b[1] + r * math.cos(a), b[3] + r * math.sin(a)
            else:
                u, v = rng.uniform(m['min'][0], m['max'][0]) * b[5], m['max'][2] * b[5] + rng.uniform(3, 17); x, z = b[1] + u * c + v * s, b[3] - u * s + v * c
            j = T.query_ball_point((x, z), 20)
            if j and (np.hypot(P[j][:, 0] - x, P[j][:, 2] - z) - W[j]).min() < 2.2: continue
            if any(math.hypot(x - q[0], z - q[1]) < 4.5 for q in middles) or any(gap(q, x, z) < 1.5 for q in near): continue
            middles.append((x, z)); got += 1
            n = int(rng.choice([2, 2, 3, 4])); a0 = rng.uniform(0, math.tau); rad = {2: .45, 3: .6, 4: .72}[n]
            for i in range(n):
                a = a0 + math.tau * i / n + rng.uniform(-.15, .15)
                px, pz = x + rad * math.sin(a), z + rad * math.cos(a)
                out.append([round(px, 2), round(b[2], 2), round(pz, 2), round(a + math.pi, 3)])
    A['meeting'] = out
    print(f'[houses] {len(middles)} groups of friends in the squares, {len(out)} people')


def main():
    A = json.load(open(AREA))
    C = json.load(open(CASAS))['houses']
    models = A['models']
    own = {}                                                   # index of an own house -> the library model it stands for
    base = [m for m in models if not m['path'].startswith(DIR)]
    old_of = {i: m['stands_for'] for i, m in enumerate(models) if m['path'].startswith(DIR)}
    first = len(base)
    assert all(not m['path'].startswith(DIR) for m in models[:first]), 'own houses must be at the end of the list'
    by_key = {os.path.basename(m['path']).rsplit('.', 1)[0]: i for i, m in enumerate(base)}
    index = {}
    for key, houses in C.items():
        if key not in by_key: continue
        for k, h in enumerate(houses):
            w, hh, d = h['size']
            index[key, k] = len(base)
            base.append(dict(path=h['path'], kit='casa', min=[-w / 2, 0.0, -d / 2], max=[w / 2, hh, d / 2], shadows=h['shadows'], stands_for=key, style=h['style'], **({'look': h['look']} if 'look' in h else {})))
    B = A['buildings']
    keys = []
    for b in B:
        i = int(b[0])
        keys.append(old_of[i] if i in old_of else os.path.basename(models[i]['path']).rsplit('.', 1)[0])
    P = np.array([[b[1], b[3]] for b in B])
    near = cKDTree(P).query(P, k=7)[1]
    chosen, n = {}, 0
    for j, b in enumerate(B):
        key = keys[j]
        if key not in C or key not in by_key: continue
        opts = C[key]
        around = [chosen[q] for q in near[j] if q in chosen]
        best, bs = 0, -1e9
        for k, h in enumerate(opts):
            u = (zlib.crc32(f'{b[1]:.1f},{b[3]:.1f},{k}'.encode()) & 0xffff) / 65535.0
            s = taste(h['style'], k, b[1], b[3], u) * (.35 + .65 * u) - .5 * around.count((key, k)) - .06 * sum(1 for a in around if C[a[0]][a[1]]['style'] == h['style'])
            if s > bs: best, bs = k, s
        chosen[j] = (key, best)
        if int(b[0]) < first:                                  # first time: the old model may not be centred on its origin
            m = models[int(b[0])]
            cx, cz = (m['min'][0] + m['max'][0]) / 2 * b[5], (m['min'][2] + m['max'][2]) / 2 * b[5]
            c, s = math.cos(b[4]), math.sin(b[4])
            b[1], b[3] = round(b[1] + cx * c + cz * s, 2), round(b[3] - cx * s + cz * c, 2)
        b[0] = index[key, best]
        n += 1
    used = {int(b[0]) for b in B} | {int(p[0]) for p in A['props']}
    A['models'] = base
    clear_roads(A)
    open_plaza(A)
    squares(A)
    for m in A['models']:                                      # the game's own cast-iron bench (tools/festival/build_street.py), at a height to sit on
        if m['kit'] == 'prop_bench': m.update(path='res://assets/models/props/own/banca.glb', min=[-0.78, 0.0, -0.33], max=[0.78, 0.88, 0.28])
    json.dump(A, open(AREA, 'w'), indent=1)
    st = {}
    for key, k in chosen.values(): st[C[key][k]['style']] = st.get(C[key][k]['style'], 0) + 1
    print(f'[houses] {n} of {len(B)} buildings are own houses now: {st}; {sum(1 for i in used if i >= first)} models used')
    asym = [(m['path'][-40:], m['min'], m['max']) for m in base[:first] if '/buildings/' in m['path'] and abs(m['min'][0] + m['max'][0]) + abs(m['min'][2] + m['max'][2]) > .2]
    print('[houses] models not centred:', len(asym))


main()
