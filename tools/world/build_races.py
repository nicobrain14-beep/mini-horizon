"""Builds the races of Valle Alto from the road network:

    python3 tools/world/build_races.py [debug_image_dir]

Each race in RACES is a list of waypoints (world x, z, or a point on a named road); the route between two
waypoints is the shortest way along the real roads (road points joined at the junctions of roads.json), so a
race follows every curve of the asphalt or dirt it uses. Kinds of road a race should avoid cost more
(`avoid`), which keeps a circuit on the main streets instead of cutting through side streets.

Writes assets/world/races.json: for each race the route (a point every STEP metres, with the road's half
width), the checkpoints (distances along the route), laps, surface, rivals and the event it belongs to (its
map icon moves to the start line). The game reads it in RaceManager.
"""
import heapq, json, math, os, sys
import numpy as np

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
W = os.path.join(ROOT, 'assets', 'world')
STEP = 3.0                         # metres between route points
GRID_ROOM = 60.0                   # road kept before the start line of a sprint (the grid stands there)
RUN_OUT = 150.0                    # road kept after the finish of a sprint (the cars slow down and stop there)
AREA = (-2600.0, -1200.0, 4000.0)  # the playable area (x0, z0, size): routes must stay inside
MARGIN = 40.0
CONNECTOR_OK = 10.0                # metres: a longer GPS connector (no asphalt) is avoided by the routes

# The races. waypoints: [x, z], {'road': id, 't': 0..1} or {'road': id, 'near': [x, z]}. A circuit goes back to its first waypoint.
RACES = [
    dict(id='autopista_fondo', event='autopista_fondo', laps=1, surface='asphalt', rivals=5, checkpoint_every=320.0,
         name='Autopista a Fondo', desc='Del festival a San Lucero por la Autopista del Valle, a fondo y con las curvas de la sierra.',
         waypoints=[[-451, 395], [-728, 967], [-1144, 1816], [-1269, 2024], {'road': 'autopista_valle', 't': 0.004}]),
    dict(id='circuito_lucero', event='circuito_lucero', laps=3, surface='asphalt', rivals=5, checkpoint_every=210.0, avoid={'street': 3.0, 'dirt': 6.0},
         desc='Tres vueltas por las calles empedradas de San Lucero, entre casas de colores.',
         waypoints=[[-1850, 1422], [-1712, 1388], [-1648, 1350], [-1703, 1267], [-1756, 1183], [-1844, 1134],
                    [-1981, 1216], [-2085, 1362], [-2012, 1465]]),
    # the coast road itself (costera_sur) is only joined to the rest by a GPS connector, no asphalt: the race comes
    # down the road from the hills to the coast instead
    dict(id='costera', event='costera', laps=1, surface='asphalt', rivals=5, checkpoint_every=300.0,
         name='Bajada a la Costa', desc='De la sierra al mar: la carretera baja en curvas largas hasta la costa del sur.',
         waypoints=[{'road': 'costera_sur_1', 't': 0.85}, {'road': 'costera_sur_1', 't': 0.0}]),
    dict(id='ruta_ceniza', event='ruta_ceniza', laps=1, surface='dirt', rivals=5, checkpoint_every=260.0,
         desc='Baja del volcán por la brecha de la ceniza: tierra suelta, curvas ciegas y el mar al fondo.',
         waypoints=[[1330, 1990], {'road': 'ceniza', 't': 0.5}, {'road': 'ceniza', 't': 0.0}]),
    dict(id='circuito_llano', event=None, laps=2, surface='asphalt', rivals=5, checkpoint_every=330.0, avoid={'street': 4.0, 'dirt': 6.0, 'calle': 3.0},
         new_event=dict(type='asfalto', name='Circuito del Llano', idea=72, difficulty=2, reward=10000,
                        desc='Dos vueltas por el llano: la carretera del lago, el camino viejo y la autopista, con el festival de fondo.'),
         waypoints=[{'road': 'carretera_lago', 'near': [-440, 110]}, {'road': 'ribera_sur_1', 'near': [-1016, 106]},
                    {'road': 'san_lucero_lago_1', 'near': [-1216, 560]}, {'road': 'san_lucero_lago_1', 'near': [-1100, 915]},
                    {'road': 'autopista_valle', 'near': [-759, 818]}, {'road': 'autopista_valle', 'near': [-500, 450]}]),
]


