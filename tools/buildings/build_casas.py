"""The game's own Mexican houses, made by code: colonial houses with stone frames and balconies, whitewashed houses with
tiled roofs, self-built houses with bare brick sides, rods and water tanks on the roof, shops with painted signs,
downtown buildings with arcades. Each is made to the exact size of a model of the old library (assets/models/buildings/
library.json: European and American houses), so tools/world/restyle_houses.py can swap them without moving anything.

    python3 tools/buildings/build_casas.py            -> assets/models/casas/*.glb + casas.json

One surface per house, all with the same material (assets/shaders/casa.gdshader). What each vertex carries:
  COLOR.r = material / 15, .g = colour slot / 7, .b = baked shade, .a = a random number of its own (per window, door...)
  UV = metres along the surface (up = +y on walls) or 0..1 on windows, doors, signs; UV2 = its size in metres, or (0, 0)
Front = +Z, base centre at the origin, 1 unit = 1 m.
"""
import json, math, os, random, struct, zlib
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'models', 'casas')

WALL, TEJA, BRICK, STONE, WOOD, CONCRETE, SIGN, PANE, TRIM, SHUTTER, IRON, LEAF, FLOWER, PLASTIC, LAMP, GATE = range(16)
# slots: WALL 0 house colour, 1 accent, 2 white | TRIM 0 frame colour, 1 accent, 2 white, 3 stripes (awning), 4-7 clothes
# PANE 0 window, 1 window with bars, 2 shop, 3 dark | SIGN 0 shop sign, 1 mural | CONCRETE 0 grey, 1 painted roof | STONE 0 carved smooth, 1 blocks
UP = np.array([0.0, 1.0, 0.0])


class Mesh:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.P, self.N, self.C, self.U, self.V, self.I, self.n = [], [], [], [], [], [], 0
        self.shadows = []                     # boxes that cast the house's shadow: [x0, y1, z0, x1, z1], inside the walls

    def shade_box(self, x0, x1, z0, z1, h, inset=.2):
        self.shadows.append([round(v, 3) for v in (x0 + inset, h, z0 + inset, x1 - inset, z1 - inset)])

    def quad(self, p, mat, slot=0, ao=1.0, rnd=None, uv=None, size=(0, 0), nrm=None):
        """p: 4 corners counter-clockwise seen from outside. ao: one value or one per corner."""
        p = np.asarray(p, float)
        n = np.cross(p[1] - p[0], p[2] - p[0]) if nrm is None else np.asarray(nrm, float)
        ln = np.linalg.norm(n)
        if ln < 1e-9:
            n = np.cross(p[2] - p[0], p[3] - p[0]); ln = np.linalg.norm(n)
            if ln < 1e-9: return
        n = n / ln
        if uv is None:
            t = np.cross(UP, n)
            t = np.array([1.0, 0, 0]) if np.linalg.norm(t) < 1e-4 else t / np.linalg.norm(t)
            b = np.cross(n, t)
            uv = [(float(q @ t), float(q @ b)) for q in p]
        ao = [ao] * len(p) if np.isscalar(ao) else ao
        a = self.r.random() if rnd is None else rnd
        for k in range(len(p)):
            self.P.append(p[k]); self.N.append(n); self.U.append(uv[k]); self.V.append(size)
            self.C.append((mat / 15.0, slot / 7.0, ao[k], a))
        self.I += [self.n, self.n + 1, self.n + 2] + ([self.n, self.n + 2, self.n + 3] if len(p) == 4 else [])
        self.n += len(p)

    def box(self, lo, hi, mat, slot=0, ao=1.0, skip='', rnd=None, M=None):
        """Axis-aligned box; skip: faces left out, of 'x-','x+','y-','y+','z-','z+' (as one string)."""
        x0, y0, z0 = lo; x1, y1, z1 = hi
        F = {'z+': [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], 'z-': [(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)],
             'x+': [(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], 'x-': [(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)],
             'y+': [(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], 'y-': [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)]}
        rnd = self.r.random() if rnd is None else rnd
        for k, q in F.items():
            if k not in skip:
                self.quad([M(c) for c in q] if M else q, mat, slot, ao * (0.62 if k == 'y-' else 1.0), rnd)

    def cyl(self, a, b, r, n, mat, slot=0, ao=1.0, caps=True, r2=None):
        a, b = np.asarray(a, float), np.asarray(b, float)
        ax = (b - a) / np.linalg.norm(b - a)
        u = np.cross(ax, [0, 0, 1.0] if abs(ax[2]) < .9 else [1.0, 0, 0]); u /= np.linalg.norm(u); w = np.cross(ax, u)
        r2 = r if r2 is None else r2
        ring = [(math.cos(math.tau * k / n), math.sin(math.tau * k / n)) for k in range(n)]
        A = [a + r * (c * u + s * w) for c, s in ring]; B = [b + r2 * (c * u + s * w) for c, s in ring]
        rnd = self.r.random()
        for k in range(n):
            j = (k + 1) % n
            self.quad([A[k], A[j], B[j], B[k]], mat, slot, ao, rnd)
        if caps:
            for k in range(1, n - 1):
                self.quad([B[0], B[k], B[k + 1]], mat, slot, ao, rnd)

    def save(self, path):
        P, N, C = np.array(self.P, '<f4'), np.array(self.N, '<f4'), (np.clip(np.array(self.C), 0, 1) * 255 + .5).astype('u1')
        U, V, I = np.array(self.U, '<f4'), np.array(self.V, '<f4'), np.array(self.I, '<u4')
        parts = [(P, 'VEC3', 5126, 34962), (N, 'VEC3', 5126, 34962), (C, 'VEC4', 5121, 34962), (U, 'VEC2', 5126, 34962), (V, 'VEC2', 5126, 34962), (I, 'SCALAR', 5125, 34963)]
        blob, views, acc = b'', [], []
        for a, t, ct, target in parts:
            d = a.tobytes(); d += b'\0' * (-len(d) % 4)
            views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(d), target=target)); blob += d
            e = dict(bufferView=len(views) - 1, componentType=ct, count=len(a), type=t)
            if ct == 5121: e['normalized'] = True
            if not acc: e['min'], e['max'] = [float(v) for v in a.min(0)], [float(v) for v in a.max(0)]
            acc.append(e)
        g = dict(asset=dict(version='2.0', generator='build_casas.py'), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0, name='Casa')],
                 meshes=[dict(name='Casa', primitives=[dict(attributes=dict(POSITION=0, NORMAL=1, COLOR_0=2, TEXCOORD_0=3, TEXCOORD_1=4), indices=5, material=0)])],
                 materials=[dict(name='casa')], buffers=[dict(byteLength=len(blob))], bufferViews=views, accessors=acc)
        j = json.dumps(g, separators=(',', ':')).encode(); j += b' ' * (-len(j) % 4)
        with open(path, 'wb') as f:
            f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(j) + len(blob)) + struct.pack('<II', len(j), 0x4E4F534A) + j + struct.pack('<II', len(blob), 0x004E4942) + blob)
        return P.min(0), P.max(0), len(I) // 3


