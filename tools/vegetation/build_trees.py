"""The game's own flowering trees, made by code: jacaranda, tabachin (flame tree), bugambilia and huizache.
Each one: a branching trunk (tapered tubes) and a crown of leaf cards whose pictures (sprays of blossoms and
leaves) are painted here too. Light on triangles (1-2 thousand) and round in the light: the cards take the
normals of the crown's ball, not their own.

    python3 tools/vegetation/build_trees.py BARK.jpg WORK_DIR      -> WORK_DIR/<name>.gltf (+ .bin, .png, .jpg)
    then prep_plant.py for each (scale, impostor) and build_library.py.   BARK.jpg: Poly Haven bark_brown_02 (CC0)
"""
import json, math, os, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

BARK, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
CELL = 512                                   # px of one spray; 2 x 2 different ones in a picture
SS = 2                                       # painted this much bigger, then reduced


def jitter(rnd, c, k):
    f = 1 + rnd.uniform(-k, k)
    return tuple(int(min(255, max(0, v * f + rnd.uniform(-9, 9)))) for v in c)


def leaflets(d, rnd, x, y, a, n, step, size, col):
    """A feather of small leaflets along a stem, as acacias and jacarandas have."""
    for i in range(n):
        for s in (-1, 1):
            b = a + s * 1.15
            px, py = x + math.cos(a) * i * step, y + math.sin(a) * i * step
            L = size * (1 - .5 * abs(i / n - .4))
            ex, ey = px + math.cos(b) * L, py + math.sin(b) * L
            d.line([(px, py), (ex, ey)], fill=jitter(rnd, col, .16) + (255,), width=max(2, int(size * .36)))


def blossom(d, rnd, x, y, r, cols):
    c = rnd.choice(cols)
    n = rnd.choice((4, 5, 5))
    a0 = rnd.uniform(0, 6.28)
    for k in range(n):
        a = a0 + k * 6.283 / n
        px, py = x + math.cos(a) * r * .55, y + math.sin(a) * r * .55
        d.ellipse([px - r * .52, py - r * .52, px + r * .52, py + r * .52], fill=jitter(rnd, c, .13) + (255,))
    e = r * .26
    d.ellipse([x - e, y - e, x + e, y + e], fill=tuple(int(v * .62) for v in c) + (255,))


def spray(seed, flowers, greens, blooms, feather, leaf, size=26.0, dense=1.0, twig=(88, 70, 54)):
    """One card: twigs from the bottom middle, leaves behind, blossoms in front, darker at the back."""
    rnd = random.Random(seed)
    N = CELL * SS
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    tips = []
    def grow(x, y, a, L, w, depth):
        n = 6
        for i in range(n):
            a += rnd.uniform(-.16, .16)
            nx, ny = x + math.cos(a) * L / n, y + math.sin(a) * L / n
            d.line([(x, y), (nx, ny)], fill=twig + (255,), width=max(2, int(w)))
            x, y = nx, ny
            if depth > 0 or i > 1: tips.append((x, y, a))
        if depth < 2:
            for _ in range(3 if depth == 0 else 2):
                grow(x, y, a + rnd.uniform(-.95, .95), L * rnd.uniform(.5, .72), w * .6, depth + 1)
    for k in range(5):
        grow(N * .5, N * .52, -math.pi / 2 + (k - 2) * 1.2 + rnd.uniform(-.25, .25), N * .2, 9, 0)
    lim = lambda x, y: math.hypot(x - N / 2, y - N / 2) < N * .47
    pts = [t for t in tips if lim(t[0], t[1])]
    for layer in range(3):                                             # back to front, each lighter
        k = (.62, .82, 1.0)[layer]
        for _ in range(int(greens[1] * dense)):
            x, y, a = rnd.choice(pts); x += rnd.gauss(0, N * .035); y += rnd.gauss(0, N * .035)
            if not lim(x, y): continue
            col = tuple(int(v * k) for v in rnd.choice(greens[0]))
            if feather: leaflets(d, rnd, x, y, rnd.uniform(0, 6.28), 9, leaf * .42 * SS, leaf * SS, col)
            else:
                a = rnd.uniform(0, 6.28); L = leaf * SS * rnd.uniform(.8, 1.3); w = L * .42
                c, s = math.cos(a), math.sin(a)
                d.polygon([(x, y), (x + c * L * .5 - s * w * .5, y + s * L * .5 + c * w * .5), (x + c * L, y + s * L), (x + c * L * .5 + s * w * .5, y + s * L * .5 - c * w * .5)], fill=jitter(rnd, col, .18) + (255,))
        for _ in range(int(blooms * dense)):
            x, y, a = rnd.choice(pts); x += rnd.gauss(0, N * .042); y += rnd.gauss(0, N * .042)
            if lim(x, y): blossom(d, rnd, x, y, size * SS * .5 * rnd.uniform(.7, 1.25), [tuple(int(v * k) for v in c) for c in flowers])
    return im.resize((CELL, CELL), Image.LANCZOS)


