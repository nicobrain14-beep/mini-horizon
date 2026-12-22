"""The big buildings of the plazas, made by code like the houses (build_casas.py, same material): San Lucero's parish
church (twin bell towers, a carved stone front, a dome of glazed tiles), the village chapel with its bell gable, and the
town halls with an arcade and a clock. Each takes the place of a European model of the old library, at its size.

    python3 tools/buildings/build_iglesias.py     -> assets/models/casas/*.glb, added to casas.json (after build_casas.py)
"""
import json, math, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_casas import *          # the mesh kit, the materials and the colonial house
from build_casas import OUT, UP, Mesh, Face

TILE = 3                            # WALL slot 3: glazed tiles in zigzag (casa.gdshader)


def block(m, x0, x1, z0, z1, y=0.0):
    """The four faces of a block standing at height y: front, right, back, left."""
    return (Face(m, (x0, y, z1), (0, 0, 1), x1 - x0), Face(m, (x1, y, z1), (1, 0, 0), z1 - z0),
            Face(m, (x1, y, z0), (0, 0, -1), x1 - x0), Face(m, (x0, y, z0), (-1, 0, 0), z1 - z0))


def dome(m, c, r, rise, n=16, rows=6, mat=WALL, slot=TILE):
    c = np.asarray(c, float)
    P = lambda i, k: c + np.array([math.cos(math.tau * i / n) * r * math.cos(math.pi / 2 * k / rows), rise * math.sin(math.pi / 2 * k / rows), math.sin(math.tau * i / n) * r * math.cos(math.pi / 2 * k / rows)])
    arc = math.pi / 2 * (r + rise) / 2
    for i in range(n):
        for k in range(rows):
            q = [P(i + 1, k), P(i, k), P(i, k + 1), P(i + 1, k + 1)]
            if k == rows - 1: q = q[:3]
            mid = np.mean(q, 0) - c; nrm = mid / np.array([r, rise, r]) / np.array([r, rise, r])
            uv = [(-math.tau * a / n * r, arc * b / rows) for a, b in ((i + 1, k), (i, k), (i, k + 1), (i + 1, k + 1))][:len(q)]
            m.quad(q, mat, slot, 1.0, .3, uv, nrm=nrm)


def cross(m, c, h):
    x, y, z = c; t = h * .045
    m.box((x - t, y, z - t), (x + t, y + h, z + t), IRON); m.box((x - h * .3, y + h * .62, z - t), (x + h * .3, y + h * .62 + 2 * t, z + t), IRON)


def pinnacle(m, c, s=1.0):
    c = np.asarray(c, float)
    m.box(c + np.array([-.2, 0, -.2]) * s, c + np.array([.2, .35, .2]) * s, STONE)
    m.cyl(c + UP * .35 * s, c + UP * .6 * s, .1 * s, 6, STONE, 0, 1, False, .2 * s); m.cyl(c + UP * .6 * s, c + UP * 1.5 * s, .2 * s, 6, STONE, 0, 1, False, .02 * s)


def quoins(f, h, w=.42, out=.06):
    v = 0.0; k = 0
    while v < h - .2:
        a = w if k % 2 else w * .66
        f.slab(0, v, a, min(v + .48, h), 0, out, STONE); f.slab(f.w - a, v, f.w, min(v + .48, h), 0, out, STONE); v += .5; k += 1


def arched_hole(f, u, w, v, h, depth, frame=.14, bell=False, glass=False):
    """An opening with a round top, h to where the arch springs; a bell in it, or glass."""
    r = w / 2; top = v + h + r
    f.open.append((u - r, v, u + r, top))
    f.reveal(u - r, v, u + r, top, depth, arch=r); f.arch(u - r, u + r, v + h, top, depth, frame=frame)
    if glass: f.panel(u - r, v, u + r, top, -depth, PANE, 0, .9)
    else: f.rect(u - r, v, u + r, top, -depth, IRON, 0, .3)
    f.slab(u - r - frame, v, u - r, v + h, 0, .05, STONE); f.slab(u + r, v, u + r + frame, v + h, 0, .05, STONE)
    if bell:
        c = f.p(u, v + h * .35, -depth * .35); s = w * .3
        f.m.cyl(c, c + UP * s * 1.7, s, 9, IRON, 1, 1.0, True, s * .5); f.slab(u - r, v + h * .35 + s * 1.7, u + r, v + h * .35 + s * 1.7 + .1, -depth * .5, -depth * .2, WOOD, 2)