def main():
    data = json.load(open(os.path.join(W, 'roads.json')))
    roads = data['roads']
    events = {e['id']: e for e in json.load(open(os.path.join(W, 'events.json')))['events']}
    # one graph node per road point; neighbours along the road, and every road point of a junction joined
    offs, pts, kind, hw = [], [], [], []
    for r in roads:
        offs.append(len(pts))
        for p in r['pts']:
            pts.append(p); kind.append(r['kind']); hw.append(r['hw'])
    pts = np.array(pts, dtype=float)
    road_of = np.concatenate([np.full(len(r['pts']), ri) for ri, r in enumerate(roads)])
    n = len(pts)
    adj = [[] for _ in range(n)]

    def link(a, b, cost=None):
        c = float(np.hypot(*(pts[a, [0, 2]] - pts[b, [0, 2]]))) if cost is None else cost
        adj[a].append((b, c)); adj[b].append((a, c))

    for ri, r in enumerate(roads):
        for k in range(len(r['pts']) - 1):
            link(offs[ri] + k, offs[ri] + k + 1)
    at_node = {}
    for e in data['graph']['edges']:
        a, b, ri, k0, k1 = int(e[0]), int(e[1]), int(e[2]), int(e[3]), int(e[4])
        if ri >= 0:
            at_node.setdefault(a, set()).add(offs[ri] + k0)
            at_node.setdefault(b, set()).add(offs[ri] + k1)
    for e in data['graph']['edges']:
        if int(e[2]) < 0:                                  # a connector between two roads: only a GPS link,
            for p in at_node.get(int(e[0]), ()):            # no asphalt, so a race uses a long one only if it must
                for q in at_node.get(int(e[1]), ()):
                    gap = float(np.hypot(*(pts[p, [0, 2]] - pts[q, [0, 2]])))
                    link(p, q, gap if gap <= CONNECTOR_OK else gap * 100.0)
    for group in at_node.values():
        g = sorted(group)
        for i in range(len(g)):
            for j in range(i + 1, len(g)):
                link(g[i], g[j])
    x0, z0, size = AREA
    inside = (pts[:, 0] > x0 + MARGIN) & (pts[:, 0] < x0 + size - MARGIN) & (pts[:, 2] > z0 + MARGIN) & (pts[:, 2] < z0 + size - MARGIN)
    road_ids = {r['id']: i for i, r in enumerate(roads)}

    def snap(w, allowed):
        if isinstance(w, dict):
            ri = road_ids[w['road']]; m = len(roads[ri]['pts'])
            if 'near' in w:                                      # the road's point closest to [x, z]
                q = pts[offs[ri]:offs[ri] + m]
                return offs[ri] + int(np.argmin(np.hypot(q[:, 0] - w['near'][0], q[:, 2] - w['near'][1])))
            return offs[ri] + int(round(float(w['t']) * (m - 1)))
        d = np.hypot(pts[:, 0] - w[0], pts[:, 2] - w[1]) + np.where(allowed & inside, 0.0, 1e9)
        return int(np.argmin(d))

    def shortest(a, b, mult):
        dist = {a: 0.0}; prev = {}; heap = [(0.0, a)]
        while heap:
            d, u = heapq.heappop(heap)
            if u == b:
                break
            if d > dist.get(u, 1e30):
                continue
            for v, c in adj[u]:
                if not inside[v]:
                    continue
                nd = d + c * mult[kind[v]]
                if nd < dist.get(v, 1e30):
                    dist[v] = nd; prev[v] = u; heapq.heappush(heap, (nd, v))
        if b not in dist:
            raise RuntimeError('no road between waypoints')
        out = [b]
        while out[-1] != a:
            out.append(prev[out[-1]])
        return out[::-1]

    out_races, debug = [], []
    for spec in RACES:
        mult = {k: 1.0 for k in set(kind)}
        mult.update(spec.get('avoid', {}))
        allowed = np.array([mult[k] <= 1.0 for k in kind])
        wps = [snap(w, allowed) for w in spec['waypoints']]
        circuit = spec['laps'] > 1
        legs = list(zip(wps, wps[1:] + ([wps[0]] if circuit else [])))
        ids = []
        for a, b in legs:
            seg = shortest(a, b, mult)
            ids += seg if not ids else seg[1:]
        if circuit and ids[-1] == ids[0]:
            ids = ids[:-1]
        ids = drop_spikes(ids, pts, circuit)
        for a, b in zip(ids, ids[1:] + ids[:1] if circuit else ids[1:]):
            gap = float(np.hypot(*(pts[a, [0, 2]] - pts[b, [0, 2]])))
            if road_of[a] != road_of[b] and gap > CONNECTOR_OK:
                print('  WARNING %s: a %.0f m gap with no road between %s and %s at (%.0f, %.0f)' % (
                    spec['id'], gap, roads[road_of[a]]['id'], roads[road_of[b]]['id'], pts[a, 0], pts[a, 2]))
        n_race = len(ids)
        if not circuit:                                         # past the finish: on along the same road
            ids = run_out(ids, RUN_OUT, pts, road_of, offs, roads, inside)
        raw = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts[ids][:, [0, 2]], axis=0).T))])
        line = pts[ids]
        widths = np.array([hw[i] for i in ids])
        res, rw, spacing = resample(line, widths, STEP, circuit)
        res = smooth(res, circuit, 2)
        length = len(res) * spacing if circuit else (len(res) - 1) * spacing   # distances count points, as the game does
        start_d = 0.0 if circuit else min(GRID_ROOM, length * 0.1)
        # the finish: where the race's own road ended, with at least RUN_OUT metres after it
        finish_d = length if circuit else round(min(length * raw[n_race - 1] / raw[-1], length - RUN_OUT), 1)
        race_len = length if circuit else finish_d - start_d
        n_cp = max(2, int(round(race_len / spec['checkpoint_every'])))
        cps = [round(start_d + race_len * (i + 1) / n_cp, 1) for i in range(n_cp)]
        turn = sharpest_turns(res, circuit)
        i0 = int(round(start_d / spacing))
        start = res[min(i0, len(res) - 1)]
        ahead = res[min(i0 + 3, len(res) - 1)] - res[max(i0 - 3, 0)]
        heading = math.atan2(ahead[0], -ahead[2])               # 0 = north (-z), clockwise, like MapData
        race = dict(id=spec['id'], event=spec['event'] or spec['id'], laps=spec['laps'], step=round(spacing, 5), surface=spec['surface'],
                    rivals=spec['rivals'], circuit=circuit, length=round(length, 1), start_d=start_d, finish_d=finish_d, checkpoints=cps,
                    start=[round(float(v), 2) for v in start], heading=round(heading, 4),
                    pts=[[round(float(p[0]), 2), round(float(p[1]), 2), round(float(p[2]), 2)] for p in res],
                    hw=[round(float(w), 2) for w in rw])
        ev = dict(events.get(spec['event'], {})) if spec['event'] else dict(spec['new_event'], id=spec['id'])
        ev.update({k: spec[k] for k in ('name', 'desc') if k in spec})
        ev.update(pos=race['start'], length=round(race_len * spec['laps']), laps=spec['laps'], route=None)
        ev['status'] = ev.get('status', 'available')
        race['event_data'] = {k: v for k, v in ev.items() if v is not None}
        out_races.append(race)
        print('%-16s %-8s laps %d  route %6.0f m  race %6.0f m  %3d checkpoints  %4d pts  sharpest %3.0f deg/6m  surfaces %s' % (
            spec['id'], spec['surface'], spec['laps'], length, race_len * spec['laps'], len(cps), len(res), turn,
            sorted({kind[i] for i in ids})))
        debug.append((spec['id'], res, cps, start_d, circuit))
    json.dump(dict(step=STEP, races=out_races), open(os.path.join(W, 'races.json'), 'w'), separators=(',', ':'))
    print('wrote assets/world/races.json:', len(out_races), 'races')
    if len(sys.argv) > 1:
        draw(sys.argv[1], roads, debug)


