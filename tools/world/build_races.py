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
    # down from the top of the Subida al Volcán (266 m) by the road that comes down to the coast (99 m)
    dict(id='costera', event='costera', laps=1, surface='asphalt', rivals=5, checkpoint_every=300.0,
         name='Bajada a la Costa', desc='De la sierra al mar: la carretera baja en curvas largas hasta la costa del sur.',
         waypoints=[{'road': 'volcan_1', 't': 0.4}, {'road': 'costera_sur_1', 't': 0.0}]),
    dict(id='ruta_ceniza', event='ruta_ceniza', laps=1, surface='dirt', rivals=5, checkpoint_every=260.0,
         desc='Baja del volcán por la brecha de la ceniza: tierra suelta, curvas ciegas y el mar al fondo.',
         waypoints=[[1330, 1990], {'road': 'ceniza', 't': 0.5}, {'road': 'ceniza', 't': 0.0}]),
    dict(id='circuito_llano', event=None, laps=2, surface='asphalt', rivals=5, checkpoint_every=330.0, avoid={'street': 4.0, 'dirt': 6.0, 'calle': 3.0},
         new_event=dict(type='asfalto', name='Circuito del Llano', idea=72, difficulty=2, reward=10000,
                        desc='Dos vueltas por el llano: la carretera del lago, el camino viejo y la autopista, con el festival de fondo.'),
         waypoints=[{'road': 'carretera_lago', 'near': [-440, 110]}, {'road': 'ribera_sur_1', 'near': [-1016, 106]},
                    {'road': 'san_lucero_lago_1', 'near': [-1216, 560]}, {'road': 'san_lucero_lago_1', 'near': [-1100, 915]},
                    {'road': 'volcan', 'near': [-800, 826]}, {'road': 'autopista_valle', 'near': [-500, 450]}]),
    # up from the lake shore to the Mirador de la Sierra by the hairpins of the Ribera Sur (53 m -> 205 m)
    dict(id='sprint_sierra', event='sprint_sierra', laps=1, surface='asphalt', rivals=5, checkpoint_every=230.0,
         desc='De la orilla del lago al Mirador de la Sierra: curvas cerradas de subida, sin respiro.',
         waypoints=[{'road': 'ribera_sur', 'near': [-2500, 640]}, {'road': 'ribera_sur', 't': 1.0}]),
    dict(id='bajada_mirador', event='bajada_mirador', laps=1, surface='asphalt', rivals=5, checkpoint_every=230.0,
         desc='El mismo camino de bajada: del mirador al lago, frenando tarde en cada horquilla.',
         waypoints=[{'road': 'ribera_sur', 't': 0.985}, {'road': 'ribera_sur', 'near': [-2440, 712]}]),
    dict(id='brecha_rio', event='brecha_rio', laps=1, surface='dirt', rivals=5, checkpoint_every=200.0,
         desc='Por la brecha que sigue al río entre los sembradíos, con tierra suelta en cada vuelta del cauce.',
         waypoints=[{'road': 'rio', 't': 0.06}, {'road': 'rio', 't': 0.66}]),
    dict(id='magueyes', event='magueyes', laps=1, surface='dirt', rivals=5, checkpoint_every=180.0,
         desc='Tierra entre los campos de agave, de la ladera del lago al llano.',
         waypoints=[{'road': 'brecha0', 't': 0.08}, {'road': 'brecha0', 't': 0.97}]),
    # one rival only, very fast: opens after three asphalt wins (RaceManager)
    dict(id='leyenda', event='leyenda', laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, legend=True,
         unlock=dict(surface='asphalt', wins=3),
         desc='La Leyenda te reta: del llano al Mirador de la Sierra y de bajada hasta la orilla del lago. Nadie le ha ganado.',
         waypoints=[{'road': 'ribera_sur_1', 'near': [-620, 20]}, {'road': 'ribera_sur_1', 't': 0.0},
                    {'road': 'ribera_sur', 'near': [-2440, 712]}]),
    # races with their own hour or weather (RaceSession holds them while the race lasts)
    dict(id='medianoche', event=None, laps=3, surface='asphalt', rivals=5, checkpoint_every=230.0, avoid={'street': 3.0, 'dirt': 8.0}, hour=0.3,
         new_event=dict(type='asfalto', name='Medianoche en Tlacotal', idea=6, difficulty=2, reward=11000,
                        desc='Tres vueltas por el pueblo dormido junto al lago: solo tus faros y los faroles de las esquinas.'),
         waypoints=[{'road': 'tlacotal_0', 'near': [-1110, -833]}, {'road': 'tlacotal_0', 'near': [-1000, -730]}, {'road': 'tlacotal_0', 'near': [-1180, -605]},
                    {'road': 'tlacotal_1', 'near': [-1313, -747]}]),
    dict(id='lluvia', event=None, laps=1, surface='asphalt', rivals=5, checkpoint_every=300.0, weather='rain', hour=17.0,
         new_event=dict(type='asfalto', name='Carrera bajo la Lluvia', idea=7, difficulty=2, reward=10000,
                        desc='De los cerros a Tlacotal y al llano por la carretera vieja, con el piso mojado: frena antes y suave con el volante.'),
         waypoints=[{'road': 'san_lucero_lago_1', 'near': [-1236, 668]}, {'road': 'san_lucero_lago_2', 'near': [-1250, -37]},
                    {'road': 'carretera_lago', 'near': [-640, -430]}, {'road': 'carretera_lago', 'near': [-502, -180]}]),
    dict(id='atardecer', event=None, laps=1, surface='asphalt', rivals=5, checkpoint_every=330.0, hour=18.55,
         new_event=dict(type='asfalto', name='Carrera al Atardecer', idea=5, difficulty=1, reward=8000,
                        desc='De Ciudad Alta hacia el sol que se mete detrás de la sierra, a fondo por la autopista.'),
         waypoints=[{'road': 'autopista_valle', 'near': [600, -40]}, {'road': 'autopista_valle', 'near': [-728, 967]}]),
    dict(id='vuelta_valle', event=None, laps=1, surface='asphalt', rivals=5, checkpoint_every=420.0,
         new_event=dict(type='asfalto', name='Vuelta al Valle', idea=8, difficulty=3, reward=16000,
                        desc='La grande: del festival a Tlacotal, la sierra, San Lucero y de regreso por la autopista. Más de cuatro kilómetros sin respiro.'),
         waypoints=[{'road': 'carretera_lago', 'near': [-505, -200]}, {'road': 'san_lucero_lago_2', 'near': [-1250, -37]}, {'road': 'san_lucero_lago_1', 'near': [-1216, 560]},
                    {'road': 'volcan', 'near': [-800, 826]}, {'road': 'autopista_valle', 'near': [-350, 268]}, {'road': 'autopista_valle', 'near': [300, 40]}]),
    dict(id='eliminacion', event=None, laps=4, surface='asphalt', rivals=4, checkpoint_every=240.0, avoid={'street': 2.0, 'dirt': 8.0}, mode='elimination', cross=True,
         new_event=dict(type='asfalto', name='Eliminación en San Lucero', idea=9, difficulty=2, reward=12000,
                        desc='Cada vez que cierran una vuelta, el último se va. Cuatro vueltas: al final solo queda uno.'),
         waypoints=[[-1597, 1440], [-1578, 1520], {'road': 'san_lucero_1_t1', 'near': [-1620, 1575]}, {'road': 'san_lucero_1_t1', 'near': [-1820, 1602]},
                    [-1838, 1500], {'road': 'san_lucero_1', 'near': [-1760, 1395]}]),
    dict(id='rally_nocturno', event=None, laps=1, surface='dirt', rivals=5, checkpoint_every=200.0, hour=22.5, weather='mist',
         new_event=dict(type='tierra', name='Rally Nocturno', idea=20, difficulty=3, reward=11000,
                        desc='La brecha del norte de noche y con neblina: confía en los faros y en la línea.'),
         waypoints=[{'road': 'brecha17', 't': 0.04}, {'road': 'brecha44', 't': 0.1}, {'road': 'brecha44', 't': 0.96}]),
    dict(id='tormenta', event=None, laps=1, surface='dirt', rivals=5, checkpoint_every=260.0, hour=16.0, weather='cloudy', weather_change=[0.35, 'storm'],
         new_event=dict(type='tierra', name='Contra la Tormenta', idea=22, difficulty=3, reward=13000,
                        desc='Sube por la falda del volcán antes de que caiga el agua. No vas a alcanzar: la tormenta empieza a media carrera.'),
         waypoints=[{'road': 'ceniza', 'near': [700, 2420]}, {'road': 'ceniza', 'near': [-290, 1500]}]),
    dict(id='gran_final', event=None, laps=1, surface='asphalt', rivals=7, checkpoint_every=420.0, hour=18.7, hour_to=20.6, unlock=dict(wins=8),
         new_event=dict(type='especial', name='Gran Final del Festival', idea=12, difficulty=3, reward=45000,
                        desc='Los siete mejores del valle, del mar a la puerta del festival. Sale con el último sol y termina de noche, con cohetes.'),
         waypoints=[{'road': 'autopista_costa', 'near': [-2300, 1780]}, {'road': 'autopista_valle', 'near': [-1144, 1816]}, {'road': 'autopista_valle', 'near': [-451, 395]},
                    {'road': 'carretera_lago', 'near': [-400, 100]}, {'road': 'carretera_lago', 'near': [-505, -200]}]),
    # one-on-one duels with the characters of the valley, one opening the next (RaceSession "duel")
    dict(id='duelo_chuy', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, avoid={'street': 3.0, 'dirt': 8.0},
         duel=dict(name='Chuy Frenos', car='tecolote_taxi', skin='franjas_negras', grip=0.70, say='¿Tú eres el del festival? Súbete, que aquí el taxímetro corre con el que gana.',
                   win='¡Órale! Hoy no cobro. Dile a la Güera que vas de mi parte.', lose='Ja. Y eso que traigo pasaje.'),
         new_event=dict(type='especial', name='Duelo: Chuy Frenos', idea=55, difficulty=1, reward=9000,
                        desc='El taxista más rápido de Tlacotal. Dice que nadie conoce el malecón como él.'),
         waypoints=[{'road': 'tlacotal_0', 'near': [-1400, -800]}, {'road': 'tlacotal_0', 'near': [-1180, -605]}, {'road': 'carretera_lago', 'near': [-880, -510]},
                    {'road': 'carretera_lago', 'near': [-509, -287]}]),
    dict(id='duelo_guera', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, avoid={'street': 3.0, 'dirt': 8.0}, unlock=dict(after='duelo_chuy'),
         duel=dict(name='La Güera Montes', car='hayate_gota_r', skin='dos_tonos', grip=0.76, say='San Lucero es mi casa. Si me sigues el paso hasta la salida, te invito las aguas.',
                   win='Manejas como de aquí. El que sigue vive allá arriba, en el camino del norte.', lose='Te perdiste en la segunda cuadra, ¿verdad?'),
         new_event=dict(type='especial', name='Duelo: La Güera Montes', idea=55, difficulty=2, reward=12000,
                        desc='Repartidora de día, corredora de noche. Se sabe cada tope de San Lucero.'),
         waypoints=[{'road': 'link6_town0', 'near': [-2250, 1000]}, {'road': 'san_lucero_lago', 'near': [-1361, 1021]}, {'road': 'volcan_town0', 'near': [-1180, 1470]}]),
    dict(id='duelo_fito', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, unlock=dict(after='duelo_guera'), hour=8.2,
         duel=dict(name='Don Fito', car='volcan_estrella', skin='linea_lateral', grip=0.80, say='Este carro es más viejo que tú, muchacho. Y también más rápido.',
                   win='Mmm. A tu edad yo tampoco soltaba el pie. Busca a Nayeli junto al lago.', lose='Paciencia. La carretera no se va a ningún lado.'),
         new_event=dict(type='especial', name='Duelo: Don Fito', idea=55, difficulty=2, reward=14000,
                        desc='Lleva cuarenta años corriendo la carretera del norte al amanecer, en el mismo carro.'),
         waypoints=[{'road': 'valle_norte', 'near': [520, -1080]}, {'road': 'valle_norte', 'near': [360, 0]}]),
    dict(id='duelo_nayeli', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, unlock=dict(after='duelo_fito'), weather='rain', hour=19.4,
         duel=dict(name='Nayeli Turbo', car='hayate_trueno', skin='camuflaje_sierra', grip=0.84, say='¿Agua? Mejor. En seco cualquiera corre.',
                   win='¡Eso! Ten cuidado con el que sigue: corre sin luces.', lose='Levanta el pie antes de la curva, no adentro.'),
         new_event=dict(type='especial', name='Duelo: Nayeli Turbo', idea=55, difficulty=3, reward=17000,
                        desc='Tres veces campeona de rally de la sierra. Solo acepta duelos cuando llueve.'),
         waypoints=[{'road': 'ribera_norte_1', 'near': [-640, -1090]}, {'road': 'ribera_norte_1', 'near': [-740, -868]}, {'road': 'carretera_lago', 'near': [-509, -287]},
                    {'road': 'ribera_sur_1', 'near': [-760, 60]}]),
    dict(id='duelo_sombra', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=300.0, unlock=dict(after='duelo_nayeli'), hour=1.5, weather='mist',
         duel=dict(name='La Sombra', car='jaguarundi_sombra', skin='mate_grafito', grip=0.87, say='...',
                   win='Nadie me había visto las luces de atrás de cerca. Rayo te espera en la autopista.', lose='...'),
         new_event=dict(type='especial', name='Duelo: La Sombra', idea=55, difficulty=3, reward=20000,
                        desc='Aparece de noche en la subida del volcán. Nadie sabe quién maneja.'),
         waypoints=[{'road': 'autopista_valle', 'near': [-1000, 1450]}, {'road': 'volcan_1', 'near': [-1118, 1612]}, {'road': 'volcan_1', 'near': [-560, 2010]}]),
    dict(id='duelo_rayo', event=None, laps=1, surface='asphalt', rivals=1, checkpoint_every=450.0, unlock=dict(after='duelo_sombra'), hour=18.4,
         duel=dict(name='Rayo Rentería', car='quetzal_tormenta', skin='franjas_blancas', grip=0.90, prize=True,
                   say='Cinco años sin perder en la autopista. Si me ganas, te llevas las llaves. Así de seguro estoy.',
                   win='Un trato es un trato. Cuídalo: nunca ha dormido afuera.', lose='Vuelve cuando quieras. Aquí voy a estar, ganando.'),
         new_event=dict(type='especial', name='Duelo: Rayo Rentería', idea=55, difficulty=3, reward=30000,
                        desc='El rey de la autopista. Toda la recta, de Ciudad Alta a San Lucero. Si le ganas, su carro es tuyo.'),
         waypoints=[{'road': 'autopista_valle', 'near': [600, -40]}, {'road': 'autopista_valle', 'near': [-1144, 1816]}, {'road': 'autopista_valle', 't': 0.02}]),
]