def tower(m, cx, cz, half, y, body, two=True, k=1.0):
    F = block(m, cx - half, cx + half, cz - half, cz + half, y)
    for i, f in enumerate(F):
        if i != 2:
            for v in (body * .36, body * .68): f.window(f.w / 2, v, .55, 1.25, .3, True)
        f.wall(0, body, WALL, 0, .95); quoins(f, body); f.cornice(body - .3)
    y += body; h2 = half
    for lvl in range(2 if two else 1):
        h2 = h2 * .86; hh = (4.3 if lvl == 0 else 3.4) * k
        m.box((cx - h2 - .35, y, cz - h2 - .35), (cx + h2 + .35, y + .28, cz + h2 + .35), STONE); y += .28
        for f in block(m, cx - h2, cx + h2, cz - h2, cz + h2, y):
            arched_hole(f, f.w / 2, f.w * .42, .55, hh * .42, .55, bell=True)
            f.wall(0, hh, WALL, 0, .95)
            for u in (.02, f.w * .16, f.w * .76, f.w - .32 * k - .02):
                f.slab(u, .1, u + .3 * k, hh - .3, 0, .14, STONE)
            f.cornice(hh - .3)
        y += hh
        for sx in (-1, 1):
            for sz in (-1, 1): pinnacle(m, (cx + sx * (h2 - .05), y, cz + sz * (h2 - .05)), .75 * k)
    m.box((cx - h2 + .1, y, cz - h2 + .1), (cx + h2 - .1, y + .3, cz + h2 - .1), STONE); y += .3
    r = h2 * .86; dome(m, (cx, y, cz), r, r * 1.15, 12, 5); y += r * 1.15
    m.cyl((cx, y - .1, cz), (cx, y + .7 * k, cz), .3 * k, 8, STONE); dome(m, (cx, y + .7 * k, cz), .36 * k, .4 * k, 8, 3)
    cross(m, (cx, y + 1.1 * k, cz), 1.3 * k)
    return y


def vault(m, x0, x1, z0, z1, y, rise, along='z', n=8, slot=1):
    """A barrel roof with its ends closed."""
    if along == 'z': c, r = (x0 + x1) / 2, (x1 - x0) / 2; P = lambda a, t: (c - r * math.cos(a), y + rise * math.sin(a), t); a0, a1 = z0, z1
    else: c, r = (z0 + z1) / 2, (z1 - z0) / 2; P = lambda a, t: (t, y + rise * math.sin(a), c + r * math.cos(a)); a0, a1 = x0, x1
    for k in range(n):
        a, b = math.pi * k / n, math.pi * (k + 1) / n
        q = [P(a, a1), P(b, a1), P(b, a0), P(a, a0)]
        q = q if np.cross(np.subtract(q[1], q[0]), np.subtract(q[2], q[0])) @ (np.mean(q, 0) - np.array([c, y - 9, q[0][2]] if along == 'z' else [q[0][0], y - 9, c])) > 0 else q[::-1]
        m.quad(q, CONCRETE, slot, [.75 if k == 0 else 1, 1, 1, .75 if k == 0 else 1])
        for t, s in ((a1, 1), (a0, -1)):
            mid = (c, y, t) if along == 'z' else (t, y, c)
            e = [mid, P(a, t), P(b, t)]; nn = np.array([0, 0, s] if along == 'z' else [s, 0, 0], float)
            m.quad(e if np.cross(np.subtract(e[1], e[0]), np.subtract(e[2], e[0])) @ nn > 0 else e[::-1], WALL, 0, 1.0, .5)


def curved_gable(f, u0, u1, v, rise, thick=.5):
    """The wavy top of a baroque front."""
    n = 18; c, h = (u0 + u1) / 2, (u1 - u0) / 2
    top = lambda u: v + rise * (.38 * max(0.0, 1 - (abs(u - c) / h) ** 2.6) + .62 * max(0.0, math.cos(min(1.0, abs(u - c) / (h * .52)) * math.pi / 2)) ** .8)
    U = [u0 + (u1 - u0) * k / n for k in range(n + 1)]
    for a, b in zip(U, U[1:]):
        for w, s in ((0, 1), (-thick, -1)):
            q = [f.p(a, v, w), f.p(b, v, w), f.p(b, top(b), w), f.p(a, top(a), w)]; f.m.quad(q if s > 0 else q[::-1], WALL, 0, 1.0, .9)
        o = .16
        f.m.quad([f.p(a, top(a) + .2, o), f.p(b, top(b) + .2, o), f.p(b, top(b) + .2, -thick - o), f.p(a, top(a) + .2, -thick - o)], STONE)
        f.m.quad([f.p(a, top(a) - .05, o), f.p(b, top(b) - .05, o), f.p(b, top(b) + .2, o), f.p(a, top(a) + .2, o)], STONE)
        f.m.quad([f.p(b, top(b) - .05, -thick - o), f.p(a, top(a) - .05, -thick - o), f.p(a, top(a) + .2, -thick - o), f.p(b, top(b) + .2, -thick - o)], STONE)
    return top(c)


