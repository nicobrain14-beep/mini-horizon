"""The woods' own trees, made by code: ocote pines (tall bare trunks, an open crown of needle tufts in cushions, as in
the sierras of central Mexico) and encino oaks (short thick trunk, wide dark crown). They replace the Christmas-tree
spruces. Same technique and materials as build_trees.py (cards with the round normals of what they belong to).

    python3 tools/vegetation/build_forest.py BARK.jpg WORK_DIR [names]   -> WORK_DIR/<name>.gltf (+ .bin, .png, .jpg)
    then prep_plant.py for each ("even": true) and build_library.py
"""
import math, random, sys
import numpy as np
from PIL import Image, ImageDraw
import build_trees as bt

CELL, SS = bt.CELL, bt.SS


def needles(seed, tufts=16, long=.135, cols=((58, 78, 42), (98, 122, 58), (148, 168, 86)), twig=(92, 68, 48)):
    """One card: a bough seen from above, with a brush of long needles at the end of every twig."""
    rnd = random.Random(seed); N = CELL * SS
    im = Image.new('RGBA', (N, N), (0, 0, 0, 0)); d = ImageDraw.Draw(im); tips = []
    for k in range(tufts):                                             # twigs from the middle, ends spread evenly
        a = k * 2.399963 + rnd.uniform(-.2, .2); r = N * .39 * math.sqrt((k + .5) / tufts)
        x, y = N / 2 + math.cos(a) * r, N / 2 + math.sin(a) * r; b = a + rnd.uniform(-.6, .6)
        mx, my = N / 2 + math.cos(b) * r * .5, N / 2 + math.sin(b) * r * .5
        d.line([(N / 2, N / 2), (mx, my), (x, y)], fill=twig + (255,), width=9); tips.append((x, y, a))
    for layer, col in enumerate(cols):                                 # dark brushes behind, light ones in front
        for x, y, a in sorted(tips, key=lambda _: rnd.random()):
            n = (62, 58, 40)[layer]; L = N * long * (1.12, 1.0, .8)[layer]; px, py = x + rnd.gauss(0, N * .012), y + rnd.gauss(0, N * .012)
            for _ in range(n):
                b = a + rnd.gauss(0, 1.5); q = L * rnd.uniform(.72, 1.08); bend = rnd.uniform(-.25, .25)
                ex, ey = px + math.cos(b) * q * .55, py + math.sin(b) * q * .55; fx, fy = ex + math.cos(b + bend) * q * .45, ey + math.sin(b + bend) * q * .45
                d.line([(px, py), (ex, ey), (fx, fy)], fill=bt.jitter(rnd, col, .16) + (255,), width=rnd.choice((4, 5, 6)))
    return im.resize((CELL, CELL), Image.LANCZOS)


OCOTES = {   # height, share of bare trunk, crown's half width, whorls, trunk radius, card size, fullness of the top
    'pine': dict(h=16.5, bare=.42, rx=3.5, whorls=9, r=.27, card=(1.7, 2.3), peak=.3, up=.18),
    'spruce': dict(h=11.0, bare=.2, rx=2.9, whorls=9, r=.19, card=(1.5, 2.0), peak=.16, up=.3),
}
ENCINO = dict(h=8.6, crown=(4.9, 2.9), trunk=.34, fork=.24, limbs=6, up=.55, flat=.22, cards=150, card=(1.8, 2.6), flowers=[(90, 96, 50)],
              greens=([(76, 98, 44), (102, 124, 54), (130, 146, 66), (60, 80, 38)], 620), blooms=0, feather=False, leaf=17, size=10, bark=(.62, .58, .54))