KINDS = {
    'jacaranda': dict(h=8.8, crown=(4.3, 2.7), trunk=.23, fork=.30, limbs=5, up=.72, flat=.15, cards=118, card=(1.7, 2.5),
                      flowers=[(178, 122, 204), (196, 146, 220), (156, 98, 186), (210, 168, 228)], greens=([(96, 128, 62), (120, 148, 70)], 26), blooms=430, feather=True, leaf=13, size=18, bark=(.86, .8, .74)),
    'tabachin': dict(h=6.6, crown=(4.4, 1.7), trunk=.24, fork=.30, limbs=5, up=.5, flat=.5, cards=104, card=(1.6, 2.4),
                     flowers=[(226, 70, 28), (238, 96, 34), (204, 44, 26), (244, 128, 48)], greens=([(78, 122, 46), (104, 146, 58), (62, 100, 40)], 120), blooms=270, feather=True, leaf=14, size=20, bark=(.95, .92, .86)),
    'huizache': dict(h=4.6, crown=(3.3, 1.3), trunk=.16, fork=.22, limbs=6, up=.55, flat=.6, cards=84, card=(1.3, 1.9),
                     flowers=[(222, 178, 40), (236, 200, 70)], greens=([(104, 128, 58), (128, 148, 72), (84, 108, 50)], 170), blooms=36, feather=True, leaf=12, size=12, bark=(.62, .55, .48)),
    'bugambilia': dict(h=2.7, crown=(1.7, 1.25), trunk=.07, fork=.12, limbs=6, up=.62, flat=.0, cards=64, card=(1.0, 1.5),
                       flowers=[(206, 34, 112), (224, 60, 138), (180, 24, 98), (236, 92, 160)], greens=([(66, 108, 42), (90, 132, 54)], 90), blooms=380, feather=False, leaf=20, size=19, bark=(.8, .72, .62)),
}


