"""Paints the atlas-style map of Valle Alto for the map screen (run after build_zones.py).

A clean road-atlas look: light blue water that gets paler over the shallows, pale green land with soft
relief shading from the north-west, darker green woods, sand, dry plateau, snow on the volcano, light grey
towns with white streets, white roads with a grey casing, dashed dirt tracks, and the zones outlined in
green (regions) or grey (colonias inside a city). Names are not painted: the map screen draws them so
they stay sharp at every zoom (a review copy with names is written for checking).

Writes assets/world/map/atlas_4096.jpg (the map screen texture), atlas_1024.jpg (minimap) and
atlas_preview.jpg (2048 px with names, event icons and a legend; for review only).
"""
import json, math, os, sys, time
import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(__file__))
import build_zones                                              # noqa: E402  (zone borders at full resolution)

ROOT = os.path.join(os.path.dirname(__file__), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
OUT = os.path.join(W, 'map')
PX = 4096
T0 = time.time()
def log(*a): print(f'[{time.time() - T0:5.1f}s]', *a, flush=True)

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
def mp(x, z): return ((x + SIZE / 2) / MPP, (z + SIZE / 2) / MPP)

M = {k: np.clip(up(C[k]), 0, 1) for k in ('forest', 'farmland', 'semidesert', 'snow', 'rock', 'beach', 'ash', 'n1', 'n2', 'lake')}
HS = up(C['h']); H = up(np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(N, N))
log('masks')

# ---------------------------------------------------------------- land colours (flat, soft transitions)
img = np.empty((PX, PX, 3), np.float32); img[:] = np.array([200, 222, 162], np.float32) / 255        # meadow
img = blend(img, (178, 207, 142), np.clip(M['forest'] * 1.3, 0, 1) * 0.9)                         # woods
img = blend(img, (220, 230, 170), M['farmland'] * 0.8)                                            # fields
img = blend(img, (232, 223, 182), M['semidesert'] * 0.85)                                         # dry plateau
img = blend(img, (212, 206, 194), M['ash'] * 0.85)
img = blend(img, (214, 208, 192), M['rock'] * 0.7)
img = blend(img, (247, 249, 251), M['snow'])
img = blend(img, (242, 232, 188), np.clip(M['beach'] * 1.4, 0, 1))
# relief: soft hillshade from the north-west plus local relief, kept light so the map stays readable
HSb = blur(HS, 1, 1)
gz, gx = np.gradient(HSb * 1.6, MPP); nl = np.sqrt(gx * gx + 1 + gz * gz)
Lv = np.array([-0.5, 0.72, -0.5]); Lv /= np.linalg.norm(Lv)
shade = np.clip((-gx * Lv[0] + Lv[1] - gz * Lv[2]) / nl, 0, 1) / Lv[1]
lr = HSb - blur(HSb, 40)
img *= np.clip(0.80 + 0.22 * shade + lr * 0.0012, 0.66, 1.06)[..., None]
del gz, gx, nl, shade, lr
img *= (0.985 + 0.03 * M['n1'])[..., None]                                                         # a faint, paper-like variation
log('land')

# towns: light grey ground along the streets, parks stay green
lots = Image.new('L', (PX, PX), 0); ld = ImageDraw.Draw(lots)
for r in R['roads']:
    if r['kind'] in ('street', 'calle', 'avenue'):
        ld.line([mp(p[0], p[2]) for p in r['pts']], fill=255, width=int((2 * r['hw'] + 34) / MPP), joint='curve')
lots = blur(np.asarray(lots, np.float32) / 255, 4, 2)
lots = np.clip((lots - 0.3) * 3.5, 0, 1)                                     # rounded town edges (no saw teeth)
park = np.clip((M['n2'] - 0.78) * 6, 0, 1)
img = blend(img, (229, 229, 226), lots * (1 - park))
img = blend(img, (186, 218, 158), lots * park)
log('towns')

# water: pale over the shallows, deeper blue offshore; a thin darker line along every shore
wat = up(C['water'].astype(np.float32)) > 0.5
inland = (M['lake'] > 0.35) & (H > 0.4)
depth = np.where(inland, 12.0, np.clip(-H, 0, 60)) * (0.6 + 0.8 * M['n2'])
t = np.clip(depth / 30.0, 0, 1)[..., None]
wcol = (np.array([178, 226, 242], np.float32) * (1 - t) + np.array([128, 198, 230], np.float32) * t) / 255
img = np.where(wat[..., None], wcol, img)
edge = wat & (blur((~wat).astype(np.float32), 1, 1) > 0.02)
img = np.where(edge[..., None], np.array([104, 164, 196], np.float32) / 255, img)
log('water')

# zone borders: green between regions, grey between colonias of the same city
lab = build_zones.labels(PX)
kinds = {z['index']: z for z in Zj['zones'] if z['index']}
is_col = np.zeros(256, bool)
for i, z in kinds.items(): is_col[i] = z['kind'] == 'colonia'
diff_r = np.zeros((PX, PX), bool); diff_c = np.zeros((PX, PX), bool)
for a, b in ((lab[:, 1:], lab[:, :-1]), (lab[1:, :], lab[:-1, :])):
    d = (a != b) & (a > 0) & (b > 0)
    both_col = is_col[a] & is_col[b]
    sl = (slice(None), slice(1, None)) if a.shape[1] == PX - 1 else (slice(1, None), slice(None))
    diff_r[sl] |= d & ~both_col; diff_c[sl] |= d & both_col
br = np.clip(blur(diff_r.astype(np.float32), 1, 2) * 3.4, 0, 1)
bc = np.clip(blur(diff_c.astype(np.float32), 1, 1) * 2.2, 0, 1)
img = blend(img, (60, 128, 72), br * 0.85)
img = blend(img, (150, 160, 152), bc * 0.7)
del lab, diff_r, diff_c, br, bc
log('borders')

# ---------------------------------------------------------------- vector layer: rivers, roads
base = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8), 'RGB')
del img
dr = ImageDraw.Draw(base)
for rv in D['rivers']:
    dr.line([mp(p[0], p[2]) for p in rv['pts']], fill=(150, 210, 236), width=max(2, int(2 * rv['hw'] / MPP)), joint='curve')
