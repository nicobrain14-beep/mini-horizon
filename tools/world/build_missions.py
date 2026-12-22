"""Places the story missions and the three secret cars of Valle Alto on the real roads of the playable area:

    python3 tools/world/build_missions.py

Story (in order, each one opens the next):
- El Primer Día (Mariana): at the festival. Speed up, stop in a circle, drift, back to the festival.
- El Mecánico (Lupe): her workshop at the edge of the agave fields; three parts spread over the valley.
- Entrega Urgente (Don Chema): a fragile parcel from San Lucero to Ciudad Alta, against the clock.
- Taxi de Ciudad Alta (Don Chema): three passengers between the colonias in the west of the city; every
  hit lowers the tip.
- Llega a Tiempo (Mariana): from Tlacotal to the wedding at the church of San Lucero before it starts.
Each place snaps to the nearest calm road (no motorway, no ring road) inside the playable area; time limits
come from the real road distance (the road graph) at an average speed per mission.

Secrets (cars that are never in the spins):
- Ocelote de Obsidiana: stopped for a while at the top of the road up the volcano (the crater's edge);
- Fantasma del Kiosco: three drifting laps around the kiosk of San Lucero without crashing;
- Relámpago en Reversa: a kilometre in reverse without crashing or stopping.

The map events move to where the missions really start (ids stay). Writes assets/world/missions.json; the
game reads it in MapData (events) and MissionEvents / SecretHunts. Deterministic.
"""
import heapq, json, math, os
import numpy as np

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
W = os.path.join(ROOT, 'assets', 'world')
AREA = (-2600.0, -1200.0, 4000.0)   # the playable area (x0, z0, size), as in build_races.py
MARGIN = 120.0
CALM = ('calle', 'street', 'road', 'avenue')   # where a mission may stop the player
STEP = 4.0

FESTIVAL = (-497.0, -75.0)          # the lake road in front of the festival's entrance (build_festival.py)
SAN_LUCERO_START = (-1627.0, 1674.0)
SANTA_CLARA = (840.0, 504.0)        # Ciudad Alta, west colonias (inside the area)
TAXI_STOPS = [(1150.0, 459.0), (965.0, -144.0), (1113.0, 785.0), (926.0, 129.0)]
TAXI_PEOPLE = [
    ('Doña Rosa', 'Mijo, a la estación, que se me va el tren.', 'Ay, qué bárbaro, llegamos. Dios te lo pague.'),
    ('El Profe Tacho', 'A la Colonia del Faro. Y sin brincos, que traigo café.', 'Bien manejado. Te pongo diez.'),
    ('Valeria', 'Al Mirador, porfa. Tengo una cita y voy tarde.', '¡Gracias! Ojalá me esperen.'),
]
TLACOTAL = (-1183.0, -523.0)
CHURCH = (-1641.0, 1313.0)          # the church of San Lucero (couvent), Plaza Mayor
KIOSK = (-1657.0, 1368.0)
VOLCANO_ROAD_END = (554.0, 1522.0)  # the highest point the road up the volcano reaches

PART_NAMES = ['Carburador', 'Juego de llantas', 'Radiador']


def log(*a):
    print('[missions]', *a, flush=True)


def inside(x, z, m=MARGIN):
    x0, z0, s = AREA
    return x0 + m <= x <= x0 + s - m and z0 + m <= z <= z0 + s - m


