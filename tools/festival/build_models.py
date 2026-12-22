"""The game's own models: the Festival Horizonte (arch, stage, ferris wheel, tents, food trucks, workshop,
bleachers, balloons, flags), the big letters of the towns and the barriers at the closed roads.
Run with Blender's Python:  python build_models.py [name ...]   -> assets/models/festival/*.glb"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
OUT = os.path.join(ROOT, 'assets', 'models', 'festival')
os.makedirs(OUT, exist_ok=True)
R = random.Random(7)
T = lambda x, y, z: Matrix.Translation(Vector((x, y, z)))
RY = lambda a: Matrix.Rotation(a, 4, 'Y')
WARM = '#ffd49a'


def scallops(k, a, b, drop, color, n, out):
    """A strip of cloth with a scalloped edge hanging from a to b."""
    a, b = Vector(a), Vector(b)
    for i in range(n):
        p, q = a.lerp(b, i / n), a.lerp(b, (i + 1) / n)
        rows = [[p.lerp(q, t) for t in (0, .25, .5, .75, 1)]]
        rows.append([p.lerp(q, t) + Vector((0, -drop * (0.55 + 0.45 * math.sin(math.pi * t)), 0)) + Vector(out) * 0.02 for t in (0, .25, .5, .75, 1)])
        k.sheet('cloth', rows, color[i % len(color)] if isinstance(color, list) else color, smooth=False)


def arch():
    k = Kit()
    W, H = 15.0, 8.2                                       # the road passes between the towers
    for s in (-1, 1):
        x = s * W / 2
        k.box('concrete', (x, 0.35, 0), (2.2, 0.7, 2.2), '#a7a39b', r=0.06)
        for a in (-0.5, 0.5):
            for b in (-0.5, 0.5):
                k.tube('solid', (x + a, 0.7, b), (x + a, H + 1.2, b), 0.05, STEEL, 0.9, 6)
        k.truss((x, 0.7, 0), (x, H + 1.2, 0), 1.0, bay=1.1)
        # tall cloth banners on both faces of the towers
        for z, f in ((0.62, 1), (-0.62, -1)):
            cols = [ORANGE, PINK] if s < 0 else [TEAL, PURPLE]
            rows = []
            for i in range(13):
                y = 1.0 + (H - 1.4) * i / 12
                rows.append([(x + (t - 0.5) * 1.15, y, z + f * 0.05 * math.sin(i * 0.9 + t * 3)) for t in (0, .33, .66, 1)])
            k.sheet('cloth', rows, lambda v, c=cols, H=H: c[0] if v.y < 1.0 + (H - 1.4) * 0.5 else c[1])
        k.tube('solid', (x, H + 1.2, 0), (x, H + 4.2, 0), 0.045, WHITE, 0.3, 6)
        rows = [[(x + s * 0.05 + u * 1.7, H + 4.1 - v * 1.0 + 0.08 * math.sin(u * 5), 0.16 * math.sin(u * 6) * u) for u in (0, .2, .4, .6, .8, 1)] for v in (0, .5, 1)]
        k.sheet('cloth', rows, YELLOW)
        # side fences with printed cloth
        for i in range(3):
            x0 = x + s * (1.3 + i * 2.6); x1 = x0 + s * 2.5
            for xx in (x0, x1): k.tube('solid', (xx, 0, 0), (xx, 1.5, 0), 0.04, STEEL, 0.9, 6)
            k.tube('solid', (x0, 1.45, 0), (x1, 1.45, 0), 0.03, STEEL, 0.9, 6)
            k.sheet('cloth', [[(x0 + (x1 - x0) * t, y, 0.03) for t in (0, .5, 1)] for y in (0.12, 1.4)], PARTY[(i + (s > 0) * 2) % 5])
    # the curved truss on top
    pts = [Vector((-W / 2 + W * i / 10, H + 0.6 + 1.7 * math.sin(math.pi * i / 10), 0)) for i in range(11)]
    for a, b in zip(pts, pts[1:]): k.truss(a, b, 0.8, bay=0.9, up=(0, 0, 1))
    k.bulbs([p + Vector((0, 0.5, z)) for p in [pts[0].lerp(pts[-1], 0)] * 0 for z in (0.45,)])
    dense = [Vector((-W / 2 + W * i / 34, H + 1.1 + 1.7 * math.sin(math.pi * i / 34), 0)) for i in range(35)]
    k.bulbs([p + Vector((0, 0, 0.46)) for p in dense], 0.085, WARM)
    k.bulbs([p + Vector((0, 0, -0.46)) for p in dense], 0.085, WARM)
    # the sign: a long dark panel with the name in light, the sun above it, on both faces
    for f in (1, -1):
        m = T(0, 0, 0) @ (RY(0) if f > 0 else RY(math.pi))
        k.box('solid', (0, H + 0.35, 0.52), (11.6, 1.85, 0.12), '#1c1430', 0.1, r=0.05, m=m)
        for y in (H - 0.5, H + 1.2): k.box('light', (0, y, 0.6), (11.5, 0.06, 0.05), PINK, 0.0, m=m)
        k.text('light', 'FESTIVAL HORIZONTE', 1.55, 0.1, '#fff1d6', m=m @ T(0, H - 0.15, 0.62))
        k.sun((0, H + 1.55, 0.56), 1.7, 0.14, m=m, mat='solid')
    k.export('festival_arch', OUT)


def stage():
    k = Kit()
    W, D, P = 26.0, 13.0, 1.5
    k.box('solid', (0, P - 0.09, 0), (W, 0.18, D), '#26272b', 0.0)
    for i in range(14):                                    # skirt in panels
        x = -W / 2 + W * (i + 0.5) / 14
        k.box('solid', (x, (P - 0.18) / 2, D / 2 - 0.04), (W / 14 - 0.04, P - 0.18, 0.05), '#131317')
        k.sheet('cloth', [[(x - W / 28 + 0.1, 0.3, D / 2 + 0.01), (x + W / 28 - 0.1, 0.3, D / 2 + 0.01)], [(x - W / 28 + 0.1, 1.15, D / 2 + 0.01), (x + W / 28 - 0.1, 1.15, D / 2 + 0.01)]], PARTY[i % 5])
    for s in (-1, 1):                                      # stairs at the sides
        for i in range(6): k.box('solid', (s * (W / 2 + 0.16 + 0.3 * (5 - i)), 0.125 + 0.125 * i, -3), (0.32, 0.25 * (i + 1), 1.8), '#3a3b40')
    # roof: a barrel vault of cloth on three curved trusses
    rx, ry, base = W / 2 + 1.6, 7.4, 5.2
    def vault(t, z, rr=0.0): return Vector((-(rx + rr) * math.cos(t), base + (ry + rr) * math.sin(t), z))
    N = 18
    for z in (D / 2 + 1.6, 0.2, -D / 2 - 0.4):
        pts = [vault(math.pi * i / N, z) for i in range(N + 1)]
        for a, b in zip(pts, pts[1:]): k.truss(a, b, 0.7, bay=1.2, up=(0, 0, 1), r=0.045)
        for s in (0, N): k.truss((pts[s].x, 0, z), pts[s], 0.8, bay=1.1, r=0.05); k.box('concrete', (pts[s].x, 0.25, z), (1.8, 0.5, 1.8), '#8f8c86', r=0.05)
    cols = [PURPLE, '#a2329e', PINK, '#fb4a52', ORANGE, '#ff8a22', YELLOW, '#ff8a22', ORANGE, '#fb4a52', PINK, '#a2329e', PURPLE]
    for c in range(13):
        t0, t1 = math.pi * c / 13, math.pi * (c + 1) / 13
        rows = [[vault(t0 + (t1 - t0) * j / 3, D / 2 + 2.6 - (D + 3.6) * i / 8, 0.42 + 0.10 * math.sin(math.pi * i / 4)) for j in range(4)] for i in range(9)]
        k.sheet('cloth', rows, cols[c])
    edge = [vault(math.pi * i / 60, D / 2 + 2.62, 0.45) for i in range(61)]
    k.bulbs(edge, 0.11, WARM)
    # sun above the front
    k.sun((0, base + ry - 0.6, D / 2 + 2.7), 2.6, 0.2, mat='light')
    # screens
    k.box('solid', (0, P + 4.0, -D / 2 + 0.7), (15.4, 7.4, 0.4), '#0c0c10', 0.2)
    k.sheet('screen', [[(-7.5, P + 0.5, -D / 2 + 0.92), (7.5, P + 0.5, -D / 2 + 0.92)], [(-7.5, P + 7.5, -D / 2 + 0.92), (7.5, P + 7.5, -D / 2 + 0.92)]], WHITE)
    for s in (-1, 1):
        k.box('solid', (s * 10.3, P + 3.2, -D / 2 + 1.6), (3.2, 5.8, 0.35), '#0c0c10', 0.2)
        k.sheet('screen', [[(s * 10.3 - 1.45, P + 0.45, -D / 2 + 1.8), (s * 10.3 + 1.45, P + 0.45, -D / 2 + 1.8)], [(s * 10.3 - 1.45, P + 5.95, -D / 2 + 1.8), (s * 10.3 + 1.45, P + 5.95, -D / 2 + 1.8)]], WHITE)
        # line arrays: a J of speaker boxes hanging from the roof
        y, z, a = 10.0, D / 2 + 1.2, -0.02
        k.tube('solid', (s * 11.2, 11.6, z - 0.1), (s * 11.2, 10.1, z - 0.1), 0.05, STEEL, 0.9)
        for i in range(10):
            M = T(s * 11.2, y, z) @ Matrix.Rotation(a, 4, 'X')
            k.box('solid', (0, -0.17, 0), (1.3, 0.33, 0.6), '#1b1c20', 0.1, r=0.04, m=M)
            k.box('solid', (0, -0.17, 0.305), (1.18, 0.24, 0.02), '#0b0b0d', 0.3, m=M)
            y -= 0.35 * math.cos(a); z -= 0.35 * math.sin(-a) * 0.6; a += 0.045
        for i in range(4):                                 # subs on the ground
            for j in range(2):
                k.box('solid', (s * (6.2 + i * 1.35), 0.42 + 0.8 * j, D / 2 + 1.0), (1.28, 0.76, 0.95), '#1d1e22', 0.05, r=0.04)
                k.lathe('solid', [(0.0, -0.05), (0.2, -0.04), (0.27, 0.0)], '#050506', 12, m=T(s * (6.2 + i * 1.35), 0.42 + 0.8 * j, D / 2 + 1.49) @ Matrix.Rotation(math.pi / 2, 4, 'X'))
        for i in range(2):                                 # stage monitors
            k.box('solid', (s * (2.5 + i * 3), P + 0.22, D / 2 - 0.7), (0.8, 0.42, 0.5), '#18191c', 0.05, r=0.06)
    # DJ booth with its own screen, drums risers
    k.box('solid', (0, P + 0.55, 0.6), (5.2, 1.1, 1.2), '#141418', 0.1, r=0.05)
    k.sheet('screen', [[(-2.5, P + 0.08, 1.22), (2.5, P + 0.08, 1.22)], [(-2.5, P + 1.02, 1.22), (2.5, P + 1.02, 1.22)]], WHITE)
    for x in (-1.5, -0.5, 0.5, 1.5): k.box('solid', (x, P + 1.16, 0.6), (0.8, 0.12, 0.6), '#2c2d33', 0.4, r=0.02)
    # moving heads on the trusses (their beams are made in the game: KitFx)
    for z in (D / 2 + 1.5, 0.2):
        for i in range(8):
            t = math.pi * (0.2 + 0.6 * i / 7); p = vault(t, z, -0.55)
            k.box('solid', (p.x, p.y, p.z), (0.42, 0.3, 0.42), '#101014', 0.2, r=0.04)
            k.box('light', (p.x, p.y - 0.2, p.z + 0.05), (0.22, 0.08, 0.22), PARTY[i % 5], 0.25 * (i % 4))
    # crowd barrier in front
    for i in range(12):
        x = -14.3 + 2.6 * i
        fence_panel(k, T(x, 0, D / 2 + 4.2))
    k.export('festival_stage', OUT)


def fence_panel(k, m, L=2.5):
    for x in (-L / 2, L / 2):
        k.tube('solid', (x, 0.0, 0), (x, 1.1, 0), 0.025, STEEL, 0.85, 6, m=m)
        k.tube('solid', (x, 0.02, -0.3), (x, 0.02, 0.3), 0.025, STEEL, 0.85, 6, m=m)
    for y in (0.18, 1.1): k.tube('solid', (-L / 2, y, 0), (L / 2, y, 0), 0.025, STEEL, 0.85, 6, m=m)
    for i in range(1, 14): k.tube('solid', (-L / 2 + L * i / 14, 0.18, 0), (-L / 2 + L * i / 14, 1.1, 0), 0.009, STEEL, 0.85, 4, m=m)


def fence():
    k = Kit(); fence_panel(k, T(0, 0, 0)); k.export('fence', OUT)


def wheel():
    """Ferris wheel: the frame, the wheel (origin at its hub, turns around z) and one gondola (hangs from its origin)."""
    HUB, RAD, N = 15.6, 13.2, 16
    k = Kit()
    for z in (-2.6, 2.6):
        for s in (-1, 1): k.truss((s * 7.2, 0.4, z * 1.35), (0, HUB, z * 0.62), 0.75, color='#f4f1ea', metal=0.3, bay=1.0, r=0.06)
        k.truss((-3.9, 7.4, z * 1.0), (3.9, 7.4, z * 1.0), 0.55, color='#f4f1ea', metal=0.3, r=0.045)
        for s in (-1, 1): k.box('concrete', (s * 7.2, 0.25, z * 1.35), (2.2, 0.5, 2.2), '#99958d', r=0.06)
    k.tube('solid', (0, HUB, -2.4), (0, HUB, 2.4), 0.34, '#3b3d42', 0.8, 14, caps=True)
    k.box('solid', (0, 0.45, 0), (9.5, 0.9, 5.2), '#d8d4ca', 0.0, r=0.05)       # boarding deck
    k.box('solid', (0, 0.92, 0), (9.4, 0.05, 5.1), '#5a4632')
    for i in range(4): k.box('solid', (5.0 + 0.35 * i, 0.4 - 0.1 * i, 0), (0.36, 0.8 - 0.2 * i, 2.4), '#8a8d92', 0.3)
    k.box('solid', (-6.4, 1.3, 3.4), (1.8, 2.6, 1.6), PINK, r=0.08); k.box('solid', (-6.4, 2.7, 3.4), (2.2, 0.22, 2.0), YELLOW, r=0.05)
    k.box('light', (-6.4, 1.75, 4.21), (1.1, 0.7, 0.03), WARM, 0.0)
    k.text('light', 'TAQUILLA', 0.4, 0.05, '#fff4dc', m=T(-6.4, 2.95, 3.6))
    k.export('wheel_frame', OUT)
    k = Kit()
    for z in (-1.15, 1.15):
        for rr, th in ((RAD, 0.085), (RAD - 1.7, 0.06)):
            pts = [Vector((rr * math.cos(math.tau * i / 48), rr * math.sin(math.tau * i / 48), z)) for i in range(49)]
            k.path('solid', pts, th, WHITE, 0.2, 6)
        for i in range(N * 2):
            t = math.tau * i / (N * 2); d = Vector((math.cos(t), math.sin(t), 0)); u = math.tau * (i + 1) / (N * 2); e = Vector((math.cos(u), math.sin(u), 0))
            a, b = (RAD - 1.7, RAD) if i % 2 else (RAD, RAD - 1.7)
            k.tube('solid', d * a + Vector((0, 0, z)), e * b + Vector((0, 0, z)), 0.04, WHITE, 0.2, 5)
        for i in range(N):
            t = math.tau * i / N; d = Vector((math.cos(t), math.sin(t), 0))
            k.tube('solid', d * 0.8 + Vector((0, 0, z)), d * RAD + Vector((0, 0, z)), 0.045, PARTY[i % 5], 0.2, 6)
            # lights along the spokes, in five colours, and around the rim
            sg = 1 if z > 0 else -1
            k.bulbs([d * (2.4 + 1.25 * j) + Vector((0, 0, z + sg * 0.09)) for j in range(9)], 0.075, PARTY[i % 5])
        k.lathe('solid', [(0.0, 0.12), (1.0, 0.1), (1.15, 0.0), (1.15, -0.15)], ORANGE, 24, m=T(0, 0, z) @ Matrix.Rotation(math.pi / 2 * (1 if z > 0 else -1), 4, 'X'))
        sg = 1 if z > 0 else -1
        k.bulbs([Vector((RAD * math.cos(math.tau * i / 96), RAD * math.sin(math.tau * i / 96), z + sg * 0.12)) for i in range(96)], 0.085, WARM)
    for i in range(N):
        t = math.tau * i / N; d = Vector((math.cos(t), math.sin(t), 0))
        k.tube('solid', d * RAD + Vector((0, 0, -1.15)), d * RAD + Vector((0, 0, 1.15)), 0.05, STEEL, 0.8, 6)
        k.tube('solid', d * (RAD - 1.7) + Vector((0, 0, -1.15)), d * (RAD - 1.7) + Vector((0, 0, 1.15)), 0.035, STEEL, 0.8, 5)
    k.export('wheel', OUT, floor=False)
    k = Kit()                                              # gondola: a round cabin with a roof, hanging 2.4 m
    k.lathe('solid', [(0.02, -2.25), (0.62, -2.22), (0.86, -2.0), (0.92, -1.35)], WHITE, 16)
    k.lathe('solid', [(0.93, -1.36), (0.95, -1.30), (0.93, -1.24)], '#33353b', 16, metal=0.6)
    k.lathe('solid', [(0.9, -1.6), (0.86, -1.99), (0.02, -2.1)], '#8b8478', 16)
    k.lathe('solid', [(1.02, -0.42), (0.98, -0.36), (0.55, -0.12), (0.03, -0.02)], WHITE, 16)
    k.lathe('solid', [(0.03, -0.13), (0.98, -0.42)], '#cfcabd', 16)
    for i in range(4):
        t = math.tau * (i + 0.5) / 4; c, s = math.cos(t) * 0.9, math.sin(t) * 0.9
        k.tube('solid', (c, -1.3, s), (c, -0.4, s), 0.025, '#33353b', 0.6, 6)
    for s in (-1, 1): k.box('solid', (s * 0.5, -1.62, 0), (0.42, 0.08, 1.15), '#6d4a2e')
    k.tube('solid', (0, -0.05, 0), (0, 0.0, 0), 0.06, STEEL, 0.9)
    k.bulbs([(math.cos(math.tau * i / 10) * 1.0, -0.44, math.sin(math.tau * i / 10) * 1.0) for i in range(10)], 0.045, WARM, 0.0)
    k.export('gondola', OUT, floor=False)


def tent(name, label, cols, goods):
    """A market tent: a concave roof in stripes, scalloped edges, bulbs, a counter full of what it sells."""
    k = Kit()
    A, E, H = 2.4, 2.35, 4.1                               # half side, eaves, tip
    for x in (-A, A):
        for z in (-A, A): k.tube('solid', (x, 0, z), (x, E, z), 0.04, WHITE, 0.4, 8); k.box('solid', (x, 0.02, z), (0.25, 0.04, 0.25), '#77797d', 0.6)
    prof = lambda t: E + (H - E) * (t ** 1.9)
    for side in range(4):
        M = RY(side * math.pi / 2)
        n = 8
        for s in range(n):
            u0, u1 = -1 + 2 * s / n, -1 + 2 * (s + 1) / n
            rows = []
            for i in range(8):
                t = i / 7; w = 1 - t
                rows.append([M @ Vector((u * (A + 0.12) * w, prof(t) - 0.05 * (1 - u * u) * math.sin(math.pi * min(t * 1.3, 1)), (A + 0.12) * w)) for u in (u0, (u0 + u1) / 2, u1)])
            k.sheet('cloth', rows, cols[s % 2])
        a, b = M @ Vector((-A - 0.12, E, A + 0.12)), M @ Vector((A + 0.12, E, A + 0.12))
        scallops(k, a, b, 0.34, [cols[0], cols[1]], 8, M @ Vector((0, 0, 1)))
        k.bulbs([a.lerp(b, (i + 0.5) / 10) + Vector((0, -0.42 - 0.05 * (i % 2), 0)) for i in range(10)], 0.05, WARM, 0.0)
    k.lathe('solid', [(0.05, H - 0.05), (0.12, H + 0.06), (0.05, H + 0.18), (0.0, H + 0.2)], YELLOW, 10, metal=0.5)
    # back wall
    k.sheet('cloth', [[(-A + 4.8 * i / 6, y, -A + 0.04 * math.sin(i * 2)) for i in range(7)] for y in (0.05, 1.2, E)], cols[1])
    # counter
    k.box('wood', (0, 0.92, 1.75), (4.3, 0.07, 0.75), '#ffffff')
    for i in range(6): k.box('wood', (-1.8 + 0.72 * i, 0.45, 2.05), (0.7, 0.86, 0.05), '#ffffff' if i % 2 else '#d8c8b0')
    for s in (-1, 1): k.box('wood', (s * 2.1, 0.45, 1.75), (0.06, 0.88, 0.65), '#d8c8b0')
    k.box('solid', (0, 1.98, A + 0.2), (3.2, 0.5, 0.06), '#231a14', r=0.02)
    k.text('light', label, 0.42, 0.04, '#fff0d0', m=T(0, 1.84, A + 0.25))
    goods(k)
    k.box('light', (0, E - 0.12, 0), (0.18, 0.1, 0.18), WARM, 0.0)
    k.export(name, OUT)


def goods_tacos(k):
    # the "trompo" of al pastor, a griddle, salsas in stone bowls, plates of tacos, limes
    k.lathe('solid', [(0.05, 0.98), (0.10, 1.02), (0.22, 1.32), (0.27, 1.52), (0.2, 1.6), (0.03, 1.62)], '#a5421c', 14, c=(-1.5, 0, 1.72))
    k.lathe('solid', [(0.1, 1.62), (0.12, 1.7), (0.04, 1.8), (0.0, 1.81)], '#e9b22a', 10, c=(-1.5, 0, 1.72))
    k.box('solid', (-1.5, 1.3, 1.4), (0.5, 0.7, 0.08), '#8d9095', 0.9)
    k.box('solid', (-0.45, 1.0, 1.72), (1.1, 0.12, 0.6), '#35363a', 0.7, r=0.02)
    for i in range(8): k.lathe('solid', [(0.0, 0.012), (0.075, 0.008), (0.08, 0.0)], '#e8c878', 10, c=(-0.85 + 0.25 * (i % 4), 1.065, 1.58 + 0.24 * (i // 4)))
    for i, c in enumerate(('#b3261c', '#4f8a2a', '#d9702a')): k.lathe('solid', [(0.0, 1.0), (0.09, 1.0), (0.11, 0.98), (0.12, 1.05), (0.09, 1.05), (0.0, 1.03)], '#3d3a38', 12, c=(0.45 + 0.3 * i, -0.02, 1.95)); k.lathe('solid', [(0.0, 1.02), (0.09, 1.02)], c, 12, c=(0.45 + 0.3 * i, 0.015, 1.95))
    for j in range(3):
        k.lathe('solid', [(0.0, 0.97), (0.15, 0.98), (0.17, 1.0)], '#e9e4d8', 14, c=(0.55 + 0.45 * j, 0, 1.6))
        for i in range(3): k.box('solid', (0.47 + 0.45 * j + 0.08 * i, 1.03, 1.6), (0.04, 0.09, 0.2), '#e6bf6a', r=0.015)
    for i in range(9): k.lathe('solid', [(0.0, 0.0), (0.035, 0.02), (0.035, 0.045), (0.0, 0.065)], '#6fa52c', 8, c=(1.75 + 0.07 * (i % 3), 0.955 + 0.05 * (i // 7), 1.6 + 0.07 * ((i // 3) % 3)))


def goods_aguas(k):
    # big glass jars ("vitroleros") of fruit water
    for i, c in enumerate(('#c0243f', '#f3e9d2', '#ef9a2a', '#6d2140', '#8fbf4a', '#e2555f')):
        x = -1.75 + 0.7 * i
        k.lathe('solid', [(0.0, 0.96), (0.2, 0.96), (0.25, 1.02), (0.26, 1.3), (0.2, 1.42)], c, 16, c=(x, 0, 1.75))
        k.lathe('solid', [(0.2, 1.42), (0.215, 1.5), (0.2, 1.52), (0.0, 1.5)], '#dfe9ec', 16, c=(x, 0, 1.75), metal=0.2)
        k.tube('solid', (x + 0.05, 1.45, 1.75), (x + 0.16, 1.85, 1.68), 0.012, STEEL, 0.9)
        for j in range(3): k.lathe('solid', [(0.045, 0.96), (0.055, 1.1)], '#f1f4f4', 8, c=(x - 0.12 + 0.12 * j, 0, 2.02))


def goods_elotes(k):
    k.box('solid', (-0.9, 1.05, 1.72), (1.2, 0.26, 0.62), '#6f747a', 0.8, r=0.03)
    for i in range(8):
        k.tube('solid', (-1.4 + 0.145 * i, 1.22, 1.5), (-1.4 + 0.145 * i, 1.22, 1.78), 0.033, '#f0c23a', 0, 8, 0.02, caps=True)
        k.tube('solid', (-1.4 + 0.145 * i, 1.22, 1.78), (-1.4 + 0.145 * i, 1.22, 1.98), 0.007, '#caa26a', 0, 5)
    for i, c in enumerate(('#f2f0ea', '#d23a24', '#e9b52c', '#f2f0ea')): k.lathe('solid', [(0.0, 0.96), (0.07, 0.96), (0.07, 1.15), (0.03, 1.2), (0.0, 1.21)], c, 10, c=(0.2 + 0.2 * i, 0, 1.8))
    for i in range(14): k.lathe('solid', [(0.045, 0.96), (0.06, 1.07), (0.0, 1.1)], '#f3e2a2' if i % 3 else '#f0ede6', 8, c=(1.15 + 0.14 * (i % 7), 0, 1.6 + 0.2 * (i // 7)))


def goods_crafts(k):
    # talavera vases, painted skulls ("alebrije" colours), woven hats, folded sarapes
    rr = random.Random(3)
    for i in range(7):
        c = rr.choice(['#1f4fae', '#f0ede2', '#d8481f', '#e7b02a', '#1c8f86'])
        s = rr.uniform(0.7, 1.15)
        k.lathe('solid', [(0.0, 0), (0.08 * s, 0), (0.13 * s, 0.12 * s), (0.12 * s, 0.2 * s), (0.055 * s, 0.28 * s), (0.08 * s, 0.34 * s)], c, 14, c=(-1.85 + 0.32 * i, 0.955, 1.68 + 0.1 * (i % 2)))
    for i in range(3): k.lathe('solid', [(0.3, 0.0), (0.16, 0.02), (0.12, 0.15), (0.0, 0.17)], ['#e6cf96', '#d8b873', '#efe0b8'][i], 18, c=(0.75 + 0.5 * i, 0.96 + 0.0 * i, 1.8))
    for j in range(5):
        for i in range(3): k.box('cloth', (-1.6 + 0.85 * j, 0.15 + 0.09 * i, 2.35), (0.7, 0.085, 0.42), PARTY[(i + j) % 5], r=0.02)
    for j in range(6):                                     # sarapes hanging at the back
        x = -2.0 + 0.8 * j
        rows = [[(x + 0.3 * u, 2.1 - 0.13 * v, -2.25 + 0.04 * math.sin(u * 4 + j)) for u in (-1, 0, 1)] for v in range(11)]
        for v in range(10): k.sheet('cloth', rows[v:v + 2], PARTY[(v + j) % 5] if v % 2 else CREAM, smooth=False)


def truck(name, label, body, trim, awn):
    """A food truck, facing -z like the cars; the window is on its right (+x)."""
    k = Kit()
    L, W, H, y0 = 5.6, 2.15, 2.35, 0.55
    side = [(-L / 2 + 0.05, y0), (-L / 2, y0 + 0.5), (-L / 2 + 0.02, y0 + 1.0), (-L / 2 + 0.55, y0 + H - 0.35), (-L / 2 + 0.9, y0 + H - 0.05),
            (L / 2 - 0.25, y0 + H), (L / 2 - 0.03, y0 + H - 0.2), (L / 2, y0 + 0.1), (L / 2 - 0.05, y0)]
    prof = [Vector((0, y, z)) for z, y in side]
    band = lambda v: trim if y0 + 0.55 < v.y < y0 + 0.72 else body
    # skin across the width with rounded shoulders
    cross = [(-W / 2, 0), (-W / 2 + 0.03, 0.05), (-W / 2 + 0.1, 0.09), (W / 2 - 0.1, 0.09), (W / 2 - 0.03, 0.05), (W / 2, 0)]
    c0 = Vector((0, y0 + H / 2, 0))
    rows = []
    for p in prof:
        d = (p - c0); d.x = 0; d.normalize()
        rows.append([p + Vector((x, 0, 0)) + d * (h - 0.09) for x, h in cross])
    k.sheet('solid', rows, body, smooth=True)
    for s in (-1, 1):                                      # flat sides, in horizontal strips (window cut on +x)
        ys = [y0, y0 + 0.55, y0 + 0.75, y0 + 0.95, y0 + 1.85, y0 + H]
        def zlim(y):
            zz = []
            for (z1, y1), (z2, y2) in zip(side, side[1:] + side[:1]):
                if (y1 - y) * (y2 - y) <= 0 and abs(y1 - y2) > 1e-6: zz.append(z1 + (z2 - z1) * (y - y1) / (y2 - y1))
            return (min(zz), max(zz)) if len(zz) > 1 else (-L / 2 + 0.9, L / 2 - 0.25)
        for i in range(5):
            a, b = zlim(ys[i] + 1e-4), zlim(ys[i + 1] - 1e-4)
            cuts = [(0, 1)]
            z_w = (-0.9, 1.9)
            col = trim if i == 1 else body
            def strip(za0, za1, zb0, zb1):
                q = [(s * W / 2, ys[i], za0), (s * W / 2, ys[i], za1), (s * W / 2, ys[i + 1], zb1), (s * W / 2, ys[i + 1], zb0)]
                k.add('solid', q if s < 0 else q[::-1], [(0, 1, 2, 3)], col, 0.05)
            if s > 0 and i == 3:
                strip(a[0], z_w[0], b[0], z_w[0]); strip(z_w[1], a[1], z_w[1], b[1])
            else: strip(a[0], a[1], b[0], b[1])
    # inside of the window: a lit kitchen
    k.box('light', (W / 2 - 0.55, y0 + 1.82, 0.5), (0.9, 0.04, 2.6), '#ffe2b4', 0.0)
    k.sheet('solid', [[(W / 2 - 1.0, y0 + 0.95, -0.9), (W / 2 - 1.0, y0 + 0.95, 1.9)], [(W / 2 - 1.0, y0 + 1.85, -0.9), (W / 2 - 1.0, y0 + 1.85, 1.9)]], '#c9c2b2')
    for i in range(4): k.box('solid', (W / 2 - 0.85, y0 + 1.15 + 0.2 * (i % 2), -0.5 + 0.6 * i), (0.2, 0.3, 0.3), ['#8b8f95', '#b13d24', '#e9b52c', '#8b8f95'][i], 0.3, r=0.02)
    k.box('solid', (W / 2 + 0.18, y0 + 0.93, 0.5), (0.42, 0.05, 2.8), STEEL, 0.9)
    # awning
    for i in range(8):
        z0, z1 = -0.95 + 2.9 * i / 8, -0.95 + 2.9 * (i + 1) / 8
        k.sheet('cloth', [[(W / 2, y0 + 1.95, z0), (W / 2, y0 + 1.95, z1)], [(W / 2 + 0.6, y0 + 1.85, z0), (W / 2 + 0.6, y0 + 1.85, z1)], [(W / 2 + 1.15, y0 + 1.6, z0), (W / 2 + 1.15, y0 + 1.6, z1)], [(W / 2 + 1.17, y0 + 1.42, z0), (W / 2 + 1.17, y0 + 1.42, z1)]], awn[i % 2])
    for z in (-0.9, 1.9): k.tube('solid', (W / 2, y0 + 1.1, z), (W / 2 + 1.13, y0 + 1.6, z), 0.018, STEEL, 0.9)
    # sign on the roof, name on both sides
    k.box('solid', (W / 2 - 0.15, y0 + H + 0.42, 0.4), (0.1, 0.62, 3.9), '#1b1418', r=0.03)
    k.text('light', label, 0.5, 0.05, '#fff0d0', m=T(W / 2 - 0.08, y0 + H + 0.25, 0.4) @ RY(math.pi / 2))
    k.text('solid', label, 0.42, 0.02, trim, m=T(-W / 2 - 0.01, y0 + 1.2, 0.2) @ RY(-math.pi / 2))
    k.bulbs([(W / 2 - 0.08, y0 + H + 0.8, -1.5 + 3.8 * i / 12) for i in range(13)], 0.045, WARM)
    # windscreen, lights, bumpers, wheels, vent, gas bottles
    k.sheet('solid', [[(-0.92, y0 + 1.08, -L / 2 - 0.0), (0.92, y0 + 1.08, -L / 2 - 0.0)], [(-0.86, y0 + 1.92, -L / 2 + 0.47), (0.86, y0 + 1.92, -L / 2 + 0.47)]], '#11161c', metal=0.6)
    for s in (-1, 1):
        k.lathe('solid', [(0.0, 0.05), (0.13, 0.03), (0.15, -0.03)], '#f4f1e4', 14, m=T(s * 0.78, y0 + 0.45, -L / 2 - 0.02) @ Matrix.Rotation(-math.pi / 2, 4, 'X'))
        k.box('solid', (s * 0.92, y0 + 0.6, L / 2 + 0.01), (0.16, 0.34, 0.05), '#b3151b', r=0.02)
        for z in (-1.75, 1.65):
            M = T(s * (W / 2 - 0.13), 0.38, z) @ Matrix.Rotation(-s * math.pi / 2, 4, 'Z')
            k.lathe('solid', [(0.0, 0.1), (0.2, 0.1), (0.24, 0.14), (0.35, 0.14), (0.38, 0.1), (0.38, -0.12), (0.0, -0.12)], lambda v, M=M: '#d4d6d8' if (v.yz - M.translation.yz).length < 0.23 else '#1a1b1d', 20, m=M)
            k.lathe('solid', [(0.44, -0.2), (0.46, 0.14)], '#101012', 20, m=M)
    for z in (-L / 2 - 0.06, L / 2 + 0.04): k.box('solid', (0, y0 + 0.05, z), (W + 0.05, 0.2, 0.14), STEEL, 0.9, r=0.04)
    k.box('solid', (-0.2, y0 + H + 0.18, 0.9), (0.7, 0.34, 0.7), STEEL, 0.85, r=0.03)
    k.export(name, OUT)


def workshop():
    """The festival's garage: a white vault open in front, with lifts, tools and room for three cars."""
    k = Kit()
    W, D = 21.0, 13.0
    rx, ry, base = W / 2, 4.6, 2.6
    P = lambda t, z, o=0.0: Vector((-(rx + o) * math.cos(t), base + (ry + o) * math.sin(t), z))
    k.box('concrete', (0, 0.03, 0), (W + 1, 0.06, D + 1), '#b9b6ae')
    for z in (D / 2, D / 4, 0, -D / 4, -D / 2):
        pts = [P(math.pi * i / 16, z) for i in range(17)]
        k.path('solid', pts, 0.09, STEEL, 0.9, 8)
        for s in (0, 16): k.tube('solid', (pts[s].x, 0, z), pts[s], 0.09, STEEL, 0.9, 8)
    for i in (2, 5, 8, 11, 14): k.tube('solid', P(math.pi * i / 16, -D / 2), P(math.pi * i / 16, D / 2), 0.05, STEEL, 0.9, 6)
    for c in range(16):
        t0, t1 = math.pi * c / 16, math.pi * (c + 1) / 16
        k.sheet('cloth', [[P(t0 + (t1 - t0) * j / 2, D / 2 + 0.5 - (D + 1) * i / 8, 0.12 - 0.06 * abs(math.sin(math.pi * i / 2))) for j in range(3)] for i in range(9)],
                [WHITE, WHITE, ORANGE, WHITE, WHITE, WHITE, PINK, YELLOW, YELLOW, PINK, WHITE, WHITE, WHITE, ORANGE, WHITE, WHITE][c])
    for s in (-1, 1):
        k.sheet('cloth', [[(s * rx, y, -D / 2 + D * i / 8 + 0.0) for i in range(9)] for y in (0.1, base)], WHITE)
    # back wall
    back = [[(-(rx) * math.cos(math.pi * i / 16), y0 if y0 == 0.06 else base + ry * math.sin(math.pi * i / 16), -D / 2) for i in range(17)] for y0 in (0.06, 1)]
    k.sheet('cloth', back, '#2a2440')
    k.sun((0, 1.9, -D / 2 + 0.12), 2.3, 0.1, mat='light')
    # front sign
    k.box('solid', (0, base + ry - 0.75, D / 2 + 0.55), (9.4, 1.25, 0.12), '#1c1430', 0.1, r=0.04)
    k.text('light', 'TALLER HORIZONTE', 1.02, 0.08, '#fff1d6', m=T(0, base + ry - 1.08, D / 2 + 0.64))
    k.bulbs([P(math.pi * i / 40, D / 2 + 0.55, 0.15) for i in range(41)], 0.08, WARM)
    for x in (-6.4, 0, 6.4):                               # LED bars over each bay
        for z in (-3, 0, 3): k.box('light', (x, base + ry * math.sin(math.acos(min(abs(x) / rx, 1))) - 0.25, z), (2.6, 0.07, 0.16), '#f2f6ff', 0.0)
    for s in (-1, 1):                                      # two-post lift on the left bay
        k.box('solid', (-6.4 + s * 1.7, 1.55, -0.6), (0.3, 3.0, 0.34), '#d92f2a', 0.1, r=0.03)
        k.box('solid', (-6.4 + s * 1.7, 0.1, -0.6), (0.6, 0.12, 0.9), '#d92f2a', 0.1)
        k.box('solid', (-6.4 + s * 1.0, 0.24, -0.6), (1.2, 0.1, 0.14), '#2b2c31', 0.6)
    k.box('solid', (-6.4, 3.05, -0.6), (3.7, 0.16, 0.26), '#d92f2a', 0.1, r=0.03)
    for i in range(5):                                     # tool cabinets and bench at the back
        x = -2.8 + 1.4 * i
        k.box('solid', (x, 0.55, -D / 2 + 0.75), (1.32, 0.98, 0.7), ['#d92f2a', '#24262b'][i % 2], 0.2, r=0.03)
        for j in range(4): k.box('solid', (x, 0.25 + 0.22 * j, -D / 2 + 1.12), (1.15, 0.03, 0.03), STEEL, 0.9)
    k.box('wood', (0, 1.08, -D / 2 + 0.75), (7.1, 0.07, 0.8), '#ffffff')
    k.box('solid', (3.2, 1.35, -D / 2 + 0.8), (0.5, 0.5, 0.35), '#2d6fb0', 0.2, r=0.04)
    for i in range(4):                                     # tyre rack
        for j in range(3): k.lathe('solid', [(0.2, -0.11), (0.3, -0.13), (0.35, -0.09), (0.35, 0.09), (0.3, 0.13), (0.2, 0.11), (0.2, -0.11)], '#1a1b1e', 18, m=T(rx - 0.7, 0.42 + 0.78 * j, -5 + 0.85 * i) @ RY(0) @ Matrix.Rotation(math.pi / 2, 4, 'Z') @ T(0, 0, 0))
    for j in range(3): k.box('solid', (rx - 0.7, 0.04 + 0.78 * j, -3.7), (0.5, 0.05, 3.6), '#d9a520', 0.3)
    for x in (-3.2, 3.2): k.box('light', (x, 0.075, 0.5), (0.1, 0.02, 9.5), ORANGE, 0.0)     # floor lines between the bays
    k.export('workshop', OUT)