def ocote(name, k, seed):
    rnd = random.Random(seed); t = bt.Tree(); H = k['h']; v3 = lambda *a: np.array(a, float)
    n = 9; lean = v3(rnd.uniform(-.05, .05), 0, rnd.uniform(-.05, .05)); pts = [v3(0, -.3, 0)]
    for i in range(1, n + 1): pts.append(v3(0, H * .97 * i / n, 0) + lean * H * (i / n) ** 2 + v3(rnd.uniform(-.09, .09), 0, rnd.uniform(-.09, .09)) * min(i, 3) / 3)
    rad = [k['r'] * 1.35] + [k['r'] * (1 - .86 * (i / n) ** 1.2) for i in range(1, n + 1)]
    t.tube(pts, rad, 8)
    trunk = lambda y: np.array([np.interp(y, [p[1] for p in pts], [p[c] for p in pts]) for c in range(3)])
    mid = H * (1 + k['bare']) / 2; crown = (k['rx'], H * (1 - k['bare']) / 2)
    def tuft(c, own, s, flat):
        """Two crossed cards; lit as a cushion: from its own middle, from the crown's axis and from above."""
        axis = v3(c[0], (c[1] - mid) * .35, c[2])
        for q in range(2):
            f = v3(rnd.uniform(-.5, .5), 1.0, rnd.uniform(-.5, .5)) if q == 0 and flat else v3(rnd.uniform(-1, 1), rnd.uniform(-.1, .5), rnd.uniform(-1, 1))
            b = len(t.s['leaf']['P']); size = s * (1 if q == 0 else .85); t.card(c + v3(0, 0 if q == 0 else .05 * s, 0), size, f, rnd.uniform(0, 6.28), rnd.randrange(4), v3(0, mid, 0), crown)
            for i in range(b, b + 4):
                p = np.array(t.s['leaf']['P'][i]); m = (p - own) / s * .8 + axis / max(np.linalg.norm(axis), .1) * .45 + v3(0, .55, 0)
                t.s['leaf']['N'][i] = [float(x) for x in m / np.linalg.norm(m)]
    turn = rnd.uniform(0, 6)
    for w in range(k['whorls']):
        u = w / (k['whorls'] - 1); y0 = H * (k['bare'] + (1 - k['bare']) * .93 * u)
        reach = k['rx'] * (min(1.0, .62 + .38 * u / k['peak']) if u < k['peak'] else math.cos((u - k['peak']) / (1 - k['peak']) * 1.33) ** .8)
        nb = 5 if u < .6 else 4 if u < .85 else 3; turn += .9
        for i in range(nb):
            a = turn + i / nb * 6.283 + rnd.uniform(-.3, .3); L = reach * rnd.uniform(.72, 1.12)
            if u < .25 and rnd.random() < .25: continue                  # the lowest boughs are the first to go
            y = y0 + rnd.uniform(-.28, .28); p = trunk(y); d = v3(math.cos(a), k['up'] + .5 * u - .12 * (1 - u), math.sin(a)); path = [p]
            for j in range(4):
                d = d / np.linalg.norm(d); p = p + d * L / 4; path.append(p); d = d + v3(rnd.uniform(-.12, .12), .12, rnd.uniform(-.12, .12))
            r = .035 + .05 * L / k['rx'] * (1 - .5 * u); t.tube(path, [r, r * .8, r * .6, r * .4, r * .2], 4)
            side = v3(-math.sin(a), 0, math.cos(a)); own = path[3]
            spots = [(path[4], 1.0), (path[3] + side * .28 * L * .5, .95), (path[2] - side * .24 * L * .5, .85)] if L > 1.3 else [(path[4], .9), (path[2], .8)]
            for c, f in spots: tuft(c + v3(0, .1, 0), own - v3(0, .3, 0), rnd.uniform(*k['card']) * f * (.8 + .2 * min(L / k['rx'], 1)), True)
    top = pts[-1]
    for i in range(3): tuft(top + v3(rnd.uniform(-.25, .25), .1 - .45 * i, rnd.uniform(-.25, .25)), top - v3(0, .8, 0), k['card'][0] * (.7 + .1 * i), False)
    sheet = Image.new('RGBA', (CELL * 2, CELL * 2))
    for i in range(4): sheet.paste(needles(seed * 10 + i), ((i % 2) * CELL, (i // 2) * CELL))
    spray = bt.spray; it = iter(range(4))
    bt.spray = lambda *a, **q: (lambda i: sheet.crop(((i % 2) * CELL, (i // 2) * CELL, (i % 2 + 1) * CELL, (i // 2 + 1) * CELL)))(next(it))
    bt.save(name, t, dict(flowers=[], greens=None, blooms=0, feather=0, leaf=0, size=0, bark=(1.0, .72, .56))); bt.spray = spray


if __name__ == '__main__':
    want = sys.argv[3:]
    for i, (n, k) in enumerate(OCOTES.items()):
        if not want or n in want: ocote(n, k, 5 + i * 3)
    if not want or 'encino' in want: bt.build('encino', ENCINO, 61)
