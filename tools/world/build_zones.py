"""Named zones of Valle Alto (run after build_roads.py: python3 tools/world/build_zones.py).

- Regions of the state (Sierra del Norte, La Barranca, Costa del Sur...): a Voronoi diagram drawn on the
  world's warped coordinates, so the borders wander like real municipal borders, never straight.
- Cities are split into colonias (Ciudad Alta) and barrios (San Lucero), one per street district, so a
  border falls where the street grid changes direction. Small towns are one zone each.
- The map screen draws these names and borders; the HUD can show the zone the player is in.

Writes assets/world/zones.json and assets/world/map/zones_1024.png (pixel value = zone index, 0 = water).
Also adds the zone name to each event in events.json.
`labels(px)` is imported by paint_atlas.py to draw the borders at full resolution.
"""
import json, os
import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', os.environ.get('WORLD', 'world'))   # WORLD=world_city for Ciudad Alta
D = json.load(open(os.path.join(W, 'world.json')))
R = json.load(open(os.path.join(W, 'roads.json')))
C = np.load(os.path.join(W, 'cache.npz'))
SIZE = D['size']

REGIONS = [  # id, name, seed x, seed z (north is -z)
    ('sierra_norte', 'Sierra del Norte', -2300, -2900), ('meseta', 'Meseta Seca', 400, -2750),
    ('barranca', 'La Barranca', 2550, -2350), ('magueyes', 'Llano de los Magueyes', 1700, -1150),
    ('oriente', 'Lomas del Oriente', 3150, -700), ('ribera', 'Ribera del Lago', -2300, -350),
    ('monte_oscuro', 'Monte Oscuro', -1250, -1750), ('animas', 'Valle de Ánimas', -250, -1350),
    ('vega', 'Vega del Río', 900, -350), ('festival', 'Llano del Festival', -350, 250),
    ('cerros_lucero', 'Cerros del Lucero', -1500, 450), ('ocotes', 'Bosque de Ocotes', -550, 1350),
    ('tizon', 'Cumbres del Tizón', 650, 1750), ('cerro_chico', 'Cerro Chico', 1450, 1150),
    ('costa_sur', 'Costa del Sur', -200, 2750), ('poniente', 'Playas del Poniente', -2950, 1100),
    ('bahia_escondida', 'Bahía Escondida', 1500, 2600), ('punta_azul', 'Punta Azul', 2750, 3000),
]
ISLAND = ('isla', 'Isla Gaviota', -1330, 3230, 520)          # id, name, x, z, radius (land inside it only)
TOWNS = {'tlacotal': 'Tlacotal', 'puerto_chico': 'Puerto Chico', 'los_magueyes': 'Los Magueyes'}
COLONIAS = ['Centro', 'El Malecón', 'La Aduana', 'Las Gaviotas', 'Colonia del Faro', 'Lomas Altas', 'San Telmo', 'Los Arcos',
            'Jardines del Mar', 'La Estación', 'Santa Clara', 'Las Brisas', 'Bellavista', 'Nuevo Horizonte', 'Las Torres',
            'Colonia Obrera', 'El Mirador', 'San Isidro', 'Los Laureles', 'La Florida', 'Rinconada', 'Tres Ríos', 'Las Huertas',
            'Villa Marina', 'El Astillero', 'Colonia Volcán', 'La Palma', 'Ciudad Jardín', 'Industrial Norte', 'Pradera',
            'El Encino', 'Los Olivos', 'Puerta del Sol', 'Lomas del Puerto', 'Santa Rita', 'El Recreo']
BARRIOS = ['Plaza Mayor', 'San Juan', 'El Carmen', 'La Soledad', 'Santa Ana', 'San Miguelito', 'El Calvario', 'La Cruz',
           'Los Lavaderos', 'El Tanque', 'San Pedro', 'Las Flores', 'El Arenal', 'Tepetate']
CITY_NAMES = {'ciudad': 'Ciudad Alta', 'san_lucero': 'San Lucero'}
if 'zones' in D:                                               # a world that brings its own names (the city world)
    REGIONS = [tuple(r) for r in D['zones']['regions']]; ISLAND = None; TOWNS = {}
    COLONIAS = D['zones']['colonias']; BARRIOS = []; CITY_NAMES = {'ciudad': D['zones']['city_name']}

# the zone table: regions, the island, towns, then colonias and barrios (index 0 = water)
ZONES = [dict(id=r[0], name=r[1], kind='region', seed=(r[2], r[3])) for r in REGIONS]
if ISLAND: ZONES.append(dict(id=ISLAND[0], name=ISLAND[1], kind='region', seed=(ISLAND[2], ISLAND[3])))
ZONES += [dict(id=k, name=v, kind='pueblo', seed=(D['cities'][k]['x'], D['cities'][k]['z'])) for k, v in TOWNS.items()]
for cid, names in (('ciudad', COLONIAS), ('san_lucero', BARRIOS)):
    for d in (d for d in R['districts'] if d['city'] == cid):
        ZONES.append(dict(id=f"{cid}_{d['i']}", name=names[d['i'] % len(names)], kind='colonia', parent=CITY_NAMES[cid], city=cid, seed=(d['x'], d['z'])))