def run_out(ids, metres, pts, road_of, offs, roads, inside):
    """A sprint's route carried on past its last point along the same road, up to `metres` (less where the
    road ends or leaves the area): the cars slow down there after the finish."""
    a, b = ids[-2], ids[-1]
    ri = road_of[b]
    if road_of[a] != ri or abs(b - a) != 1:
        return ids
    lo, hi = offs[ri], offs[ri] + len(roads[ri]['pts']) - 1
    out, cur, got = list(ids), b, 0.0
    while got < metres and lo <= cur + (b - a) <= hi and inside[cur + (b - a)]:
        nxt = cur + (b - a)
        got += float(np.hypot(*(pts[nxt, [0, 2]] - pts[cur, [0, 2]])))
        out.append(nxt)
        cur = nxt
    return out


def drop_spikes(ids, pts, closed):
    """Cuts out-and-back bits where a route runs past a junction and comes back to it (a waypoint off the
    main line, or a corner that is not a junction)."""
    ids = list(ids)
    changed = True
    while changed:
        changed = False
        xz = pts[ids][:, [0, 2]]
        y = pts[ids][:, 1]
        for i in range(len(ids)):
            for j in range(min(len(ids) - 1, i + 40), i + 2, -1):
                # the same spot, at the same height (not a road passing over itself on a hairpin or bridge)
                if np.hypot(*(xz[i] - xz[j])) < 2.5 and abs(y[i] - y[j]) < 2.0:
                    ids = ids[:i + 1] + ids[j + 1:]
                    changed = True
                    break
            if changed:
                break
    return ids


