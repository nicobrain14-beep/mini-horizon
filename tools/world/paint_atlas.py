"""Paints the map of Valle Alto for the map screen (run after build_zones.py).

    python3 tools/world/paint_atlas.py [dark|light] [texture folder]      (default: dark)

dark  - the look of a console open-world pause map, with colour: deep green land and woods with soft relief,
        olive fields, sandy plateau and beaches, blue water, grey city blocks with building footprints (warm
        roofs in San Lucero), white roads (no casing), dashed dirt tracks.
light - a road atlas: pale green land, light blue water, cased roads and zones outlined in green.

Smooth things (land colours, relief, water) are painted at 4096 px; everything with edges (blocks,
buildings, roads, rivers, borders) is drawn at 8192 px (about 1 m per pixel), so streets stay sharp
when the map screen zooms in. Names are not painted: the map screen draws them.
Zoomed in, the dark style also shows detail, kept light so the map stays clean: tree crowns with a soft
shadow (dense in the woods, scattered in fields, parks and yards), field parcels with furrows, and a faint
ground texture from real aerial photos (Poly Haven, CC0; the folder of 1k JPGs is the second argument,
without it the ground detail is skipped).

Writes assets/world/map/atlas_4096.jpg (whole map), hd/<x>_<y>.jpg (16 x 16 tiles of 512 px, the 8192 px
map, loaded by the map screen when zoomed in), atlas_1024.jpg (minimap) and atlas_preview.jpg (review).
"""
import json, math, os, sys, time
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(__file__))
import build_zones                                              # noqa: E402  (zone borders, light style)

STYLE = sys.argv[1] if len(sys.argv) > 1 else 'dark'
TEX_DIR = sys.argv[2] if len(sys.argv) > 2 else None
ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', os.environ.get('WORLD', 'world'))   # WORLD=world_city for Ciudad Alta
OUT = os.path.join(W, 'map')
PX, HD = 4096, 8192
T0 = time.time()
def log(*a): print(f'[{time.time() - T0:5.1f}s]', *a, flush=True)

PALETTES = {
    'dark': dict(
        meadow=(80, 98, 70), woods=(54, 82, 56), fields=(108, 112, 70), dry=(128, 114, 84), ash=(96, 90, 86), rock=(106, 100, 92),
        snow=(206, 212, 220), beach=(178, 162, 112), shade=(0.74, 0.34), lots=(98, 100, 106), park=(72, 108, 70),
        water_shallow=(58, 118, 146), water_deep=(28, 64, 96), shore=(118, 160, 178), river=(66, 124, 152),
        buildings=[(126, 128, 134), (136, 138, 142), (118, 120, 126), (142, 140, 136)],
        buildings_warm=[(156, 116, 94), (168, 132, 106), (150, 138, 124), (176, 150, 120)], pier=(120, 122, 126),
        roads={'hwy': ((244, 244, 244), 14), 'ring': ((240, 240, 240), 13), 'avenue': ((232, 232, 232), 9), 'road': ((226, 226, 226), 8),
               'calle': ((200, 202, 204), 5), 'street': ((192, 194, 196), 4)},
        casing=None, dirt=((178, 146, 104), 3), borders=None,
        trees=dict(alpha=150, shadow=0.3, colors=[(50, 86, 52), (58, 94, 56), (66, 102, 60), (46, 78, 50), (72, 98, 58)], light=(18, 16, 10))),
    'light': dict(
        meadow=(200, 222, 162), woods=(178, 207, 142), fields=(220, 230, 170), dry=(232, 223, 182), ash=(212, 206, 194), rock=(214, 208, 192),
        snow=(247, 249, 251), beach=(242, 232, 188), shade=(0.80, 0.22), lots=(229, 229, 226), park=(186, 218, 158),
        water_shallow=(178, 226, 242), water_deep=(128, 198, 230), shore=(104, 164, 196), river=(150, 210, 236),
        buildings=None, pier=(204, 202, 196),
        roads={'hwy': ((255, 255, 255), 14), 'ring': ((255, 255, 255), 12), 'avenue': ((255, 255, 255), 8), 'road': ((255, 255, 255), 8),
               'calle': ((255, 255, 255), 4), 'street': ((255, 255, 255), 4)},
        casing={'hwy': (150, 150, 150), 'ring': (150, 150, 150), 'avenue': (176, 176, 176), 'road': (165, 165, 160), 'calle': (196, 196, 194), 'street': (200, 200, 198)},
        dirt=((150, 112, 72), 5), borders=((60, 128, 72), (150, 160, 152)), trees=None),
}
PAL = PALETTES[STYLE]