IDX = {z['id']: i + 1 for i, z in enumerate(ZONES)}


def _up(a, px):
    return np.asarray(Image.fromarray(np.asarray(a, np.float32), 'F').resize((px, px), Image.BILINEAR), np.float32)


def labels(px):
    """Zone index of every pixel of a px x px map (0 = sea or lake)."""
    c = (np.arange(px, dtype=np.float32) + 0.5) / px * SIZE - SIZE / 2
    X, Z = np.meshgrid(c, c)
    WX, WZ = _up(C['WX'], px), _up(C['WZ'], px)
    out = np.zeros((px, px), np.uint8)
    # regions on warped coordinates (wandering borders)
    best = np.full((px, px), np.inf, np.float32)
    for z in ZONES:
        if z['kind'] != 'region' or (ISLAND and z['id'] == ISLAND[0]): continue
        d = np.hypot(WX - z['seed'][0], WZ - z['seed'][1]); b = d < best
        best[b] = d[b]; out[b] = IDX[z['id']]
    if ISLAND:
        island = np.hypot(X - ISLAND[2], Z - ISLAND[3]) < ISLAND[4]
        out[island] = IDX[ISLAND[0]]
    # towns and city districts (a lighter warp: borders follow the change of street grid)
    MX, MZ = X + 0.25 * (WX - X), Z + 0.25 * (WZ - Z)
    mini = _up(C['mini'], px) > 0.5
    for mask, cid in ((_up(C['metro'], px) > 0.45, 'ciudad'), (_up(C['colonial'], px) > 0.45, 'san_lucero')):
        best = np.full((px, px), np.inf, np.float32); lab = np.zeros((px, px), np.uint8)
        for z in ZONES:
            if z.get('city') != cid: continue
            d = np.hypot(MX - z['seed'][0], MZ - z['seed'][1]); b = d < best
            best[b] = d[b]; lab[b] = IDX[z['id']]
        out[mask] = lab[mask]
    best = np.full((px, px), np.inf, np.float32); lab = np.zeros((px, px), np.uint8)
    for k in TOWNS:
        s = ZONES[IDX[k] - 1]['seed']; d = np.hypot(X - s[0], Z - s[1]); b = d < best
        best[b] = d[b]; lab[b] = IDX[k]
    if TOWNS:                                                  # a town keeps the shore in front of it
        cell = SIZE / px; far = lambda m: nd.distance_transform_edt(~m) * cell
        lake = _up(C['lake'], px) > 0.35; edge = (far(mini) < 140) & (far(lake) < 170) & ~mini
        out[mini | edge] = lab[mini | edge]
    water = (_up(C['water'].astype(np.float32), px) > 0.5) & ((_up(C['h'], px) < 0.4) | (_up(C['lake'], px) > 0.35))
    out[water] = 0
    return out


if __name__ == '__main__':
    PX = 1024
    lab = labels(PX)
    os.makedirs(os.path.join(W, 'map'), exist_ok=True)
    Image.fromarray(lab, 'L').save(os.path.join(W, 'map', 'zones_1024.png'), optimize=True)
    c = (np.arange(PX) + 0.5) / PX * SIZE - SIZE / 2
    out = []
    for i, z in enumerate(ZONES):
        zz, xx = np.nonzero(lab == i + 1)
        if len(xx) == 0: continue
        cx, cz = c[xx].mean(), c[zz].mean()
        k = int(np.argmin(np.hypot(c[xx] - cx, c[zz] - cz)))           # the label sits inside the zone (concave shapes)
        e = dict(index=i + 1, id=z['id'], name=z['name'], kind=z['kind'], x=round(float(c[xx[k]]), 1), z=round(float(c[zz[k]]), 1),
                 area_km2=round(len(xx) * (SIZE / PX) ** 2 / 1e6, 2))
        if 'parent' in z: e['parent'] = z['parent']
        out.append(e)
    # big city names (labels only: their colonias carry the area)
    for cid, name in CITY_NAMES.items():
        out.append(dict(index=0, id=cid, name=name, kind='ciudad', x=D['cities'][cid]['x'], z=D['cities'][cid]['z']))
    json.dump(dict(size=SIZE, raster='zones_1024.png', raster_size=PX, zones=out), open(os.path.join(W, 'zones.json'), 'w'), ensure_ascii=False, indent=1)
    # every event knows the zone it sits in
    names = {e['index']: (e['name'] + (', ' + e['parent'] if 'parent' in e else '')) for e in out if e['index']}
    E = json.load(open(os.path.join(W, 'events.json')))
    for ev in E['events']:
        x, _, z = ev['pos']; px_ = int(np.clip((x + SIZE / 2) / SIZE * PX, 0, PX - 1)); pz_ = int(np.clip((z + SIZE / 2) / SIZE * PX, 0, PX - 1))
        ev['zone'] = names.get(int(lab[pz_, px_]), '')
    json.dump(E, open(os.path.join(W, 'events.json'), 'w'), ensure_ascii=False, indent=1)
    print('zones', len(out), 'regions', sum(e['kind'] == 'region' for e in out), 'colonias', sum(e['kind'] == 'colonia' for e in out))