def resample(line, widths, step, closed):
    p = np.vstack([line, line[:1]]) if closed else line
    w = np.concatenate([widths, widths[:1]]) if closed else widths
    seg = np.hypot(*np.diff(p[:, [0, 2]], axis=0).T)
    keep = np.concatenate([[True], seg > 1e-3])              # drop repeated points (junctions)
    p, w = p[keep], w[keep]
    s = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p[:, [0, 2]], axis=0).T))])
    total = s[-1]
    count = int(total // step) if closed else int(total // step) + 1
    spacing = total / count if closed else step
    t = np.arange(count) * spacing
    return np.stack([np.interp(t, s, p[:, i]) for i in range(3)], axis=1), np.interp(t, s, w), spacing


def smooth(p, closed, passes):
    """Rounds the corners a little where two roads meet (the y stays the road's)."""
    q = p.copy()
    for _ in range(passes):
        if closed:
            q[:, [0, 2]] = (np.roll(q[:, [0, 2]], 1, 0) + 2 * q[:, [0, 2]] + np.roll(q[:, [0, 2]], -1, 0)) / 4
        else:
            q[1:-1, [0, 2]] = (q[:-2, [0, 2]] + 2 * q[1:-1, [0, 2]] + q[2:, [0, 2]]) / 4
    return q


def sharpest_turns(p, closed):
    d = np.diff(p[:, [0, 2]], axis=0)
    a = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    turn = np.abs(a[2:] - a[:-2])
    if not len(turn):
        return 0.0
    i = int(np.argmax(turn))
    if np.degrees(turn[i]) > 100.0:
        print('   sharp turn at x %.0f z %.0f (point %d)' % (p[i + 1, 0], p[i + 1, 2], i + 1))
    return float(np.degrees(turn[i]))


def draw(folder, roads, debug):
    from PIL import Image, ImageDraw
    os.makedirs(folder, exist_ok=True)
    for rid, res, cps, start_d, circuit in debug:
        lo = res[:, [0, 2]].min(0) - 80; hi = res[:, [0, 2]].max(0) + 80
        size = float((hi - lo).max()); px = 1400; s = px / size
        img = Image.new('RGB', (px, px), (24, 28, 33)); dr = ImageDraw.Draw(img)
        P = lambda x, z: ((x - lo[0]) * s, (z - lo[1]) * s)
        for r in roads:
            q = np.array(r['pts'])
            if ((q[:, 0] > lo[0]) & (q[:, 0] < lo[0] + size) & (q[:, 2] > lo[1]) & (q[:, 2] < lo[1] + size)).any():
                dr.line([P(a[0], a[2]) for a in q], fill=(90, 100, 110), width=max(1, int(r['hw'] * s)))
        dr.line([P(a[0], a[2]) for a in res] + ([P(res[0][0], res[0][2])] if circuit else []), fill=(255, 60, 140), width=3)
        for d in cps:
            a = res[min(int(d / STEP), len(res) - 1)]; x, y = P(a[0], a[2])
            dr.ellipse([x - 6, y - 6, x + 6, y + 6], outline=(80, 220, 255), width=2)
        a = res[int(start_d / STEP)]; x, y = P(a[0], a[2])
        dr.rectangle([x - 8, y - 8, x + 8, y + 8], fill=(255, 255, 255))
        img.save(os.path.join(folder, rid + '.png'))


if __name__ == '__main__':
    main()