# Lines along the roads that are not races: a chase or a flight over the road in a story mission (build_missions.py)
ROUTES = [
    dict(id='ladron', surface='asphalt', avoid={'street': 6.0, 'dirt': 8.0, 'calle': 2.5},
         waypoints=[[-497, -75], [-1070, -420], [-1900, 560], [-2230, 996], [-1950, 1700]]),
    dict(id='avioneta', surface='asphalt', avoid={'street': 4.0, 'dirt': 8.0, 'calle': 2.5}, waypoints=[[-497, -75], [-1690, 1990]]),
]
for _r in ROUTES:
    _r.update(event=None, laps=1, rivals=0, checkpoint_every=400.0, route_only=True, new_event=dict(name=_r['id']))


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

    # places where the asphalt of two roads touches though the network has no junction there: only for races with cross=True
    from scipy.spatial import cKDTree
    touch = [[] for _ in range(n)]
    for a, b in cKDTree(pts).query_pairs(3.0):
        if road_of[a] != road_of[b] and abs(pts[a, 1] - pts[b, 1]) < 0.5:
            c = float(np.hypot(*(pts[a, [0, 2]] - pts[b, [0, 2]]))) + 0.5
            touch[a].append((b, c)); touch[b].append((a, c))

    def shortest(a, b, mult, cross=False):
        dist = {a: 0.0}; prev = {}; heap = [(0.0, a)]
        while heap:
            d, u = heapq.heappop(heap)
            if u == b:
                break
            if d > dist.get(u, 1e30):
                continue
            for v, c in (adj[u] + touch[u] if cross else adj[u]):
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

    out_races, routes, debug = [], [], []
    for spec in RACES + ROUTES:
        mult = {k: 1.0 for k in set(kind)}
        mult.update(spec.get('avoid', {}))
        allowed = np.array([mult[k] <= 1.0 for k in kind])
        wps = [snap(w, allowed) for w in spec['waypoints']]
        circuit = spec['laps'] > 1
        legs = list(zip(wps, wps[1:] + ([wps[0]] if circuit else [])))
        ids = []
        for a, b in legs:
            seg = shortest(a, b, mult, spec.get('cross', False))
            ids += seg if not ids else seg[1:]
        if circuit and ids[-1] == ids[0]:
            ids = ids[:-1]
        ids = drop_spikes(ids, pts, circuit)
        for a, b in zip(ids, ids[1:] + ids[:1] if circuit else ids[1:]):
            gap = float(np.hypot(*(pts[a, [0, 2]] - pts[b, [0, 2]])))
            if road_of[a] != road_of[b] and gap > CONNECTOR_OK:
                print('  WARNING %s: a %.0f m gap with no road between %s and %s at (%.0f, %.0f)' % (
                    spec['id'], gap, roads[road_of[a]]['id'], roads[road_of[b]]['id'], pts[a, 0], pts[a, 2]))
        ids = ease_junctions(ids, pts, road_of, circuit)
        n_race = len(ids)
        if not circuit:                                         # past the finish: on along the same road
            ids = run_out(ids, RUN_OUT, pts, road_of, offs, roads, inside)
        raw = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(pts[ids][:, [0, 2]], axis=0).T))])
        line = pts[ids]
        widths = np.array([hw[i] for i in ids])
        res, rw, spacing = resample(line, widths, STEP, circuit)
        res = smooth(res, circuit, 2)
        res = round_corners(res, circuit)
        res, pushed = keep_on_road(res, rw, roads, circuit)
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
        for k in ('legend', 'unlock', 'hour', 'hour_to', 'weather', 'weather_change', 'mode', 'duel'):
            if k in spec:
                race[k] = spec[k]
        ev = dict(events.get(spec['event'], {})) if spec['event'] else dict(spec['new_event'], id=spec['id'])
        ev.update({k: spec[k] for k in ('name', 'desc') if k in spec})
        ev.update(pos=race['start'], length=round(race_len * spec['laps']), laps=spec['laps'], route=None)
        ev['status'] = ev.get('status', 'available')
        race['event_data'] = {k: v for k, v in ev.items() if v is not None}
        if spec.get('route_only'):
            routes.append({k: race[k] for k in ('id', 'step', 'surface', 'circuit', 'length', 'start_d', 'finish_d', 'pts', 'hw')})
        else:
            out_races.append(race)
        print('%-16s %-8s laps %d  route %6.0f m  race %6.0f m  %3d checkpoints  %4d pts  sharpest %3.0f deg/6m  kept on the road %3d  surfaces %s' % (
            spec['id'], spec['surface'], spec['laps'], length, race_len * spec['laps'], len(cps), len(res), turn, pushed,
            sorted({kind[i] for i in ids})))
        debug.append((spec['id'], res, cps, start_d, circuit))
    json.dump(dict(step=STEP, races=out_races, routes=routes), open(os.path.join(W, 'races.json'), 'w'), separators=(',', ':'))
    clear_streets(out_races + routes)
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
            for j in range(min(len(ids) - 1, i + 40), i + 1, -1):     # j = i + 2: a one-point spike
                # the same spot, at the same height (not a road passing over itself on a hairpin or bridge)
                if np.hypot(*(xz[i] - xz[j])) < 2.5 and abs(y[i] - y[j]) < 2.0:
                    ids = ids[:i + 1] + ids[j + 1:]
                    changed = True
                    break
            if changed:
                break
    return ids


