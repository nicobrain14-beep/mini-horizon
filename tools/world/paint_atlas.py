"""Paints the map of Valle Alto for the map screen (run after build_zones.py).

    python3 tools/world/paint_atlas.py [dark|light]      (default: dark)

dark  - the look of a console open-world pause map, with colour: deep green land and woods with soft relief,
        olive fields, sandy plateau and beaches, blue water, grey city blocks with building footprints (warm
        roofs in San Lucero), white roads (no casing), dashed dirt tracks.
light - a road atlas: pale green land, light blue water, cased roads and zones outlined in green.

Smooth things (land colours, relief, water) are painted at 4096 px; everything with edges (blocks,
buildings, roads, rivers, borders) is drawn at 8192 px (about 1 m per pixel), so streets stay sharp
when the map screen zooms in. Names are not painted: the map screen draws them.

Writes assets/world/map/atlas_4096.jpg (whole map), hd/<x>_<y>.jpg (16 x 16 tiles of 512 px, the 8192 px
map, loaded by the map screen when zoomed in), atlas_1024.jpg (minimap) and atlas_preview.jpg (review).
"""
import json, math, os, sys, time
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(__file__))
import build_zones                                              # noqa: E402  (zone borders, light style)

STYLE = sys.argv[1] if len(sys.argv) > 1 else 'dark'
ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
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
        casing=None, dirt=((178, 146, 104), 3), borders=None),
    'light': dict(
        meadow=(200, 222, 162), woods=(178, 207, 142), fields=(220, 230, 170), dry=(232, 223, 182), ash=(212, 206, 194), rock=(214, 208, 192),
        snow=(247, 249, 251), beach=(242, 232, 188), shade=(0.80, 0.22), lots=(229, 229, 226), park=(186, 218, 158),
        water_shallow=(178, 226, 242), water_deep=(128, 198, 230), shore=(104, 164, 196), river=(150, 210, 236),
        buildings=None, pier=(204, 202, 196),
        roads={'hwy': ((255, 255, 255), 14), 'ring': ((255, 255, 255), 12), 'avenue': ((255, 255, 255), 8), 'road': ((255, 255, 255), 8),
               'calle': ((255, 255, 255), 4), 'street': ((255, 255, 255), 4)},
        casing={'hwy': (150, 150, 150), 'ring': (150, 150, 150), 'avenue': (176, 176, 176), 'road': (165, 165, 160), 'calle': (196, 196, 194), 'street': (200, 200, 198)},
        dirt=((150, 112, 72), 5), borders=((60, 128, 72), (150, 160, 152))),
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
HSb = blur(HS, 1, 1)
gz, gx = np.gradient(HSb * 1.6, MPP); nl = np.sqrt(gx * gx + 1 + gz * gz)
Lv = np.array([-0.5, 0.72, -0.5]); Lv /= np.linalg.norm(Lv)
shade = np.clip((-gx * Lv[0] + Lv[1] - gz * Lv[2]) / nl, 0, 1) / Lv[1]
lr = HSb - blur(HSb, 40)
s0, s1 = PAL['shade']
img *= np.clip(s0 + s1 * shade + lr * 0.0014, s0 - 0.16, 1.1)[..., None]
del gz, gx, nl, shade, lr
img *= (0.985 + 0.03 * M['n1'])[..., None]
wat = up(C['water'].astype(np.float32)) > 0.5
inland = (M['lake'] > 0.35) & (H > 0.4)
depth = np.where(inland, 12.0, np.clip(-H, 0, 60)) * (0.6 + 0.8 * M['n2'])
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
del img, wcol, depth, t, wat, inland

# ---------------------------------------------------------------- 8192 px: blocks, buildings, rivers, roads
base = base4.resize((HD, HD), Image.BICUBIC)
del base4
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
# building footprints along the streets (dark style): bigger and taller downtown, small houses in towns
rng = np.random.default_rng(5)
if PAL['buildings']:
    mx, mz = D['cities']['ciudad']['x'], D['cities']['ciudad']['z']
    def mask_at(name, x, z):
        i = int(np.clip((z + SIZE / 2) / SIZE * PX, 0, PX - 1)); j = int(np.clip((x + SIZE / 2) / SIZE * PX, 0, PX - 1)); return M[name][i, j]
    nb = 0
    for r in R['roads']:
        if r['kind'] not in ('street', 'calle', 'avenue'): continue
        P = np.array(r['pts'])[:, [0, 2]]
        for i in range(2, len(P) - 2, 3):
            x, z = P[i]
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
# dirt tracks: dashes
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
        base.crop((tx * 512, ty * 512, tx * 512 + 512, ty * 512 + 512)).save(os.path.join(OUT, 'hd', f'{tx}_{ty}.jpg'), quality=86, optimize=True, subsampling=0)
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
