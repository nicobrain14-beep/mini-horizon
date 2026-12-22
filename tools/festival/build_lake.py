"""Tlacotal's shore, made by code: a wooden pier, painted fishing boats (one with the butterfly nets of the lakes of
Michoacan), a palm-thatched shelter and nets hung out to dry. y = 0 is the water's surface for the pier and boats.

    <python with bpy> tools/festival/build_lake.py [names]
"""
import math, os, random, sys
import bpy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
OUT = os.path.join(ROOT, 'assets', 'models', 'festival')
PLANK, PLANK2, POST, ROPE = '#8d7355', '#7a6349', '#5d4a37', '#c9b58c'


def muelle():
    """30 m out over the water (towards -z) with a wider end; the deck is 0.85 m above the surface."""
    k = Kit(); rnd = random.Random(4); W, L, D = 3.5, 30.0, .85
    n = int(L / .24)
    for i in range(n):                                     # planks across, none quite like the next
        z = 4.0 - i * .24; w = W + rnd.uniform(-.06, .08)
        k.box('wood', (rnd.uniform(-.03, .03), D - .03 + rnd.uniform(-.008, .008), z), (w, .055, .225), rnd.choice((PLANK, PLANK2, '#99805f', '#86705a')), yaw=rnd.uniform(-.008, .008))
    for i in range(24):
        k.box('wood', (rnd.uniform(-.03, .03), D - .03, 4.0 - L - i * .24), (6.4 + rnd.uniform(-.08, .08), .055, .225), rnd.choice((PLANK, PLANK2, '#99805f')))
    for x in (-1.4, 0, 1.4): k.box('wood', (x, D - .16, 4.0 - L / 2), (.14, .2, L), POST)
    for i in range(18):                                    # the ramp up from the grass
        t = (i + .5) / 18; k.box('wood', (rnd.uniform(-.03, .03), D - .04 - 1.05 * t, 4.1 + 4.2 * t), (W, .055, .235), rnd.choice((PLANK, PLANK2, '#99805f')), m=None)
    for x in (-2.8, 0, 2.8): k.box('wood', (x, D - .16, 4.0 - L - 2.8), (.14, .2, 5.7), POST)
    for i in range(8):
        z = 1.0 - i * 3.7
        for x in (-1.74, 1.74):
            top = 1.75 if i % 2 == 0 else D + .02
            k.tube('wood', (x, -5.5, z), (x, top, z), .11, POST, n=7, r2=.1, caps=True)
        k.tube('wood', (-1.7, -.1, z), (1.7, D - .3, z), .05, POST, n=5)
    for x in (-3.05, 3.05):
        for z in (3.6 - L, 1.2 - L, -1.4 - L): k.tube('wood', (x, -5.5, z), (x, 1.75, z), .12, POST, n=7, r2=.1, caps=True)
        for z0, z1 in ((3.6 - L, 1.2 - L), (1.2 - L, -1.4 - L)):
            P = [(x, 1.6 - .32 * math.sin(math.pi * t / 6), z0 + (z1 - z0) * t / 6) for t in range(7)]; k.path('cloth', P, .022, ROPE, n=5)
    for s in (-1.74, 1.74):                                # rope between the tall posts
        for i in range(0, 6, 2):
            z0, z1 = 1.0 - i * 3.7, 1.0 - (i + 2) * 3.7
            k.path('cloth', [(s, 1.6 - .4 * math.sin(math.pi * t / 8), z0 + (z1 - z0) * t / 8) for t in range(9)], .022, ROPE, n=5)
    for z in (-2.7, -17.5): k.tube('wood', (-1.74, 1.7, z), (-1.74, 3.4, z), .06, POST, n=6); k.tube('solid', (-1.74, 3.35, z), (-1.26, 3.35, z), .025, BLACK, .5, 5); k.lathe('solid', [(.02, .28), (.17, .12), (.17, .08)], TEAL, 10, c=(-1.26, 3.0, z), metal=.2); k.bulbs([(-1.26, 3.05, z)], .08, group=1.0)
    for (x, z, r) in ((2.2, -28.6, .34), (2.75, -28.0, .3)): k.lathe('wood', [(r * .9, D), (r, D + .35), (r * .85, D + .62), (0, D + .62)], '#7f5b38', 12, c=(x, 0, z))
    for i in range(3): k.box('wood', (-2.4, D + .16 + i * .32, -29.6 + .05 * i), (.62, .3, .42), rnd.choice((TEAL, ORANGE, '#d8c9a4')), yaw=.1 * i)
    k.export('muelle', OUT, floor=False)


