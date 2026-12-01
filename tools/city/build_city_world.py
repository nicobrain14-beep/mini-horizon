"""Builds the world data of Ciudad Alta (the city-only world) from the reference layout:

    python3 tools/city/build_city_world.py          (needs numpy, scipy, pillow)

The reference (assets/world_city/reference/, derived from a photogrammetry model of a real downtown, used only
as a guide so the city reads as a real, human-made place) gives the ground relief, which cells are built up
and how tall, and the straight streets with their widths (tools/city/README.md explains how it was made).

Writes, in the same formats as the Valle Alto world so the same tools and game code use them:
- world.json      size, grid, the city, its zones' names, the bay
- cache.npz       layers (height, land, water, city...) on the 4 m grid
- height.bin      the ground; height_roads.bin the ground with the streets levelled across
- roads.json      streets (avenues, calles, streets) as polylines with their width, the street graph (GPS) and
                  the districts (neighbourhood seeds)
- events.json     the first events in the city
"""
import json, math, os
import numpy as np
from scipy import ndimage as ndi
from PIL import Image, ImageDraw

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world_city')
REF = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'reference')
SIZE = 6400.0                       # world square, metres (the city is about 4.6 x 4.5 km in the middle)
SP = 4.0                            # grid spacing
N = int(SIZE / SP) + 1
rng = np.random.default_rng(11)

L = np.load(os.path.join(REF, 'layout.npz'))
REF_W, REF_H = [float(v) for v in L['size']]
G4 = L['ground'].astype(np.float32); V4 = L['valid'][::2, ::2][:G4.shape[0], :G4.shape[1]]
xs = -SIZE / 2 + np.arange(N) * SP
X, Z = np.meshgrid(xs, xs)


def smooth_noise(sigma_m, seed):
    r = np.random.default_rng(seed).standard_normal((N, N)).astype(np.float32)
    r = ndi.gaussian_filter(r, sigma_m / SP)
    return r / (r.std() + 1e-9)


