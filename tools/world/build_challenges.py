"""Places the challenges of Valle Alto on the real roads of the playable area:

    python3 tools/world/build_challenges.py

- Radar de Velocidad: on the straightest stretches of fast roads (a line across the road, a camera beside it);
- Zona de Velocidad: 600 m of flowing fast road (average speed between two gates);
- Zona de Derrape: 400 m of the twistiest road that is not a town street (drift points between two gates);
- Escalera al Cielo: the climb up the Subida al Volcán (time between two gates);
- Salto Largo: a wooden ramp on a straight bit of dirt road with no climb after it (jump distance);
- Letreros de Bonus: boards beside the roads, spread over the whole area, away from houses (smash them);
- Graneros Olvidados: barns at the dead ends of dirt roads, far from towns, each with a classic car inside;
- Miradores: the highest points the roads reach.

The map events of these kinds move here (the ones outside the playable area too: their ids stay, so the
map, the saved records and the discoveries keep working); new ones get their own event. Events outside the
playable area that nothing moves are locked until the map grows (MapData reads `area`).
Writes assets/world/challenges.json; the game reads it in MapData (events) and ChallengeEvents (the rest).
Deterministic: the same roads give the same file.
"""
import json, math, os
import numpy as np

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
W = os.path.join(ROOT, 'assets', 'world')
AREA = (-2600.0, -1200.0, 4000.0)   # the playable area (x0, z0, size), as in build_races.py
MARGIN = 60.0
STEP = 4.0                          # metres between resampled road points

RADAR_STARS = {'hwy': [140, 175, 210], 'ring': [110, 140, 170], 'avenue': [100, 130, 160], 'road': [120, 150, 180]}
ZONE_STARS = {'hwy': [120, 150, 180], 'ring': [100, 125, 150], 'road': [100, 125, 150]}
DRIFT_STARS = [900, 1800, 3000]
JUMP_STARS = [20, 32, 45]
CLIMB_SPEEDS = [45, 58, 72]         # km/h on average for each star of the climb
BARN_CARS = ['coyote_ranchero', 'volcan_estrella', 'jaguarundi_sombra']
NO_RAMPS = {'rio', 'brecha0'}   # dirt roads kept for races (Brecha del Río, Ruta de los Magueyes): no ramps there
COUNTS = dict(radar=5, zona_vel=3, derrape=4, salto=4, letrero=20, granero=3, mirador=4)
INFO = {
    'radar': ('Radar de Velocidad', 23, 'Pasa por el radar a la mayor velocidad posible.', 1, 3000),
    'zona_vel': ('Zona de Velocidad', 24, 'Mantén la mayor velocidad promedio en todo el tramo.', 2, 4000),
    'derrape': ('Zona de Derrape', 26, 'Encadena derrapes en las curvas para sumar puntos.', 2, 4000),
    'salto': ('Salto Largo', 25, 'Agarra la rampa a toda velocidad y salta lo más lejos que puedas.', 2, 4000),
    'letrero': ('Letrero de Bonus', 44, 'Rompe el letrero para ganar Fama.', 1, 1000),
    'granero': ('Granero Olvidado', 43, 'Un carro abandonado espera dentro del granero.', 1, 5000),
    'mirador': ('Mirador', 45, 'Llega a uno de los puntos más altos del valle.', 1, 2000),
}


def log(*a):
    print('[challenges]', *a, flush=True)


def resample(P, step=STEP):
    P = np.asarray(P, dtype=float)
    seg = np.hypot(*np.diff(P[:, [0, 2]], axis=0).T)
    cum = np.concatenate([[0.0], np.cumsum(seg)])
    if cum[-1] < step * 2:
        return P, cum
    s = np.arange(0.0, cum[-1], step)
    out = np.stack([np.interp(s, cum, P[:, k]) for k in range(3)], axis=1)
    return out, s


def headings(P):
    d = np.gradient(P[:, [0, 2]], axis=0)
    return np.arctan2(d[:, 0], d[:, 1])           # yaw: 0 = +z