def hull(k, L, B, H, out, inside, band, wood=PLANK):
    """An open boat, bow towards -z: outer skin, inner skin, gunwale, benches."""
    N = 14; sec = [(0.0, -.16), (.42, -.13), (.78, .02), (.94, .2), (1.0, 1.0)]
    def beam(t): return B / 2 * (1 - max(0, (t - .45) / .55) ** 2.3) * (1 if t > .12 else .86 + .14 * t / .12)
    def sheer(t): return H * (1 + .55 * max(0, (t - .5) / .5) ** 2 + .1 * max(0, (.2 - t) / .2))
    def row(t, s, inset):
        z = L / 2 - L * t; w = max(beam(t) - inset, .012); h = sheer(t); lift = .3 * max(0, (t - .72) / .28) ** 2
        return [(s * a * w, (b if b <= .2 else h) + lift * (1 - a) + (inset if b < .1 else 0), z) for a, b in sec]
    T = [i / N for i in range(N + 1)]
    for s in (-1, 1):
        A = [row(t, s, 0) for t in T]; I = [row(t, s, .045) for t in T]
        for lo, hi, c in ((0, 3, out), (3, 4, band)):
            R = [r[lo:hi + 1] for r in A]; R = R if s > 0 else [r[::-1] for r in R]; k.sheet('solid', [r[::-1] for r in R], c)
            Q = [r[lo:hi + 1] for r in I]; Q = Q if s > 0 else [r[::-1] for r in Q]; k.sheet('solid', Q, inside)
        k.path('wood', [(p[-1][0], p[-1][1] + .01, p[-1][2]) for p in A], .035, wood, n=6)
    e = row(0, 1, 0); f = row(0, -1, 0)
    k.add('solid', f[::-1] + e[1:], [tuple(range(len(e) + len(f) - 1))], out); k.add('solid', f[::-1] + e[1:], [tuple(range(len(e) + len(f) - 1))[::-1]], inside)
    for t in (.16, .42, .66): k.box('wood', (0, sheer(t) - .16, L / 2 - L * t), (beam(t) * 1.93, .045, .26), wood)
    k.box('wood', (0, .02, 0), (B * .5, .03, L * .62), '#6f5a43')
    return beam, sheer


def lancha(name, title, out, inside, band, motor=True, nets=False):
    k = Kit(); L, B, H = 6.4, 1.62, .56
    beam, sheer = hull(k, L, B, H, out, inside, band)
    for s in (-1, 1):                                      # its name on both bows
        t = .73; x = beam(t); z = L / 2 - L * t; slope = math.atan2(beam(t - .1) - beam(t + .1), L * .2)
        m = Matrix.Translation(Vector((s * (x + .02), sheer(t) * .62, z))) @ Matrix.Rotation(s * (math.pi / 2 + slope), 4, 'Y') @ Matrix.Rotation(-.06, 4, 'X')
        k.text('solid', title, .2, .0, WHITE if out != WHITE else '#1d4f8a', m=m)
    if motor:
        k.box('solid', (0, .86, L / 2 + .1), (.26, .32, .36), '#23262b', .3, r=.05); k.box('solid', (0, .98, L / 2 + .1), (.265, .06, .365), ORANGE)
        k.tube('solid', (0, .7, L / 2 + .14), (0, -.35, L / 2 + .16), .055, '#3a3d42', .5, 7); k.tube('solid', (0, .8, L / 2 - .1), (.12, .84, L / 2 - .6), .022, BLACK, 0, 6)
    k.box('wood', (-.3, .24, .5), (.42, .26, .36), '#d9cba6', yaw=.2); k.lathe('cloth', [(.0, .3), (.2, .26), (.3, .12), (.32, .05)], '#3c7a78', 10, c=(.25, 0, 1.1))
    for s in (-1, 1): k.tube('wood', (s * .32, .45, 1.6), (s * .4, .62, -1.6), .022, '#a98b62', n=5); k.box('wood', (s * .4, .64, -1.9), (.15, .02, .6), '#a98b62')
    if nets:                                               # the butterfly nets, raised
        for s in (-1, 1):
            c = Vector((s * .75, .75, -.2)); tip = c + Vector((s * 1.55, 1.9, -.5)); a = Vector((s * .4, .3, 1)).normalized()
            rim = [c + (tip - c) * (.5 - .5 * math.cos(math.pi * t / 12)) + a * math.sin(math.pi * t / 12) * 1.15 for t in range(13)]
            rim2 = [c + (tip - c) * (.5 - .5 * math.cos(math.pi * t / 12)) - a * math.sin(math.pi * t / 12) * 1.15 for t in range(13)]
            k.tube('wood', Vector((0, .5, .1)), c + (tip - c) * 1.02, .026, '#a98b62', n=5)
            for r in (rim, rim2): k.path('wood', r, .018, '#a98b62', n=5)
            deep = Vector((s * -.25, .18, 0))
            for g in range(1, 10):                          # the mesh: threads
                t = g / 10 * 12; i = int(t); f = t - i
                p, q = rim[i].lerp(rim[min(i + 1, 12)], f), rim2[i].lerp(rim2[min(i + 1, 12)], f)
                k.path('cloth', [p.lerp(q, u / 6) + deep * math.sin(math.pi * u / 6) for u in range(7)], .006, '#efe6cc', n=3)
            for g in (-.6, -.2, .2, .6):
                P = [(rim[t].lerp(rim2[t], .5 + g / 2)) + deep * math.cos(g * math.pi / 2) * math.sin(math.pi * t / 12) for t in range(1, 12)]; k.path('cloth', P, .006, '#efe6cc', n=3)
    k.export(name, OUT, floor=False)