def column(f, u, v0, v1, w, r):
    f.slab(u - r * 1.7, v0, u + r * 1.7, v0 + r * 1.6, 0, w + r * 1.7, STONE); f.slab(u - r * 1.6, v1 - r * 1.5, u + r * 1.6, v1, 0, w + r * 1.6, STONE)
    h = v1 - v0 - r * 3.1; a = f.p(u, v0 + r * 1.6, w)
    for t0, t1, r0, r1 in ((0, .12, 1.25, .95), (.12, .55, .95, 1.12), (.55, .62, 1.35, 1.35), (.62, 1, 1.0, .82)):      # turned, not straight
        f.m.cyl(a + UP * h * t0, a + UP * h * t1, r * r0, 8, STONE, 0, 1.0, False, r * r1)


def carving(f, u0, v0, u1, v1, w, step=.34):
    """Relief: rosettes and scrolls suggested with little stones, even on both sides."""
    r = f.m.r; c = (u0 + u1) / 2; nv = max(1, int((v1 - v0) / step)); nu = max(1, int((u1 - u0) / 2 / step))
    for i in range(nv):
        for k in range(nu):
            s = step * r.uniform(.28, .46); d = r.uniform(.05, .13); y = v0 + (i + .5) * (v1 - v0) / nv
            for g in (-1, 1): f.slab(c + g * (k + .5) * (u1 - u0) / 2 / nu - s / 2, y - s / 2, c + g * (k + .5) * (u1 - u0) / 2 / nu + s / 2, y + s / 2, w, w + d, STONE, 0, .92)


def portal(f, c, s=1.0):
    """The carved stone front: a door between columns, a choir window over it, a saint in a niche."""
    w, h = 2.7 * s, 3.5 * s; half = 3.55 * s; L1, L2 = 5.7 * s, 9.9 * s
    f.door(c, w, h, 0, .55, 'stone', True); t = h + w / 2 * .92
    f.slab(c - half, 0, c - w / 2 - .02, L1, 0, .1, STONE); f.slab(c + w / 2 + .02, 0, c + half, L1, 0, .1, STONE); f.slab(c - w / 2 - .02, t + .02, c + w / 2 + .02, L1, 0, .1, STONE)
    for g in (-1, 1):
        for q in (1.85, 3.05): f.slab(c + g * q * s - .34 * s, 0, c + g * q * s + .34 * s, 1.05 * s, 0, .62 * s, STONE); column(f, c + g * q * s, 1.05 * s, L1, .32 * s, .19 * s)
        x = c + g * 2.45 * s; carving(f, x - .3 * s, 1.2 * s, x + .3 * s, L1 - .2, .1, .3 * s)
    carving(f, c - 1.3 * s, t + .15, c + 1.3 * s, L1 - .1, .1, .3 * s)
    for a, b, o in ((0, .28, .62), (.28, .5, .5), (.5, .72, .78)): f.slab(c - half - o * .2, L1 + a * s, c + half + o * .2, L1 + b * s, 0, o * s, STONE)
    y = L1 + .72 * s; h2 = 2.65 * s
    arched_hole(f, c, 1.5 * s, y + .75 * s, 1.5 * s, .35, .2, glass=True)
    f.slab(c - h2, y, c - .97 * s, L2, 0, .08, STONE); f.slab(c + .97 * s, y, c + h2, L2, 0, .08, STONE)
    for g in (-1, 1):
        for q in (1.35, 2.25): column(f, c + g * q * s, y + .2, L2, .26 * s, .15 * s)
        x = c + g * 1.8 * s; carving(f, x - .22 * s, y + .4, x + .22 * s, L2 - .2, .08, .27 * s); pinnacle(f.m, f.p(c + g * 3.2 * s, y, .32 * s), .95 * s)
    for a, b, o in ((0, .22, .5), (.22, .5, .66)): f.slab(c - h2 - o * .2, L2 + a * s, c + h2 + o * .2, L2 + b * s, 0, o * s, STONE)
    y = L2 + .5 * s
    arched_hole(f, c, .95 * s, y + .3 * s, 1.0 * s, .3, .16)
    q = f.p(c, y + .3 * s, -.08); f.m.cyl(q, q + UP * 1.0 * s, .24 * s, 8, STONE, 0, 1, False, .15 * s); f.m.cyl(q + UP * 1.0 * s, q + UP * 1.3 * s, .12 * s, 7, STONE, 0, 1, True, .09 * s)
    for g in (-1, 1): pinnacle(f.m, f.p(c + g * 2.2 * s, y, .26 * s), .8 * s)
    return y + 2.0 * s