# ---------------------------------------------------------------- ground: the reference inside, hills and bay around
gi = (X + REF_W / 2) / 4.0 - 0.5; gj = (Z + REF_H / 2) / 4.0 - 0.5
inside_ref = (gi >= 0) & (gj >= 0) & (gi <= G4.shape[1] - 1) & (gj <= G4.shape[0] - 1)
gin = ndi.map_coordinates(G4, [np.clip(gj, 0, G4.shape[0] - 1), np.clip(gi, 0, G4.shape[1] - 1)], order=1)
vin = ndi.map_coordinates(V4.astype(np.float32), [np.clip(gj, 0, G4.shape[0] - 1), np.clip(gi, 0, G4.shape[1] - 1)], order=1) > 0.5
city = inside_ref & vin
ground = np.where(city, ndi.gaussian_filter(np.where(city, gin, 0), 2) / np.maximum(ndi.gaussian_filter(city.astype(np.float32), 2), 1e-3), 0)
def push_pull(values, known):
    """Smooth fill of the unknown cells from the known ones (a pyramid: average down, fill up)."""
    v = np.where(known, values, 0.0).astype(np.float64); w = known.astype(np.float64)
    levels = []
    while min(v.shape) > 4:
        levels.append((v, w))
        hh, ww = (v.shape[0] + 1) // 2 * 2, (v.shape[1] + 1) // 2 * 2
        vp = np.pad(v, ((0, hh - v.shape[0]), (0, ww - v.shape[1]))); wp = np.pad(w, ((0, hh - w.shape[0]), (0, ww - w.shape[1])))
        v = vp.reshape(hh // 2, 2, ww // 2, 2).sum((1, 3)); w = wp.reshape(hh // 2, 2, ww // 2, 2).sum((1, 3))
        v = np.where(w > 0, v / np.maximum(w, 1e-9), 0) * np.minimum(w, 1); w = np.minimum(w, 1)
        v = np.where(w > 0, v / np.maximum(w, 1e-9), 0); w = (w > 0).astype(np.float64); v = v * w
    est = np.where(w > 0, v, v[w > 0].mean() if (w > 0).any() else 0)
    for v0, w0 in reversed(levels):
        upv = np.kron(est, np.ones((2, 2)))[:v0.shape[0], :v0.shape[1]]
        upv = ndi.gaussian_filter(upv, 1.0)
        est = np.where(w0 > 0, v0, upv)
    return est.astype(np.float32)


dist = ndi.distance_transform_edt(~city) * SP
wf = push_pull(ground, city)                       # the city's ground carried smoothly outwards
wf = np.where(city, ground, ndi.gaussian_filter(wf, 6))
n1 = smooth_noise(120, 1); n2 = smooth_noise(45, 2); n3 = smooth_noise(400, 3)
# the bay: where the carried ground stays at sea level, past a wandering shore
shore_d = 60 + 50 * n1 + 30 * n2
water = (~city) & (wf + 0.012 * dist * np.clip(n3 + 0.4, 0, 2) < 3.5) & (dist > shore_d)
water = ndi.binary_opening(ndi.binary_closing(water, iterations=4), iterations=4)
lab_w, nw = ndi.label(water)
if nw > 1:                                          # one bay: drop puddles
    sizes = ndi.sum(water, lab_w, range(1, nw + 1)); water = lab_w == (1 + int(np.argmax(sizes)))
wd = ndi.distance_transform_edt(water) * SP
coast = ndi.distance_transform_edt(~water) * SP
land_out = ~city & ~water
rise = (26 + 12 * n3) * (1 - np.exp(-dist / 320.0)) + 7 * n2 * np.clip(dist / 250.0, 0, 1)
rise = rise * np.clip((coast - 30) / 260.0, 0, 1)   # low land along the shore
h = np.where(city, ground, np.where(water, -1.5 - np.minimum(wd * 0.05, 22.0), wf + np.maximum(rise, 0)))
h = np.where(land_out & (coast < 90), np.minimum(h, 0.6 + coast * 0.05), h)
h = ndi.gaussian_filter(h, 1.2).astype(np.float32)
h[water] = np.minimum(h[water], -1.0)

# ---------------------------------------------------------------- streets from the reference
S = json.load(open(os.path.join(REF, 'streets.json')))
streets = S['streets']; nodes = S['nodes']; edges = S['edges']


def hgt(x, z):
    return float(ndi.map_coordinates(h, [[(z + SIZE / 2) / SP], [(x + SIZE / 2) / SP]], order=1)[0])


NAMES = ['Hidalgo', 'Morelos', 'Allende', 'Madero', 'Zaragoza', 'Guerrero', 'Bravo', 'Abasolo', 'Aldama', 'Matamoros',
         'Galeana', 'Ocampo', 'Victoria', 'Libertad', 'Reforma', 'Independencia', 'Constitución', '5 de Mayo',
         '16 de Septiembre', '20 de Noviembre', 'Insurgentes', 'Revolución', 'Juárez', 'Corregidora', 'Pípila',
         'Mina', 'Rayón', 'Comonfort', 'Degollado', 'Mariano Escobedo', 'Ignacio Ramírez', 'Prieto', 'Lerdo',
         'Altamirano', 'Vasconcelos', 'Sor Juana', 'Nezahualcóyotl', 'Cuauhtémoc', 'Moctezuma', 'Tlaloc',
         'Los Pinos', 'Las Rosas', 'Los Laureles', 'Las Palmas', 'Los Fresnos', 'Las Jacarandas', 'El Olivo',
         'Del Puerto', 'Del Faro', 'De la Marina', 'Del Muelle', 'Las Gaviotas', 'Del Mar', 'Del Ancla', 'La Bahía',
         'Del Comercio', 'De la Industria', 'Del Trabajo', 'Ferrocarril', 'La Estación', 'De la Aduana', 'Del Mercado',
         'Colón', 'Magallanes', 'Humboldt', 'Copérnico', 'Galileo', 'Newton', 'Kepler', 'Darwin', 'Pasteur', 'Volta',
         'Mérida', 'Puebla', 'Oaxaca', 'Durango', 'Sonora', 'Jalisco', 'Colima', 'Nayarit', 'Sinaloa', 'Tabasco',
         'Chiapas', 'Campeche', 'Yucatán', 'Zacatecas', 'Querétaro', 'Tlaxcala', 'Morelia', 'Toluca', 'Saltillo',
         'Monterrey', 'Tampico', 'Veracruz', 'Acapulco', 'Mazatlán', 'Ensenada', 'Hermosillo', 'Chihuahua', 'Celaya']
rng.shuffle(NAMES)
roads = []; graph_nodes = []; graph_edges = []
node_y = [hgt(p[0], p[1]) for p in nodes]
graph_nodes = [[round(p[0], 1), round(node_y[k], 2), round(p[1], 1)] for k, p in enumerate(nodes)]
by_street = {}
for e in edges:
    by_street.setdefault(e['street'], []).append(e)
name_i = 0
for si, s in enumerate(streets):
    es = by_street.get(si)
    if not es: continue
    a = np.array(s['a']); b = np.array(s['b']); d = b - a; Lg = float(np.hypot(*d)); d /= Lg
    ids = sorted({e['a'] for e in es} | {e['b'] for e in es}, key=lambda k: float(np.dot(np.array(nodes[k]) - a, d)))
    ts = [float(np.dot(np.array(nodes[k]) - a, d)) for k in ids]
    # points: the street's nodes, and every 8 m between them (the ground under hilly streets)
    pts = []; node_at = {}
    for k in range(len(ids)):
        node_at[ids[k]] = len(pts)
        p = nodes[ids[k]]; pts.append([p[0], node_y[ids[k]], p[1]])
        if k + 1 < len(ids):
            n_sub = int((ts[k + 1] - ts[k]) // 8.0)
            for q in range(1, n_sub + 1):
                t = ts[k] + (ts[k + 1] - ts[k]) * q / (n_sub + 1)
                x, z = a + d * t
                pts.append([float(x), hgt(x, z), float(z)])
    if len(pts) < 2: continue
    P = np.array(pts)
    # gentle along the street: average the heights over ~24 m, but keep the nodes where they are
    yy = ndi.uniform_filter1d(P[:, 1], 3, mode='nearest')
    for k in node_at.values(): yy[k] = P[k, 1]
    P[:, 1] = yy
    w = s['w']
    if w >= 34: kind, hw = 'avenue', float(np.clip((w - 9) / 2, 7, 12))
    elif w >= 22: kind, hw = 'calle', float(np.clip((w - 7) / 2, 5, 8))
    else: kind, hw = 'street', float(np.clip((w - 6) / 2, 3.5, 5.5))
    nm = NAMES[name_i % len(NAMES)]; name_i += 1
    ri = len(roads)
    roads.append(dict(id=('avenida_%d' if kind == 'avenue' else 'ciudad_%d') % ri, kind=kind,
                      name=('Avenida ' if kind == 'avenue' else 'Calle ') + nm, hw=round(hw, 2),
                      pts=[[round(p[0], 2), round(p[1], 2), round(p[2], 2)] for p in P], bridge=[]))
    for e in es:
        i0, i1 = sorted((node_at[e['a']], node_at[e['b']]))
        length = float(np.sum(np.hypot(*np.diff(P[i0:i1 + 1][:, [0, 2]], axis=0).T)))
        graph_edges.append([e['a'], e['b'], ri, i0, i1, round(length, 1)])
print('roads', len(roads), {k: sum(1 for r in roads if r['kind'] == k) for k in ('avenue', 'calle', 'street')}, 'graph', len(graph_nodes), len(graph_edges))

# ---------------------------------------------------------------- streets levelled across (the terrain under them)
hr = h.copy()
img = Image.new('F', (N, N), 0.0); msk = Image.new('L', (N, N), 0)
di = ImageDraw.Draw(img); dm = ImageDraw.Draw(msk)
for r in roads:
    P = np.array(r['pts'])
    for k in range(len(P) - 1):
        a = ((P[k][0] + SIZE / 2) / SP, (P[k][2] + SIZE / 2) / SP); b = ((P[k + 1][0] + SIZE / 2) / SP, (P[k + 1][2] + SIZE / 2) / SP)
        wpx = int((2 * r['hw'] + 6.0) / SP) + 1
        di.line([a, b], fill=float((P[k][1] + P[k + 1][1]) / 2), width=wpx); dm.line([a, b], fill=255, width=wpx)
road_h = np.asarray(img, np.float32); road_m = np.asarray(msk) > 0
hr = np.where(road_m, road_h, hr)
soft = ndi.gaussian_filter(road_m.astype(np.float32), 1.5)
hr = (hr * (1 - 0.0) + 0).astype(np.float32)
hr = np.where(~road_m & (soft > 0.05), h + (ndi.gaussian_filter(np.where(road_m, road_h, h), 1.5) - h) * np.clip(soft * 2, 0, 1), hr).astype(np.float32)

# ---------------------------------------------------------------- districts (neighbourhood seeds) and zones' names
P = np.array([[p[0], p[1]] for p in nodes])
K = 18
cent = P[rng.choice(len(P), K, replace=False)]
for _ in range(30):
    lab = np.argmin(((P[:, None, :] - cent[None]) ** 2).sum(-1), axis=1)
    cent = np.array([P[lab == k].mean(0) if (lab == k).any() else cent[k] for k in range(K)])
districts = [dict(city='ciudad', i=k, x=round(float(c[0]), 1), z=round(float(c[1]), 1)) for k, c in enumerate(cent)]

# ---------------------------------------------------------------- layers (4 m grid) for the map painter and the exporter
f16 = lambda a: np.asarray(a, np.float16)
cityf = ndi.gaussian_filter(city.astype(np.float32), 4)
zero = np.zeros((N, N), np.float16)
cache = dict(h=h.astype(np.float32), land=f16(~water), lake=zero, water=water, dist_r=np.full((N, N), 1e4, np.float32),
             forest=f16(np.clip((n2 - 0.9) * 2, 0, 1) * land_out), farmland=zero, semidesert=zero,
             metro=f16(cityf), colonial=zero, snow=zero, rock=zero, beach=f16(land_out & (coast < 40)),
             ash=zero, mud=zero, pen=zero, farm=zero, mini=zero, hilly=f16(land_out), vr=np.zeros((N, N), np.float32),
             n1=f16(np.clip(n1 * 0.25 + 0.5, 0, 1)), n2=f16(np.clip(n2 * 0.25 + 0.5, 0, 1)),
             WX=(X + 90 * smooth_noise(300, 7)).astype(np.float32), WZ=(Z + 90 * smooth_noise(300, 8)).astype(np.float32))
np.savez_compressed(os.path.join(W, 'cache.npz'), **cache)
h.astype('<f4').tofile(os.path.join(W, 'height.bin'))
hr.astype('<f4').tofile(os.path.join(W, 'height_roads.bin'))

# ---------------------------------------------------------------- world.json
centre = P.mean(0)
world = dict(v=3, name='Ciudad Alta', size=SIZE, n=N, spacing=SP, sea=0.0, lake=dict(level=-100.0), rivers=[],
             cities=dict(ciudad=dict(tier='grande', x=round(float(centre[0]), 1), z=round(float(centre[1]), 1), r=2300)),
             volcano=dict(x=0.0, z=0.0), places=[dict(id='festival', x=round(float(centre[0]), 1), z=round(float(centre[1]), 1))],
             area=dict(x0=-2600.0, z0=-2600.0, size=5200.0, spacing=2.0),
             zones=dict(city_name='Ciudad Alta', regions=[['lomas_poniente', 'Lomas del Poniente', -2900, 600],
                                                          ['cerros_sur', 'Cerros del Sur', 300, 2900],
                                                          ['bahia', 'La Bahía', 0, -2900]],
                        colonias=['Centro Histórico', 'Barrio Financiero', 'El Muelle', 'La Diagonal', 'Colonia del Puerto',
                                  'Lomas del Mirador', 'San Telmo', 'Los Arcos', 'La Estación', 'Santa Clara', 'Bellavista',
                                  'Las Torres', 'Colonia Obrera', 'El Mirador', 'La Florida', 'Villa Marina', 'El Astillero',
                                  'Puerta del Sol']))
json.dump(world, open(os.path.join(W, 'world.json'), 'w'), ensure_ascii=False, indent=1)
json.dump(dict(roads=roads, graph=dict(nodes=graph_nodes, edges=graph_edges), districts=districts),
          open(os.path.join(W, 'roads.json'), 'w'), ensure_ascii=False)

# ---------------------------------------------------------------- first events: on the longest avenues and the steepest street
def road_len(r): Q = np.array(r['pts'])[:, [0, 2]]; return float(np.sum(np.hypot(*np.diff(Q, axis=0).T)))
avs = sorted([r for r in roads if r['kind'] == 'avenue'], key=road_len, reverse=True) or sorted(roads, key=road_len, reverse=True)
def grade(r):
    Q = np.array(r['pts']); L_ = road_len(r)
    return abs(Q[-1][1] - Q[0][1]) / max(L_, 1)
steep = max((r for r in roads if road_len(r) > 300), key=grade)
def mid(r, f=0.5):
    Q = r['pts']; p = Q[int((len(Q) - 1) * f)]; return [round(p[0], 1), round(p[1], 1), round(p[2], 1)]
events = [
    dict(id='festival', type='festival', name='Base Ciudad Alta', pos=[round(float(centre[0]), 1), round(hgt(*centre), 1), round(float(centre[1]), 1)],
         desc='Tu base en la ciudad. Desde aquí empiezan las carreras.', status='available'),
    dict(id='sprint_diagonal', type='asfalto', name='Sprint de la Diagonal', pos=mid(avs[0], 0.15), idea=2,
         desc='De punta a punta por la avenida más larga de la ciudad.', difficulty=1, reward=8000, status='available'),
    dict(id='circuito_centro', type='asfalto', name='Circuito del Centro', pos=mid(avs[min(1, len(avs) - 1)], 0.4), idea=1,
         desc='Tres vueltas entre las torres del centro.', difficulty=2, reward=12000, status='available'),
    dict(id='radar_malecon', type='desafio', name='Radar del Malecón', pos=mid(avs[min(2, len(avs) - 1)], 0.6), idea=23,
         desc='Pasa el radar lo más rápido que puedas.', difficulty=1, reward=3000, status='available'),
    dict(id='derrape_puerto', type='desafio', name='Derrape en el Puerto', pos=mid(avs[min(3, len(avs) - 1)], 0.5), idea=26,
         desc='Encadena derrapes en las calles del puerto.', difficulty=2, reward=5000, status='available'),
    dict(id='subida_colina', type='desafio', name='Subida a la Colina', pos=mid(steep, 0.1), idea=31,
         desc='La calle más empinada de la ciudad, de abajo a la cima.', difficulty=2, reward=6000, status='available'),
    dict(id='primer_dia', type='historia', name='El Primer Día', pos=mid(avs[min(4, len(avs) - 1)], 0.3), idea=51,
         desc='Tutorial de manejo: acelera, frena para girar y aprende a derrapar.', difficulty=1, reward=5000,
         giver='Mariana', letter='M', status='available'),
]
json.dump(dict(events=events), open(os.path.join(W, 'events.json'), 'w'), ensure_ascii=False, indent=1)
print('ground', round(float(h[city].min()), 1), round(float(h[city].max()), 1), 'water cells', int(water.sum()), 'events', len(events))