def palapa():
    """Six posts and a palm roof with a ragged edge, a table and two benches; y = 0 is the ground."""
    k = Kit(); rnd = random.Random(9); R = 3.3
    for i in range(6):
        a = math.tau * (i + .5) / 6; x, z = math.cos(a) * 2.5, math.sin(a) * 2.5
        k.tube('wood', (x, -.6, z), (x * 1.0, 2.35, z * 1.0), .09, '#80684b', n=7, r2=.075); k.tube('wood', (x, 2.3, z), (0, 4.05, 0), .05, '#80684b', n=5)
        b = math.tau * (i + 1.5) / 6; k.tube('wood', (x, 2.3, z), (math.cos(b) * 2.5, 2.3, math.sin(b) * 2.5), .055, '#80684b', n=5)
    for ring, (r0, y0, r1, y1, c) in enumerate(((R, 2.02, 2.1, 2.98, '#a68a55'), (2.35, 2.78, 1.2, 3.6, '#b3975f'), (1.4, 3.42, .02, 4.4, '#bfa46b'))):
        n = 44 - ring * 8
        for i in range(n):                                 # the palm in overlapping strips
            a0, a1 = math.tau * i / n, math.tau * (i + 1.25) / n; d = rnd.uniform(-.12, .06); q = rnd.uniform(.82, 1.12); e = r0 + d * .5
            col = tuple(min(1, int(c[j:j + 2], 16) / 255 * q) for j in (1, 3, 5)); lift = .03 * (i % 2)
            V = [(math.cos(a0) * e, y0 + d + lift, math.sin(a0) * e), (math.cos(a1) * e, y0 + d + lift, math.sin(a1) * e), (math.cos(a1) * r1, y1 + lift, math.sin(a1) * r1), (math.cos(a0) * r1, y1 + lift, math.sin(a0) * r1)]
            k.add('cloth', V, [(3, 2, 1, 0)], col); k.add('cloth', [(x, y - .02, z) for x, y, z in V], [(0, 1, 2, 3)], tuple(x * .55 for x in col))
    k.box('wood', (0, .74, 0), (1.9, .06, .85), PLANK)
    for x in (-.8, .8): k.box('wood', (x, .37, 0), (.09, .72, .7), POST)
    for z in (-.85, .85):
        k.box('wood', (0, .44, z), (1.9, .05, .3), PLANK2)
        for x in (-.75, .75): k.box('wood', (x, .22, z), (.08, .42, .26), POST)
    k.export('palapa', OUT)


def redes():
    """Nets drying on poles, 7 m long; y = 0 is the ground."""
    k = Kit(); X = (-3.4, -1.1, 1.2, 3.4)
    for x in X: k.tube('wood', (x, -.5, 0), (x + .04, 2.1, 0), .055, POST, n=6, r2=.045, caps=True)
    top = lambda x: 2.0 - .22 * math.sin(math.pi * ((x + 3.4) % 2.27) / 2.27)
    k.path('cloth', [(-3.4 + 6.8 * t / 24, top(-3.4 + 6.8 * t / 24), 0) for t in range(25)], .014, ROPE, n=4)
    sway = lambda x, u: .16 * math.sin(x * 2.1 + u * 1.4) * u + .06 * math.sin(x * 5.3) * u
    for i in range(46):
        x = -3.35 + 6.7 * i / 45; k.path('cloth', [(x + .04 * math.sin(i + u), top(x) - 1.45 * u / 5 - .1 * math.sin(x * 1.7) * u / 5, sway(x, u / 5)) for u in range(6)], .006, '#5fa7a0' if i % 9 else '#e8dcbc', n=3)
    for j in range(1, 11):
        u = j / 10; k.path('cloth', [(-3.35 + 6.7 * t / 30, top(-3.35 + 6.7 * t / 30) - 1.45 * u - .1 * math.sin((-3.35 + 6.7 * t / 30) * 1.7) * u, sway(-3.35 + 6.7 * t / 30, u)) for t in range(31)], .006, '#5fa7a0', n=3)
    for t in range(18): k.lathe('solid', [(0, .05), (.05, .02), (.05, -.02), (0, -.05)], ORANGE, 6, c=(-3.3 + 6.6 * t / 17, top(-3.3 + 6.6 * t / 17), .02))
    k.export('redes', OUT)


JOBS = {'muelle': muelle, 'lancha_a': lambda: lancha('lancha_a', 'LUPITA', '#1f6fb2', '#e9dfc5', YELLOW), 'lancha_b': lambda: lancha('lancha_b', 'EL CHARAL', '#d8432f', '#e9dfc5', WHITE),
        'lancha_c': lambda: lancha('lancha_c', 'MARIPOSA', '#17857f', '#d9cfae', ORANGE, False, True), 'palapa': palapa, 'redes': redes}
if __name__ == '__main__':
    for j in ([a for a in sys.argv[1:] if a in JOBS] or JOBS):
        bpy.ops.wm.read_factory_settings(use_empty=True); JOBS[j]()