D = json.load(open(os.path.join(W, 'world.json')))
R = json.load(open(os.path.join(W, 'roads.json')))
E = json.load(open(os.path.join(W, 'events.json')))['events']
Zj = json.load(open(os.path.join(W, 'zones.json')))
C = np.load(os.path.join(W, 'cache.npz'))
SIZE, N = D['size'], D['n']
MPP = SIZE / PX

def up(a): return np.asarray(Image.fromarray(np.asarray(a, np.float32), 'F').resize((PX, PX), Image.BILINEAR), np.float32)
def blur(a, r, passes=3):
    a = a.astype(np.float32)
    for _ in range(passes):
        for ax in (0, 1):
            c = np.cumsum(np.pad(a, [(r + 1, r) if i == ax else (0, 0) for i in range(a.ndim)], mode='edge'), axis=ax, dtype=np.float64)
            a = ((np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)).astype(np.float32)
    return a
def blend(img, col, w): w = np.clip(w, 0, 1)[..., None]; return img * (1 - w) + np.asarray(col, np.float32) / 255 * w
def hp(x, z): return ((x + SIZE / 2) / SIZE * HD, (z + SIZE / 2) / SIZE * HD)     # world -> 8192 px

def _len(r): P = np.array(r['pts'])[:, [0, 2]]; return float(np.sum(np.hypot(*np.diff(P, axis=0).T)))
# street stubs (a few metres of street cut off by a district edge) only make town edges look hairy
ROADS_ALL = R['roads']                                        # graph edges index this full list
R['roads'] = [r for r in R['roads'] if r['kind'] not in ('street', 'calle') or _len(r) > 70.0]
M = {k: np.clip(up(C[k]), 0, 1) for k in ('forest', 'farmland', 'semidesert', 'snow', 'rock', 'beach', 'ash', 'n1', 'n2', 'lake', 'metro', 'colonial', 'mini')}
HS = up(C['h']); H = up(np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(N, N))
log('masks')

# ---------------------------------------------------------------- 4096 px: land colours, relief, water
img = np.empty((PX, PX, 3), np.float32); img[:] = np.array(PAL['meadow'], np.float32) / 255
img = blend(img, PAL['woods'], np.clip(M['forest'] * 1.3, 0, 1) * 0.9)
img = blend(img, PAL['fields'], M['farmland'] * 0.8)
img = blend(img, PAL['dry'], M['semidesert'] * 0.85)
img = blend(img, PAL['ash'], M['ash'] * 0.85)
img = blend(img, PAL['rock'], M['rock'] * 0.7)
img = blend(img, PAL['snow'], M['snow'])
img = blend(img, PAL['beach'], np.clip(M['beach'] * 1.4, 0, 1))
img = blend(img, PAL['beach'], np.clip(blur(M['lake'], 5, 2) * 5, 0, 1) * 0.8)                      # the lake's sandy edge
HSb = blur(HS, 1, 1)
gz, gx = np.gradient(HSb * 1.6, MPP); nl = np.sqrt(gx * gx + 1 + gz * gz)
Lv = np.array([-0.5, 0.72, -0.5]); Lv /= np.linalg.norm(Lv)
shade = np.clip((-gx * Lv[0] + Lv[1] - gz * Lv[2]) / nl, 0, 1) / Lv[1]
lr = HSb - blur(HSb, 40)
s0, s1 = PAL['shade']
img *= np.clip(s0 + s1 * shade + lr * 0.0014, s0 - 0.16, 1.1)[..., None]
del gz, gx, nl, shade, lr
img *= (0.985 + 0.03 * M['n1'])[..., None]
wat = blur(up(C['water'].astype(np.float32)), 2, 2) > 0.5                     # rounded shores (no 4 m steps)
inland = (M['lake'] > 0.35) & (H > 0.4)
lake_depth = np.clip((1 - blur((~wat).astype(np.float32), 130, 2)) * 34, 0, 22)         # clear shallows, deeper towards the middle
depth = np.where(inland, lake_depth, np.clip(-H, 0, 60) * (0.6 + 0.8 * M['n2']))
t = np.clip(depth / 30.0, 0, 1)[..., None]
wcol = (np.array(PAL['water_shallow'], np.float32) * (1 - t) + np.array(PAL['water_deep'], np.float32) * t) / 255
img = np.where(wat[..., None], wcol, img)
log('land and water')
if PAL['borders']:                                              # light style: zones outlined
    lab = build_zones.labels(PX)
    is_col = np.zeros(256, bool)
    for z in Zj['zones']:
        if z['index']: is_col[z['index']] = z['kind'] == 'colonia'
    diff_r = np.zeros((PX, PX), bool); diff_c = np.zeros((PX, PX), bool)
    for a, b, sl in ((lab[:, 1:], lab[:, :-1], (slice(None), slice(1, None))), (lab[1:, :], lab[:-1, :], (slice(1, None), slice(None)))):
        d = (a != b) & (a > 0) & (b > 0); both = is_col[a] & is_col[b]
        diff_r[sl] |= d & ~both; diff_c[sl] |= d & both
    img = blend(img, PAL['borders'][0], np.clip(blur(diff_r.astype(np.float32), 1, 2) * 3.4, 0, 1) * 0.85)
    img = blend(img, PAL['borders'][1], np.clip(blur(diff_c.astype(np.float32), 1, 1) * 2.2, 0, 1) * 0.7)
    del lab, diff_r, diff_c
    log('borders')