def big_dome(m, cx, cz, y, r, drum):
    n = 8; ring = [(cx + r * math.cos(math.tau * (k + .5) / n), cz + r * math.sin(math.tau * (k + .5) / n)) for k in range(n)]
    for k in range(n):
        a, b = ring[(k + 1) % n], ring[k]
        nr = np.array([math.cos(math.tau * (k + 1) / n), 0, math.sin(math.tau * (k + 1) / n)])
        wd = math.dist(a, b); f = Face(m, (a[0], y, a[1]), nr, wd)
        arched_hole(f, wd / 2, wd * .34, drum * .28, drum * .34, .25, .12, glass=True); f.wall(0, drum, WALL, 0, .95)
        f.slab(0, 0, .2, drum, 0, .12, STONE); f.slab(wd - .2, 0, wd, drum, 0, .12, STONE); f.cornice(drum - .3)
    y += drum; R = r * math.cos(math.pi / n) * 1.03; rise = R * 1.02
    dome(m, (cx, y, cz), R, rise, 24, 8)
    for k in range(n):                                          # stone ribs
        a = math.tau * (k + .5) / n
        P = [np.array([cx + math.cos(a) * R * math.cos(t) * 1.012, y + rise * math.sin(t) * 1.012, cz + math.sin(a) * R * math.cos(t) * 1.012]) for t in np.linspace(0, math.pi / 2 * .93, 8)]
        for p, q in zip(P, P[1:]): m.cyl(p, q, .13, 5, STONE, 0, 1, False)
    y += rise; m.cyl((cx, y - .25, cz), (cx, y + .1, cz), 1.05, 10, STONE)
    m.cyl((cx, y + .1, cz), (cx, y + 1.7, cz), .62, 8, IRON, 0, .4, False)
    for k in range(8): m.cyl((cx + .72 * math.cos(math.tau * k / 8), y + .1, cz + .72 * math.sin(math.tau * k / 8)), (cx + .72 * math.cos(math.tau * k / 8), y + 1.7, cz + .72 * math.sin(math.tau * k / 8)), .11, 6, STONE, 0, 1, False)
    m.cyl((cx, y + 1.7, cz), (cx, y + 1.95, cz), .98, 10, STONE); dome(m, (cx, y + 1.95, cz), .85, .9, 12, 4); cross(m, (cx, y + 2.8, cz), 1.6)


def low_wall(m, a, b, h=1.0, t=.36):
    a, b = np.array(a, float), np.array(b, float)
    lo, hi = np.minimum(a, b) - t / 2, np.maximum(a, b) + t / 2
    m.box((lo[0], 0, lo[1]), (hi[0], h, hi[1]), WALL, 0); m.box((lo[0] - .06, h, lo[1] - .06), (hi[0] + .06, h + .12, hi[1] + .06), STONE)


def pier(m, x, z, h=2.3, s=.62):
    m.box((x - s / 2, 0, z - s / 2), (x + s / 2, h, z + s / 2), WALL, 0); m.box((x - s / 2 - .1, h, z - s / 2 - .1), (x + s / 2 + .1, h + .18, z + s / 2 + .1), STONE); pinnacle(m, (x, h + .18, z), .8)