class Tree:
    def __init__(self): self.s = {k: dict(P=[], N=[], U=[], I=[]) for k in ('bark', 'leaf')}
    def add(self, k, P, N, U, I):
        s = self.s[k]; b = len(s['P']); s['P'] += [list(map(float, p)) for p in P]; s['N'] += [list(map(float, p)) for p in N]
        s['U'] += [list(map(float, p)) for p in U]; s['I'] += [i + b for i in I]
    def tube(self, pts, rad, sides):
        P, N, U, I = [], [], [], []; L = 0.0
        ref = np.array([1.0, 0, 0.13])
        for i, p in enumerate(pts):
            t = pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]; t = t / np.linalg.norm(t)
            u = np.cross(t, ref); u /= np.linalg.norm(u); v = np.cross(t, u)
            if i: L += np.linalg.norm(p - pts[i - 1])
            for k in range(sides + 1):
                a = k / sides * 2 * math.pi; n = u * math.cos(a) + v * math.sin(a)
                P.append(p + n * rad[i]); N.append(n); U.append((k / sides * max(1, round(rad[0] * 8)), L * .9))
        w = sides + 1
        for i in range(len(pts) - 1):
            for k in range(sides):
                a = i * w + k; I += [a, a + 1, a + w, a + 1, a + w + 1, a + w]
        self.add('bark', P, N, U, I)
    def card(self, c, size, front, spin, cell, centre, crown):
        f = front / np.linalg.norm(front); u = np.cross([0, 1.0, 0.02], f); u /= np.linalg.norm(u); v = np.cross(f, u)
        cs, sn = math.cos(spin), math.sin(spin); u, v = u * cs + v * sn, v * cs - u * sn
        P = [c + (a * u + b * v) * size / 2 for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        N = []
        for p in P:
            n = (p - centre) / np.array([crown[0], crown[1], crown[0]]); n = n / max(np.linalg.norm(n), 1e-6) * .85 + np.array([0, .35, 0]) + f * .15
            N.append(n / np.linalg.norm(n))
        x, y = (cell % 2) * .5, (cell // 2) * .5
        self.add('leaf', P, N, [(x + .004, y + .496), (x + .496, y + .496), (x + .496, y + .004), (x + .004, y + .004)], [0, 1, 2, 0, 2, 3])


def build(name, k, seed):
    rnd = random.Random(seed); t = Tree(); H, (rx, ry) = k['h'], k['crown']
    centre = np.array([0, H - ry * (1.0 if k['flat'] < .3 else .9), 0.0])
    v3 = lambda *a: np.array(a, float)
    def path(p, d, L, n, bend):
        out = [p]; d = d / np.linalg.norm(d)
        for _ in range(n):
            d = d + v3(rnd.uniform(-bend, bend), rnd.uniform(-bend * .4, bend * .7), rnd.uniform(-bend, bend)); d /= np.linalg.norm(d)
            p = p + d * L / n; out.append(p)
        return out, d
    fork = H * k['fork']
    trunk, d = path(v3(0, -.25, 0), v3(rnd.uniform(-.1, .1), 1, rnd.uniform(-.1, .1)), fork + .25, 4, .1)
    r0 = k['trunk']; t.tube(trunk, [r0 * 1.45] + [r0 * (1 - .07 * i) for i in range(4)], 9)
    tips = []
    for i in range(k['limbs']):
        a = i / k['limbs'] * 2 * math.pi + rnd.uniform(-.35, .35); out = rnd.uniform(.72, 1.0)
        aim = centre + v3(math.cos(a) * rx * .62 * out, ry * rnd.uniform(-.25, .45), math.sin(a) * rx * .62 * out)
        d = aim - trunk[-1]; L = np.linalg.norm(d); d = d / L + v3(0, k['up'] * .5, 0)
        limb, d = path(trunk[-1] - v3(0, .06, 0), d, L * 1.04, 5, .13)
        t.tube(limb, [r0 * .62 * (1 - .15 * j) for j in range(6)], 6)
        for j in (3, 4, 5, 5):
            b = a + rnd.uniform(-1.1, 1.1); q = limb[j]
            sub, _ = path(q, v3(math.cos(b), rnd.uniform(.1, .9) * (1 - k['flat'] * .6), math.sin(b)), rx * rnd.uniform(.3, .52), 3, .22)
            for q_ in sub[1:]:                                          # twigs end inside the crown
                o = (q_ - centre) / np.array([rx, ry, rx]); m = np.linalg.norm(o)
                if m > .72: q_[:] = centre + (q_ - centre) * (.72 / m)
            t.tube(sub, [r0 * .24, r0 * .17, r0 * .1, r0 * .05], 4); tips += sub[1:]
    cards = 0
    for i in range(k['cards']):                                         # an even ball of cards, fuller outside and above
        g = i * 2.399963; y = 1 - 2 * (i + .5) / k['cards'] * (.82 if k['flat'] < .3 else .72)
        r = math.sqrt(max(0, 1 - y * y)); d = v3(math.cos(g) * r, y, math.sin(g) * r)
        lump = 1 + .13 * math.sin(d[0] * 4.1 + seed) + .1 * math.sin(d[2] * 5.3 + seed * 2)
        rr = rnd.uniform(.66, .98) * lump
        p = centre + d * v3(rx, ry, rx) * rr * .88
        near = min(tips, key=lambda q: np.linalg.norm(q - p)); p = p * .86 + near * .14                     # hangs on its branch
        s = rnd.uniform(*k['card'])
        f = d + v3(rnd.uniform(-.6, .6), rnd.uniform(-.2, .7), rnd.uniform(-.6, .6))
        t.card(p, s, f, rnd.uniform(0, 6.28), rnd.randrange(4), centre, (rx, ry)); cards += 1
        if i % 2 == 0:                                                 # and one across it, so it has body from the side
            t.card(p - d * .1 * s, s * .9, np.cross(f, v3(rnd.uniform(-1, 1), 1, rnd.uniform(-1, 1))), rnd.uniform(0, 6.28), rnd.randrange(4), centre, (rx, ry))
    save(name, t, k)


def save(name, t, k):
    leaf = Image.new('RGBA', (CELL * 2, CELL * 2))
    for i in range(4): leaf.paste(spray(hash_(name) + i, k['flowers'], k['greens'], k['blooms'], k['feather'], k['leaf'], k['size']), ((i % 2) * CELL, (i // 2) * CELL))
    leaf.save(os.path.join(OUT, name + '_spray.png'))
    b = np.asarray(Image.open(BARK).convert('RGB').resize((512, 512), Image.LANCZOS)).astype(float)
    b = b.mean(-1, keepdims=True) * .75 + b * .25; b *= np.array(k['bark']) * 118 / b.mean()
    Image.fromarray(np.clip(b, 0, 255).astype(np.uint8)).save(os.path.join(OUT, name + '_bark.jpg'), quality=88)
    blob = b''; views, acc, prims = [], [], []
    def put(a, comp, typ, target):
        nonlocal blob
        blob += b'\0' * (-len(blob) % 4); views.append(dict(buffer=0, byteOffset=len(blob), byteLength=a.nbytes, target=target)); blob += a.tobytes()
        e = dict(bufferView=len(views) - 1, componentType=comp, count=len(a), type=typ)
        if typ == 'VEC3': e['min'] = a.min(0).tolist(); e['max'] = a.max(0).tolist()
        acc.append(e); return len(acc) - 1
    tris = 0
    for m, s in enumerate(('bark', 'leaf')):
        q = t.s[s]; tris += len(q['I']) // 3
        prims.append(dict(attributes=dict(POSITION=put(np.array(q['P'], '<f4'), 5126, 'VEC3', 34962), NORMAL=put(np.array(q['N'], '<f4'), 5126, 'VEC3', 34962),
                                          TEXCOORD_0=put(np.array(q['U'], '<f4'), 5126, 'VEC2', 34962)), indices=put(np.array(q['I'], '<u4'), 5125, 'SCALAR', 34963), material=m))
    mat = lambda n, i, **e: dict(name=n, doubleSided=True, pbrMetallicRoughness=dict(baseColorTexture=dict(index=i), metallicFactor=0, roughnessFactor=.85), **e)
    g = dict(asset=dict(version='2.0'), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name=name)], meshes=[dict(primitives=prims, name=name)],
             materials=[mat('bark', 0), mat('leaves', 1, alphaMode='MASK', alphaCutoff=.4)], textures=[dict(source=0), dict(source=1)],
             images=[dict(uri=name + '_bark.jpg', name=name + '_bark'), dict(uri=name + '_spray.png', name=name + '_spray')],
             buffers=[dict(uri=name + '.bin', byteLength=len(blob))], bufferViews=views, accessors=acc)
    open(os.path.join(OUT, name + '.bin'), 'wb').write(blob); json.dump(g, open(os.path.join(OUT, name + '.gltf'), 'w'))
    print(name, tris, 'triangles')


hash_ = lambda s: sum(ord(c) * (i + 7) for i, c in enumerate(s))
if __name__ == '__main__':
    for i, (n, k) in enumerate(KINDS.items()):
        if len(sys.argv) < 4 or n in sys.argv[3:]: build(n, k, 11 + i * 7)