park = np.clip((M['n2'] - 0.78) * 6, 0, 1)
base4 = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), 'RGB')
park4 = Image.fromarray((park * 255).astype(np.uint8), 'L')
shore4 = Image.fromarray(((wat & (blur((~wat).astype(np.float32), 1, 1) > 0.02)) * 255).astype(np.uint8), 'L')
water4 = wat.copy()                                            # no trees or ground texture on water
del img, wcol, depth, t, wat, inland, lake_depth

# ---------------------------------------------------------------- 8192 px: blocks, buildings, rivers, roads
base = base4.resize((HD, HD), Image.BICUBIC)
del base4

# ---------------------------------------------------------------- 8192 px detail: ground texture and field parcels
def load_lum(name):
    for ext in ('jpg', 'png'):
        p = os.path.join(TEX_DIR or '', f'{name}_Diffuse.{ext}')
        if TEX_DIR and os.path.exists(p):
            t = np.asarray(Image.open(p).convert('L'), np.float32); return t / max(float(t.mean()), 1e-3)
    return None
def sample_lum(T, X, Z, metres, angle=0.0):
    th, tw = T.shape
    if angle: ca, sa = np.cos(angle), np.sin(angle); X, Z = X * ca + Z * sa, -X * sa + Z * ca
    return T[((Z / metres * th) % th).astype(np.int32), ((X / metres * tw) % tw).astype(np.int32)]
def worley(X, Z, cell, seed):
    gx_, gz_ = X / cell, Z / cell
    ix, iz = np.floor(gx_).astype(np.int64), np.floor(gz_).astype(np.int64)
    f1 = np.full(X.shape, 9.0, np.float32); f2 = np.full(X.shape, 9.0, np.float32); idb = np.zeros(X.shape, np.int64)
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx_, cz_ = ix + dx, iz + dz
            hsh = (cx_ * 374761393 + cz_ * 668265263 + seed * 2246822519) & 0xFFFFFFFF
            hsh = ((hsh ^ (hsh >> 13)) * 1274126177) & 0xFFFFFFFF
            d = np.hypot(gx_ - (cx_ + (hsh & 0xFFFF) / 65535.0), gz_ - (cz_ + ((hsh >> 16) & 0xFFFF) / 65535.0)).astype(np.float32)
            closer = d < f1
            f2 = np.where(closer, f1, np.minimum(f2, d)); idb = np.where(closer, hsh, idb); f1 = np.where(closer, d, f1)
    return idb, f2 - f1