def parroquia(m, w, d):
    X, Z = w / 2, d / 2; zf = Z - 6.8; y = .3
    m.box((-X, -.4, -Z), (X, .12, Z), STONE, 1, 1, 'y-'); m.box((-11.6, .1, -Z + .6), (11.6, y, zf + 1.6), STONE, 1, 1, 'y-')
    front = Face(m, (-4.1, y, zf - .35), (0, 0, 1), 8.2)
    top = portal(front, 4.1, 1.0); front.wall(0, 13.0, WALL, 0, 1.0); curved_gable(front, 0, 8.2, 13.0, 2.7); cross(m, (0, y + 15.8, zf - .6), 1.5)
    for s in (-1, 1): tower(m, s * 6.75, zf - 2.75, 2.75, y, 12.6); m.shade_box(s * 6.75 - 2.75, s * 6.75 + 2.75, zf - 5.5, zf, 21.5, .1)
    z0 = -Z + 2.6; cz = z0 + 9.8; H = 10.4
    _, ri, ba, le = block(m, -5.7, 5.7, z0, zf - 5.4, y)
    for f in (ri, le):
        n = 5; b = f.w / n
        for k in range(n):
            u = b * (k + .5); zc = (zf - 5.4 - u) if f is ri else (z0 + u)
            if abs(zc - cz) > 5.6: arched_hole(f, u, 1.15, 5.4, 1.7, .3, glass=True)
        f.wall(0, H, WALL, 0, .95); f.cornice(H - .3)
        for k in range(n + 1):
            u = min(max(b * k, .5), f.w - .5); zc = (zf - 5.4 - u) if f is ri else (z0 + u)
            if abs(zc - cz) > 5.3:
                f.slab(u - .5, 0, u + .5, 7.6, 0, 1.25, WALL, 0)
                m.quad([f.p(u - .5, 7.6, 1.25), f.p(u + .5, 7.6, 1.25), f.p(u + .5, 9.0, 0), f.p(u - .5, 9.0, 0)], STONE, 0)
                for g, e in ((-.5, 0), (.5, 1)):
                    q = [f.p(u + g, 7.6, 1.25), f.p(u + g, 9.0, 0), f.p(u + g, 7.6, 0)]; m.quad(q if e == 0 else q[::-1], WALL, 0, 1, .5)
    arched_hole(ba, ba.w / 2, 1.4, 6, 1.4, .3, glass=True); ba.wall(0, H, WALL, 0, .95); ba.cornice(H - .3)
    vault(m, -5.7, 5.7, z0, zf - 5.3, y + H, 2.5); m.shade_box(-5.7, 5.7, z0, zf - 5, 12.2, .1)
    T = block(m, -10.6, 10.6, cz - 4.7, cz + 4.7, y)                                     # the transept
    for i, f in enumerate(T):
        if i in (1, 3): arched_hole(f, f.w / 2, 1.7, 5.2, 1.7, .3, .2, glass=True); quoins(f, H)
        if i in (1, 3): f.door(f.w / 2, 1.5, 2.6, 0, .3, 'stone', True)
        f.wall(0, H, WALL, 0, .95); f.cornice(H - .3)
    vault(m, -10.6, 10.6, cz - 4.7, cz + 4.7, y + H, 2.5, 'x'); m.shade_box(-10.6, 10.6, cz - 4.7, cz + 4.7, 12.0, .1)
    big_dome(m, 0, cz, y + H + 1.7, 4.75, 3.0); m.shade_box(-4, 4, cz - 4, cz + 4, 18.2, .1)
    e = .35                                                                             # the atrium: a low wall with piers and an open gate
    for s in (-1, 1):
        low_wall(m, (s * (X - e), -Z + e), (s * (X - e), Z - e)); low_wall(m, (s * 3.2, Z - e), (s * (X - e), Z - e)); pier(m, s * 3.2, Z - e, 2.6, .7); pier(m, s * (X - e), Z - e); pier(m, s * (X - e) * .55, Z - e, 1.5, .5)
        for k in range(3): front.bush((s * (X - 1.6), .5, Z - 2 - k * 1.9), .7, 60, .45, (1, .8, 1), .13)
    low_wall(m, (-X + e, -Z + e), (X - e, -Z + e), 1.6)
    m.box((-1.1, .1, zf + 3.1), (1.1, .5, zf + 5.3), STONE, 1); m.box((-.6, .5, zf + 3.6), (.6, 1.1, zf + 4.8), STONE); m.cyl((0, 1.1, zf + 4.2), (0, 3.2, zf + 4.2), .16, 8, STONE); m.box((-.75, 2.6, zf + 4.07), (.75, 2.86, zf + 4.33), STONE)


