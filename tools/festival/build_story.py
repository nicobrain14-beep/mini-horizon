"""The game's own models for the story's second chapter, by code (same kit as build_models.py):
the light plane and its propeller, the banner it tows, the fallen comet and the crates (spare parts, fireworks).

    <python with bpy> tools/festival/build_story.py [job ...]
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
GLASS, CREAMY = '#0d1319', '#f4ecdb'


def ring(hw, yc, hh, e, n):
    sg = lambda v, p: math.copysign(abs(v) ** p, v)
    return [(hw * sg(math.cos(math.tau * j / n), 2 / e), yc + hh * sg(math.sin(math.tau * j / n), 2 / e)) for j in range(n + 1)]


def loft(k, secs, color, n=24, metal=0.0, mat='solid', m=None):
    """A body along z through sections (z, half width, middle y, half height, squareness), z growing."""
    k.sheet(mat, [[(x, y, s[0]) for x, y in ring(*s[1:], n)] for s in secs], color, metal=metal, m=m)


def foil(t, chord, thick):
    """A wing section, leading edge at z = 0: over the top to the back, and back underneath."""
    up = [(0.0, 0.0), (0.03, 0.42), (0.1, 0.78), (0.28, 1.0), (0.55, 0.78), (0.8, 0.36), (1.0, 0.03)]
    lo = [(0.8, -0.1), (0.5, -0.2), (0.2, -0.28), (0.05, -0.22), (0.0, 0.0)]
    return [(z * chord, y * thick) for z, y in up + lo]


def plane():
    """A high-wing light plane, 8 m long and 10.8 m across, nose to -z, wheels on y = 0."""
    k = Kit()
    secs = [(-3.0, 0.34, 1.3, 0.3, 2.2), (-2.92, 0.43, 1.3, 0.39, 2.3), (-2.6, 0.5, 1.29, 0.46, 2.6), (-2.0, 0.53, 1.27, 0.51, 2.8), (-1.55, 0.55, 1.26, 0.54, 3.0),
            (-0.9, 0.58, 1.25, 0.56, 3.2), (0.0, 0.59, 1.25, 0.57, 3.2), (0.9, 0.55, 1.28, 0.55, 3.0), (1.6, 0.44, 1.36, 0.47, 2.6), (2.6, 0.3, 1.47, 0.35, 2.4),
            (3.6, 0.18, 1.57, 0.25, 2.2), (4.5, 0.08, 1.66, 0.16, 2.0), (4.75, 0.03, 1.7, 0.08, 2.0)]
    loft(k, secs, CREAMY, 32)
    at = lambda z: next(tuple(a[q] + (b[q] - a[q]) * (z - a[0]) / (b[0] - a[0]) for q in range(5)) for a, b in zip(secs, secs[1:]) if a[0] <= z <= b[0])
    # the festival's sash, three colours along both sides, and the belly
    for lo, hi, col in ((-0.03, -0.12, PINK), (-0.13, -0.24, ORANGE), (-0.33, -2.0, TEAL)):
        for s in (1, -1):
            rows = []
            for i in range(45):
                z = -2.96 + 7.6 * i / 44; _, hw, yc, hh, e = at(z); base = 1.2 + 0.075 * (z + 1.0); row = []
                for j in range(9 if col == TEAL else 3):
                    t = j / (8 if col == TEAL else 2)
                    y = max(base + lo + (hi - lo) * t, yc - hh * 0.999) if col != TEAL else yc + (base + lo - yc) * (1 - t) - hh * t ** 0.6 * (t > 0)
                    y = min(max(y, yc - hh), yc + hh)
                    x = hw * max(1 - abs((y - yc) / hh) ** e, 0) ** (1 / e)
                    row.append((s * (x + 0.006), y - (0.006 if y < yc - hh * 0.8 else 0), z))
                rows.append(row if s < 0 else row[::-1])
            k.sheet('solid', rows, col)
    k.sheet('solid', [[(0, 1.3, -3.02)] * 13, [(x * 0.98, y, -3.0) for x, y in ring(0.34, 1.3, 0.3, 2.2, 12)]], '#2a2c30')   # cowl front
    for x in (-0.2, 0.2): k.box('solid', (x, 1.36, -3.02), (0.18, 0.16, 0.04), '#050506', r=0.02)
    # the cabin's glass, its pillars and roof
    cab = [(-1.75, 0.4, 1.7, 0.06, 3.0), (-1.45, 0.46, 1.78, 0.2, 3.2), (-1.0, 0.5, 1.84, 0.38, 3.4), (-0.6, 0.51, 1.86, 0.42, 3.4), (0.5, 0.5, 1.86, 0.42, 3.4),
           (1.1, 0.44, 1.82, 0.34, 3.2), (1.75, 0.3, 1.74, 0.16, 2.8), (2.0, 0.2, 1.72, 0.06, 2.4)]
    loft(k, cab, GLASS, 28, metal=0.55)
    for z, w in ((-0.62, 0.075), (0.42, 0.075), (1.12, 0.06)):
        s = min(cab, key=lambda c: abs(c[0] - z))
        for x in (-1, 1): k.box('solid', (x * (s[1] + 0.005), 1.92, z), (0.035, 0.62, w), CREAMY, r=0.01)
    for x in (-1, 1): k.path('solid', [(x * 0.44, 1.78, -1.55), (x * 0.5, 2.22, -0.95), (x * 0.5, 2.26, 0.5), (x * 0.4, 2.12, 1.35)], 0.03, CREAMY, n=6)
    # wing, with ailerons drawn by a dark gap, and its struts
    def wing_color(v): return ORANGE if abs(v.x) > 4.85 else (PINK if abs(v.x) > 4.6 else (TEAL if abs(v.x) > 4.42 else CREAMY))
    rows = []
    for x in [-5.4, -5.36, -5.2, -4.9, -4.86, -4.84, -4.61, -4.59, -4.43, -4.41, -3.0, -1.5, -0.5, 0.5, 1.5, 3.0, 4.41, 4.43, 4.59, 4.61, 4.84, 4.86, 4.9, 5.2, 5.36, 5.4]:
        a = abs(x); ch = 1.52 - 0.2 * max(a - 2.5, 0) / 2.9; tip = 1.0 if a < 5.2 else (0.8 if a < 5.3 else (0.45 if a < 5.39 else 0.05))
        rows.append([(x, 2.3 + 0.028 * a + y, -0.95 + 0.1 * max(a - 2.5, 0) / 2.9 + (1 - tip) * ch * 0.3 + z * (0.4 + 0.6 * tip)) for z, y in foil(0, ch, 0.17 * tip)])
    k.sheet('solid', rows, wing_color)
    for s in (-1, 1):
        for x0, x1 in ((0.75, 2.75), (2.85, 4.9)):         # flap and aileron lines
            k.box('solid', (s * (x0 + x1) / 2, 2.352 + 0.028 * (x0 + x1) / 2, 0.2), (x1 - x0, 0.012, 0.025), '#3a3d42')
        k.tube('solid', (s * 0.52, 0.95, -0.35), (s * 2.7, 2.32, -0.35), 0.045, CREAMY, n=8)
        k.tube('solid', (s * 0.52, 0.95, 0.25), (s * 2.7, 2.33, 0.05), 0.035, CREAMY, n=8)
        k.lathe('light', [(0.0, -0.06), (0.06, 0.0), (0.0, 0.08)], '#ff2a1a' if s < 0 else '#2aff6a', 8, c=(s * 5.42, 2.46, -0.6))
        # tailplane
        t = []
        for a in (0.0, 0.5, 1.2, 1.62, 1.7):
            ch = 0.92 - 0.24 * a; tp = 1.0 if a < 1.6 else 0.1
            t.append([(s * a, 1.68 + y, 3.75 + 0.14 * a + z) for z, y in foil(0, ch * (1 if tp == 1 else 0.7), 0.07 * tp)])
        k.sheet('solid', t if s > 0 else [r[::-1] for r in t][::1], lambda v: ORANGE if abs(v.x) > 1.25 else CREAMY)
        # wheels: leg, fairing and tyre
        k.tube('solid', (s * 0.45, 0.85, 0.15), (s * 1.12, 0.32, 0.2), 0.045, CREAMY, r2=0.035, n=8)
        k.lathe('solid', [(0.0, -0.09), (0.16, -0.09), (0.21, -0.05), (0.21, 0.05), (0.16, 0.09), (0.0, 0.09)], '#17181a', 18, m=T(s * 1.16, 0.21, 0.22) @ RZ(math.pi / 2))
        k.sheet('solid', [[(s * 1.16 + x, 0.3 + y, z) for x, y in ring(w, 0, h, 2.4, 14)] for z, w, h in ((-0.2, 0.02, 0.03), (-0.1, 0.1, 0.13), (0.15, 0.13, 0.16), (0.45, 0.09, 0.1), (0.72, 0.01, 0.02))], TEAL)
    k.tube('solid', (0, 0.9, -2.35), (0, 0.32, -2.5), 0.045, CREAMY, n=8)
    k.lathe('solid', [(0.0, -0.08), (0.14, -0.08), (0.18, -0.04), (0.18, 0.04), (0.14, 0.08), (0.0, 0.08)], '#17181a', 18, m=T(0, 0.18, -2.52) @ RZ(math.pi / 2))
    # fin and rudder: the +x side from the back to the front, then the other
    f = []
    for y, z0, ch, tp in ((1.7, 3.1, 1.6, 1.0), (2.05, 3.62, 1.12, 1.0), (2.6, 3.95, 0.86, 1.0), (2.98, 4.15, 0.68, 0.8), (3.06, 4.25, 0.5, 0.1)):
        sec = foil(0, ch, 0.05 * tp); up = [(z, abs(t)) for z, t in sec[:7]]
        f.append([(w, y, z0 + z) for z, w in up[::-1]] + [(-w, y, z0 + z) for z, w in up[1:]])
    k.sheet('solid', f, lambda v: ORANGE if v.y > 2.7 else (PINK if v.y > 2.5 else (TEAL if v.y > 2.35 else CREAMY)))
    k.lathe('light', [(0.0, -0.05), (0.05, 0.0), (0.0, 0.07)], '#ff3a2a', 8, c=(0, 3.1, 4.45))
    k.lathe('light', [(0.0, -0.04), (0.07, 0.0), (0.0, 0.04)], '#fff4d8', 10, m=T(0, 1.08, -2.98) @ RX(math.pi / 2))
    for s in (-1, 1):
        k.text('solid', 'XB-SOL', 0.34, 0.006, '#2a2c30', m=T(s * 0.375, 1.43, 2.2) @ RY(s * math.pi / 2 - 0.15 * s), font=FONT_UP)
    k.tube('solid', (0.3, 0.86, -2.1), (0.34, 0.7, -1.95), 0.04, '#5a5c60', 0.8, 8, caps=True)
    k.export('avioneta', OUT, floor=False)
    k = Kit()                                              # its propeller, turning around z at the origin
    k.lathe('solid', [(0.0, 0.36), (0.09, 0.3), (0.17, 0.16), (0.2, 0.0), (0.0, 0.0)], ORANGE, 18, m=RX(-math.pi / 2))
    for b in range(2):
        rows = []
        for i in range(9):
            t = i / 8; y = 0.1 + 0.86 * t; c = 0.17 * math.sin(math.pi * (0.18 + 0.72 * t)) + 0.02; tw = math.radians(52 - 34 * t)
            sec = [(-0.5, 0), (-0.15, 0.1), (0.3, 0.07), (0.5, 0), (0.3, -0.04), (-0.15, -0.05), (-0.5, 0)]
            rows.append([(x * c * math.cos(tw) - z * c * math.sin(tw), y, -0.08 + x * c * math.sin(tw) + z * c * math.cos(tw)) for x, z in sec])
        k.sheet('solid', rows, lambda v: '#f7b500' if v.y > 0.86 else '#1b1c1f', m=RZ(math.pi * b))
    k.export('avioneta_helice', OUT, ao=False)


def warp(k, f):
    for p in k.parts.values(): p[0] = [Vector(f(v)) for v in p[0]]


def banner():
    """The banner the plane tows: 17 m of cloth behind a pole (at the origin, running to +z)."""
    k = Kit()
    L, H, n = 17.0, 1.9, 60
    k.sheet('cloth', [[(0, H / 2 - H * i / 4, 1.0 + L * j / n) for j in range(n + 1)] for i in range(5)], CREAMY)
    for y in (H / 2 - 0.08, -H / 2 + 0.08):
        for x in (0.012, -0.012): k.sheet('cloth', [[(x, y + 0.09 * s, 1.0 + L * j / n) for j in range(n + 1)] for s in (1, -1)], PINK if y > 0 else TEAL)
    for s in (1, -1):
        k.text('cloth', 'FESTIVAL HORIZONTE', 1.65, 0.0, ORANGE, m=T(s * 0.03, -0.55, 1.0 + L / 2) @ RY(s * math.pi / 2), colors=None)
    k.tube('solid', (0, -H / 2 - 0.05, 1.0), (0, H / 2 + 0.05, 1.0), 0.03, '#d8d9da', 0.6, 6)
    for y in (H / 2, 0, -H / 2): k.tube('solid', (0, y, 1.0), (0, 0, -1.6), 0.008, '#3a3c40', n=4)
    k.tube('solid', (0, 0, -1.6), (0, 0.5, -9.0), 0.008, '#3a3c40', n=4)
    def f(v):
        t = max(v.z - 1.0, 0) / L; a = 0.42 * t ** 0.7
        return (v.x + a * math.sin(v.z * 0.95 + v.y * 0.35), v.y - 0.5 * t * t + 0.12 * t * math.sin(v.z * 0.6), v.z)
    warp(k, f)
    k.export('manta', OUT, ao=False)


def rock(k, c, r, seed, color, mat='rock', squash=(1, 1, 1), sub=3, rough=0.55):
    import bmesh
    bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=1.0)
    V = []
    for v in bm.verts:
        p = v.co.normalized(); q = p * 1.3 + Vector((seed * 7.1, seed * 3.3, 0))
        d = 1 + rough * noise.fractal(q, 1.0, 2.0, 4) * 0.55 - 0.16 * abs(noise.noise(q * 2.6))
        V.append(Vector(c) + Vector((p.x * squash[0], p.y * squash[1], p.z * squash[2])) * r * d)
    k.add(mat, V, [tuple(v.index for v in f.verts) for f in bm.faces], color, 0.0, sub > 3)
    bm.free()


def comet():
    """What fell from the sky: a cracked stone, still glowing, in a small crater (7 m across)."""
    rng = random.Random(4)
    k = Kit()
    n, rows = 36, []
    prof = [(3.9, -0.25), (3.3, 0.12), (2.75, 0.5), (2.3, 0.62), (1.9, 0.42), (1.4, 0.1), (0.7, 0.02), (0.05, 0.0)]
    for r, y in prof:
        rows.append([(r * (1 + 0.09 * noise.noise(Vector((math.cos(a) * 1.7, math.sin(a) * 1.7, r)))) * math.cos(a),
                      y * (1 + 0.55 * noise.noise(Vector((math.cos(a) * 2.6, math.sin(a) * 2.6, 9 + r * 0.6)))), r * math.sin(a))
                     for a in (math.tau * (j % n) / n for j in range(n + 1))])
    k.sheet('rock', [r[::-1] for r in rows], '#4a3d33')
    rock(k, (0, 0.95, 0), 1.15, 2, '#7d726a', squash=(1.05, 0.9, 1.0), sub=4)
    for i in range(26):                                    # glowing shards through the cracks
        a = rng.uniform(0, math.tau); e = rng.uniform(-0.5, 1.2)
        d = Vector((math.cos(a) * math.cos(e), math.sin(e), math.sin(a) * math.cos(e))); s = rng.uniform(0.1, 0.2)
        p = Vector((0, 0.95, 0)) + d * 1.02
        u = d.cross(Vector((0.3, 1, 0.2))).normalized(); w = d.cross(u)
        V = [p + d * rng.uniform(0.28, 0.62), p + u * s, p + w * s * 0.8, p - u * s, p - w * s * 0.8]
        k.add('light', V, [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 1)], '#8fe9ff' if i % 3 else '#ffe9a8', 0.0)
    for i in range(16):
        a = rng.uniform(0, math.tau); r = rng.uniform(1.6, 4.4)
        rock(k, (r * math.cos(a), 0.12, r * math.sin(a)), rng.uniform(0.09, 0.28), 10 + i, '#d8d2cc', sub=2)
    k.export('cometa', OUT)


def crates():
    def crate(k, w, h, d, m=None):
        for x in (-1, 1):
            for z in (-1, 1): k.box('wood', (x * (w / 2 - 0.05), h / 2, z * (d / 2 - 0.05)), (0.1, h, 0.1), '#b9986a', m=m)
        for i in range(4):
            y = 0.09 + (h - 0.18) * i / 3
            for z in (-1, 1): k.box('wood', (0, y, z * (d / 2 + 0.012)), (w + 0.05, (h - 0.1) / 4.6, 0.028), ('#d9b98a', '#cbab7c')[i % 2], m=m)
            for x in (-1, 1): k.box('wood', (x * (w / 2 + 0.012), y, 0), (0.028, (h - 0.1) / 4.6, d + 0.02), ('#cbab7c', '#d9b98a')[i % 2], m=m)
        k.box('wood', (0, 0.05, 0), (w, 0.04, d), '#9a7c52', m=m)
    k = Kit()                                              # spare parts: a wheel, a radiator and a filter in a crate
    crate(k, 1.2, 0.72, 0.9)
    k.lathe('solid', [(0.17, -0.1), (0.3, -0.11), (0.35, -0.06), (0.35, 0.06), (0.3, 0.11), (0.17, 0.1)], '#1a1b1d', 24, m=T(-0.22, 0.74, 0.02) @ RX(1.2))
    k.lathe('solid', [(0.0, -0.03), (0.17, -0.09), (0.19, 0.0), (0.17, 0.09), (0.0, 0.03)], '#c9ccd0', 20, metal=0.9, m=T(-0.22, 0.74, 0.02) @ RX(1.2))
    M = T(0.3, 0.7, 0) @ RZ(-0.25)
    k.box('solid', (0, 0, 0), (0.09, 0.62, 0.66), '#2c2f33', 0.4, m=M)
    for i in range(12): k.box('solid', (0.05, -0.26 + 0.047 * i, 0), (0.02, 0.014, 0.6), '#aeb4ba', 0.8, m=M)
    k.tube('solid', (0.05, 0.62, 0.28), (0.05, 0.92, 0.28), 0.09, ORANGE, n=14, caps=True)
    k.export('caja_piezas', OUT)
    k = Kit()                                              # fireworks: a bunch of rockets standing in a crate
    crate(k, 1.0, 0.62, 0.8)
    rng = random.Random(7)
    for i in range(5):
        for j in range(4):
            x, z = -0.36 + 0.18 * i + rng.uniform(-.02, .02), -0.26 + 0.17 * j + rng.uniform(-.02, .02); y = 0.62 + rng.uniform(0.0, 0.3)
            c = PARTY[(i * 2 + j) % 5]
            k.tube('wood', (x, 0.1, z), (x, y, z), 0.01, '#c7a679', n=4)
            k.tube('solid', (x, y - 0.12, z), (x, y + 0.24, z), 0.05, c, n=10, caps=True)
            k.tube('solid', (x, y + 0.02, z), (x, y + 0.08, z), 0.053, CREAMY, n=10)
            k.lathe('solid', [(0.066, 0.0), (0.0, 0.14)], YELLOW if c != YELLOW else PINK, 10, c=(x, y + 0.24, z), smooth=False)
    k.box('solid', (0, 0.36, 0.435), (0.72, 0.28, 0.012), '#c8202a'); k.text('solid', 'COHETES', 0.22, 0.004, CREAMY, m=T(0, 0.29, 0.444), font=FONT_UP)
    k.export('caja_cohetes', OUT)


JOBS = {'plane': plane, 'banner': banner, 'comet': comet, 'crates': crates}
for j in (sys.argv[1:] or JOBS):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    JOBS[j]()