def ease_junctions(ids, pts, road_of, closed, reach=8.0, max_turn=50.0):
    """Where the route goes from one road to another it may step sideways or back a few metres (the junction joins
    the two roads at any of their points there): a hook the rivals swerve through. Near each change of road
    (within `reach` metres), the point where the route turns most is dropped while that turn is over `max_turn`
    degrees; a real corner keeps its shape (cutting it put the racing line over the sidewalk)."""
    ids = list(ids)
    def xz(k): return pts[ids[k % len(ids)], [0, 2]] if closed else pts[ids[k], [0, 2]]
    for _ in range(200):
        n = len(ids)
        marks = [k for k in range(n if closed else n - 1) if road_of[ids[k]] != road_of[ids[(k + 1) % n]]]
        best, bk = max_turn, None
        for k in marks:
            m = (xz(k) + xz(k + 1)) / 2
            for d in range(-4, 6):
                j = k + d
                if not closed and not 1 <= j < n - 1:
                    continue
                p, a, b = xz(j), xz(j - 1), xz(j + 1)
                if float(np.hypot(*(p - m))) > reach:
                    continue
                u, v = p - a, b - p
                lu, lv = float(np.hypot(*u)), float(np.hypot(*v))
                if lu < 1e-6 or lv < 1e-6:
                    t = 180.0
                else:
                    t = math.degrees(math.acos(max(-1.0, min(1.0, float(np.dot(u, v)) / (lu * lv)))))
                if t > best:
                    best, bk = t, j % n if closed else j
        if bk is None:
            break
        del ids[bk]
    return ids