def capilla(m, w, d):
    X, Z = w / 2, d / 2; zf = Z - .9; y = .15
    m.box((-X, -.4, -Z), (X, .15, Z), STONE, 1, 1, 'y-')
    f, ri, ba, le = block(m, -4.1, 4.1, -Z + .4, zf, y); H = 7.0
    f.door(4.1, 1.9, 2.6, 0, .4, 'stone', True); arched_hole(f, 4.1, 1.15, 4.7, .75, .3, .16, glass=True)
    for g in (-1, 1): column(f, 4.1 + g * 1.65, 0, 4.0, .22, .16); pinnacle(m, f.p(4.1 + g * 1.65, 4.32, .22), .7)
    f.slab(2.1, 4.0, 6.1, 4.3, 0, .5, STONE); quoins(f, 7.4); f.wall(0, 7.4, WALL, 0, 1); f.cornice(7.1)
    g = Face(m, (-2.3, y + 7.4, zf), (0, 0, 1), 4.6); bk = Face(m, (2.3, y + 7.4, zf - .8), (0, 0, -1), 4.6)      # the bell gable: open arches seen from both sides
    for q in (g, bk):
        for u in (1.25, 3.35): arched_hole(q, u, 1.05, .5, .95, .38, .12, bell=True)
        q.wall(0, 2.7, WALL, 0, 1); q.cornice(2.55, .8)
    for s, n in ((-2.3, -1), (2.3, 1)): Face(m, (s, y + 7.4, zf if n > 0 else zf - .8), (n, 0, 0), .8).wall(0, 2.7)
    for s in (-1, 1): curved_gable(Face(m, (-4.1 if s < 0 else 2.3, y + 7.4, zf), (0, 0, 1), 1.8), 0, 1.8, 0, .9, .8)
    g2 = Face(m, (-1.2, y + 10.35, zf), (0, 0, 1), 2.4); arched_hole(g2, 1.2, .85, .3, .7, .38, .12, bell=True); g2.wall(0, 1.9); Face(m, (1.2, y + 10.35, zf - .8), (0, 0, -1), 2.4).wall(0, 1.9)
    for s, n in ((-1.2, -1), (1.2, 1)): Face(m, (s, y + 10.35, zf if n > 0 else zf - .8), (n, 0, 0), .8).wall(0, 1.9)
    m.box((-1.45, y + 12.25, zf - 1.0), (1.45, y + 12.45, zf + .2), STONE); cross(m, (0, y + 12.45, zf - .4), 1.3)
    for s in (-1, 1): pinnacle(m, (s * 1.85, y + 10.4, zf - .4), .9)
    for q in (ri, le):
        for u in (q.w * .3, q.w * .72): arched_hole(q, u, .8, 3.8, 1.0, .3, .12, glass=True)
        q.wall(0, H, WALL, 0, .95); q.cornice(H - .3, .8)
        for u in (.5, q.w * .5, q.w - .5): q.slab(u - .4, 0, u + .4, 5.2, 0, .8, WALL, 0)
    ba.wall(0, H, WALL, 0, .95); vault(m, -4.1, 4.1, -Z + .4, zf - .1, y + H, 1.7); big = -Z + 3.9
    n = 8; r = 2.7; dome_y = y + H + .9
    for k in range(n):
        a = math.tau * (k + 1) / n; wd = 2 * r * math.sin(math.pi / n); nr = np.array([math.cos(a), 0, math.sin(a)]); ap = r * math.cos(math.pi / n)
        t = np.cross(UP, nr); q = Face(m, np.array([0, dome_y, big]) + nr * ap - t * wd / 2, nr, wd); q.window(wd / 2, .5, .6, .7, .2); q.wall(0, 1.7); q.cornice(1.45, .8)
    dome(m, (0, dome_y + 1.7, big), r * .96, r * .98, 16, 6); m.cyl((0, dome_y + 1.6 + r, big), (0, dome_y + 2.4 + r, big), .35, 8, STONE); cross(m, (0, dome_y + 2.4 + r, big), 1.1)
    m.shade_box(-4.1, 4.1, -Z + .4, zf, 8.2, .1); m.shade_box(-2.2, 2.2, zf - .9, zf + .1, 12, .1); m.shade_box(-2.3, 2.3, big - 2.3, big + 2.3, 12, .1)
    a0, a1, b0, b1 = 4.95, X - .5, -Z + .8, 3.4; hf = 3.1                                # the priest's house, with a tiled roof
    F = block(m, a0, a1, b0, b1, y); F[0].door(1.6, 1.1, 2.2, trim='paint'); F[0].window(4.2, 1.0, 1.1, 1.3, trim='paint', bars=True); F[1].window(F[1].w / 2, 1.0, 1.0, 1.2, trim='paint', bars=True)
    for q in F: q.wall(0, hf, WALL, 0, .9)
    tile_roof(m, a0, a1, b0, b1, y + hf, .42, .45); m.shade_box(a0, a1, b0, b1, hf + 1, .1)
    q = Face(m, (-X + .4, y, 4.6), (0, 0, 1), X - 4.5); arched_hole(q, q.w * .5, 1.7, 0, 1.7, .4, .16); q.wall(0, 3.2); q.cornice(3.2, .7)      # the garden wall
    b = Face(m, (-4.1, y, 4.2), (0, 0, -1), X - 4.5); b.wall(0, 3.2); m.quad([(-X + .4, y + 3.2, 4.6), (-4.1, y + 3.2, 4.6), (-4.1, y + 3.2, 4.2), (-X + .4, y + 3.2, 4.2)], STONE)
    Face(m, (-X + .4, y, 4.2), (-1, 0, 0), .4).wall(0, 3.2); q.bougainvillea(q.w * .16, 0, 3.1, n=260); m.shade_box(-X + .4, -4.1, 4.15, 4.65, 3.2, .02)
    low_wall(m, (-X + .3, -Z + .3), (-X + .3, 4.2), 1.6); low_wall(m, (-X + .3, -Z + .3), (-4.3, -Z + .3), 1.6)