def main():
    roads = json.load(open(os.path.join(W, 'roads.json')))
    events = {e['id']: e for e in json.load(open(os.path.join(W, 'events.json')))['events']}
    chal = json.load(open(os.path.join(W, 'challenges.json')))['challenges']
    R = []
    for r in roads['roads']:
        P = np.asarray(r['pts'], dtype=float)
        seg = np.hypot(*np.diff(P[:, [0, 2]], axis=0).T)
        cum = np.concatenate([[0.0], np.cumsum(seg)])
        if cum[-1] > STEP * 2:
            s = np.arange(0.0, cum[-1], STEP)
            P = np.stack([np.interp(s, cum, P[:, k]) for k in range(3)], axis=1)
        d = np.gradient(P[:, [0, 2]], axis=0)
        R.append(dict(id=r['id'], kind=r['kind'], hw=float(r['hw']), P=P, h=np.arctan2(d[:, 0], d[:, 1])))
    nodes = np.array(roads['graph']['nodes'], dtype=float)
    adj = [[] for _ in nodes]
    for e in roads['graph']['edges']:
        a, b, L = int(e[0]), int(e[1]), float(e[5])
        if a != b:
            adj[a].append((b, L)); adj[b].append((a, L))
    chal_pts = np.array([[c['pos'][0], c['pos'][2]] for c in chal], dtype=float)

    def snap(x, z, kinds=CALM, avoid=0.0, near=None):
        """The nearest road point (centre line) of these kinds, inside the area, `avoid` m from challenges."""
        best = None
        for r in R:
            if r['kind'] not in kinds:
                continue
            P = r['P']
            d = np.hypot(P[:, 0] - x, P[:, 2] - z)
            ok = np.array([inside(p[0], p[2]) for p in P])
            if avoid > 0.0 and len(chal_pts):
                dc = np.min(np.hypot(P[:, 0, None] - chal_pts[None, :, 0], P[:, 2, None] - chal_pts[None, :, 1]), axis=1)
                ok &= dc > avoid
            d[~ok] = 1e9
            i = int(np.argmin(d))
            if best is None or d[i] < best[0]:
                best = (float(d[i]), r, i)
        _, r, i = best
        p = r['P'][i]
        return dict(pos=[round(float(p[0]), 2), round(float(p[1]), 2), round(float(p[2]), 2)],
                    yaw=round(float(r['h'][i]), 4), road=r['id'], hw=r['hw'])

    def along(spot, metres):
        """The point `metres` further along the same road (backwards if negative)."""
        r = next(x for x in R if x['id'] == spot['road'])
        P = r['P']
        i = int(np.argmin(np.hypot(P[:, 0] - spot['pos'][0], P[:, 2] - spot['pos'][2])))
        j = int(np.clip(i + round(metres / STEP), 0, len(P) - 1))
        p = P[j]
        return dict(pos=[round(float(p[0]), 2), round(float(p[1]), 2), round(float(p[2]), 2)],
                    yaw=round(float(r['h'][j]), 4), road=r['id'], hw=r['hw'])

    def nearest_node(p):
        return int(np.argmin(np.hypot(nodes[:, 0] - p[0], nodes[:, 2] - p[2])))

    def road_distance(a, b):
        """Metres by road from a to b (Dijkstra on the graph, plus the bits to the nearest nodes)."""
        s, t = nearest_node(a), nearest_node(b)
        dist = {s: 0.0}
        q = [(0.0, s)]
        while q:
            d, u = heapq.heappop(q)
            if u == t:
                break
            if d > dist.get(u, 1e18):
                continue
            for v, L in adj[u]:
                nd = d + L
                if nd < dist.get(v, 1e18):
                    dist[v] = nd
                    heapq.heappush(q, (nd, v))
        core = dist.get(t, 1e9)
        ends = math.hypot(a[0] - nodes[s][0], a[2] - nodes[s][2]) + math.hypot(b[0] - nodes[t][0], b[2] - nodes[t][2])
        return core + ends

    def limit(a, b, kmh, extra):
        L = road_distance(a['pos'], b['pos'])
        return L, int(math.ceil((L / (kmh / 3.6) + extra) / 5.0) * 5)

    missions = []

    # ---------------------------------------------------------------- El Primer Día
    spawn = snap(*FESTIVAL, kinds=('road',))
    start = along(spawn, 70.0)
    stop = along(start, 520.0)
    home = along(spawn, -24.0)
    missions.append(dict(
        id='primer_dia', giver='Mariana', start=start,
        intro=['¡Bienvenido al Festival Horizonte! Soy Mariana, la organizadora.',
               'Antes de soltarte en el valle, enséñame cómo manejas.'],
        steps=[
            dict(type='speed', kmh=100, text='Acelera hasta 100 km/h',
                 line='Primero lo fácil: pisa a fondo hasta los cien.'),
            dict(type='stop', at=stop, radius=7.0, text='Frena y detente dentro del círculo',
                 line='¡Eso! Ahora frena a tiempo y párate en el círculo.'),
            dict(type='drift', points=300, text='Derrapa: frena, gira y acelera',
                 line='Ahora lo divertido: frena, gira y acelera para derrapar.'),
            dict(type='stop', at=home, radius=10.0, text='Regresa al festival',
                 line='¡Así se hace! Regrésate al festival, te están esperando.'),
        ],
        outro='Ya eres parte del festival. Lupe, la mecánica, quiere conocerte.',
        credits=5000, fame=1500))

    # ---------------------------------------------------------------- El Mecánico
    old = events['mecanico']['pos']
    shop = snap(old[0], old[2], kinds=('street', 'calle', 'road'), avoid=120.0)
    parts = []
    cands = []
    for r in R:
        if r['kind'] not in ('dirt', 'road'):
            continue
        for p in r['P'][::10]:
            if not inside(p[0], p[2], 200.0):
                continue
            dshop = math.hypot(p[0] - shop['pos'][0], p[2] - shop['pos'][2])
            if 600.0 < dshop < 1500.0 and (not len(chal_pts) or np.min(np.hypot(chal_pts[:, 0] - p[0], chal_pts[:, 1] - p[2])) > 200.0):
                cands.append((r['id'], float(p[0]), float(p[2])))
    # three spots, each as far as possible from the others and the shop (deterministic spread)
    chosen = [(shop['pos'][0], shop['pos'][2])]
    for k in range(3):
        best = max(cands, key=lambda c: min(math.hypot(c[1] - q[0], c[2] - q[1]) for q in chosen)
                   - 0.35 * math.hypot(c[1] - shop['pos'][0], c[2] - shop['pos'][2]))
        chosen.append((best[1], best[2]))
        kinds = ('dirt',) if next(x for x in R if x['id'] == best[0])['kind'] == 'dirt' else ('road',)
        parts.append(dict(snap(best[1], best[2], kinds=kinds), name=PART_NAMES[k]))
    missions.append(dict(
        id='mecanico', giver='Lupe', start=shop,
        intro=['¿Tú eres el nuevo del festival? Yo soy Lupe.',
               'Me faltan tres piezas para dejar este taller como nuevo. ¿Me echas la mano?'],
        steps=[
            dict(type='collect', items=parts, radius=7.0, text='Recoge las piezas de Lupe',
                 line='Las dejaron tiradas por el valle. Te las marco en el mapa.'),
            dict(type='stop', at=shop, radius=9.0, text='Lleva las piezas al taller',
                 line='¡Ya las tienes todas! Tráemelas al taller.'),
        ],
        outro='¡Quedó de lujo! Don Chema anda buscando a alguien de confianza en San Lucero.',
        credits=8000, fame=2000))

    # ---------------------------------------------------------------- Entrega Urgente
    pick = snap(*SAN_LUCERO_START, kinds=('calle', 'street'))
    drop = snap(*SANTA_CLARA, kinds=('calle', 'street'))
    L, t = limit(pick, drop, 48.0, 45.0)
    log('entrega', round(L), 'm', t, 's')
    missions.append(dict(
        id='entrega_urgente', giver='Don Chema', start=pick,
        intro=['Joven, necesito que este paquete llegue hoy a Ciudad Alta.',
               'Es de cristal fino. Si se rompe, no hay pago.'],
        steps=[
            dict(type='deliver', at=drop, radius=9.0, time=t, cargo='Paquete', fragile=True,
                 text='Lleva el paquete a Santa Clara, Ciudad Alta',
                 line='Con cuidado en los baches, ¿eh? Y que no se te haga tarde.'),
        ],
        outro='Llegó entero. Oye, ¿no quieres sacar unos pesos de taxista en Ciudad Alta?',
        credits=12000, fame=2500))

    # ---------------------------------------------------------------- Taxi de Ciudad Alta
    stops = [snap(x, z, kinds=('calle', 'street', 'avenue')) for x, z in TAXI_STOPS]
    steps = []
    for k, (who, ask, thanks) in enumerate(TAXI_PEOPLE):
        a, b = stops[k], stops[k + 1]
        if k > 0:
            a = along(a, 40.0)                       # the next passenger waits a little further on
        L, t = limit(a, b, 42.0, 30.0)
        log('taxi', k, round(L), 'm', t, 's')
        if k > 0:
            steps.append(dict(type='stop', at=a, radius=7.0, text='Recoge a %s' % who,
                              line='Te toca %s, está a la vuelta.' % who))
        steps.append(dict(type='deliver', at=b, radius=8.0, time=t, cargo='Propina', fragile=False,
                          passenger=who, text='Lleva a %s' % who, line=ask, thanks=thanks))
    missions.append(dict(
        id='taxi', giver='Don Chema', start=stops[0],
        intro=['Mi compadre tiene este taxi parado. Hoy es tuyo.',
               'Tres pasajeros. Cada golpe le baja a la propina.'],
        steps=steps,
        outro='Nada mal. Mariana te anda buscando: dice que es urgente.',
        credits=10000, fame=2500))

    # ---------------------------------------------------------------- Llega a Tiempo
    tl = snap(*TLACOTAL, kinds=('calle', 'street'))
    church = snap(*CHURCH, kinds=('calle', 'street'))
    L, t = limit(tl, church, 66.0, 12.0)
    log('boda', round(L), 'm', t, 's')
    missions.append(dict(
        id='llega_tiempo', giver='Mariana', start=tl,
        intro=['¡Mi prima se casa en San Lucero y el padrino se quedó sin aventón!',
               'Súbete, padrino. Si no llegamos antes de la misa, no hay boda.'],
        steps=[
            dict(type='deliver', at=church, radius=12.0, time=t, cargo='', fragile=False,
                 text='Llega a la iglesia de San Lucero', line='¡Ándale, que ya están tocando las campanas!'),
        ],
        outro='¡Llegamos! Eres oficialmente parte de la familia del festival.',
        credits=15000, fame=4000))

    order = [m['id'] for m in missions]
    for k, m in enumerate(missions):
        m['after'] = order[k - 1] if k else ''
        ev = dict(events[m['id']])
        ev['pos'] = m['start']['pos']
        ev.pop('zone', None)
        if m['id'] == 'llega_tiempo':
            ev['goal'] = ev['desc'] = 'Llega de Tlacotal a la boda en San Lucero antes de que empiece la misa.'
        if m['id'] == 'mecanico':
            ev['desc'] = 'Lupe necesita tres piezas para su taller. Búscalas por el valle.'
        if m['id'] == 'taxi':
            ev['desc'] = 'Lleva tres pasajeros por las colonias de Ciudad Alta: cada golpe baja la propina.'
        m['event_data'] = ev

    # ---------------------------------------------------------------- secrets
    top = snap(*VOLCANO_ROAD_END, kinds=('road', 'dirt', 'calle', 'street', 'avenue'))
    secrets = dict(
        ocelote_obsidiana=dict(kind='still', pos=top['pos'], radius=30.0, seconds=10.0),
        fantasma_kiosco=dict(kind='laps', pos=[KIOSK[0], 69.0, KIOSK[1]], radius=130.0, laps=3, drift_per_lap=350),
        relampago_reversa=dict(kind='reverse', metres=1000.0),
    )
    out = dict(area=list(AREA), missions=missions, secrets=secrets)
    path = os.path.join(W, 'missions.json')
    with open(path, 'w') as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    for m in missions:
        log(m['id'], m['start']['pos'], m['start']['road'], len(m['steps']), 'steps')
    for p in parts:
        log('  part', p['name'], p['pos'], p['road'])
    log('wrote', path)


if __name__ == '__main__':
    main()