class Face:
    """A vertical wall seen from outside: u to the right, v up, w towards the viewer."""
    def __init__(self, m, origin, n, width):
        self.m, self.o, self.nrm, self.w = m, np.asarray(origin, float), np.asarray(n, float), width
        self.t = np.cross(UP, self.nrm)
        self.open = []

    def p(self, u, v, w=0.0):
        return self.o + self.t * u + UP * v + self.nrm * w

    def rect(self, u0, v0, u1, v1, w, mat, slot=0, ao=1.0, rnd=None, uv=None, size=(0, 0)):
        self.m.quad([self.p(u0, v0, w), self.p(u1, v0, w), self.p(u1, v1, w), self.p(u0, v1, w)], mat, slot, ao, rnd, uv, size)

    def panel(self, u0, v0, u1, v1, w, mat, slot=0, ao=1.0, rnd=None):
        """0..1 across, with its size: windows, doors, signs."""
        self.rect(u0, v0, u1, v1, w, mat, slot, ao, rnd, [(0, 0), (1, 0), (1, 1), (0, 1)], (u1 - u0, v1 - v0))

    def slab(self, u0, v0, u1, v1, w0, w1, mat, slot=0, ao=1.0, back=False, rnd=None):
        """A box on the wall, from w0 to w1 out of it."""
        self.m.box((u0, v0, w0), (u1, v1, w1), mat, slot, ao, '' if back else 'z-', rnd, lambda c: self.p(*c))

    def wall(self, v0, v1, mat=WALL, slot=0, top_ao=1.0, cuts=()):
        """The wall itself with this face's openings cut out, in cells that share their corners."""
        U = sorted({0.0, self.w, *[round(c, 4) for o in self.open for c in (o[0], o[2])]})
        V = sorted({v0, v1, *cuts, *[round(c, 4) for o in self.open for c in (o[1], o[3]) if v0 < c < v1]})
        rnd = min(v1 / 25.0, 1.0)                 # the wall's height: rain streaks come down from there
        for a, b in zip(U, U[1:]):
            for c, d in zip(V, V[1:]):
                x, y = (a + b) / 2, (c + d) / 2
                if any(o[0] < x < o[2] and o[1] < y < o[3] for o in self.open): continue
                k = [top_ao if q >= v1 - 1e-6 else 1.0 for q in (c, c, d, d)]
                self.rect(a, c, b, d, 0.0, mat, slot, k, rnd)

    def reveal(self, u0, v0, u1, v1, d, mat=WALL, slot=0, sill=True, arch=0.0):
        p, q = self.p, self.m.quad
        top = v1 - arch
        q([p(u0, v0, 0), p(u0, v0, -d), p(u0, top, -d), p(u0, top, 0)], mat, slot, [.85, .55, .55, .85], .1)
        q([p(u1, v0, -d), p(u1, v0, 0), p(u1, top, 0), p(u1, top, -d)], mat, slot, [.55, .85, .85, .55], .1)
        if sill: q([p(u0, v0, 0), p(u1, v0, 0), p(u1, v0, -d), p(u0, v0, -d)], STONE, 0, [1, 1, .6, .6])
        if arch <= 0:
            q([p(u0, v1, -d), p(u1, v1, -d), p(u1, v1, 0), p(u0, v1, 0)], mat, slot, [.4, .4, .7, .7], .1)

    def arch(self, u0, u1, v0, v1, d, mat=WALL, slot=0, frame=None, segs=10):
        """The top of an arched opening: what is left between the curve and the square hole (v0 = where it springs)."""
        c, r = (u0 + u1) / 2, (u1 - u0) / 2
        pts = [(c - r * math.cos(math.pi * k / segs), v0 + (v1 - v0) * math.sin(math.pi * k / segs)) for k in range(segs + 1)]
        for (a, b), (e, f) in zip(pts, pts[1:]):
            self.m.quad([self.p(a, b), self.p(e, f), self.p(e, v1), self.p(a, v1)], mat, slot, 1.0, .4)
            self.m.quad([self.p(a, b, -d), self.p(e, f, -d), self.p(e, f, 0), self.p(a, b, 0)], mat, slot, [.5, .5, .8, .8], .1)
            if frame is not None:
                w = frame
                ka, kb = [(c + (x - c) * (r + w) / r, v0 + (y - v0) * (v1 - v0 + w) / max(v1 - v0, .01)) for x, y in ((a, b), (e, f))]
                self.m.quad([self.p(a, b, .05), self.p(e, f, .05), self.p(*kb, .05), self.p(*ka, .05)], STONE, 0, 1.0, .3)
                self.m.quad([self.p(*ka, .05), self.p(*kb, .05), self.p(*kb, 0), self.p(*ka, 0)], STONE, 0, .9, .3)
                self.m.quad([self.p(e, f, .05), self.p(a, b, .05), self.p(a, b, 0), self.p(e, f, 0)], STONE, 0, .7, .3)

    # ------------------------------------------------------------------ the parts of a facade
    def frame(self, u0, v0, u1, v1, w=.14, out=.05, mat=STONE, slot=0, foot=False):
        self.slab(u0 - w, v0, u0, v1 + w, 0, out, mat, slot)
        self.slab(u1, v0, u1 + w, v1 + w, 0, out, mat, slot)
        self.slab(u0, v1, u1, v1 + w, 0, out, mat, slot)
        if not foot: self.slab(u0 - w - .05, v0 - .1, u1 + w + .05, v0, 0, out + .06, mat, slot)

    def crown(self, u0, u1, v, mat=STONE, slot=0):
        self.slab(u0 - .2, v, u1 + .2, v + .08, 0, .12, mat, slot)
        self.slab(u0 - .26, v + .08, u1 + .26, v + .14, 0, .19, mat, slot)

    def window(self, u, v, w, h, depth=.16, bars=False, trim='stone', crown=False, cage=False):
        u0, u1, v1 = u - w / 2, u + w / 2, v + h
        self.open.append((u0, v, u1, v1))
        self.reveal(u0, v, u1, v1, depth)
        self.panel(u0, v, u1, v1, -depth, PANE, 1 if bars else 0, .9)
        if trim == 'stone': self.frame(u0, v, u1, v1)
        elif trim == 'paint': self.frame(u0, v, u1, v1, .13, .025, TRIM, 0)
        elif trim == 'sill': self.slab(u0 - .08, v - .08, u1 + .08, v, 0, .1, CONCRETE, 0)
        if crown: self.crown(u0, u1, v1 + .14)
        if cage:                                   # an iron cage standing out from the wall, on a stone sill
            self.slab(u0 - .12, v - .16, u1 + .12, v - .02, 0, .3, STONE)
            self.railing(u0 - .06, u1 + .06, v, v + h + .05, .26, step=.15, top=False)
            self.slab(u0 - .08, v + h + .05, u1 + .08, v + h + .1, 0, .28, IRON)

    def railing(self, u0, u1, v0, v1, w, step=.13, top=True):
        """Iron bars in front and at the sides, from the wall to w out."""
        m, p = self.m, self.p
        n = max(2, int(round((u1 - u0) / step)))
        b = .013
        for k in range(n + 1):
            u = u0 + (u1 - u0) * k / n
            for d in (1, -1):
                self.m.quad([p(u - b * d, v0, w), p(u + b * d, v0, w), p(u + b * d, v1, w), p(u - b * d, v1, w)], IRON, 0, 1.0, .5)
        ns = max(1, int(round(w / step)))
        for u in (u0, u1):
            for k in range(ns):
                s = w * k / ns + .02
                for d in (1, -1):
                    self.m.quad([p(u, v0, s - b * d), p(u, v0, s + b * d), p(u, v1, s + b * d), p(u, v1, s - b * d)], IRON, 0, 1.0, .5)
        for v in ([v0 + .06, v1] if top else [v0 + (v1 - v0) * .5]):
            t = .022 if v == v1 else .012
            self.slab(u0 - .02, v - t, u1 + .02, v + t, w - .02, w + .02, IRON, back=True)
            self.slab(u0 - .02, v - t, u0 + .02, v + t, 0, w, IRON)
            self.slab(u1 - .02, v - t, u1 + .02, v + t, 0, w, IRON)

    def balcony(self, u0, u1, v, out=.75, plants=True):
        self.slab(u0, v - .16, u1, v, 0, out, STONE)
        self.slab(u0 + .05, v - .24, u1 - .05, v - .16, 0, out - .1, STONE)
        for u in (u0 + .2, u1 - .2) + (((u0 + u1) / 2,) if u1 - u0 > 2.4 else ()):    # corbels
            self.slab(u - .08, v - .5, u + .08, v - .24, 0, out * .45, STONE)
            self.slab(u - .08, v - .36, u + .08, v - .24, 0, out * .75, STONE)
        self.railing(u0 + .05, u1 - .05, v, v + .95, out - .06)
        r = self.m.r
        if plants:
            u = u0 + .3
            while u < u1 - .25:
                if r.random() < .55: self.pot(u, v, out - .22, r.uniform(.8, 1.15))
                u += r.uniform(.38, .7)

    def pot(self, u, v, w, s=1.0):
        c = self.p(u, v, w)
        self.m.cyl(c, c + UP * .2 * s, .09 * s, 6, TEJA, 1, .9, True, .12 * s)
        self.bush(c + UP * .3 * s, .2 * s, 16, .35)

    def bush(self, c, rad, n, flowers=.5, squash=(1, 1, 1), leaf=None):
        """A tuft of little leaf and petal cards."""
        r, m = self.m.r, self.m
        for k in range(n):
            d = np.array([r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1)]); d /= np.linalg.norm(d)
            q = np.asarray(c) + d * rad * r.uniform(.45, 1.0) * np.asarray(squash)
            s = (leaf or .09 + rad * .12) * r.uniform(.7, 1.35)
            a = np.array([r.gauss(0, 1), r.gauss(0, 1), r.gauss(0, 1)]); a -= d * (a @ d) * .7; a /= np.linalg.norm(a)
            b = np.cross(d, a); b /= max(np.linalg.norm(b), 1e-6)
            fl = r.random() < flowers
            up = d * .6 + UP * .55
            for side in (1,):
                m.quad([q - a * s, q + b * s * .62, q + a * s, q - b * s * .62], FLOWER if fl else LEAF, 0, .62 + .38 * min(1.0, max(0.0, .5 + d[1] * .6)), None, nrm=up)

    def bougainvillea(self, u, v0, v1, w=.1, spread=1.1, n=230):
        """A climbing bougainvillea: a trunk by the wall and a cascade of bracts at the top."""
        r = self.m.r
        x = u
        for k in range(5):
            a, b = v0 + (v1 - v0) * k / 5, v0 + (v1 - v0) * (k + 1) / 5
            nx = x + r.uniform(-.14, .14)
            self.m.cyl(self.p(x, a, w), self.p(nx, b, w), .035 - .004 * k, 4, WOOD, 2, .8, False)
            x = nx
        for k in range(9):
            t = r.uniform(-1, 1)
            c = self.p(u + t * spread, v1 + r.uniform(-.75, .3) - abs(t) * .35, w + .14)
            self.bush(c, r.uniform(.32, .52), n // 9, .72, [abs(q) * 1.15 + .55 for q in self.t] if False else (1, 1, 1), .085)

    def door(self, u, w, h, v=0.0, depth=.2, trim='stone', arch=False, wood=True, step=True):
        u0, u1 = u - w / 2, u + w / 2
        rise = w / 2 * (.92 if arch else 0)
        self.open.append((u0, v, u1, v + h + rise))
        self.reveal(u0, v, u1, v + h + rise, depth, sill=False, arch=rise)
        self.panel(u0, v, u1, v + h + rise, -depth, WOOD if wood else GATE, 1 if wood else 0, .85)
        if arch: self.arch(u0, u1, v + h, v + h + rise, depth, frame=.16 if trim == 'stone' else None)
        if trim == 'stone':
            if arch:
                self.slab(u0 - .16, v, u0, v + h, 0, .05, STONE); self.slab(u1, v, u1 + .16, v + h, 0, .05, STONE)
                self.slab(u0 - .2, v + h - .06, u0 + .0, v + h + .06, 0, .09, STONE); self.slab(u1 - .0, v + h - .06, u1 + .2, v + h + .06, 0, .09, STONE)
            else: self.frame(u0, v, u1, v + h, .16, .06, foot=True)
        elif trim == 'paint' and not arch: self.frame(u0, v, u1, v + h, .13, .025, TRIM, 0, True)
        if step: self.slab(u0 - .15, v, u1 + .15, v + .09, 0, .28, STONE)
        return u0, u1, v + h + rise

    def gate(self, u, w, h):
        u0, u1 = u - w / 2, u + w / 2
        self.open.append((u0, 0, u1, h))
        self.reveal(u0, 0, u1, h, .12, sill=False)
        self.panel(u0, 0, u1, h, -.12, GATE, 0, .92)

    def shop(self, u, w, h, open_=True, awning=True, sign=True, arch=False, sh=.7):
        u0, u1 = u - w / 2, u + w / 2
        rise = min(w / 2, .95) if arch else 0
        top = h + rise
        self.open.append((u0, 0, u1, top))
        d = .55 if open_ else .14
        self.reveal(u0, 0, u1, top, d, sill=False, arch=rise)
        r = self.m.r
        if open_:
            self.panel(u0, 0, u1, top, -d, PANE, 2, .9)
            self.rect(u0, 0, u1, .02, -.02, CONCRETE, 0, .7)
            if not arch: self.slab(u0, h - .22, u1, h, -.3, -.02, SHUTTER, 0, .75)          # the shutter, rolled up
            if r.random() < .7:                                                              # crates of goods at the door
                for k in range(r.randint(1, 3)):
                    x = r.uniform(u0 + .3, u1 - .3)
                    self.slab(x - .24, 0, x + .24, .3, -.4, -.02, WOOD, 0, .8)
                    self.bush(self.p(x, .34, -.2), .17, 10, .8, leaf=.08)
        else:
            self.panel(u0, 0, u1, top, -d, SHUTTER, 0, .95)
        if arch: self.arch(u0, u1, h, top, d, frame=.16)
        if awning and not arch:
            a, b, drop, out = u0 - .15, u1 + .15, .55, 1.15
            A, B, C, D = self.p(a, h + .12, .02), self.p(b, h + .12, .02), self.p(b, h + .12 - drop, out), self.p(a, h + .12 - drop, out)
            uv = [(a, 0), (b, 0), (b, 1.2), (a, 1.2)]
            self.m.quad([D, C, B, A], TRIM, 3, 1.0, .2, uv[::-1])
            self.m.quad([A, B, C, D], TRIM, 3, .55, .2, uv)
            for s, o in ((1, out), (-1, out)):
                q = [self.p(a, h + .12 - drop - .22, o), self.p(b, h + .12 - drop - .22, o), self.p(b, h + .12 - drop, o), self.p(a, h + .12 - drop, o)]
                self.m.quad(q if s > 0 else q[::-1], TRIM, 3, 1.0 if s > 0 else .6, .2, [(a, 0), (b, 0), (b, .2), (a, .2)] if s > 0 else [(a, .2), (b, .2), (b, 0), (a, 0)])
        if sign:
            sw = min(w + .5, sh * 4.3)
            v = top + (.22 if not arch else .28)
            self.slab(u - sw / 2 - .05, v - .05, u + sw / 2 + .05, v + sh + .05, 0, .06, IRON)
            self.panel(u - sw / 2, v, u + sw / 2, v + sh, .065, SIGN, 0)

    def lamp(self, u, v):
        self.slab(u - .02, v + .18, u + .02, v + .22, 0, .26, IRON)
        self.slab(u - .02, v - .1, u + .02, v + .22, 0, .03, IRON)
        c = self.p(u, v, .24)
        self.m.cyl(c - UP * .14, c + UP * .1, .06, 6, LAMP, 0, 1.0, False, .1)
        self.m.cyl(c + UP * .1, c + UP * .2, .13, 6, IRON, 0, 1.0, False, .02)

    def cornice(self, v, big=1.0, mat=STONE, slot=0, u0=0.0, u1=None):
        u1 = self.w if u1 is None else u1
        for a, b, o in ((0, .1, .07), (.1, .2, .16), (.2, .3, .26)) if big >= 1 else ((0, .08, .05), (.08, .18, .11)):
            self.slab(u0, v + a * big, u1, v + b * big, 0, o * big, mat, slot, .95)

    def vigas(self, v, step=.85, out=.45):
        n = max(2, int(self.w / step))
        for k in range(n):
            u = self.w * (k + .5) / n
            self.slab(u - .07, v - .16, u + .07, v, 0, out, WOOD, 2, .85)


def seg(m, x0, x1, z0, z1):
    """The four faces of a block: front, right, back, left."""
    return (Face(m, (x0, 0, z1), (0, 0, 1), x1 - x0), Face(m, (x1, 0, z1), (1, 0, 0), z1 - z0),
            Face(m, (x1, 0, z0), (0, 0, -1), x1 - x0), Face(m, (x0, 0, z0), (-1, 0, 0), z1 - z0))


def flat_roof(m, x0, x1, z0, z1, h, parapet, t=.16, coping=STONE, slot=0, inner=WALL):
    y = h - parapet
    m.quad([(x0, y, z1), (x1, y, z1), (x1, y, z0), (x0, y, z0)], CONCRETE, 1, .9)
    if parapet > .05:
        for q in ([(x1, y, z1 - t), (x0, y, z1 - t), (x0, h, z1 - t), (x1, h, z1 - t)], [(x0, y, z0 + t), (x1, y, z0 + t), (x1, h, z0 + t), (x0, h, z0 + t)],
                  [(x0 + t, y, z1), (x0 + t, y, z0), (x0 + t, h, z0), (x0 + t, h, z1)], [(x1 - t, y, z0), (x1 - t, y, z1), (x1 - t, h, z1), (x1 - t, h, z0)]):
            m.quad(q, inner, 0, .8, .02)
    o = .04
    for lo, hi in (((x0 - o, z1 - t - o), (x1 + o, z1 + o)), ((x0 - o, z0 - o), (x1 + o, z0 + t + o)), ((x0 - o, z0 + t), (x0 + t + o, z1 - t)), ((x1 - t - o, z0 + t), (x1 + o, z1 - t))):
        m.box((lo[0], h, lo[1]), (hi[0], h + .07, hi[1]), coping, slot)


def roof_things(m, x0, x1, z0, z1, y, kind):
    """What stands on a flat roof: a water tank, gas, a washing line, a stair room, rods waiting for the next floor."""
    r = m.r
    w, d = x1 - x0, z1 - z0
    if w < 2.5 or d < 2.5: return
    side = r.choice([-1, 1])
    bx, bz = (x0 + x1) / 2 + side * (w / 2 - 1.1), z0 + 1.2
    m.box((bx - .7, y, bz - .7), (bx + .7, y + .9, bz + .7), BRICK if kind == 'popular' else WALL, 2)
    m.cyl((bx, y + .9, bz), (bx, y + 2.0, bz), .56, 12, PLASTIC, 0, 1.0, False)
    m.cyl((bx, y + 2.0, bz), (bx, y + 2.2, bz), .56, 12, PLASTIC, 0, 1.0, True, .26)
    if kind != 'popular': return
    if w > 5 and d > 6 and r.random() < .7:                  # the room where the stairs come out
        sx = (x0 + x1) / 2 - side * (w / 2 - 1.5)
        f = seg(m, sx - 1.25, sx + 1.25, z0 + .3, z0 + 3.0)
        f[0].door(1.25, .85, 2.0, depth=.08, trim='', wood=False, step=False)
        for k, q in enumerate(f): q.o = q.o + UP * y; q.wall(0, 2.4, BRICK if r.random() < .5 else WALL, 0)
        m.box((sx - 1.4, y + 2.4, z0 + .15), (sx + 1.4, y + 2.52, z0 + 3.15), CONCRETE)
    if r.random() < .75 and d > 5:                          # the washing
        zz = (z0 + z1) / 2 + r.uniform(-.5, .9)
        a, b = x0 + .9, x1 - .9
        for x in (a, b): m.cyl((x, y, zz), (x, y + 1.9, zz), .03, 5, IRON, 0, 1.0, False)
        m.box((a, y + 1.83, zz - .008), (b, y + 1.846, zz + .008), PLASTIC, 1)
        x = a + .2
        while x < b - .7:
            cw, ch = r.uniform(.35, .75), r.uniform(.5, 1.1)
            sl = r.randint(4, 7)
            for q in ([(x, y + 1.83 - ch, zz), (x + cw, y + 1.83 - ch, zz), (x + cw, y + 1.83, zz), (x, y + 1.83, zz)],):
                m.quad(q, TRIM, sl, 1.0, .3); m.quad(q[::-1], TRIM, sl, .9, .3)
            x += cw + r.uniform(.05, .3)
    if r.random() < .8:                                      # rods for a floor that never comes
        for x in (x0 + .16, x1 - .16):
            for z in (z1 - .16, (z0 + z1) / 2):
                for dx, dz in ((-.06, -.06), (.06, .06), (.06, -.06)):
                    m.cyl((x + dx, y, z + dz), (x + dx + r.uniform(-.05, .05), y + r.uniform(1.1, 1.5), z + dz + r.uniform(-.05, .05)), .012, 3, IRON, 1, 1.0, False)
    if r.random() < .5:                                      # gas tank
        gx = (x0 + x1) / 2 + r.uniform(-1, 1)
        m.cyl((gx - .5, y + .42, z0 + 1), (gx + .5, y + .42, z0 + 1), .3, 10, PLASTIC, 1)
        m.box((gx - .35, y, z0 + .85), (gx - .25, y + .2, z0 + 1.15), IRON); m.box((gx + .25, y, z0 + .85), (gx + .35, y + .2, z0 + 1.15), IRON)


def tile_roof(m, x0, x1, z0, z1, y, pitch, eave=.5, side=.25, hip=False):
    """A two-slope roof of clay tiles, ridge along x; gables closed with wall."""
    zc, dz = (z0 + z1) / 2, (z1 - z0) / 2
    ry = y + dz * pitch
    X0, X1, e, t = x0 - side, x1 + side, eave, .1
    dy = e * pitch
    for s in (1, -1):
        zo = zc + s * (dz + e)
        a, b, c, d = (X0, y - dy, zo), (X1, y - dy, zo), (X1, ry, zc), (X0, ry, zc)
        q = [a, b, c, d] if s > 0 else [b, a, d, c]
        m.quad([np.add(v, (0, t, 0)) for v in q], TEJA, 0, [.95, .95, 1, 1], .5)
        m.quad(q[::-1], WOOD, 2, .5, .5)                                   # planks under the eaves
        f = [(X0, y - dy, zo), (X1, y - dy, zo), (X1, y - dy + t, zo), (X0, y - dy + t, zo)]
        m.quad(f if s > 0 else f[::-1], TEJA, 1, .85, .5)
    for x, s in ((X0, -1), (X1, 1)):
        q = [(x, y - dy, zc + dz + e), (x, ry, zc), (x, ry + t, zc), (x, y - dy + t, zc + dz + e)]
        q2 = [(x, y - dy, zc - dz - e), (x, y - dy + t, zc - dz - e), (x, ry + t, zc), (x, ry, zc)]
        for k in (q, q2): m.quad(k if s > 0 else k[::-1], TEJA, 1, .9, .5, nrm=(s, 0, 0))
    for x, s in ((x0, -1), (x1, 1)):
        g = [(x, y, z1), (x, y, z0), (x, ry, zc)]
        m.quad(g if s > 0 else [g[1], g[0], g[2]], WALL, 0, [1, 1, .7], min(ry / 25, 1))
    m.cyl((X0, ry + t * .6, zc), (X1, ry + t * .6, zc), .14, 6, TEJA, 1, 1.0)
    return ry


# ---------------------------------------------------------------------- the houses
def bays(w, target=2.9, lo=1):
    n = max(lo, int(round(w / target)))
    return n, w / n


def side_wall(m, f, h, kind, r, windows=0, mural=False):
    mat, slot = (BRICK, 0) if kind == 'popular' and r.random() < .75 else (WALL, 0)
    if windows and f.w > 3:
        n, b = bays(f.w, 3.6)
        for fl in range(windows):
            for k in range(n):
                if r.random() < .45: f.window(b * (k + .5), 1.2 + fl * 3.0, .9, 1.0, trim='sill')
    f.wall(0, h, mat, slot, .92)
    if mat == BRICK:                                         # the concrete frame between the bricks
        n, b = bays(f.w, 3.6)
        for k in range(n + 1): f.slab(max(0, b * k - .11), 0, min(f.w, b * k + .11), h, 0, .012, CONCRETE)
        for v in [q for q in (2.75, 5.5, 8.25) if q < h - .5]: f.slab(0, v, f.w, v + .24, 0, .014, CONCRETE)
    elif mural and f.w > 4.4 and h > 4:
        mw = min(f.w - .8, (h - 1.3) * 2); mh = mw / 2
        u = f.w / 2
        f.panel(u - mw / 2, 1.0, u + mw / 2, 1.0 + mh, .015, SIGN, 1)


def colonial(m, w, h, d, floors, r, shop=0, corner=False, arcade=False, stone=True):
    """Stone frames, balconies, cornices, a parapet and a flat roof."""
    par = .75
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    fr, ri, ba, le = seg(m, x0, x1, z0, z1)
    H = h - par
    g = min(H, max(3.3, H / floors * 1.08)) if floors > 1 else H
    fh = (H - g) / max(floors - 1, 1)
    trim = 'stone' if stone else 'paint'
    cage = r.random() < .4
    for idx, f in enumerate((fr, ri, le) if corner else (fr,)):
        n, b = bays(f.w, 2.9 if w > 6 else 2.6)
        if n > 1 and f.w / n > 3.3: n += 1; b = f.w / n
        dk = n // 2 if n % 2 else r.randrange(n)
        shops = set(range(n)) if arcade else set(r.sample(range(n), min(shop, n))) if idx == 0 or shop > 1 else set()
        if idx == 0 and not arcade and len(shops) == n and n > 1: shops.discard(dk)
        gh = g - .45
        for k in range(n):
            u = b * (k + .5)
            if k in shops:
                sw = min(b - .55, 2.9)
                sg = min(.7, sw / 4.3)
                if arcade == 'portal':                       # a town hall: wooden doors under the arches, no shops
                    aw = min(sw, 2.3); f.door(u, aw, gh - aw / 2 * .95 - .45, trim='stone', arch=True, depth=.6, step=False)
                elif arcade: f.shop(u, min(sw, 2.4), gh - min(sw, 2.4) / 2 * .95 - .45, r.random() < .7, False, False, True)
                else: f.shop(u, sw, min(2.65, gh - sg - .5), r.random() < .72, r.random() < .6, True, False, sg)
            elif k == dk and idx == 0:
                ar = r.random() < .5 and g > 3.7
                dw = min(1.5 if w > 6 else 1.15, b - .5)
                top = f.door(u, dw, min(2.5, gh - .8) - (dw / 2 * .6 if ar else 0), trim=trim, arch=ar)
                if not ar and stone: f.crown(top[0], top[1], top[2] + .16)
                f.lamp(top[0] - .45, 2.2); f.lamp(top[1] + .45, 2.2)
            else:
                f.window(u, 1.0, min(1.05, b - .7), min(1.9, gh - 1.4), bars=not cage, trim=trim, crown=stone and r.random() < .6, cage=cage and idx == 0)
        long_balcony = r.random() < .3 and n >= 3 and idx == 0
        for fl in range(1, floors):
            v = g + (fl - 1) * fh
            f.cornice(v - .1, .7, STONE if stone else TRIM)
            for k in range(n):
                u = b * (k + .5)
                ww, wh = min(1.05, b - .6), min(2.3, fh - .75)
                if idx == 0 and (fl == 1 or r.random() < .6) and fh > 2.6:
                    f.window(u, v + .12, ww, wh, .18, trim=trim, crown=stone and fl == 1)
                    if long_balcony and fl == 1:
                        if k == 0: f.balcony(.35, f.w - .35, v + .12)
                    else: f.balcony(u - ww / 2 - .3, u + ww / 2 + .3, v + .12)
                else:
                    f.window(u, v + .75, ww, min(1.5, fh - 1.3), trim=trim)
        f.cornice(H - .12, 1.0, STONE if stone else TRIM)
        f.wall(0, h, WALL, 0, 1.0)
        if stone:
            if r.random() < .65:
                for u in (0, f.w - .34): f.slab(u, 0, u + .34, H - .12, 0, .07, STONE, 1)
        for k in range(1, n):
            if r.random() < .7: f.slab(b * k - .06, h - par + .02, b * k + .06, h - par + .14, 0, .5, STONE)       # rain spouts
        if idx == 0:
            k = r.random()
            if k < .35:                                       # stone finials on the parapet
                for u in [f.w * q / n for q in range(n + 1)]:
                    u = min(max(u, .16), f.w - .16)
                    c = f.p(u, h + .07, -.08)
                    m.box(c - (.13, 0, .13), c + (.13, .22, .13), STONE); m.cyl(c + UP * .22, c + UP * .5, .1, 6, STONE, 0, 1.0, True, .02)
            elif k < .55:                                     # a raised middle
                a, e = f.w * .32, f.w * .68
                for lift, inn in ((.0, 0), (.3, .35)):
                    f.slab(a + inn, h + .07 + lift, e - inn, h + .37 + lift, -.16, 0, WALL, 0, 1, True, min(h / 25, 1))
                f.slab(a + .3, h + .67, e - .3, h + .75, -.2, .05, STONE, 0, 1, True)
    if not corner:
        mural = r.random() < .3
        side_wall(m, ri, h, 'plaster', r, 0 if mural else floors, mural); side_wall(m, le, h, 'plaster', r, floors, False)
    side_wall(m, ba, h, 'plaster', r, floors)
    flat_roof(m, x0, x1, z0, z1, h, par)
    m.shade_box(x0, x1, z0, z1, h - .1)
    roof_things(m, x0, x1, z0, z1, H, 'colonial')
    if r.random() < .4 and not arcade and not shop:
        fr.bougainvillea(r.choice([.5, w - .5]), 0, min(g + .3, h - 1.2), n=260)


def tejado(m, w, h, d, floors, r, shop=0, porch=False):
    """Whitewashed walls, a clay tile roof on beams, sometimes a porch on wooden posts."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    dd = min(d, 9.5)                                          # deep houses: the tiled part in front, a lower wing behind
    pitch = min(.5, max(.3, 2.3 / (dd / 2)))
    H = h - dd / 2 * pitch - .1
    if H < 2.7: H = 2.7; pitch = (h - .1 - H) / (dd / 2)
    if H < 5.1: floors = 1
    zb = z1 - dd
    pd = 1.7 if porch else 0
    fr, ri, ba, le = seg(m, x0, x1, zb, z1 - pd)
    g = H / floors
    n, b = bays(w, 2.8)
    dk = r.randrange(n)
    shops = set(r.sample([k for k in range(n) if k != dk] or [0], min(shop, max(1, n - 1)))) if shop else set()
    for fl in range(floors):
        for k in range(n):
            u, v = b * (k + .5), fl * g
            if fl == 0 and k in shops: fr.shop(u, min(b - .5, 2.6), 2.35, True, not porch, not porch and g > 3.3, False, .55)
            elif fl == 0 and k == dk: fr.door(u, 1.15, 2.2, trim='paint')
            elif fl and r.random() < .5:
                fr.window(u, v + .15, 1.0, min(2.1, g - .5), trim='paint'); fr.balcony(u - .85, u + .85, v + .15, .7)
            else: fr.window(u, v + 1.0, 1.0, min(1.25, g - 1.35), bars=fl == 0, trim='paint')
    fr.wall(0, H, WALL, 0, .7)
    if not porch: fr.vigas(H - .02)
    for f in (ri, le): side_wall(m, f, H, 'plaster', r, floors if r.random() < .5 else 0)
    side_wall(m, ba, H, 'plaster', r, floors)
    ry = tile_roof(m, x0, x1, zb, z1, H, pitch, .55 if not porch else .35)
    m.shade_box(x0, x1, zb, z1 - pd, H)
    m.shade_box(x0, x1, zb + dd * .3, z1 - dd * .3, H + (ry - H) * .6)
    if porch:
        nb, pb = bays(w, 2.7)
        for k in range(nb + 1):
            x = x0 + .15 + (w - .3) * k / nb
            m.box((x - .16, 0, z1 - .32), (x + .16, .35, z1), STONE)
            m.box((x - .085, .35, z1 - .245), (x + .085, H - .22, z1 - .075), WOOD, 2)
            m.box((x - .32, H - .38, z1 - .24), (x + .32, H - .22, z1 - .08), WOOD, 2)
        m.box((x0, H - .22, z1 - .27), (x1, H, z1 - .05), WOOD, 2)
        for s in ((x0, -1), (x1, 1)):                         # the gable over the porch is open: beams
            pass
        m.quad([(x0, .1, z1), (x1, .1, z1), (x1, .1, z1 - pd), (x0, .1, z1 - pd)], STONE, 0, .8)
        m.quad([(x0, 0, z1), (x1, 0, z1), (x1, .1, z1), (x0, .1, z1)], STONE, 0, .9)
        for k in range(r.randint(1, 3)): fr.pot(r.uniform(.4, w - .4), .1, .4, r.uniform(1.4, 2.0))
    if d - dd > 1.6:                                          # behind: a flat-roofed wing
        f2 = seg(m, x0, x1, z0, zb)
        hb = min(H, 3.1)
        for f in (f2[1], f2[3]): side_wall(m, f, hb, 'plaster', r, 1)
        side_wall(m, f2[2], hb, 'plaster', r, 1)
        flat_roof(m, x0, x1, z0, zb, hb, .3)
        m.shade_box(x0, x1, z0, zb, hb - .1)
        roof_things(m, x0, x1, z0, zb, hb - .3, 'colonial')
    if r.random() < .5: fr.bougainvillea(r.choice([.4, w - .4]), 0, H - .5, n=240)


def popular(m, w, h, d, floors, r, shop=0):
    """Self-built: concrete slabs, bare brick on the sides, a metal gate, everything on the roof."""
    par = .55
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    H = h - par
    if floors > 1 and H / floors > 3.1 and r.random() < .5: H = floors * 2.95; h = H + par
    dd = d if d < 10 else r.uniform(8.0, 9.5)
    zb = z1 - dd
    fr, ri, ba, le = seg(m, x0, x1, zb, z1)
    g = H / floors
    n, b = bays(w, 3.0)
    gate = r.randrange(n) if n > 1 or not shop else -1
    dk = (gate + 1) % n if n > 1 else -1
    shops = set([k for k in range(n) if k not in (gate, dk)][:shop]) or ({gate} if shop else set())
    if shops: gate = -1 if gate in shops else gate
    for k in range(n):
        u = b * (k + .5)
        if k in shops: fr.shop(u, min(b - .4, 2.8), 2.2, r.random() < .7, r.random() < .5, True, False, min(.62, g - 2.5) if g > 2.95 else .42)
        elif k == gate: fr.gate(u, min(b - .4, 2.7), 2.25)
        elif k == dk: fr.door(u, .95, 2.1, depth=.1, trim='paint', wood=r.random() < .3)
        else: fr.window(u, 1.0, 1.3, 1.15, .1, True, 'sill')
    out = .85 if floors > 1 and r.random() < .55 else 0       # a balcony the width of the house
    for fl in range(1, floors):
        v = fl * g
        for k in range(n):
            u = b * (k + .5)
            if out and k == n // 2: fr.window(u, v + .1, 1.5, 2.05, .1, False, 'sill')
            else: fr.window(u, v + .95, 1.35, 1.15, .1, False, 'sill')
        fr.slab(0, v - .2, w, v, 0, out or .16, CONCRETE)
        if out:
            if r.random() < .5: fr.railing(.05, w - .05, v, v + .95, out - .06, .16)
            else:
                fr.slab(0, v, w, v + .85, out - .13, out, WALL, 1, 1, True, .4)
                for u in (0, w - .13): fr.slab(u, v, u + .13, v + .85, 0, out - .13, WALL, 1, 1, False, .4)
    fr.slab(0, H - .1, w, H + .1, 0, .2, CONCRETE)
    top = floors > 1 and r.random() < .3                      # the last floor still without plaster
    if top:
        fr.wall(0, h, WALL, 0, 1.0, (H - g,))
        for a, e in [(0, .15), (w - .15, w)]: fr.slab(a, H - g, e, h, 0, .012, CONCRETE)
    else: fr.wall(0, h, WALL, 0, 1.0)
    side_wall(m, ri, h, 'popular', r); side_wall(m, le, h, 'popular', r)
    side_wall(m, ba, h, 'popular' if r.random() < .6 else 'plaster', r, floors)
    flat_roof(m, x0, x1, zb, z1, h, par, .14, CONCRETE, 0, BRICK)
    m.shade_box(x0, x1, zb, z1, h - .1)
    roof_things(m, x0, x1, zb, z1, H, 'popular')
    if d - dd > 1.6:
        f2 = seg(m, x0, x1, z0, zb)
        for f in (f2[1], f2[3]): side_wall(m, f, 2.7, 'popular', r)
        side_wall(m, f2[2], 2.7, 'popular', r, 0)
        flat_roof(m, x0, x1, z0, zb, 2.7, .12, .14, CONCRETE, 0, BRICK)
        m.shade_box(x0, x1, z0, zb, 2.6)


def villa(m, w, h, d, r):
    """A wide house: a tiled two-floor body with an arched gallery and a lower wing with the gate."""
    x0, x1, z0, z1 = -w / 2, w / 2, -d / 2, d / 2
    s = r.choice([-1, 1])
    ww = w * r.uniform(.6, .68)
    a0, a1 = (x0, x0 + ww) if s > 0 else (x1 - ww, x1)
    dd = min(d, 10.0)
    zb = z1 - dd
    pitch = .36
    H = h - dd / 2 * pitch - .1
    floors = 2 if H > 5.2 else 1
    g = H / floors
    pd = 1.8
    fr, ri, ba, le = seg(m, a0, a1, zb, z1 - pd)
    n, b = bays(ww, 2.9)
    for k in range(n):
        u = b * (k + .5)
        if k == n // 2: fr.door(u, 1.4, 2.3, trim='stone')
        else: fr.window(u, .9, 1.1, 1.5, trim='stone')
        if floors > 1: fr.window(u, g + .15, 1.05, min(2.1, g - .6), trim='stone')
    fr.wall(0, H, WALL, 0, .75)
    for f in (ri, le): side_wall(m, f, H, 'plaster', r, floors)
    side_wall(m, ba, H, 'plaster', r, floors)
    ry = tile_roof(m, a0, a1, zb, z1 - pd, H, dd * pitch / (dd - pd), .55)
    m.shade_box(a0, a1, zb, z1 - pd, H)
    m.shade_box(a0, a1, zb + dd * .3, z1 - pd - dd * .3, H + (ry - H) * .6)
    # the gallery: arches in front, a terrace on top
    ga = Face(m, (a0, 0, z1), (0, 0, 1), ww)
    na, ab = bays(ww, 2.5)
    aw = ab - .5
    hs = min(2.0, g - .55 - aw * .42)
    for k in range(na):
        u = ab * (k + .5)
        ga.open.append((u - aw / 2, 0, u + aw / 2, hs + aw * .42))
        ga.reveal(u - aw / 2, 0, u + aw / 2, hs + aw * .42, .3, sill=False, arch=aw * .42)
        ga.arch(u - aw / 2, u + aw / 2, hs, hs + aw * .42, .3, frame=.12)
    top = g + (.12 if floors > 1 else 0)
    ga.wall(0, top)
    for x, nn in ((a1, 1), (a0, -1)):
        e = Face(m, (x, 0, z1) if nn > 0 else (x, 0, z1 - pd), (nn, 0, 0), pd)
        e.wall(0, top)
    m.quad([(a0, top, z1), (a1, top, z1), (a1, top, z1 - pd), (a0, top, z1 - pd)], CONCRETE, 1, .8)
    ga.slab(0, top - .12, ww, top + .06, 0, .1, STONE)
    ga.o = ga.o - np.array([0, 0, 1.0]) * pd
    if floors > 1: ga.railing(.05, ww - .05, top, top + .95, pd - .08, .16)
    # the lower wing with the gate, its wall and a tree of flowers over it
    b0, b1 = (a1, x1) if s > 0 else (x0, a0)
    wing = Face(m, (b0, 0, z1 - .3), (0, 0, 1), b1 - b0)
    hw = 2.75
    wing.gate((b1 - b0) / 2, min(3.0, b1 - b0 - .8), 2.3)
    wing.wall(0, hw)
    m.box((b0, hw, z1 - .55), (b1, hw + .12, z1 - .2), TEJA, 1)
    zz = zb + .5
    f2 = seg(m, b0, b1, zz, z1 - 4.2)
    f2[0].window((b1 - b0) / 2, .9, 1.4, 1.2, trim='paint'); f2[0].wall(0, 3.1)
    out = f2[1] if s > 0 else f2[3]
    side_wall(m, out, 3.1, 'plaster', r, 1); side_wall(m, f2[2], 3.1, 'plaster', r, 1)
    flat_roof(m, b0, b1, zz, z1 - 4.2, 3.1, .35)
    m.shade_box(b0, b1, zz, z1 - 4.2, 3.0)
    e = Face(m, (x1, 0, z1 - .3), (1, 0, 0), 3.9) if s > 0 else Face(m, (x0, 0, z1 - 4.2), (-1, 0, 0), 3.9)
    e.wall(0, hw)
    inn = Face(m, (b1, 0, z1 - .3 - .18), (0, 0, -1), b1 - b0); inn.open = [(o[0], o[1], o[2], o[3]) for o in [(b1 - b0 - q[2], q[1], b1 - b0 - q[0], q[3]) for q in wing.open]]; inn.wall(0, hw)
    wing.bougainvillea(r.choice([.5, b1 - b0 - .5]), 0, hw + .2, n=300, w=.05)
    roof_things(m, b0, b1, zz, z1 - 4.2, 2.75, 'colonial')
    if d - dd > 1.6:
        f3 = seg(m, a0, a1, z0, zb)
        for f in f3[1:]: side_wall(m, f, 3.1, 'plaster', r, 1)
        flat_roof(m, a0, a1, z0, zb, 3.1, .35)
        m.shade_box(a0, a1, z0, zb, 3.0)


# ---------------------------------------------------------------------- which houses, at which sizes
def catalogue():
    lib = json.load(open(os.path.join(ROOT, 'assets', 'models', 'buildings', 'library.json')))['models']
    jobs = []
    for e in lib:
        if e['kind'] not in ('colonial', 'house', 'centro'): continue
        key = os.path.basename(e['path']).rsplit('.', 1)[0]
        w, h, d = e['size']
        h = min(h, 16.0)                                                                     # never taller than four floors
        seed = zlib.crc32(key.encode()) & 0xffff
        if e['kind'] in ('colonial', 'house'):
            fl = 2 if h > 6.2 else 1
            v = []
            if w >= 14 and d >= 12: v = [('villa', {}), ('tejado', dict(porch=True)), ('colonial', dict(floors=2)), ('popular', dict(floors=2, shop=2))]
            elif w >= 12: v = [('tejado', dict(shop=1)), ('colonial', dict(floors=2, shop=2)), ('popular', dict(floors=2, shop=1)), ('tejado', dict(porch=True)), ('colonial', dict(floors=2, stone=False))]
            else: v = [('colonial', dict(floors=2)), ('popular', dict(floors=2, shop=1)), ('tejado', dict()), ('colonial', dict(floors=2, shop=1, stone=False)), ('popular', dict(floors=2))]
            for k, (style, kw) in enumerate(v):
                kw = dict(kw); kw.setdefault('floors', fl)
                jobs.append((key, k, style, (w, h if style in ('tejado', 'villa') else min(h, 7.6 if k % 2 else 7.0), d), kw, seed + k * 977))
        else:
            corner = 'corner' in key
            fl = max(2, min(4, int(round((h * .9 - .75) / 3.7))))
            hh = min(h, fl * 3.7 + 1.0)
            arc = w >= 14 or (w > 8.5 and seed % 3 == 0)
            jobs.append((key, 0, 'colonial', (w, hh, d), dict(floors=fl, corner=corner, arcade=arc, shop=1 if seed % 5 < 3 else 0), seed))
            jobs.append((key, 1, 'colonial', (w, min(hh, 2 * 3.7 + 1.0), d), dict(floors=2, corner=corner, arcade=False, shop=2 if seed % 2 else 0, stone=seed % 4 != 0), seed + 555))
    return jobs


STYLES = dict(colonial=colonial, tejado=tejado, popular=popular, villa=villa)


def main():
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith('.glb'): os.remove(os.path.join(OUT, f))
    out, tris = {}, 0
    for key, k, style, (w, h, d), kw, seed in catalogue():
        m = Mesh(seed)
        if style == 'villa': kw = {}
        STYLES[style](m, w, h, d, r=m.r, **kw)
        name = f'casa_{key.rsplit("_", 1)[1]}_{"abcde"[k]}'
        lo, hi, t = m.save(os.path.join(OUT, name + '.glb'))
        tris += t
        out.setdefault(key, []).append(dict(path=f'res://assets/models/casas/{name}.glb', style=style, size=[round(w, 3), round(h, 3), round(d, 3)], tris=t, shadows=m.shadows))
    json.dump(dict(note='Own houses (tools/buildings/build_casas.py): by the library model whose place they take.', houses=out), open(os.path.join(OUT, 'casas.json'), 'w'), separators=(',', ':'))
    n = sum(map(len, out.values()))
    print(f'[casas] {n} houses, {tris / n:.0f} triangles on average, {sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT)) / 1e6:.1f} MB')


if __name__ == '__main__':
    main()