def palacio(m, w, d):
    h = 9.4; colonial(m, w, h, d, floors=2, corner=False, arcade='portal', shop=0, stone=True, r=m.r)
    z = d / 2; f, ri, ba, le = block(m, -2.6, 2.6, z - 3.0, z, h - .1)
    for q in (f, ri, ba, le):
        q.wall(0, 3.4, WALL, 0, 1); quoins(q, 3.4); q.cornice(3.2)
    c = f.p(2.6, 1.75, .02); m.cyl(c, c + f.nrm * .16, 1.12, 24, STONE); m.cyl(c + f.nrm * .14, c + f.nrm * .2, .96, 24, WALL, 2)          # the clock
    for k in range(12):
        a = math.tau * k / 12; p = c + f.nrm * .21 + (f.t * math.sin(a) + UP * math.cos(a)) * .8; m.box(p - .045, p + .045, IRON)
    for a, L in ((math.tau * .84, .5), (math.tau * .17, .72)):
        e = c + f.nrm * .23; m.cyl(e, e + (f.t * math.sin(a) + UP * math.cos(a)) * L, .035, 4, IRON)
    g = Face(m, (-1.5, h + 3.4, z - 1.0), (0, 0, 1), 3.0); b = Face(m, (1.5, h + 3.4, z - 1.9), (0, 0, -1), 3.0)
    for q in (g, b): arched_hole(q, 1.5, 1.25, .35, 1.2, .43, .14, bell=True); q.wall(0, 2.7)
    for s, n in ((-1.5, -1), (1.5, 1)): Face(m, (s, h + 3.4, z - 1.0 if n > 0 else z - 1.9), (n, 0, 0), .9).wall(0, 2.7)
    curved_gable(Face(m, (-1.5, h + 6.1, z - 1.0), (0, 0, 1), 3.0), 0, 3.0, 0, 1.0, .9)
    for s in (-1, 1): pinnacle(m, (s * 2.1, h + 3.3, z - 1.4), 1.2); pinnacle(m, (s * (w / 2 - .5), h, z - .4), 1.2)
    m.cyl((0, h + 7.2, z - 1.45), (0, h + 11.5, z - 1.45), .05, 6, IRON)
    m.shade_box(-2.6, 2.6, z - 3, z, h + 3.3, .05); m.shade_box(-1.5, 1.5, z - 1.9, z - 1, h + 6.6, .05)


def quiosco(m, w, d):
    """The bandstand of the square: eight sides, a stone base with steps, thin columns, an iron railing, a tiled roof."""
    n, R, H, T0, T1 = 8, 4.2, 1.35, 4.75, 5.05
    ring = lambda r, y, off=.5: [np.array([r * math.cos(math.tau * (k + off) / n), y, r * math.sin(math.tau * (k + off) / n)]) for k in range(n)]

    def band(r0, y0, r1, y1, mat, slot=0, ao=1.0, under=False):
        A, B = ring(r0, y0), ring(r1, y1)
        for k in range(n):
            j = (k + 1) % n; q = [A[j], A[k], B[k], B[j]]; m.quad(q[::-1] if under else q, mat, slot, ao, .3)

    def lid(r, y, mat, slot=0, ao=1.0, under=False):
        A = ring(r, y)
        for k in range(1, n - 1): m.quad([A[0], A[k], A[k + 1]] if under else [A[0], A[k + 1], A[k]], mat, slot, ao, .3)

    band(R + .12, -1.6, R + .12, .3, STONE, 1); band(R + .12, .3, R, .3, STONE); band(R, .3, R, H - .2, WALL, 0)
    band(R, H - .2, R + .14, H - .2, STONE, under=True); band(R + .14, H - .2, R + .14, H, STONE); lid(R + .14, H, STONE, 1)
    for k in range(5): m.box((-1.15, -1.6, R * .9), (1.15, H - (k + 1) * H / 6, R * .92 + .34 * (k + 1)), STONE, 0, 1.0, 'y-')      # the steps, towards +z
    for s_ in (-1, 1): m.box((s_ * 1.3 - .16, -1.6, R * .9), (s_ * 1.3 + .16, H * .62, R * .92 + 1.75), WALL, 0); m.box((s_ * 1.3 - .2, H * .62, R * .9), (s_ * 1.3 + .2, H * .62 + .1, R * .92 + 1.8), STONE)
    P = ring(R - .28, H)
    for k in range(n):
        a = P[k]; h = T0 - H
        m.cyl(a, a + UP * .5, .15, 8, STONE, 0, 1, False, .12); m.cyl(a + UP * .5, a + UP * (h - .35), .062, 8, TRIM, 2, 1, False, .05); m.cyl(a + UP * (h - .35), a + UP * h, .06, 8, TRIM, 2, 1, False, .17)
        b = P[(k + 1) % n]; mid = (a + b) / 2; nr = np.array([mid[0], 0, mid[2]]); nr /= np.linalg.norm(nr); wd = float(np.linalg.norm(b - a))
        f = Face(m, b, nr, wd)                                            # from b to a: its u axis runs that way
        if k != 1: f.railing(.12, wd - .12, .06, 1.0, .02, .16)
        for i in range(7):                                                # iron lace under the eaves
            u0, u1 = wd * i / 7, wd * (i + 1) / 7; dip = lambda u: .62 * (abs(u / wd - .5) * 2) ** 2.2 + .1
            q = [f.p(u0, h - dip(u0)), f.p(u1, h - dip(u1)), f.p(u1, h), f.p(u0, h)]; m.quad(q, TRIM, 2, 1, .2); m.quad(q[::-1], TRIM, 2, .8, .2)
    band(R + .5, T0, R - .4, T0, TRIM, 2, .7, True); lid(R - .4, T0 + .02, WOOD, 2, .55, True); band(R + .5, T0, R + .5, T0 + .2, TRIM, 2)

    def tiled(prof):                                                      # a roof in rings, tiles running up it
        v = 0.0
        for (r0, y0), (r1, y1) in zip(prof, prof[1:]):
            A, B = ring(r0, y0), ring(r1, y1); L = math.hypot(r0 - r1, y1 - y0)
            for k in range(n):
                j = (k + 1) % n; h0, h1 = np.linalg.norm(A[j] - A[k]) / 2, np.linalg.norm(B[j] - B[k]) / 2
                m.quad([A[j], A[k], B[k], B[j]], WALL, TILE, 1.0, .3, [(-h0, v), (h0, v), (h1, v + L), (-h1, v + L)])
            for a, b in zip(A, B): m.cyl(a, b, .055, 5, STONE, 0, 1, False)
            v += L
    y = T0 + .2; tiled([(R + .52, y), (3.3, y + .55), (2.2, y + 1.25), (1.35, y + 2.1)])
    band(1.2, y + 2.0, 1.2, y + 2.6, TRIM, 2); band(1.2, y + 2.6, 1.5, y + 2.6, TRIM, 2, .7, True); band(1.5, y + 2.6, 1.5, y + 2.7, TRIM, 2)
    tiled([(1.5, y + 2.7), (1.05, y + 3.15), (.5, y + 3.6), (.1, y + 3.95)])
    m.cyl((0, y + 3.9, 0), (0, y + 4.7, 0), .05, 6, IRON); m.cyl((0, y + 4.15, 0), (0, y + 4.35, 0), .14, 8, IRON, 1, 1, True, .1)
    for k in range(4): a = math.tau * (k + .5) / 4; m.cyl((1.4 * math.cos(a), H + 1.9, 1.4 * math.sin(a)), (1.4 * math.cos(a), H + 2.15, 1.4 * math.sin(a)), .09, 6, LAMP, 0, 1, True); m.cyl((1.4 * math.cos(a), H + 2.15, 1.4 * math.sin(a)), (1.4 * math.cos(a), T0, 1.4 * math.sin(a)), .015, 4, IRON)
    m.shade_box(-3.6, 3.6, -3.6, 3.6, H, .1); m.shadows.append([-3.7, y + .5, -3.7, 3.7, 3.7])