def round_corners(p, closed, max_turn=42.0, passes=30):
    """A corner from one road into another (90 degrees in one step) becomes a curve a car can follow: the points around
    it are averaged with their neighbours until no 6 m turn more than `max_turn` degrees. Heights stay."""
    p = p.copy(); n = len(p)
    for _ in range(passes):
        a = np.roll(p, 1, 0); b = np.roll(p, -1, 0)
        u, v = (p - a)[:, [0, 2]], (b - p)[:, [0, 2]]
        cosang = (u * v).sum(1) / np.maximum(np.hypot(*u.T) * np.hypot(*v.T), 1e-9)
        t = np.degrees(np.arccos(np.clip(cosang, -1, 1)))
        if not closed:
            t[0] = t[-1] = 0
        two = t + np.maximum(np.roll(t, 1), np.roll(t, -1))
        bad = np.nonzero(two > max_turn)[0]
        if not len(bad):
            break
        near = np.zeros(n, bool)
        for i in bad:
            for d in range(-4, 5):
                j = i + d
                if closed:
                    near[j % n] = True
                elif 2 <= j < n - 2:
                    near[j] = True
        q = (a + 2 * p + b) / 4
        p[near] = np.where(near[:, None], q, p)[near]
    return p


def keep_on_road(p, widths, roads, closed, depth=0.4, passes=4):
    """Points of the route line that ended up near the edge of the road or off it (where it rounds a corner from one
    road on to another it cuts across the inside of the corner, over the grass at the tip of a junction) are moved back
    until they lie `depth` x the half width inside the road surface (2 m on a street: the car and a metre to spare);
    the line is smoothed a little between passes so the moves blend in. Returns the line and how many points moved."""
    from scipy.spatial import cKDTree
    A, B, HW = [], [], []
    for r in roads:
        P = np.asarray(r['pts'], float)
        if len(P) < 2:
            continue
        A.append(P[:-1]); B.append(P[1:]); HW.append(np.full(len(P) - 1, float(r['hw'])))
    A = np.vstack(A); B = np.vstack(B); HW = np.concatenate(HW)
    mid = (A[:, [0, 2]] + B[:, [0, 2]]) / 2
    reach = float(np.max(np.hypot(*(B[:, [0, 2]] - A[:, [0, 2]]).T))) / 2 + float(HW.max()) + 1.0
    tree = cKDTree(mid)
    q = p.copy(); moved = np.zeros(len(q), bool)
    for k in range(passes):
        for i, js in enumerate(tree.query_ball_point(q[:, [0, 2]], reach)):
            if not js:
                continue
            js = np.asarray(js); a = A[js]; b = B[js]; v = b - a
            t = np.clip(((q[i] - a)[:, [0, 2]] * v[:, [0, 2]]).sum(1) / np.maximum((v[:, [0, 2]] ** 2).sum(1), 1e-9), 0, 1)
            c = a + t[:, None] * v
            d = np.hypot(*(q[i, [0, 2]] - c[:, [0, 2]]).T)
            ok = np.abs(c[:, 1] - q[i, 1]) < 4.0                    # not a road passing over or under
            if not ok.any():
                continue
            dep = np.where(ok, HW[js] - d, -np.inf); j = int(np.argmax(dep))
            want = depth * widths[i]
            if dep[j] >= want:
                continue
            off = q[i, [0, 2]] - c[j, [0, 2]]; n = float(np.hypot(*off))
            room = HW[js][j] - want
            q[i, [0, 2]] = c[j, [0, 2]] + (off / n * room if n > 1e-6 else 0.0)
            moved[i] = True
        if k < passes - 1:
            q = smooth(q, closed, 1)
    return q, int(moved.sum())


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


