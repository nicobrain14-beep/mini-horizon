"""The game's own roadside models, by code: guardrail, delineator, curve and speed signs, green direction boards,
roadside shrine, boulders, petrol station, lighthouse, radio mast, wind turbine and ranch windmill.
Like build_models.py (same kit, same material names, plus "rock").

    <python with bpy> tools/festival/build_roadside.py [job ...]
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
import bpy
from mathutils import Matrix, Vector, noise

OUT = os.path.join(ROOT, 'assets', 'models', 'festival')
T = lambda x, y, z: Matrix.Translation((x, y, z))
RX = lambda a: Matrix.Rotation(a, 4, 'X')
RY = lambda a: Matrix.Rotation(a, 4, 'Y')
RZ = lambda a: Matrix.Rotation(a, 4, 'Z')
SIGN_Y, SIGN_K, SIGN_G, SIGN_R = '#f7b500', '#15161a', '#0d6b46', '#c8202a'


def guardrail():
    k = Kit()                                              # 4 m of W-beam on two posts, the road on the +z side
    prof = [(0.0, 0.0), (0.05, 0.085), (0.13, 0.085), (0.16, 0.02), (0.2, 0.02), (0.23, 0.085), (0.31, 0.085), (0.36, 0.0)]
    for back in (0.0, -0.008):
        rows = [[(x, 0.42 + y, z + back) for y, z in prof] for x in (-2.02, 2.02)]
        k.sheet('solid', rows if not back else rows[::-1], '#aeb4ba', smooth=False, metal=0.85)
    for x in (-1.0, 1.0):
        k.box('solid', (x, 0.34, -0.09), (0.09, 0.92, 0.13), '#8f959b', 0.8)
        k.box('solid', (x, 0.6, -0.02), (0.08, 0.26, 0.06), '#7d8288', 0.8)
        k.box('light', (x, 0.6, 0.09), (0.06, 0.05, 0.01), '#ff9a2a')
    k.export('guardrail', OUT)


def delineator():
    k = Kit()
    k.box('solid', (0, 0.5, 0), (0.13, 1.0, 0.05), WHITE, r=0.015)
    k.box('solid', (0, 0.8, 0), (0.134, 0.24, 0.054), SIGN_K)
    for z in (0.03, -0.03): k.box('light', (0, 0.8, z), (0.06, 0.16, 0.006), '#ff8a2a')
    k.export('delineator', OUT)


def post(k, h, x=0.0, z=-0.03, r=0.035):
    k.tube('solid', (x, -0.3, z), (x, h, z), r, '#8d9095', 0.8, 8, caps=True)


def flat(k, pts, z, color, mat='solid'):
    """A flat shape facing +z (a fan around its middle)."""
    c = (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts), z)
    V = [c] + [(x, y, z) for x, y in pts]
    k.add(mat, V, [(0, i + 1, (i + 1) % len(pts) + 1) for i in range(len(pts))], color)


def tin(k, y, w, h, z, m=None):
    """The bare metal back of a sign, with its two rails."""
    args = dict(m=m) if m is not None else {}
    k.box('solid', (0, 0 if m is not None else y, z), (w - 0.012, h - 0.012, 0.012), '#8b9196', metal=0.6, **args)
    for g in (-0.25, 0.25):
        if m is None: k.box('solid', (0, y + g * h, z - 0.016), (w * 0.86, 0.045, 0.022), '#767c81', metal=0.6)


def signs():
    for side, s in (('l', -1), ('r', 1)):
        k = Kit()                                          # chevron: turn this way
        post(k, 1.7)
        k.box('solid', (0, 1.35, 0), (0.66, 0.8, 0.03), SIGN_Y, r=0.01)
        a = [(-0.17, 0.3), (0.05, 0.3), (0.22, 0.0), (0.05, -0.3), (-0.17, -0.3), (0.0, 0.0)]
        for q in ([a[0], a[1], a[2], a[5]], [a[5], a[2], a[3], a[4]]):
            q = [(s * x, 1.35 + y) for x, y in q]
            if s > 0: q = q[::-1]
            flat(k, q, 0.022, SIGN_K)
        tin(k, 1.35, 0.66, 0.8, -0.012)
        k.export('sign_chevron_' + side, OUT)
        k = Kit()                                          # warning: a bend ahead
        post(k, 2.0)
        for d, z, c in ((0.62, 0.0, SIGN_K), (0.585, 0.012, SIGN_Y)):
            k.box('solid', (0, 0, 0), (d * 1.2, d * 1.2, 0.02), c, r=0.008, m=T(0, 2.05, z) @ RZ(math.pi / 4))
        pts = [(-s * 0.1, 1.8), (-s * 0.1, 2.02), (-s * 0.06, 2.12), (s * 0.03, 2.17), (s * 0.1, 2.17)]
        for p, q in zip(pts, pts[1:]):
            d = (Vector((q[0], q[1], 0)) - Vector((p[0], p[1], 0))).normalized(); n = Vector((-d.y, d.x, 0)) * 0.035
            v = [Vector((p[0], p[1], 0.03)) - n - d * 0.01, Vector((q[0], q[1], 0.03)) - n + d * 0.01, Vector((q[0], q[1], 0.03)) + n + d * 0.01, Vector((p[0], p[1], 0.03)) + n - d * 0.01]
            k.add('solid', v, [(0, 1, 2, 3)], SIGN_K)
        h = [(s * 0.1, 2.26), (s * 0.23, 2.17), (s * 0.1, 2.08)]
        flat(k, h if s < 0 else h[::-1], 0.03, SIGN_K)
        tin(k, 0, 0.744, 0.744, -0.008, T(0, 2.05, 0) @ RZ(math.pi / 4))
        k.export('sign_curve_' + side, OUT)
    for v in (40, 80, 110):
        k = Kit()
        post(k, 1.9)
        k.box('solid', (0, 2.05, 0), (0.78, 0.95, 0.03), WHITE, r=0.012)
        n = 28
        ring = lambda r: [(r * math.cos(2 * math.pi * i / n), 2.13 + r * math.sin(2 * math.pi * i / n)) for i in range(n)]
        flat(k, ring(0.34), 0.018, SIGN_R)
        flat(k, ring(0.262), 0.021, WHITE)
        k.text('solid', str(v), 0.3 if v < 100 else 0.25, 0.006, SIGN_K, m=T(0, 2.02 if v < 100 else 2.04, 0.022), font=FONT_UP, fatten=0.006)
        k.text('solid', 'km/h', 0.13, 0.006, SIGN_K, m=T(0, 1.64, 0.018), font=FONT_UP)
        tin(k, 2.05, 0.78, 0.95, -0.012)
        k.export('sign_speed_%d' % v, OUT)
    k = Kit()                                              # the green direction board (its text is put on in the game)
    for x in (-1.55, 1.55): post(k, 3.5, x, -0.08, 0.06)
    k.box('solid', (0, 2.75, 0), (4.4, 1.7, 0.05), WHITE, r=0.02)
    k.box('solid', (0, 2.75, 0.014), (4.3, 1.6, 0.04), SIGN_G)
    tin(k, 2.75, 4.4, 1.7, -0.022)
    k.export('sign_board', OUT)
    k = Kit()                                              # the small one with a place's name
    for x in (-0.9, 0.9): post(k, 1.9, x, -0.05, 0.045)
    k.box('solid', (0, 1.65, 0), (2.6, 0.72, 0.04), WHITE, r=0.015)
    k.box('solid', (0, 1.65, 0.012), (2.52, 0.64, 0.032), SIGN_G)
    tin(k, 1.65, 2.6, 0.72, -0.017)
    k.export('sign_name', OUT)


def shrine():
    """A roadside shrine like the ones along Mexican roads: a little white chapel with flowers and a candle."""
    k = Kit()
    k.box('concrete', (0, 0.12, 0), (1.5, 0.24, 1.2), '#b9b3a6')
    k.box('solid', (0, 0.62, -0.05), (1.1, 0.76, 0.8), '#f4efe2', r=0.02)
    k.box('solid', (0, 0.3, -0.05), (1.14, 0.12, 0.84), '#1f6fb0')
    for s in (-1, 1): k.box('solid', (s * 0.46, 1.32, -0.05), (0.18, 0.66, 0.8), '#f4efe2')
    k.box('solid', (0, 1.32, -0.41), (0.8, 0.66, 0.08), '#2f8ac9')
    prof = [(-0.66, 1.62), (0, 2.12), (0.66, 1.62)]
    for (a, b), (c, d) in zip(prof, prof[1:]):
        k.sheet('solid', [[(a, b, 0.42), (c, d, 0.42)], [(a, b, -0.5), (c, d, -0.5)]], '#b8452c', smooth=False)
    k.add('solid', [(-0.55, 1.6, 0.35), (0.55, 1.6, 0.35), (0, 2.05, 0.35)], [(0, 1, 2)], '#f4efe2')
    k.add('solid', [(0.55, 1.6, -0.45), (-0.55, 1.6, -0.45), (0, 2.05, -0.45)], [(0, 1, 2)], '#f4efe2')
    k.box('solid', (0, 2.36, -0.05), (0.06, 0.52, 0.06), '#e9d9a6'); k.box('solid', (0, 2.44, -0.05), (0.28, 0.06, 0.06), '#e9d9a6')
    # the figure: a blue mantle, a halo; candles and flowers in front
    k.lathe('solid', [(0.13, 1.0), (0.15, 1.06), (0.12, 1.25), (0.075, 1.4), (0.0, 1.42)], '#2360a8', 12, c=(0, 0, -0.2))
    k.lathe('solid', [(0.0, 1.37), (0.05, 1.41), (0.055, 1.46), (0.0, 1.53)], '#c98f68', 10, c=(0, 0, -0.2))
    k.box('light', (0, 1.46, -0.3), (0.26, 0.26, 0.01), '#ffcf66', m=None)
    rnd = random.Random(4)
    for i in range(3):
        x = -0.24 + 0.24 * i
        k.tube('solid', (x, 1.0, 0.12), (x, 1.12 + 0.03 * (i % 2), 0.12), 0.026, ['#c22a35', '#f0ead8', '#c22a35'][i], n=8, caps=True)
        k.box('light', (x, 1.17 + 0.03 * (i % 2), 0.12), (0.018, 0.045, 0.018), '#ffb347')
    for i in range(34):
        x, z = rnd.uniform(-0.62, 0.62), rnd.uniform(0.38, 0.56)
        y = 0.24 + rnd.uniform(0.08, 0.3)
        k.box('cloth', (x, y, z), (0.085, 0.07, 0.085), rnd.choice(['#ff8a12', '#ffb31a', '#e83a78', '#fff3da']), yaw=rnd.uniform(0, 3), r=0.02)
        if i % 3 == 0: k.tube('solid', (x, 0.24, z), (x, y, z), 0.012, '#3d6b2c', n=4)
    k.export('shrine', OUT)


def boulders():
    for name, seed, squash in (('boulder_a', 3, (1.0, 0.72, 0.85)), ('boulder_b', 11, (1.25, 0.55, 0.9)), ('boulder_c', 23, (0.85, 1.05, 0.8))):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=1.0)
        o = bpy.context.object
        off = Vector((seed * 7.1, seed * 3.3, seed * 1.7))
        planes = []
        rnd = random.Random(seed)
        for _ in range(13):                                # flat faces, like broken rock
            d = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.6, 1))).normalized(); planes.append((d, rnd.uniform(0.66, 0.9)))
        V = []
        for v in o.data.vertices:
            p = v.co.normalized()
            for d, r in planes:
                t = p.dot(d)
                if t > r: p = p - d * (t - r) * 0.92
            p = p * (1.0 + 0.13 * noise.fractal(p * 1.4 + off, 1.0, 2.1, 4) + 0.035 * noise.noise(p * 6.0 + off))
            V.append((p.x * squash[0], (p.y + 0.42) * squash[1], p.z * squash[2]))
        F = [tuple(f.vertices) for f in o.data.polygons]
        k = Kit()
        k.add('rock', V, F, '#ffffff', smooth=True)
        k.export(name, OUT)


def gas_station():
    """GASOLINA COLIBRÍ: canopy with four pumps, a shop and the tall price sign. The road is on the +z side."""
    k = Kit()
    A, B, C = '#0f8f86', '#fff4dc', '#f4572e'
    k.box('concrete', (0, 0.05, 0), (32, 0.1, 22), '#aba79d')
    y = 5.0                                                # canopy
    k.box('solid', (0, y + 0.45, 3.0), (20, 0.9, 9.5), B, r=0.05)
    k.box('solid', (0, y + 0.62, 3.0), (20.1, 0.34, 9.6), A)
    k.box('solid', (0, y + 0.18, 3.0), (20.06, 0.12, 9.56), C)
    k.box('solid', (0, y - 0.02, 3.0), (19.6, 0.06, 9.1), '#f7f7f4')
    for x in (-6, -2, 2, 6):
        for z in (0.8, 5.2): k.box('light', (x, y - 0.07, z), (1.5, 0.05, 0.5), '#fff6e0', m=None)
    k.text('solid', 'COLIBRÍ', 1.0, 0.08, C, m=T(0, y + 0.12, 7.86), font=FONT)
    for x in (-5.0, 5.0):
        k.box('concrete', (x, 0.2, 3.0), (1.5, 0.22, 7.2), '#d3cec2', r=0.05)
        for z in (0.2, 5.8): k.box('solid', (x, y * 0.5, z), (0.36, y, 0.36), B, r=0.03); k.box('solid', (x, 0.85, z), (0.4, 1.1, 0.4), A, r=0.03)
        for z in (1.9, 4.1):
            k.box('solid', (x, 1.12, z), (0.78, 1.65, 0.52), B, r=0.04)
            k.box('solid', (x, 1.88, z), (0.84, 0.3, 0.58), A, r=0.04)
            for s in (-1, 1):
                k.box('solid', (x + s * 0.4, 1.42, z), (0.02, 0.34, 0.36), '#0c1013', m=None)
                k.box('light', (x + s * 0.412, 1.47, z), (0.006, 0.1, 0.26), '#9dffcf')
                for j, c in enumerate((C, '#1a9b4c', '#22252a')):
                    k.box('solid', (x + s * 0.42, 1.02, z - 0.16 + 0.16 * j), (0.07, 0.26, 0.07), c, r=0.015)
                    k.path('solid', [(x + s * 0.45, 0.95, z - 0.16 + 0.16 * j), (x + s * 0.56, 0.5, z - 0.16 + 0.16 * j), (x + s * 0.44, 0.42, z - 0.12 + 0.12 * j)], 0.014, '#16181b', n=5)
    k.box('solid', (0, 1.75, -7.2), (13, 3.3, 5.6), B, r=0.05)       # shop
    k.box('solid', (0, 3.62, -7.1), (13.6, 0.55, 6.4), A, r=0.05)
    k.box('solid', (0, 3.32, -7.1), (13.62, 0.1, 6.42), C)
    k.text('solid', 'TIENDA', 0.36, 0.03, B, m=T(-3.3, 3.46, -3.885), font=FONT)
    k.text('solid', 'CAFÉ · TORTAS · HIELO', 0.27, 0.03, B, m=T(2.5, 3.5, -3.89), font=FONT_UP)
    k.box('solid', (0, 1.5, -4.42), (10.6, 2.3, 0.05), '#10181d', 0.4)
    k.box('light', (0, 1.5, -4.395), (10.4, 2.1, 0.01), '#ffe2ac')
    for i in range(8): k.box('solid', (-5.2 + 10.4 * i / 7, 1.5, -4.38), (0.08, 2.3, 0.05), B)
    k.box('solid', (0, 0.62, -4.38), (10.6, 0.08, 0.05), B)
    rnd = random.Random(2)
    for i in range(18):                                    # crates and gas bottles along the front
        x = -6.0 + i * 0.36 if i < 7 else (3.4 + (i - 7) * 0.27)
        if i < 7: k.box('solid', (x, 0.3 + 0.32 * (i % 2), -3.95), (0.34, 0.3, 0.34), rnd.choice(['#d3322a', '#1b5fae', '#e8b32a']), r=0.02)
        else: k.lathe('solid', [(0.0, 0.1), (0.11, 0.12), (0.11, 0.62), (0.05, 0.72), (0.0, 0.74)], '#f0f0ec', 10, c=(x, 0, -3.95))
    x = -13.6                                              # price sign by the road
    k.box('concrete', (x, 0.2, 7.5), (2.6, 0.4, 1.2), '#c4bfb2')
    for s in (-1, 1): k.box('solid', (x + s * 0.95, 3.5, 7.5), (0.2, 6.6, 0.3), '#e8e4d8')
    k.box('solid', (x, 6.2, 7.5), (2.5, 2.0, 0.42), A, r=0.06)
    k.box('solid', (x, 3.9, 7.5), (2.3, 2.3, 0.36), '#14181b', r=0.04)
    for zs, a in ((1, 0.0), (-1, math.pi)):
        M = T(x, 0, 7.5) @ RY(a)
        k.text('solid', 'COLIBRÍ', 0.62, 0.03, B, m=M @ T(0, 5.42, 0.21))
        k.lathe('solid', [(0.0, 0.05), (0.3, 0.04), (0.34, 0.0)], C, 20, m=M @ T(0, 6.6, 0.22) @ RX(math.pi / 2))
        for i, (n, p, c) in enumerate((('VERDE', '23.49', '#38d67a'), ('ROJA', '25.19', '#ff5a4a'), ('DIESEL', '24.85', '#ffd24a'))):
            k.text('solid', n, 0.3, 0.02, '#e9e6db', m=M @ T(-0.58, 4.52 - 0.68 * i, 0.19), font=FONT_UP)
            k.text('light', p, 0.44, 0.02, c, m=M @ T(0.5, 4.46 - 0.68 * i, 0.19), font=FONT_UP)
    k.export('gas_station', OUT)


def lighthouse():
    k = Kit()
    k.box('concrete', (0, 0.4, 0), (9, 0.8, 9), '#bdb7aa', r=0.1)
    prof = [(3.1, 0.8), (2.95, 2.5), (2.72, 5.0), (2.5, 7.5), (2.3, 10.0), (2.12, 12.5), (1.98, 15.0), (1.9, 17.5)]
    for i, (a, b) in enumerate(zip(prof, prof[1:])):
        k.lathe('solid', [a, b], '#f3efe4' if i % 2 == 0 else '#c8322b', 28)
    for i in range(4):                                     # windows up the stairs
        y, r = 3.4 + 3.6 * i, 3.0 - 0.09 * (3.4 + 3.6 * i) + 0.12
        a = i * 1.3
        M = RY(a) @ T(0, y, r - 0.22)
        k.box('solid', (0, 0, 0), (0.7, 1.1, 0.3), '#e4dccb', m=M); k.box('light', (0, 0, 0.16), (0.44, 0.84, 0.02), '#ffd58a', m=M)
    k.box('wood', (0, 2.0, 2.95), (1.2, 2.3, 0.3), '#7a5230')
    k.lathe('solid', [(1.9, 17.5), (2.7, 17.7), (2.7, 17.95), (0.0, 17.95)], '#5d6066', 28, smooth=False)
    for i in range(20):
        a = 2 * math.pi * i / 20; b = 2 * math.pi * (i + 1) / 20
        p = lambda t, y, r=2.55: (r * math.cos(t), y, r * math.sin(t))
        k.tube('solid', p(a, 17.95), p(a, 18.95), 0.025, '#33363b', 0.7, 5)
        for y in (18.45, 18.95): k.tube('solid', p(a, y), p(b, y), 0.025, '#33363b', 0.7, 5)
    for i in range(10):
        a = 2 * math.pi * i / 10
        k.tube('solid', (1.35 * math.cos(a), 17.95, 1.35 * math.sin(a)), (1.35 * math.cos(a), 20.6, 1.35 * math.sin(a)), 0.05, '#2c2f33', 0.7, 6)
    k.lathe('light', [(0.0, 18.4), (0.5, 18.6), (0.62, 19.2), (0.5, 19.8), (0.0, 20.0)], '#fff1c4', 16)
    k.lathe('solid', [(1.75, 20.55), (1.6, 20.75), (0.9, 21.6), (0.12, 22.1), (0.1, 23.0), (0.0, 23.0)], '#c8322b', 28)
    k.box('solid', (6.6, 2.1, -1.2), (5.0, 2.8, 5.6), '#f3efe4', r=0.03)     # the keeper's house
    k.sheet('solid', [[(3.9, 3.4, 1.9), (6.6, 4.9, 1.9), (9.3, 3.4, 1.9)], [(3.9, 3.4, -4.3), (6.6, 4.9, -4.3), (9.3, 3.4, -4.3)]], '#b4472e', smooth=False)
    for z, n in ((1.6, 1), (-4.0, -1)): k.add('solid', [(4.1, 3.5, z), (9.1, 3.5, z), (6.6, 4.85, z)][::n], [(0, 1, 2)], '#f3efe4')
    k.box('wood', (6.6, 1.75, 1.62), (1.0, 2.1, 0.08), '#2a6f8f')
    for x in (4.9, 8.3): k.box('solid', (x, 2.2, 1.62), (0.9, 1.0, 0.08), '#2a6f8f'); k.box('light', (x, 2.2, 1.67), (0.72, 0.82, 0.02), '#ffd58a')
    k.export('lighthouse', OUT)


def mast():
    k = Kit()                                              # red and white lattice tower, 42 m
    H, n = 42.0, 14
    w = lambda y: 1.9 * (1 - y / H) + 0.28
    corner = lambda i, y: (w(y) * (1 if i in (0, 3) else -1), y, w(y) * (1 if i < 2 else -1))
    for s in range(n):
        y0, y1 = H * s / n, H * (s + 1) / n
        c = SIGN_R if (s // 2) % 2 == 0 else WHITE
        for i in range(4):
            j = (i + 1) % 4
            k.tube('solid', corner(i, y0), corner(i, y1), 0.07, c, 0.3, 5)
            k.tube('solid', corner(i, y0), corner(j, y1), 0.035, c, 0.3, 4); k.tube('solid', corner(j, y0), corner(i, y1), 0.035, c, 0.3, 4)
            k.tube('solid', corner(i, y1), corner(j, y1), 0.035, c, 0.3, 4)
    k.tube('solid', (0, H, 0), (0, H + 5, 0), 0.05, WHITE, 0.5, 6)
    for y, a in ((30, 0.3), (33, 2.5), (27, 4.2)):
        k.lathe('solid', [(0.0, 0.25), (0.5, 0.2), (0.95, 0.0), (0.9, -0.05), (0.0, 0.12)], '#eceae4', 18, m=RY(a) @ T(0, y, w(y) + 0.4) @ RX(math.pi / 2))
    for y in (H + 5, 28, 14): k.lathe('light', [(0, -0.16), (0.16, 0.0), (0.0, 0.18)], '#ff2a1a', 8, c=(0, y, 0) if y > H else (w(y) + 0.05, y, w(y) + 0.05))
    k.box('concrete', (0, 0.2, 0), (5, 0.4, 5), '#b3aea3')
    k.box('solid', (4.6, 1.3, 0), (2.6, 2.4, 2.2), '#dfd9c9', r=0.04)
    k.export('radio_mast', OUT)


def turbines():
    k = Kit()                                              # modern wind turbine: tower and nacelle, 46 m
    k.lathe('solid', [(1.55, 0.0), (1.4, 12.0), (1.2, 26.0), (0.95, 45.0), (0.0, 45.2)], '#eceff0', 24)
    k.box('solid', (0, 46.0, -0.9), (2.0, 1.9, 5.4), '#eceff0', r=0.4)
    k.lathe('light', [(0, -0.2), (0.2, 0.0), (0.0, 0.2)], '#ff2a1a', 8, c=(0, 47.3, -2.6))
    k.export('turbine_tower', OUT)
    k = Kit()                                              # its rotor, turning around z at the origin
    k.lathe('solid', [(1.0, -0.8), (1.0, 0.2), (0.7, 0.9), (0.0, 1.3)], '#eceff0', 20, m=RX(math.pi / 2))
    for b in range(3):
        rows = []
        for i in range(12):
            t = i / 11; y = 0.6 + 19.5 * t; c = (1.0 if i == 0 else 1.9 * (1 - t) ** 0.8 + 0.18); tw = math.radians(26 * (1 - t) ** 2 + 3)
            sec = [(-0.3, 0), (0.0, 0.11), (0.45, 0.07), (0.72, 0), (0.45, -0.03), (0.0, -0.07), (-0.3, 0)]
            rows.append([(x * c * math.cos(tw) - z * c * math.sin(tw), y, x * c * math.sin(tw) + z * c * math.cos(tw)) for x, z in sec])
        k.sheet('solid', rows, '#eceff0' , m=RZ(2 * math.pi * b / 3))
        k.sheet('solid', [rows[10], rows[11]], SIGN_R, m=RZ(2 * math.pi * b / 3) @ Matrix.Scale(1.02, 4))
    k.export('turbine_rotor', OUT, ao=False)
    k = Kit()                                              # ranch windmill: a wooden-looking tower with a tank
    H = 9.0
    w = lambda y: 1.25 * (1 - y / H) + 0.14
    cr = lambda i, y: (w(y) * (1 if i in (0, 3) else -1), y, w(y) * (1 if i < 2 else -1))
    for s in range(5):
        y0, y1 = H * s / 5, H * (s + 1) / 5
        for i in range(4):
            j = (i + 1) % 4
            k.tube('solid', cr(i, y0), cr(i, y1), 0.05, '#8c8f92', 0.7, 5); k.tube('solid', cr(i, y0), cr(j, y1), 0.022, '#8c8f92', 0.7, 4); k.tube('solid', cr(i, y1), cr(j, y1), 0.03, '#8c8f92', 0.7, 4)
    k.box('solid', (0, H + 0.25, -0.2), (0.3, 0.35, 1.0), '#6d6f73', 0.6)
    k.tube('solid', (0, H + 0.25, -0.6), (0, H + 0.25, -2.2), 0.03, '#6d6f73', 0.6, 5)
    V = [(0.01, H - 0.1, -2.0), (0.01, H + 0.6, -2.0), (0.01, H + 0.8, -3.2), (0.01, H - 0.3, -3.2)]
    k.add('solid', V, [(0, 1, 2, 3)], '#c8322b'); k.add('solid', [(-x, y, z) for x, y, z in V], [(3, 2, 1, 0)], '#c8322b')
    k.lathe('concrete', [(2.1, 0.0), (2.1, 1.1), (1.9, 1.1), (1.9, 0.85), (0.0, 0.85)], '#b1aa9b', 24, c=(3.9, 0, 0), smooth=False)
    k.lathe('solid', [(1.9, 0.9), (0.0, 0.9)], '#1d4a55', 24, c=(3.9, 0, 0), metal=0.4)
    k.export('windpump_tower', OUT)
    k = Kit()
    for i in range(18):
        a = 2 * math.pi * i / 18
        V = [(-0.06, 0.45, -0.05), (0.09, 0.45, 0.05), (0.2, 1.5, 0.08), (-0.14, 1.5, -0.08)]
        k.add('solid', V, [(0, 1, 2, 3)], '#b9bec2', 0.8, m=RZ(a)); k.add('solid', [(x, y, z - 0.006) for x, y, z in V], [(3, 2, 1, 0)], '#9ba0a5', 0.8, m=RZ(a))
        for r in (0.8, 1.42):
            p = lambda t: (r * math.cos(t), r * math.sin(t), -0.03)
            k.tube('solid', p(a), p(a + 2 * math.pi / 18), 0.012, '#8c8f92', 0.8, 4)
    k.lathe('solid', [(0.0, 0.14), (0.16, 0.08), (0.16, -0.1), (0.0, -0.12)], '#c8322b', 10, m=RX(math.pi / 2))
    k.export('windpump_rotor', OUT, ao=False)


JOBS = {'guardrail': guardrail, 'delineator': delineator, 'signs': signs, 'shrine': shrine, 'boulders': boulders, 'gas_station': gas_station,
        'lighthouse': lighthouse, 'mast': mast, 'turbines': turbines}
for j in (sys.argv[1:] or JOBS):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    JOBS[j]()