BIG = {   # library model whose place it takes: (function, name, wall colour, seed 0..1)
    'couvent_des_recollets_nivelles_belgium_3ae372': (parroquia, 'parroquia', '#ecb14b', .62),
    'low_poly_portuguese_chapel_657c8a': (capilla, 'capilla', '#f1ebdd', .18),
    'crown_court_old_city_hall_in_lublin_old_276d96': (palacio, 'palacio', '#e9b878', .44),
    'low_poly_portuguese_palace_135116': (palacio, 'palacio_viejo', '#d9705a', .71),
    'gazebo_341f8e': (quiosco, 'quiosco', '#e7dfcd', .37),
}

if __name__ == '__main__':
    lib = {os.path.basename(e['path']).rsplit('.', 1)[0]: e for e in json.load(open(os.path.join(ROOT, 'assets', 'models', 'buildings', 'library.json')))['models']}
    J = json.load(open(os.path.join(OUT, 'casas.json')))
    for key, (fn, name, color, seed) in BIG.items():
        w, _, d = lib[key]['size']; m = Mesh(len(key) * 31); fn(m, w, d)
        m.C = [(c[0], 4 / 7.0, c[2], c[3]) if c[0] == WALL / 15.0 and c[1] == 0 else c for c in m.C]      # slot 4: well-kept plaster
        lo, hi, t = m.save(os.path.join(OUT, name + '.glb'))
        rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
        if name == 'quiosco': w = d = 5.7                              # the square of stone under it, inside the eight sides
        J['houses'][key] = [dict(path=f'res://assets/models/casas/{name}.glb', style='plaza', size=[round(w, 3), round(float(hi[1]), 3), round(d, 3)], tris=t, shadows=m.shadows, look=[round(v, 3) for v in rgb] + [seed])]
        print(name, t, 'triangles', [round(float(v), 1) for v in lo], [round(float(v), 1) for v in hi], 'place', [round(w, 1), round(d, 1)])
    json.dump(J, open(os.path.join(OUT, 'casas.json'), 'w'), separators=(',', ':'))