STYLE = {  # casing colour, fill colour, width in px (at 4096)
    'hwy': ((150, 150, 150), (255, 255, 255), 7), 'ring': ((150, 150, 150), (255, 255, 255), 6),
    'avenue': ((176, 176, 176), (255, 255, 255), 4), 'road': ((165, 165, 160), (255, 255, 255), 4),
    'calle': ((196, 196, 194), (255, 255, 255), 2), 'street': ((200, 200, 198), (255, 255, 255), 2)}
def dashes(P, on=14, off=10):
    """Splits a polyline (pixels) into dashes `on` px long with `off` px gaps."""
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
for r in R['roads']:
    if r['kind'] == 'dirt':
        for seg in dashes([mp(p[0], p[2]) for p in r['pts']]):
            dr.line(seg, fill=(150, 112, 72), width=3)
order = ['street', 'calle', 'road', 'avenue', 'ring', 'hwy']
for pass_ in (0, 1):                                            # casings first, then fills, so junctions join cleanly
    for kind in order:
        cas, fill, w = STYLE[kind]
        for r in R['roads']:
            if r['kind'] != kind: continue
            P = [mp(p[0], p[2]) for p in r['pts']]
            dr.line(P, fill=cas if pass_ == 0 else fill, width=w + 2 if pass_ == 0 else w, joint='curve')
log('roads')

os.makedirs(OUT, exist_ok=True)
base.save(os.path.join(OUT, 'atlas_4096.jpg'), quality=90, optimize=True, subsampling=0)
base.resize((1024, 1024), Image.LANCZOS).save(os.path.join(OUT, 'atlas_1024.jpg'), quality=90, optimize=True, subsampling=0)
log('saved')

# ---------------------------------------------------------------- review copy with names and icons
pv = base.resize((2048, 2048), Image.LANCZOS); dr = ImageDraw.Draw(pv); S = 2048 / SIZE
FB = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'; FR = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
for z in Zj['zones']:
    x, y = (z['x'] + SIZE / 2) * S, (z['z'] + SIZE / 2) * S
    if z['kind'] == 'ciudad': f, col, txt = ImageFont.truetype(FB, 30), (40, 44, 48), z['name'].upper()
    elif z['kind'] in ('region', 'pueblo'): f, col, txt = ImageFont.truetype(FB, 17), (34, 86, 48), z['name']
    else: f, col, txt = ImageFont.truetype(FR, 11), (70, 74, 78), z['name']
    if z['kind'] == 'ciudad': y -= 40
    dr.text((x, y), txt, font=f, fill=col, anchor='mm', stroke_width=3 if z['kind'] != 'colonia' else 2, stroke_fill=(250, 250, 246))
COLORS = {'asfalto': (40, 120, 255), 'tierra': (214, 120, 40), 'desafio': (150, 70, 220), 'especial': (232, 180, 20),
          'historia': (40, 170, 80), 'exploracion': (236, 80, 160), 'festival': (255, 255, 255)}
for e in E:
    x, y = (e['pos'][0] + SIZE / 2) * S, (e['pos'][2] + SIZE / 2) * S; c = COLORS[e['type']]; r = 9
    if e['status'] == 'locked': c = (150, 150, 150)
    dr.ellipse((x - r, y - r, x + r, y + r), fill=c, outline=(30, 30, 30) if e['type'] == 'festival' else (255, 255, 255), width=2)
    if e.get('letter'): dr.text((x, y), e['letter'], font=ImageFont.truetype(FB, 12), fill=(255, 255, 255), anchor='mm')
pv.save(os.path.join(OUT, 'atlas_preview.jpg'), quality=88)
log('done')