if PAL['trees']:
    TX = {k: load_lum(k) for k in ('aerial_grass_rock', 'forest_leaves_04', 'farm_furrows', 'rocky_terrain_02', 'aerial_beach_01', 'dry_ground_rocks', 'aerial_asphalt_01')}
    arr = np.asarray(base).copy()
    STRIP = 512
    xs8 = ((np.arange(HD, dtype=np.float32) + 0.5) / HD * SIZE - SIZE / 2)
    for y0 in range(0, HD, STRIP):
        X8, Z8 = np.meshgrid(xs8, xs8[y0:y0 + STRIP])
        m = {k: np.repeat(np.repeat(M[k][y0 // 2:(y0 + STRIP) // 2], 2, 0), 2, 1) for k in ('forest', 'farmland', 'semidesert', 'rock', 'beach', 'metro', 'colonial', 'mini', 'snow')}
        f = np.ones(X8.shape, np.float32)
        dry8 = 1.0 - np.repeat(np.repeat(water4[y0 // 2:(y0 + STRIP) // 2], 2, 0), 2, 1).astype(np.float32)
        for k_ in m: m[k_] = m[k_] * dry8
        def add(name, w, strength, metres, angle=0.0):
            global f
            if TX.get(name) is not None: f += w * strength * (sample_lum(TX[name], X8, Z8, metres, angle) - 1.0)
        open_land = np.clip(1 - m['forest'] - m['farmland'] - m['semidesert'], 0, 1)
        add('aerial_grass_rock', open_land * dry8, 0.14, 140.0)
        add('forest_leaves_04', m['forest'], 0.1, 40.0)
        add('dry_ground_rocks', m['semidesert'], 0.16, 70.0)
        add('rocky_terrain_02', m['rock'], 0.22, 90.0)
        add('aerial_beach_01', m['beach'], 0.1, 60.0)
        add('aerial_asphalt_01', np.clip(m['metro'] + m['colonial'] + m['mini'], 0, 1), 0.06, 60.0)
        # fields: parcels of different crops, each its own tone and furrow direction, hedges between them
        if m['farmland'].max() > 0.02:
            pid, edge = worley(X8 + 40 * np.sin(Z8 / 230), Z8 + 40 * np.sin(X8 / 260), 140.0, 7)
            tone = 0.9 + 0.2 * ((pid >> 5) % 97) / 96.0
            hedge = 0.82 + 0.18 * np.clip(edge / 0.05, 0, 1)
            fw = m['farmland'] * (pid % 7 != 0)
            f *= 1 + fw * (tone * hedge - 1)
            if TX.get('farm_furrows') is not None:
                ang = ((pid >> 9) % 4) * (np.pi / 4)
                fur = np.where(ang < 0.5, sample_lum(TX['farm_furrows'], X8, Z8, 24.0), sample_lum(TX['farm_furrows'], X8, Z8, 24.0, np.pi / 2))
                f += fw * 0.1 * (fur - 1.0)
        f = np.clip(f, 0.75, 1.25)
        arr[y0:y0 + STRIP] = np.clip(arr[y0:y0 + STRIP].astype(np.float32) * f[..., None], 0, 255).astype(np.uint8)
    base = Image.fromarray(arr, 'RGB'); del arr
    log('ground detail')
dr = ImageDraw.Draw(base)
# the shore: a thin line where land meets water
base.paste(PAL['shore'], (0, 0), shore4.resize((HD, HD), Image.BILINEAR).point(lambda v: 255 if v > 100 else 0))
# city blocks: the ground along the streets, with rounded edges, parks stay green
lots = Image.new('L', (HD, HD), 0); ld = ImageDraw.Draw(lots)
for r in R['roads']:
    if r['kind'] in ('street', 'calle', 'avenue'):
        ld.line([hp(p[0], p[2]) for p in r['pts']], fill=255, width=int((2 * r['hw'] + 34) / SIZE * HD), joint='curve')
lots = np.asarray(lots.resize((PX, PX), Image.BILINEAR), np.float32) / 255
lots = np.clip((blur(lots, 4, 2) - 0.3) * 3.5, 0, 1)
pk = np.asarray(park4, np.float32) / 255
lots_m = Image.fromarray((lots * (1 - pk) * 255).astype(np.uint8), 'L').resize((HD, HD), Image.BILINEAR)
park_m = Image.fromarray((lots * pk * 255).astype(np.uint8), 'L').resize((HD, HD), Image.BILINEAR)
base.paste(PAL['lots'], (0, 0), lots_m); base.paste(PAL['park'], (0, 0), park_m)
del lots, pk, lots_m, park_m
log('blocks')
# trees: crowns with a soft shadow to the south-east and a light top; dense in the woods, scattered in open
# land, along rivers, in parks and yards. Semi-transparent, so the map underneath still reads.
if PAL['trees']:
    TR = PAL['trees']; trng = np.random.default_rng(11)
    CELLM = 6.5                                                   # one candidate tree per 6.5 m cell
    n = int(SIZE / CELLM)
    gzc, gxc = np.mgrid[0:n, 0:n].astype(np.float32)
    wxp = (gxc + trng.random((n, n), dtype=np.float32)) * CELLM - SIZE / 2
    wzp = (gzc + trng.random((n, n), dtype=np.float32)) * CELLM - SIZE / 2
    i4 = np.clip(((wzp + SIZE / 2) / SIZE * PX).astype(np.int32), 0, PX - 1); j4 = np.clip(((wxp + SIZE / 2) / SIZE * PX).astype(np.int32), 0, PX - 1)
    town = np.clip(M['metro'] + M['colonial'] + M['mini'], 0, 1)[i4, j4]
    dens = (np.clip(M['forest'][i4, j4] * 1.15, 0, 1) * 0.56 * (0.7 + 0.6 * M['n2'][i4, j4])
            + 0.035 * (1 - M['farmland'][i4, j4] * 0.7)                       # lone trees in the open
            + town * 0.06 + town * park[i4, j4] * 0.5)                        # yards and parks
    dens *= (1 - M['snow'][i4, j4]) * (1 - np.clip(M['rock'][i4, j4] * 1.4, 0, 1)) * (1 - M['ash'][i4, j4] * 0.9) * (1 - M['beach'][i4, j4])
    dens *= (H[i4, j4] > 0.6) & (np.asarray(shore4)[i4, j4] == 0) & ~water4[i4, j4]
    keep = trng.random((n, n), dtype=np.float32) < dens
    tx_, tz_ = wxp[keep], wzp[keep]
    del gzc, gxc, wxp, wzp, i4, j4, town, dens, keep
    radii = trng.uniform(2.0, 4.2, tx_.size).astype(np.float32)
    cols = trng.integers(0, len(TR['colors']), tx_.size)
    shadow = Image.new('L', (HD, HD), 0); sd = ImageDraw.Draw(shadow)
    crowns = Image.new('RGBA', (HD, HD), (0, 0, 0, 0)); cd = ImageDraw.Draw(crowns)
    k = HD / SIZE
    for x, z, r, ci in zip(tx_.tolist(), tz_.tolist(), radii.tolist(), cols.tolist()):
        px, pz, rp = (x + SIZE / 2) * k, (z + SIZE / 2) * k, r * k
        o = rp * 0.55
        sd.ellipse((px - rp + o, pz - rp + o, px + rp + o, pz + rp + o), fill=255)
        c = TR['colors'][ci]
        cd.ellipse((px - rp, pz - rp, px + rp, pz + rp), fill=c + (TR['alpha'],))
        hl = rp * 0.5; hx, hz = px - rp * 0.25, pz - rp * 0.25
        cd.ellipse((hx - hl, hz - hl, hx + hl, hz + hl), fill=tuple(min(255, v + 16) for v in c) + (TR['alpha'],))
    dark = Image.eval(base, lambda v: int(v * (1 - TR['shadow'])))
    base = Image.composite(dark, base, shadow); del dark, shadow
    base = Image.alpha_composite(base.convert('RGBA'), crowns).convert('RGB'); del crowns
    dr = ImageDraw.Draw(base)
    log('trees', tx_.size)
# building footprints along the streets (dark style): bigger and taller downtown, small houses in towns
rng = np.random.default_rng(5)
if PAL['buildings']:
    mx, mz = D['cities']['ciudad']['x'], D['cities']['ciudad']['z']
    def mask_at(name, x, z):
        i = int(np.clip((z + SIZE / 2) / SIZE * PX, 0, PX - 1)); j = int(np.clip((x + SIZE / 2) / SIZE * PX, 0, PX - 1)); return M[name][i, j]
    nb = 0
    # the playable area: the real buildings and street trees the game places (assets/.../godot/area_a.json),
    # each footprint where it stands; outside it, footprints along the streets as before
    GA = os.path.join(W, 'godot', 'area_a.json'); AR = None
    if os.path.exists(GA):
        ga = json.load(open(GA)); AR = ga['area']; GM = ga['models']
        def in_area(x, z): return AR['x0'] <= x <= AR['x0'] + AR['size'] and AR['z0'] <= z <= AR['z0'] + AR['size']
        roof_of = {}
        for b in ga['buildings']:
            m = GM[b[0]]; kind = m['kit']; sc = b[5]; yaw = b[4]; cy, sy = math.cos(yaw), math.sin(yaw)
            mn, mx_ = m['min'], m['max']
            pts = []
            for u, v in ((mn[0], mn[2]), (mx_[0], mn[2]), (mx_[0], mx_[2]), (mn[0], mx_[2])):
                u *= sc; v *= sc
                pts.append(hp(b[1] + u * cy + v * sy, b[3] - u * sy + v * cy))
            if kind == 'casa':                              # the towns' own houses: tile, mostly, each its own shade
                c = PAL['buildings_warm'][int(abs(b[1] * 7.3 + b[3] * 3.1)) % len(PAL['buildings_warm'])]
                dr.polygon(pts, fill=c, outline=tuple(int(v * 0.8) for v in c)); nb += 1; continue
            if b[0] not in roof_of:
                warm = kind in ('colonial', 'barrio', 'house', 'palace', 'hacienda', 'church', 'kiosk')
                pal = PAL['buildings_warm'] if warm else PAL['buildings']
                hgt = (mx_[1] - mn[1])
                c = pal[b[0] % len(pal)]
                if not warm: c = tuple(int(min(255, v * (0.92 + min(hgt, 80) / 400))) for v in c)   # taller: lighter roofs
                roof_of[b[0]] = c
            dr.polygon(pts, fill=roof_of[b[0]], outline=tuple(int(v * 0.8) for v in roof_of[b[0]])); nb += 1
        TRc = PAL['trees']['colors'] if PAL['trees'] else [(60, 96, 58)]
        for pp in ga['props']:
            kind = GM[pp[0]]['kit']
            if kind not in ('prop_tree', 'prop_tree_plaza'): continue
            r_ = (2.6 if kind == 'prop_tree' else 6.0) * pp[5]; px, pz = hp(pp[1], pp[3]); rp = r_ * HD / SIZE
            dr.ellipse((px - rp, pz - rp, px + rp, pz + rp), fill=TRc[int(abs(pp[1] * 7 + pp[3])) % len(TRc)])
        log('real buildings in the playable area', nb)
    for r in R['roads']:
        if r['kind'] not in ('street', 'calle', 'avenue'): continue
        P = np.array(r['pts'])[:, [0, 2]]
        for i in range(2, len(P) - 2, 3):
            x, z = P[i]
            if AR is not None and in_area(x, z): continue
            d = P[i + 1] - P[i - 1]; d /= max(np.linalg.norm(d), 1e-6); nrm = np.array([-d[1], d[0]])
            metro, colonial = mask_at('metro', x, z), mask_at('colonial', x, z)
            for side in (-1, 1):
                if rng.random() < 0.14: continue
                if metro > 0.4:
                    core = max(0.0, 1 - math.hypot(x - mx, z - mz) / 1100)
                    wl, dp = rng.uniform(12, 26) * (1 + core), rng.uniform(10, 20) * (1 + core * 0.8)
                elif colonial > 0.4: wl, dp = rng.uniform(8, 14), rng.uniform(9, 15)
                else: wl, dp = rng.uniform(7, 12), rng.uniform(7, 11)
                ctr = np.array([x, z]) + nrm * side * (r['hw'] + 3 + dp / 2)
                poly = [hp(*(ctr + d * a * wl / 2 + nrm * b * dp / 2)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                roofs = PAL['buildings_warm'] if metro <= 0.4 and (colonial > 0.4 or rng.random() < 0.4) else PAL['buildings']   # tile roofs in the towns
                dr.polygon(poly, fill=roofs[rng.integers(len(roofs))]); nb += 1
    # loose houses and farms along the country roads
    for r in R['roads']:
        if r['kind'] not in ('road', 'dirt'): continue
        P = np.array(r['pts'])[:, [0, 2]]
        for i in range(3, len(P) - 3, 7):
            if rng.random() > 0.05: continue
            x, z = P[i]; d = P[i + 1] - P[i - 1]; d /= max(np.linalg.norm(d), 1e-6); nrm = np.array([-d[1], d[0]])
            ctr = np.array([x, z]) + nrm * (1 if rng.random() < 0.5 else -1) * (r['hw'] + 10)
            wl, dp = rng.uniform(8, 16), rng.uniform(7, 11)
            dr.polygon([hp(*(ctr + d * a * wl / 2 + nrm * b * dp / 2)) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], fill=PAL['buildings'][0]); nb += 1
    log('buildings', nb)
# rivers
for rv in D['rivers']:
    dr.line([hp(p[0], p[2]) for p in rv['pts']], fill=PAL['river'], width=max(3, int(2 * rv['hw'] / SIZE * HD)), joint='curve')
# ---------------------------------------------------------------- realistic streets for the zoomed-in tiles
# Asphalt with a real texture, concrete sidewalks in towns, painted lines (yellow centre lines, white lane
# dashes and edge lines), zebra crossings at town junctions, bridges with railings, earth-coloured dirt
# tracks. The overview keeps the white map-style roads drawn further below; the map screen fades from one
# to the other as it zooms in.
REAL = dict(asphalt={'hwy': (58, 60, 64), 'ring': (60, 62, 66), 'avenue': (66, 68, 72), 'road': (64, 66, 70), 'calle': (72, 74, 78), 'street': (76, 78, 82)},
            sidewalk=(156, 154, 148), shoulder=(112, 110, 102), white=(214, 214, 208), yellow=(222, 182, 52),
            dirt=(150, 124, 92), dirt_edge=(124, 110, 84), deck=(150, 150, 148), rail=(38, 40, 44))
TOWN_KINDS = ('street', 'calle', 'avenue')
def offset_line(P, off):
    P = np.asarray(P, float)
    d = np.gradient(P, axis=0); n = np.stack([-d[:, 1], d[:, 0]], 1); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)
    return P + n * off
NODES = np.array([[n[0], n[2]] for n in R['graph']['nodes']])
DEG = np.zeros(len(NODES), int)
for e in R['graph']['edges']: DEG[e[0]] += 1; DEG[e[1]] += 1
NH = {}
for i, (x, z) in enumerate(NODES): NH.setdefault((int(x // 20), int(z // 20)), []).append(i)
def near_node(P, radius):
    """True where a point is within `radius` m of a junction (markings stop short of crossings)."""
    out = np.zeros(len(P), bool)
    for k, (x, z) in enumerate(P):
        kx, kz = int(x // 20), int(z // 20)
        for i in (-1, 0, 1):
            for j in (-1, 0, 1):
                for ni in NH.get((kx + i, kz + j), ()):
                    if DEG[ni] >= 3 and (NODES[ni][0] - x) ** 2 + (NODES[ni][1] - z) ** 2 < radius * radius: out[k] = True
    return out
def runs(mask):
    """Index ranges [a, b) where mask is True."""
    idx = np.flatnonzero(np.diff(np.concatenate([[0], mask.astype(np.int8), [0]])))
    return list(zip(idx[::2], idx[1::2]))
def dashes(P, on=22, off=14):
    out, cur, acc, drawing = [], [P[0]], 0.0, True
    for a, b in zip(P[:-1], P[1:]):
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        while seg > 0:
            room = (on if drawing else off) - acc; step = min(room, seg); f = step / max(seg, 1e-6)
            a = (a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f); seg -= step; acc += step
            if drawing: cur.append(a)
            if acc >= (on if drawing else off) - 1e-6:
                if drawing and len(cur) > 1: out.append(cur)
                drawing = not drawing; acc = 0.0; cur = [a]
    if drawing and len(cur) > 1: out.append(cur)
    return out
dcol, dw = PAL['dirt']
for r in R['roads']:
    if r['kind'] == 'dirt':
        for seg in dashes([hp(p[0], p[2]) for p in r['pts']]): dr.line(seg, fill=dcol, width=dw)
hd = None
if PAL['trees']:
    hd = base.copy(); rd = ImageDraw.Draw(hd)
    rmask = Image.new('L', (HD, HD), 0); md = ImageDraw.Draw(rmask)
    k8 = HD / SIZE
    def px(P): return [hp(x, z) for x, z in P]
    roads2 = [(r, np.array(r['pts'])[:, [0, 2]]) for r in R['roads']]
    # dirt tracks: an earth band with soft edges
    for r, P in roads2:
        if r['kind'] == 'dirt':
            rd.line(px(P), fill=REAL['dirt_edge'], width=max(3, int((2 * r['hw'] + 2) * k8)), joint='curve')
    for r, P in roads2:
        if r['kind'] == 'dirt':
            rd.line(px(P), fill=REAL['dirt'], width=max(2, int(2 * r['hw'] * k8)), joint='curve')
    order_real = ['street', 'calle', 'road', 'avenue', 'ring', 'hwy']
    # sidewalks in towns, shoulders in the country, bridge decks
    for kind in order_real:
        for r, P in roads2:
            if r['kind'] != kind: continue
            band = REAL['sidewalk'] if kind in TOWN_KINDS else REAL['shoulder']
            rd.line(px(P), fill=band, width=int((2 * r['hw'] + (5.0 if kind in TOWN_KINDS else 2.5)) * k8), joint='curve')
            if r['bridge']:
                br = np.zeros(len(P), bool); br[r['bridge']] = True
                for a, b in runs(br):
                    seg = P[max(a - 2, 0):min(b + 2, len(P))]
                    if len(seg) < 2: continue
                    rd.line(px(seg), fill=REAL['rail'], width=int((2 * r['hw'] + 4.0) * k8), joint='curve')
                    rd.line(px(seg), fill=REAL['deck'], width=int((2 * r['hw'] + 2.0) * k8), joint='curve')
    # asphalt (and a mask of it for the texture)
    for kind in order_real:
        for r, P in roads2:
            if r['kind'] != kind: continue
            w = int(2 * r['hw'] * k8)
            rd.line(px(P), fill=REAL['asphalt'][kind], width=w, joint='curve'); md.line(px(P), fill=255, width=w, joint='curve')
    log('asphalt')
    # asphalt texture: real aerial asphalt photo, a little wear
    if TX.get('aerial_asphalt_01') is not None:
        arr = np.asarray(hd).copy(); mk = np.asarray(rmask)
        for y0 in range(0, HD, 512):
            m_ = mk[y0:y0 + 512].astype(np.float32) / 255
            if m_.max() == 0: continue
            X8, Z8 = np.meshgrid(xs8, xs8[y0:y0 + 512])
            tf = 1 + m_ * (0.16 * (sample_lum(TX['aerial_asphalt_01'], X8, Z8, 30.0) - 1) + 0.05 * (sample_lum(TX['aerial_asphalt_01'], X8, Z8, 210.0, 0.7) - 1))
            arr[y0:y0 + 512] = np.clip(arr[y0:y0 + 512].astype(np.float32) * np.clip(tf, 0.8, 1.2)[..., None], 0, 255).astype(np.uint8)
        hd = Image.fromarray(arr, 'RGB'); rd = ImageDraw.Draw(hd); del arr
    del rmask, md
    # painted lines: they stop short of crossings
    def paint(P, off, col, dash=None):
        Q = offset_line(P, off) if off else P
        for seg in ([px(Q)] if dash is None else dashes(px(Q), *dash)):
            if len(seg) > 1: rd.line(seg, fill=col, width=1)
    for r, P in roads2:
        kind, hw = r['kind'], r['hw']
        if kind not in ('hwy', 'ring', 'avenue', 'road', 'calle') or len(P) < 3: continue
        clear = near_node(P, hw + 9.0)
        for a, b in runs(~clear):
            Q = P[a:b]
            if len(Q) < 3: continue
            if kind in ('hwy', 'ring'):
                paint(Q, -0.7, REAL['yellow']); paint(Q, 0.7, REAL['yellow'])
                for side in (-1, 1):
                    paint(Q, side * (hw - 1.2), REAL['white'])
                    paint(Q, side * hw / 2, REAL['white'], (3, 9))
            elif kind == 'avenue':
                paint(Q, -0.6, REAL['yellow']); paint(Q, 0.6, REAL['yellow'])
                for side in (-1, 1): paint(Q, side * hw / 2, REAL['white'], (3, 7))
            elif kind == 'road':
                paint(Q, 0, REAL['yellow'], (4, 6))
                for side in (-1, 1): paint(Q, side * (hw - 0.8), REAL['white'])
            else:
                paint(Q, 0, (150, 150, 146), (3, 6))
    # zebra crossings where town streets meet
    nz = 0
    for e in R['graph']['edges']:
        na, nb, ri, a, b, L = e
        if ri < 0 or L < 30: continue
        r = ROADS_ALL[ri]
        if r['kind'] not in TOWN_KINDS: continue
        P = np.array(r['pts'])[a:b + 1, [0, 2]]
        for node, idx, step in ((na, 0, 1), (nb, len(P) - 1, -1)):
            if DEG[node] < 3 or not (0 <= idx + 3 * step < len(P)): continue
            c = P[idx + 2 * step]; d = P[idx + 3 * step] - P[idx + step]; d /= max(np.linalg.norm(d), 1e-6); nrm = np.array([-d[1], d[0]])
            for o in np.arange(-r['hw'] + 0.8, r['hw'] - 0.5, 1.6):
                q0, q1 = c + nrm * o - d * 1.5, c + nrm * o + d * 1.5
                rd.line([hp(*q0), hp(*q1)], fill=REAL['white'], width=1)
            nz += 1
    log('street lines, zebras', nz)

# roads: minor first, highways last, so the big roads run over the junctions
order = ['street', 'calle', 'road', 'avenue', 'ring', 'hwy']
for pass_ in ((0, 1) if PAL['casing'] else (1,)):
    for kind in order:
        fill, w = PAL['roads'][kind]
        for r in R['roads']:
            if r['kind'] != kind: continue
            P = [hp(p[0], p[2]) for p in r['pts']]
            if pass_ == 0: dr.line(P, fill=PAL['casing'][kind], width=w + 4, joint='curve')
            else: dr.line(P, fill=fill, width=w, joint='curve')
log('roads')

# ---------------------------------------------------------------- outputs
os.makedirs(os.path.join(OUT, 'hd'), exist_ok=True)
for ty in range(HD // 512):
    for tx in range(HD // 512):
        (hd or base).crop((tx * 512, ty * 512, tx * 512 + 512, ty * 512 + 512)).save(os.path.join(OUT, 'hd', f'{tx}_{ty}.jpg'), quality=88, optimize=True, subsampling=0)
small = base.resize((PX, PX), Image.LANCZOS)
small.save(os.path.join(OUT, 'atlas_4096.jpg'), quality=90, optimize=True, subsampling=0)
small.resize((1024, 1024), Image.LANCZOS).save(os.path.join(OUT, 'atlas_1024.jpg'), quality=90, optimize=True, subsampling=0)
log('saved')
pv = small.resize((2048, 2048), Image.LANCZOS); d2 = ImageDraw.Draw(pv); S = 2048 / SIZE
FB = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
light = STYLE == 'dark'
for z in Zj['zones']:
    if z['kind'] == 'colonia': continue
    x, y = (z['x'] + SIZE / 2) * S, (z['z'] + SIZE / 2) * S
    big = z['kind'] == 'ciudad'
    f = ImageFont.truetype(FB, 28 if big else 15)
    d2.text((x, y - (36 if big else 0)), z['name'].upper() if big else z['name'], font=f, anchor='mm',
            fill=(240, 240, 240) if light else (34, 86, 48), stroke_width=3, stroke_fill=(10, 12, 14) if light else (250, 250, 246))
pv.save(os.path.join(OUT, 'atlas_preview.jpg'), quality=88)
log('done', STYLE)