def clear_streets(races, reach=3.0, post_reach=1.9):
    """No parking where a race goes by: takes away the parked cars, stalls and tables of the towns (area_a.json, from
    build_godot_world.py) with a corner within `reach` m of a race's line, and any other solid thing (a lamp on the
    corner the line cuts) within `post_reach` m. Run this script again after that one."""
    from collections import Counter
    from scipy.spatial import cKDTree
    f = os.path.join(W, 'godot', 'area_a.json')
    if not os.path.exists(f):
        return
    A = json.load(open(f)); kits = ('prop_car', 'prop_works', 'prop_barrier', 'prop_cafe', 'prop_cart', 'prop_picnic')
    soft = ('prop_clutter', 'prop_pot', 'prop_shrub', 'prop_chair')                     # these fly away when hit
    line = []
    for r in races:
        q = np.array(r['pts'], float)
        if r['circuit']:
            q = np.vstack([q, q[:1]])
        for t in np.linspace(0, 1, 7)[:-1]:                                             # every half metre
            line.append(q[:-1] + (q[1:] - q[:-1]) * t)
    line = np.concatenate(line); tree = cKDTree(line[:, [0, 2]])
    keep, gone = [], Counter()
    for e in A['props']:
        m = A['models'][e[0]]; kit = m['kit']; near = reach if kit in kits else post_reach
        if tree.query([e[1], e[3]])[0] < 12 and kit not in soft and m.get('collide') != 'none':
            if kit in kits or m.get('collide') == 'box':
                mn, mx = np.array(m['min']) * e[5], np.array(m['max']) * e[5]; c, s = math.cos(e[4]), math.sin(e[4])
                q = np.array([[e[1] + u * c + v * s, e[3] - u * s + v * c] for u in np.linspace(mn[0], mx[0], 4) for v in np.linspace(mn[2], mx[2], 6)])
            else:
                q = np.array([[e[1], e[3]]])
            d, i = tree.query(q)
            if ((d < near) & (np.abs(line[i, 1] - e[2]) < 4)).any():
                gone[kit] += 1
                continue
        keep.append(e)
    print('taken off the race streets', dict(gone))
    if gone:
        A['props'] = keep
        json.dump(A, open(f, 'w'), indent=1)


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