def podium():
    """A round platform with a ring of light, for a show car."""
    k = Kit()
    k.lathe('solid', [(3.3, 0.0), (3.3, 0.22), (3.22, 0.3), (0.0, 0.3)], '#1d1e24', 48, metal=0.25)
    k.lathe('light', [(3.32, 0.09), (3.34, 0.13), (3.32, 0.17)], PINK, 48)
    k.lathe('solid', [(2.9, 0.302), (2.8, 0.306), (0.0, 0.306)], '#3a3b44', 48, metal=0.4)
    k.export('podium', OUT)


def bleachers():
    k = Kit()
    W, ROWS = 12.0, 6
    for r in range(ROWS):
        y, z = 0.45 + 0.42 * r, -0.8 * r
        k.box('solid', (0, y - 0.06, z), (W, 0.08, 0.5), '#8f9297', 0.7)
        for i in range(24): k.box('solid', (-W / 2 + W * (i + 0.5) / 24, y + 0.0, z), (0.42, 0.06, 0.4), PARTY[(i // 4 + r) % 5], r=0.015)
        k.box('solid', (0, y - 0.32, z + 0.38), (W, 0.05, 0.36), '#5e6167', 0.6)
    for x in (-W / 2, -W / 4, 0, W / 4, W / 2):
        k.tube('solid', (x, 0.05, 0.3), (x, 0.42 * ROWS, -0.8 * ROWS + 0.5), 0.05, STEEL, 0.85)
        for r in range(1, ROWS): k.tube('solid', (x, 0, -0.8 * r), (x, 0.36 + 0.42 * r, -0.8 * r), 0.04, STEEL, 0.85, 5)
    for x in (-W / 2, W / 2):
        for r in range(0, ROWS, 1): k.tube('solid', (x, 0.4 + 0.42 * r, -0.8 * r), (x, 1.4 + 0.42 * r, -0.8 * r), 0.025, STEEL, 0.85, 5)
        k.tube('solid', (x, 1.4, 0), (x, 1.4 + 0.42 * (ROWS - 1), -0.8 * (ROWS - 1)), 0.03, STEEL, 0.85)
    k.tube('solid', (-W / 2, 3.6, -0.8 * ROWS + 0.35), (W / 2, 3.6, -0.8 * ROWS + 0.35), 0.03, STEEL, 0.85)
    k.export('bleachers', OUT)


def balloon(name, pat):
    """A hot-air balloon, 17 m tall, origin at the basket's floor."""
    k = Kit()
    prof = [(0.75, 3.4), (1.2, 4.1), (2.2, 5.6), (3.6, 7.6), (4.9, 9.8), (5.75, 12.0), (6.0, 13.6), (5.7, 15.2), (4.7, 16.9), (3.0, 18.2), (1.2, 18.9), (0.0, 19.0)]
    N = 24
    for i in range(N):
        t0, t1 = math.tau * i / N, math.tau * (i + 1) / N
        for a in range(len(prof) - 1):
            rows = []
            for (r, y) in (prof[a], prof[a + 1]):
                rows.append([(r * 1.0 * math.cos(t0 + (t1 - t0) * u) * (1 + 0.03 * math.sin(math.pi * u)), y, r * math.sin(t0 + (t1 - t0) * u) * (1 + 0.03 * math.sin(math.pi * u))) for u in (0, .5, 1)])
            k.sheet('cloth', rows, pat(i, a, N, len(prof) - 1))
    for i in range(4):
        t = math.tau * (i + 0.5) / 4
        k.tube('solid', (0.6 * math.cos(t), 1.1, 0.6 * math.sin(t)), (0.8 * math.cos(t), 3.45, 0.8 * math.sin(t)), 0.015, '#3a3a3a', 0.5, 4)
        k.tube('solid', (0.6 * math.cos(t), 1.0, 0.6 * math.sin(t)), (0.55 * math.cos(t), 2.2, 0.55 * math.sin(t)), 0.03, '#7a5a35', 0, 5)
    k.box('wood', (0, 0.55, 0), (1.25, 1.05, 1.25), '#c89a5a', r=0.06)
    k.box('solid', (0, 1.1, 0), (1.35, 0.12, 1.35), '#5a3820', r=0.05)
    k.box('solid', (0, 2.2, 0), (0.5, 0.18, 0.3), '#8d9095', 0.9, r=0.03)
    k.box('light', (0, 2.42, 0), (0.16, 0.3, 0.16), '#ffb24a', 0.0)
    k.export(name, OUT, floor=False)


def flags():
    k = Kit()                                              # feather flag: white cloth, tinted per copy in the game
    pts = [Vector((0, 0, 0)), Vector((0, 3.6, 0)), Vector((0.12, 4.3, 0)), Vector((0.42, 4.75, 0)), Vector((0.85, 4.85, 0))]
    k.path('solid', pts, 0.022, '#d8dadd', 0.6, 6)
    k.box('solid', (0, 0.04, 0), (0.7, 0.08, 0.7), '#3a3c41', 0.4, r=0.03)
    rows = []
    for i in range(11):
        t = i / 10; y = 0.75 + 4.0 * t
        x0 = 0.0 if y < 3.6 else 0.42 * ((y - 3.6) / 1.15) ** 1.8
        w = 0.85 * (0.9 + 0.1 * t) if t < 0.82 else 0.85 * (1 - ((t - 0.82) / 0.18) ** 2 * 0.55)
        rows.append([(x0 + w * u, y, 0.05 * math.sin(3 * u + 4 * t) * u) for u in (0, .33, .66, 1)])
    k.sheet('cloth', rows, '#ffffff')
    k.export('feather_flag', OUT, ao=False)
    k = Kit()                                              # pole for strings of bulbs and paper
    k.box('concrete', (0, 0.18, 0), (0.7, 0.36, 0.7), '#a6a29a', r=0.05)
    k.tube('solid', (0, 0.3, 0), (0, 6.0, 0), 0.06, '#f4f1ea', 0.2, 8)
    k.lathe('solid', [(0.0, 5.96), (0.1, 6.0), (0.12, 6.1), (0.0, 6.2)], ORANGE, 10)
    k.export('string_pole', OUT)


def letters(name, text, size=2.3):
    """The big letters every Mexican town has in its square: colours, white edges, on a stone base."""
    k = Kit()
    cols = [PINK, ORANGE, YELLOW, '#59a63a', TEAL, '#2b6fd4', PURPLE]
    c = [x for x in cols]
    k.text('solid', text, size / 0.7, 0.62, WHITE, m=T(0, 0.42, 0), font=FONT_UP, fatten=0.075, colors=[WHITE], metal=0.0)
    k.text('solid', text, size / 0.7, 0.68, WHITE, m=T(0, 0.42, 0), font=FONT_UP, fatten=0.02, colors=c, metal=0.0)
    V = [v for v in k.parts['solid'][0]]
    x0, x1 = min(v.x for v in V) - 0.4, max(v.x for v in V) + 0.4
    y0 = min(v.y for v in V)
    for p in (k.parts['solid'][0],):
        for v in p: v.y += 0.42 - y0
    k.box('concrete', ((x0 + x1) / 2, 0.2, 0), (x1 - x0, 0.44, 1.5), '#c9c3b6', r=0.06)
    k.export(name, OUT)


def barriers():
    k = Kit()                                              # one barricade, 2.4 m wide
    for s in (-1, 1):
        for z in (-0.28, 0.28): k.tube('solid', (s * 0.95, 0.0, z), (s * 0.95, 1.25, 0), 0.03, '#e9e6de', 0.1, 6)
        k.lathe('light', [(0.0, 0.2), (0.07, 0.17), (0.09, 0.08), (0.07, 0.0)], '#ffb020', 10, c=(s * 0.95, 1.24, 0), metal=0.5)
        k.box('solid', (s * 0.95, 0.12, 0), (0.42, 0.2, 0.72), '#8a7a55', r=0.07)      # sandbags
    for y in (0.45, 0.78, 1.1):
        n = 8
        for i in range(n):
            x0, x1 = -1.2 + 2.4 * i / n, -1.2 + 2.4 * (i + 1) / n
            sl = 0.1
            q = [(x0 - sl, y - 0.11, 0), (x1 - sl, y - 0.11, 0), (x1 + sl, y + 0.11, 0), (x0 + sl, y + 0.11, 0)]
            col = '#f25a13' if i % 2 else '#f3f1ea'
            for z, rev in ((0.02 + 0.04, False), (-0.06, True)):
                v = [(max(min(a, 1.2), -1.2), b, z) for a, b, _ in q]
                k.add('solid', v[::-1] if rev else v, [(0, 1, 2, 3)], col)
        for yy in (-0.11, 0.11): k.box('solid', (0, y + yy, 0), (2.4, 0.012, 0.12), '#d8d4ca')
    k.export('barricade', OUT)
    k = Kit()                                              # the sign over the closed road
    for s in (-1, 1): k.tube('solid', (s * 1.1, 0, 0), (s * 1.1, 2.75, 0), 0.05, '#8d9095', 0.8, 8)
    k.box('solid', (0, 2.0, 0.07), (3.2, 1.35, 0.06), '#f25a13', r=0.02)
    k.box('solid', (0, 2.0, 0.095), (3.05, 1.2, 0.03), '#141414')
    k.box('solid', (0, 2.0, 0.1), (3.0, 1.15, 0.03), '#f7690f')
    k.text('solid', 'CAMINO', 0.55, 0.03, '#141414', m=T(0, 2.08, 0.125), font=FONT_UP, fatten=0.008)
    k.text('solid', 'EN OBRAS', 0.55, 0.03, '#141414', m=T(0, 1.55, 0.125), font=FONT_UP, fatten=0.008)
    k.export('closed_sign', OUT)
    k = Kit()                                              # new-jersey concrete barrier, 3 m
    prof = [(-0.3, 0), (-0.3, 0.08), (-0.14, 0.33), (-0.09, 0.82), (0.09, 0.82), (0.14, 0.33), (0.3, 0.08), (0.3, 0)]
    for (a, b), (c, d) in zip(prof, prof[1:]): k.add('concrete', [(-1.5, b, a), (1.5, b, a), (1.5, d, c), (-1.5, d, c)], [(0, 1, 2, 3)], '#bdb9b0')
    for s in (-1, 1): k.add('concrete', [(s * 1.5, y, z) for z, y in prof][:: -s], [tuple(range(8))], '#aaa69d')
    k.export('jersey', OUT)


JOBS = {
    'arch': arch, 'stage': stage, 'wheel': wheel, 'workshop': workshop, 'podium': podium, 'bleachers': bleachers, 'flags': flags,
    'fence': fence, 'barriers': barriers,
    'tents': lambda: (tent('tent_tacos', 'TACOS AL PASTOR', (PINK, CREAM), goods_tacos), tent('tent_aguas', 'AGUAS FRESCAS', (TEAL, WHITE), goods_aguas),
                      tent('tent_elotes', 'ELOTES Y ESQUITES', (YELLOW, WHITE), goods_elotes), tent('tent_artesanias', 'ARTESANÍAS', (PURPLE, ORANGE), goods_crafts)),
    'trucks': lambda: (truck('truck_birria', 'BIRRIA EL VOLCÁN', '#c7352b', '#f3e4c2', (CREAM, '#c7352b')), truck('truck_mariscos', 'MARISCOS LA BAHÍA', '#1c8fa8', '#f6efe0', (WHITE, '#1c8fa8'))),
    'balloons': lambda: (balloon('balloon_a', lambda i, a, n, m: PARTY[i // 2 % 5] if i % 2 else PARTY[(i // 2) % 5]),
                         balloon('balloon_b', lambda i, a, n, m: [ORANGE, YELLOW, PINK][(i // 2 + a) % 3]),
                         balloon('balloon_c', lambda i, a, n, m: CREAM if a in (4, 5) else (TEAL if (i // 3) % 2 else PURPLE))),
    'letters': lambda: (letters('letters_horizonte', 'HORIZONTE'), letters('letters_san_lucero', 'SAN LUCERO'), letters('letters_tlacotal', 'TLACOTAL'), letters('letters_ciudad_alta', 'CIUDAD ALTA')),
}
for j in (sys.argv[1:] or JOBS):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    JOBS[j]()