def turn_between(h, i0, i1):
    dh = np.diff(np.unwrap(h[i0:i1 + 1]))
    return float(np.sum(np.abs(dh)))


def inside(p, m=MARGIN):
    x0, z0, s = AREA
    return x0 + m <= p[0] <= x0 + s - m and z0 + m <= p[2] <= z0 + s - m


def main():
    roads = json.load(open(os.path.join(W, 'roads.json')))
    events = {e['id']: e for e in json.load(open(os.path.join(W, 'events.json')))['events']}
    races = json.load(open(os.path.join(W, 'races.json')))['races']
    area = json.load(open(os.path.join(W, 'godot', 'area_a.json')))
    R = []
    for r in roads['roads']:
        P, cum = resample(r['pts'])
        R.append(dict(id=r['id'], kind=r['kind'], hw=float(r['hw']), P=P, cum=cum, h=headings(P),
                      ok=np.array([inside(p) for p in P])))
    nodes = np.array(roads['graph']['nodes'], dtype=float)
    deg = np.zeros(len(nodes), int)
    for e in roads['graph']['edges']:
        if int(e[2]) >= 0 and int(e[0]) != int(e[1]):
            deg[int(e[0])] += 1; deg[int(e[1])] += 1
    junctions = nodes[deg >= 3][:, [0, 2]]
    houses = np.array([[b[1], b[3]] for b in area['buildings']], dtype=float)
    props = np.array([[p[1], p[3]] for p in area['props']], dtype=float)
    race_pts = np.concatenate([np.array(r['pts'], dtype=float)[:, [0, 2]] for r in races])
    all_pts = np.concatenate([x['P'][:, [0, 2]] for x in R])
    all_road = np.concatenate([np.full(len(x['P']), i) for i, x in enumerate(R)])
    all_hw = np.concatenate([np.full(len(x['P']), x['hw']) for x in R])

    def nearest(arr, q):
        return float(np.min(np.hypot(arr[:, 0] - q[0], arr[:, 1] - q[1]))) if len(arr) else 1e9

    def clear_of_roads(q, own, room):
        """No other road's asphalt within `room` metres of q (own road excluded)."""
        d = np.hypot(all_pts[:, 0] - q[0], all_pts[:, 1] - q[1]) - all_hw
        d[all_road == own] = 1e9
        return float(d.min()) > room

    picked = []                                     # (x, z) of everything placed: spacing between kinds

    def far_from(q, pts, dist):
        return all(math.hypot(q[0] - p[0], q[1] - p[1]) >= dist for p in pts)

    def ok_spot(kind, q, same):
        """`same` metres from challenges of its own kind, 250 m from any other."""
        mine = [(c['pos'][0], c['pos'][2]) for c in out if c['kind'] == kind]
        return far_from(q, mine, same) and far_from(q, picked, 250.0)

    out = []

    def add(kind, k, entry):
        entry['kind'] = kind
        out.append(entry)
        picked.append((entry['pos'][0], entry['pos'][2]))

    def pt(ri, i):
        p = R[ri]['P'][i]
        return [round(float(p[0]), 2), round(float(p[1]), 2), round(float(p[2]), 2)]

    def windows(kinds, length, pre=0.0):
        """(road index, i0, i1) windows of `length` m on roads of these kinds, inside the area."""
        n = int(length / STEP)
        b = int(pre / STEP)
        for ri, r in enumerate(R):
            if r['kind'] not in kinds or len(r['P']) < n + b + 2:
                continue
            for i0 in range(b, len(r['P']) - n - 1, 3):
                if r['ok'][i0 - b:i0 + n + 1].all():
                    yield ri, i0, i0 + n

    # ---- radars: the straightest 250 m of fast road (200 m to speed up, 50 m after the camera), off junctions
    cands = []
    for ri, i0, i1 in windows(RADAR_STARS, 250.0):
        t = turn_between(R[ri]['h'], i0, i1)
        if t < math.radians(16):
            mid = i0 + int(200 / STEP)
            q = R[ri]['P'][mid]
            if nearest(junctions, (q[0], q[2])) > 60.0:
                cands.append((t, ri, mid))
    cands.sort()
    k = 0
    for t, ri, mid in cands:
        q = R[ri]['P'][mid]
        if k < COUNTS['radar'] and ok_spot('radar', (q[0], q[2]), 700.0):
            add('radar', k, dict(pos=pt(ri, mid), yaw=round(float(R[ri]['h'][mid]), 4), hw=R[ri]['hw'], road=R[ri]['id'],
                                 stars=RADAR_STARS[R[ri]['kind']], unit='km/h'))
            k += 1
    log('radars', k)

    # ---- speed zones: 600 m with some flowing curves (20-50 degrees in all), never tight
    cands = []
    for ri, i0, i1 in windows(ZONE_STARS, 600.0):
        h = R[ri]['h']
        t = turn_between(h, i0, i1)
        tight = max(turn_between(h, j, j + 10) for j in range(i0, i1 - 10, 5))   # turn over 40 m
        if math.radians(15) < t < math.radians(55) and tight < math.radians(14):
            cands.append((abs(t - math.radians(30)), ri, i0, i1))
    cands.sort()
    k = 0
    for _, ri, i0, i1 in cands:
        q = R[ri]['P'][(i0 + i1) // 2]
        if k < COUNTS['zona_vel'] and ok_spot('zona_vel', (q[0], q[2]), 800.0):
            L = float(R[ri]['cum'][i1] - R[ri]['cum'][i0])
            add('zona_vel', k, dict(pos=pt(ri, i0), pts=[pt(ri, i) for i in range(i0, i1 + 1)], hw=R[ri]['hw'], road=R[ri]['id'],
                                    length=round(L, 1), stars=ZONE_STARS[R[ri]['kind']], unit='km/h'))
            k += 1
    log('speed zones', k)

    # ---- drift zones: 400 m of the most turning (no hairpins under 15 m radius), few junctions
    cands = []
    for ri, i0, i1 in windows({'road', 'calle', 'dirt', 'avenue'}, 400.0):
        h = R[ri]['h']
        t = turn_between(h, i0, i1)
        if t < math.radians(150):
            continue
        tight = max(turn_between(h, j, j + 3) for j in range(i0, i1 - 3))   # turn over 12 m
        if tight > 12.0 / 15.0:                       # radius under 15 m
            continue
        seg = R[ri]['P'][i0:i1 + 1][:, [0, 2]]
        crossings = sum(1 for j in junctions if np.min(np.hypot(seg[:, 0] - j[0], seg[:, 1] - j[1])) < 12.0)
        if crossings > 2:
            continue
        cands.append((-t, ri, i0, i1))
    cands.sort()
    k = 0
    for _, ri, i0, i1 in cands:
        q = R[ri]['P'][(i0 + i1) // 2]
        if k < COUNTS['derrape'] and ok_spot('derrape', (q[0], q[2]), 800.0):
            L = float(R[ri]['cum'][i1] - R[ri]['cum'][i0])
            add('derrape', k, dict(pos=pt(ri, i0), pts=[pt(ri, i) for i in range(i0, i1 + 1)], hw=R[ri]['hw'], road=R[ri]['id'],
                                   length=round(L, 1), stars=DRIFT_STARS, unit='pts'))
            k += 1
    log('drift zones', k)

    # ---- the climb: Escalera al Cielo up the Subida al Volcán (its event is "cumbre")
    vi = next(i for i, r in enumerate(R) if r['id'] == 'volcan_2')
    V = R[vi]
    i0, i1 = int(30 / STEP), len(V['P']) - 1 - int(20 / STEP)
    L = float(V['cum'][i1] - V['cum'][i0])
    climb = dict(id='cumbre', kind='cumbre', pos=pt(vi, i0), pts=[pt(vi, i) for i in range(i0, i1 + 1)], hw=V['hw'], road=V['id'],
                 length=round(L, 1), unit='s', stars=[round(L / (v / 3.6)) for v in CLIMB_SPEEDS], new=False)
    climb['event_data'] = dict(events['cumbre'], pos=climb['pos'],
                               desc='Sube el volcán de %d a %d m en menos de %d:%02d.' % (V['P'][i0][1], V['P'][i1][1], climb['stars'][0] // 60, climb['stars'][0] % 60),
                               length=round(L))
    climb['event_data'].pop('route', None)
    out.append(climb)
    picked.append((climb['pos'][0], climb['pos'][2]))
    log('climb %.0f m, stars (s) %s' % (L, climb['stars']))

    # ---- jumps: a ramp on dirt, 50 m straight before and 80 m almost straight after (a long jump lands on the
    # road), the road after it not climbing and not dropping more than 10 m, off the race routes
    cands = []
    for ri, i0, i1 in windows({'dirt'}, 80.0, pre=50.0):
        if R[ri]['id'] in NO_RAMPS:
            continue
        h = R[ri]['h']
        P = R[ri]['P']
        if turn_between(h, i0 - int(50 / STEP), i1) > math.radians(12):
            continue
        rise = P[i1][1] - P[i0][1]
        if rise > 1.5 or rise < -10.0 or np.max(P[i0:i1 + 1, 1]) > P[i0][1] + 1.5:
            continue
        q = (P[i0][0], P[i0][2])
        if nearest(race_pts, q) < 30.0 or nearest(junctions, q) < 40.0 or not clear_of_roads(q, ri, 20.0):
            continue
        cands.append((-rise, ri, i0))
    cands.sort()
    k = 0
    for _, ri, i0 in cands:
        q = R[ri]['P'][i0]
        if k < COUNTS['salto'] and ok_spot('salto', (q[0], q[2]), 600.0):
            add('salto', k, dict(pos=pt(ri, i0), yaw=round(float(R[ri]['h'][i0]), 4), hw=R[ri]['hw'], road=R[ri]['id'],
                                 stars=JUMP_STARS, unit='m'))
            k += 1
    log('jumps', k)

    # ---- barns at dead ends of dirt roads, far from houses and other roads
    cands = []
    for ri, r in enumerate(R):
        if r['kind'] != 'dirt':
            continue
        for end in (0, -1):
            q = r['P'][end]
            dn = np.hypot(nodes[:, 0] - q[0], nodes[:, 2] - q[2])
            if not inside(q, 120.0) or dn.min() > 10.0 or deg[int(dn.argmin())] != 1 or q[1] > 600.0:
                continue                             # joins another road (not a dead end), or up on the volcano
            back = r['P'][3 if end == 0 else -4]
            d = np.array([q[0] - back[0], q[2] - back[2]])
            d /= max(np.linalg.norm(d), 1e-6)
            spot = (q[0] + d[0] * 16.0, q[2] + d[1] * 16.0)
            if nearest(houses, spot) < 60.0 or not clear_of_roads(spot, ri, 18.0):
                continue
            cands.append((ri, end, spot, float(math.atan2(-d[0], -d[1]))))
    k = 0
    while k < COUNTS['granero'] and cands:
        # farthest from what is already placed (barns spread over the area)
        best = max(cands, key=lambda c: min([math.hypot(c[2][0] - p[0], c[2][1] - p[1]) for p in picked] or [1e9]))
        cands.remove(best)
        ri, end, spot, yaw = best
        if not ok_spot('granero', spot, 700.0):
            continue
        q = R[ri]['P'][end]
        add('granero', k, dict(pos=[round(spot[0], 2), round(float(q[1]), 2), round(spot[1], 2)], yaw=round(yaw, 4),
                               road=R[ri]['id'], car=BARN_CARS[k]))
        k += 1
    log('barns', k)

    # ---- viewpoints: the highest road points (no town streets), 1 km apart
    cands = []
    for ri, r in enumerate(R):
        if r['kind'] == 'street':
            continue
        for i in range(0, len(r['P']), 5):
            if r['ok'][i]:
                cands.append((-float(r['P'][i][1]), ri, i))
    cands.sort()
    k = 0
    tops = []
    for negy, ri, i in cands:
        q = R[ri]['P'][i]
        if k < COUNTS['mirador'] and far_from((q[0], q[2]), tops, 1000.0):
            tops.append((q[0], q[2]))
            add('mirador', k, dict(pos=pt(ri, i), road=R[ri]['id']))
            k += 1
    log('viewpoints', k, [round(-c[0]) for c in cands[:1]])

    # ---- bonus boards: beside the roads (not highways nor town streets), spread out, away from houses
    cands = []
    for ri, r in enumerate(R):
        if r['kind'] in ('hwy', 'street'):
            continue
        for i in range(3, len(r['P']) - 3, 6):
            if not r['ok'][i]:
                continue
            q = r['P'][i]
            yaw = float(r['h'][i])
            side = 1.0 if (i // 6 + ri) % 2 == 0 else -1.0
            right = np.array([-math.cos(yaw), math.sin(yaw)]) * -1.0   # (x, z) right of the direction of travel
            off = r['hw'] + 4.0
            spot = (q[0] + right[0] * side * off, q[2] + right[1] * side * off)
            if nearest(houses, spot) < 20.0 or nearest(props, spot) < 4.0 or not clear_of_roads(spot, ri, 6.0):
                continue
            if nearest(junctions, (q[0], q[2])) < 40.0:
                continue
            face = math.atan2(-right[0] * side, -right[1] * side)          # the board looks at the road
            cands.append((spot, float(q[1]), face, ri))
    k = 0
    boards = []
    while k < COUNTS['letrero'] and cands:
        best = max(cands, key=lambda c: min([math.hypot(c[0][0] - p[0], c[0][1] - p[1]) for p in boards + picked] or [1e9]))
        cands.remove(best)
        spot, y, face, ri = best
        boards.append(spot)
        add('letrero', k, dict(pos=[round(spot[0], 2), round(y, 2), round(spot[1], 2)], yaw=round(face, 4), road=R[ri]['id']))
        k += 1
    log('boards', k)

    # map events: the existing events of each kind move to the places picked (one inside the area keeps the
    # nearest place, so it barely moves); places left over get new events
    moved = 0
    for kind, (name, idea, desc, diff, reward) in INFO.items():
        mine = [c for c in out if c['kind'] == kind]
        old = [e for e in events.values() if e.get('idea') == idea and e['id'] != 'cumbre']
        old.sort(key=lambda e: (not inside(e['pos'], 0.0), e['id']))
        free = list(mine)
        for e in old:
            if not free:
                break
            c = min(free, key=lambda c: math.hypot(c['pos'][0] - e['pos'][0], c['pos'][2] - e['pos'][2])) if inside(e['pos'], 0.0) else free[0]
            free.remove(c)
            c['id'] = e['id']
            moved += 1
        used = {e['id'] for e in events.values()}
        n = 0
        for c in free:
            while '%s%d' % (kind, n) in used:
                n += 1
            c['id'] = '%s%d' % (kind, n)
            used.add(c['id'])
        for c in mine:
            p = c['pos']
            ev = dict(events.get(c['id'], {}))
            ev.pop('route', None)
            ev.update(id=c['id'], type='exploracion' if kind in ('letrero', 'granero', 'mirador') else 'desafio', name=name,
                      pos=[round(p[0], 1), round(p[1], 1), round(p[2], 1)], idea=idea, desc=desc, difficulty=diff, reward=reward,
                      status='available')
            ev.pop('zone', None)                     # the game works the zone out at the new place
            c['event_data'] = ev
            c['new'] = c['id'] not in events
    out.sort(key=lambda c: (list(INFO).index(c['kind']) if c['kind'] in INFO else -1, c['id']))
    log('events moved', moved, 'new', sum(1 for c in out if c['new']))
    json.dump(dict(area=list(AREA), challenges=out), open(os.path.join(W, 'challenges.json'), 'w'),
              ensure_ascii=False, separators=(',', ':'))
    log('wrote challenges.json', len(out))


if __name__ == '__main__':
    main()
