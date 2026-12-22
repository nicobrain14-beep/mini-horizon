"""The game's own street models, by code (same kit as build_models.py):
- banca: the cast-iron bench of every Mexican plaza, white with a green slatted seat at 45 cm (people sit on it)
- taxi_sign: the lit sign on the roof of the taxis
- microbus, camion_redilas: the traffic's town bus and stake-bed cargo truck, with the nodes and material names of the
  cars (Body, Wheel_FL..RR; Paint, glass, HeadLight, TailLight), so CarModel and CarController drive them like a car.

    <python with bpy> tools/festival/build_street.py [job ...]
"""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
import bpy
from mathutils import Matrix, Vector

PROPS = os.path.join(ROOT, 'assets', 'models', 'props', 'own')
CARS = os.path.join(ROOT, 'assets', 'models', 'cars')
T = lambda x, y, z: Matrix.Translation((x, y, z))
RX = lambda a: Matrix.Rotation(a, 4, 'X')
RY = lambda a: Matrix.Rotation(a, 4, 'Y')
RZ = lambda a: Matrix.Rotation(a, 4, 'Z')


def arc(c, r, a0, a1, n, x):
    """Points of an arc in the (z, y) plane at x."""
    return [Vector((x, c[1] + r * math.sin(a0 + (a1 - a0) * i / n), c[0] + r * math.cos(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


# ---------------------------------------------------------------- the bench (seat towards +z)
def banca():
    k = Kit(); iron, wood = '#e9ebe6', '#2f6b4a'
    W = 1.56
    for x in (-W / 2 + 0.06, 0.0, W / 2 - 0.06):
        r = 0.019
        leg = [Vector((x, 0.0, 0.27)), Vector((x, 0.05, 0.235)), Vector((x, 0.22, 0.2)), Vector((x, 0.36, 0.23)), Vector((x, 0.43, 0.26))]
        k.path('solid', leg, r, iron, 0.25, 5)
        back = [Vector((x, 0.0, -0.27)), Vector((x, 0.05, -0.23)), Vector((x, 0.24, -0.16)), Vector((x, 0.42, -0.17)), Vector((x, 0.62, -0.23)), Vector((x, 0.88, -0.31))]
        k.path('solid', back, r, iron, 0.25, 5)
        k.path('solid', [Vector((x, 0.425, 0.26)), Vector((x, 0.41, 0.05)), Vector((x, 0.42, -0.17))], r, iron, 0.25, 5)
        k.path('solid', arc((0.03, 0.17), 0.15, 0.25, math.pi - 0.25, 7, x), 0.013, iron, 0.25, 4)          # the arch between the legs
        for z, s in ((0.1, 1), (-0.05, -1)):                                                              # scrolls under the seat
            k.path('solid', [Vector((x, 0.33 + 0.05 * math.sin(a) * (1 - a / 9), z + s * 0.05 * math.cos(a) * (1 - a / 9))) for a in [i * 0.9 for i in range(8)]], 0.009, iron, 0.25, 4)
        if x != 0.0:                                                                                      # arm rest, curling at the front
            k.path('solid', [Vector((x, 0.66, -0.24)), Vector((x, 0.68, -0.08)), Vector((x, 0.665, 0.12)), Vector((x, 0.63, 0.23)), Vector((x, 0.57, 0.26)), Vector((x, 0.54, 0.215)), Vector((x, 0.57, 0.19))], 0.02, iron, 0.25, 5)
            k.path('solid', [Vector((x, 0.43, 0.24)), Vector((x, 0.5, 0.2)), Vector((x, 0.57, 0.22)), Vector((x, 0.645, 0.2))], 0.015, iron, 0.25, 4)
    for i in range(6): k.box('solid', (0, 0.445 - 0.004 * abs(i - 2.5), 0.235 - 0.075 * i), (W, 0.024, 0.06), wood, 0.0, r=0.008)
    for i in range(4):
        y = 0.55 + 0.095 * i
        k.box('solid', (0, y, -0.195 - 0.105 * i / 3 + 0.0), (W, 0.07, 0.022), wood, 0.0, r=0.008, m=T(0, y, -0.2) @ RX(-0.3) @ T(0, -y, 0.2))
    k.export('banca', PROPS)


# ---------------------------------------------------------------- vehicles
LOOK = {'Paint': (0.5, 0.0), 'glass': (0.06, 0.0), 'HeadLight': (0.15, 0.0), 'TailLight': (0.25, 0.0), 'solid': (0.62, 0.0),
        'amber': (0.4, 0.0), 'sign': (0.4, 0.0), 'chrome': (0.22, 1.0), 'rubber': (0.88, 0.0), 'wood': (0.85, 0.0)}


def shell(k, prof, W, mats, sh=0.09, sides='Paint'):
    """A body from its side outline (z, y): a skin over it with rounded shoulders and flat sides. mats(z, y) -> material, colour."""
    P = [Vector((0, y, z)) for z, y in prof]
    c0 = sum(P, Vector()) / len(P)
    cross = [(-W / 2, 0), (-W / 2 + sh * .3, sh * .55), (-W / 2 + sh, sh), (0, sh * 1.12), (W / 2 - sh, sh), (W / 2 - sh * .3, sh * .55), (W / 2, 0)]
    rows = []
    for p in P:
        d = p - c0; d.normalize()
        rows.append([p + Vector((x, 0, 0)) + d * (h - sh) for x, h in cross])
    for i in range(len(rows)):
        j = (i + 1) % len(rows)
        mid = (P[i] + P[j]) / 2
        mat, col = mats(mid.z, mid.y)
        a, b = rows[i], rows[j]
        out = (a[4] - a[3]).cross(b[3] - a[3])            # wound to be seen from outside
        k.sheet(mat, [a, b] if out.dot(mid - c0) > 0 else [b, a], col, smooth=True)
    for s in (0, -1):
        ring = [r[s] for r in rows]
        mat, col = mats(None, None)
        nx = sum(a.y * b.z - a.z * b.y for a, b in zip(ring, ring[1:] + ring[:1]))
        k.add(sides, ring, [tuple(range(len(ring)))[::1 if (nx > 0) == (s == -1) else -1]], col)
    return rows



def panel(k, mat, pts, color, x=None, two=False):
    """A flat piece through pts (Vectors, counter-clockwise from outside)."""
    k.add(mat, pts, [tuple(range(len(pts)))], color)
    if two: k.add(mat, pts, [tuple(range(len(pts)))[::-1]], color)


def side(s, x, pts):
    """Points (z, y) on the side s (-1 left, 1 right) at |x|, wound to be seen from outside."""
    q = [Vector((s * x, y, z)) for z, y in pts]
    n = (q[1] - q[0]).cross(q[2] - q[0])
    return q if n.x * s > 0 else q[::-1]


def rrect(z0, y0, z1, y1, r, n=3):
    out = []
    for cz, cy, a in ((z1 - r, y1 - r, 0), (z0 + r, y1 - r, math.pi / 2), (z0 + r, y0 + r, math.pi), (z1 - r, y0 + r, math.pi * 1.5)):
        for i in range(n + 1): out.append((cz + r * math.cos(a + math.pi / 2 * i / n), cy + r * math.sin(a + math.pi / 2 * i / n)))
    return out


def window(k, s, x, pts, frame='#1b1d20'):
    """A side window: rubber frame, dark inside and the glass over it."""
    c = (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))
    grow = [(c[0] + (z - c[0]) * 1.0 + math.copysign(.025, z - c[0]), y + math.copysign(.025, y - c[1])) for z, y in pts]
    panel(k, 'rubber', side(s, x + .006, grow), frame)
    panel(k, 'glass', side(s, x + .014, pts), '#0c1114')


def wheel(r, w, rim, hub, dual=False, holes=8):
    """A wheel with its middle at the origin, its outer face towards +x."""
    k = Kit(); M = RZ(-math.pi / 2)                                       # the lathe's axis (y) along +x
    h = w / 2
    prof = [(r * .62, h * .86), (r * .72, h), (r * .93, h * .96), (r, h * .7), (r, -h * .7), (r * .93, -h * .96), (r * .62, -h)]
    k.lathe('rubber', prof, '#17181a', 22, m=M)
    if dual:
        k.lathe('rubber', [(a, y - w * 1.08) for a, y in prof], '#17181a', 22, m=M)
    k.lathe('solid', [(r * .62, h * .86), (r * .6, h * .55), (r * .5, h * .3), (r * .3, h * .5), (r * .22, h * .62)], rim, 22, m=M)
    k.lathe('chrome', [(r * .22, h * .62), (r * .2, h * .98), (r * .12, h * 1.1), (0.001, h * 1.12)], hub, 12, m=M)
    for i in range(holes):
        a = math.tau * i / holes
        k.lathe('solid', [(r * .055, h * .44), (0.001, h * .44)], '#0d0e10', 7, c=(0, 0, 0), m=T(0, math.cos(a) * r * .42, math.sin(a) * r * .42) @ M)
    for i in range(6):
        a = math.tau * (i + .5) / 6
        k.lathe('chrome', [(r * .035, h * .5), (r * .03, h * .72), (0.001, h * .74)], hub, 5, m=T(0, math.cos(a) * r * .27, math.sin(a) * r * .27) @ M)
    return k


def lamps(k, x, y, z, r, front=True):
    f = -1 if front else 1
    for s in (-1, 1):
        M = T(s * x, y, z) @ RX(f * math.pi / 2)
        k.lathe('chrome', [(r * 1.22, 0.0), (r * 1.18, .035), (r * .98, .04), (r * .96, .02)], '#d9dcdf', 14, m=M)
        k.lathe('HeadLight' if front else 'TailLight', [(r * .96, .025), (r * .6, .045), (0.001, .055)], '#f3f1e6' if front else '#b0141a', 14, m=M)


def arch(k, s, x, z, y, r):
    """The dark wheel arch on a flat side."""
    pts = [(z + r * math.cos(math.pi * i / 12), y + r * math.sin(math.pi * i / 12)) for i in range(13)]
    panel(k, 'rubber', side(s, x + .004, pts), '#0e0f11')
    ring = [Vector((s * (x + .02), y + (r + .02) * math.sin(math.pi * i / 12), z + (r + .02) * math.cos(math.pi * i / 12))) for i in range(13)]
    k.path('rubber', ring, .03, '#1a1b1d', 0, 5)


def export_car(name, body, wheels, at):
    """body: Kit; wheels: four Kits (outer face towards +x) at the points `at` (FL, FR, RL, RR; front = -z)."""
    body.bake_ao(reach=1.4, strength=.55)
    out = os.path.join(CARS, name); os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    made = {}
    def material(n):
        if n not in made:
            m = bpy.data.materials.new(n); m.use_nodes = True
            b = m.node_tree.nodes['Principled BSDF']; b.inputs['Roughness'].default_value, b.inputs['Metallic'].default_value = LOOK[n]
            if n == 'glass': b.inputs['Base Color'].default_value = (.03, .04, .045, 1); b.inputs['Alpha'].default_value = .96
            if n in ('amber', 'sign'):                     # small lit things that are not headlights (CarModel finds those by name)
                b.inputs['Emission Color'].default_value = (1.0, .32, .03, 1) if n == 'amber' else (1.0, .62, .2, 1); b.inputs['Emission Strength'].default_value = .8
            made[n] = m
        return made[n]
    tris, lo, hi = 0, [9] * 3, [-9] * 3
    for nm, k, pos, flip in [('Body', body, (0, 0, 0), False)] + [(n, w, p, i % 2 == 0) for i, (n, w, p) in enumerate(zip(('Wheel_FL', 'Wheel_FR', 'Wheel_RL', 'Wheel_RR'), wheels, at))]:
        me = bpy.data.meshes.new(nm); V, F, C, U, S, M = [], [], [], [], [], []
        mats = list(k.parts)
        for i, mat in enumerate(mats):
            p = k.parts[mat]; o = len(V)
            V += [Vector((-v.x, v.y, -v.z)) for v in p[0]] if flip else p[0]          # the left wheels: turned half round
            F += [tuple(o + j for j in f) for f in p[1]]; C += p[2]; U += p[3]; S += p[4]; M += [i] * len(p[1])
        me.from_pydata([(v.x, -v.z, v.y) for v in V], [], F)
        for mat in mats: me.materials.append(material(mat))
        me.polygons.foreach_set('material_index', M); me.polygons.foreach_set('use_smooth', S)
        ca = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT')
        ca.data.foreach_set('color', [x for c in C for x in (*c[:3], 1.0)]); me.color_attributes.active_color = ca
        uv = me.uv_layers.new(name='UVMap')
        for l in me.loops: uv.data[l.index].uv = (V[l.vertex_index].z + V[l.vertex_index].x, V[l.vertex_index].y)
        me.update()
        ob = bpy.data.objects.new(nm, me); ob.location = (pos[0], -pos[2], pos[1]); bpy.context.collection.objects.link(ob)
        tris += sum(len(f) - 2 for f in F)
        if nm == 'Body':
            lo = [min(v[i] for v in V) for i in range(3)]; hi = [max(v[i] for v in V) for i in range(3)]
    path = os.path.join(out, name + '.glb')
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, export_vertex_color='ACTIVE', export_all_vertex_colors=False,
            export_materials='EXPORT', export_animations=False)
    print(f'{name:18s} {tris:6d} tris  body {[round(v, 2) for v in lo]} {[round(v, 2) for v in hi]}  {os.path.getsize(path) // 1024} KB', flush=True)


def microbus():
    """The town bus: rounded, painted below, white above, a rack with luggage on the roof, its route over the windscreen."""
    k = Kit(); rng = random.Random(4)
    W, X = 2.2, 1.1
    prof = [(-3.38, .44), (-3.5, .6), (-3.52, 1.26), (-3.36, 2.34), (-3.2, 2.62), (-2.8, 2.78), (2.8, 2.78), (3.2, 2.66), (3.4, 2.36), (3.5, 1.2), (3.48, .56), (3.38, .44)]
    CREAM = '#efe9da'
    def mats(z, y): return ('Paint', '#ffffff') if z is None or 1.2 > y > .5 or abs(z) > 3.3 and y < 1.9 else ('solid', CREAM) if y > 1.2 else ('rubber', '#17181a')
    shell(k, prof, W, mats)
    for s in (-1, 1):
        # the upper half in cream, stripes, name
        up = [(-3.3, 1.28), (3.4, 1.28), (3.31, 2.3), (3.12, 2.56), (2.76, 2.69), (-2.76, 2.69), (-3.1, 2.53), (-3.24, 2.3)]
        panel(k, 'solid', side(s, X + .003, up), CREAM)
        panel(k, 'solid', side(s, X + .005, [(-3.38, 1.02), (3.42, 1.02), (3.42, 1.12), (-3.38, 1.12)]), CREAM)
        panel(k, 'chrome', side(s, X + .008, [(-3.36, 1.255), (3.42, 1.255), (3.42, 1.29), (-3.36, 1.29)]), '#cfd3d6')
        z0 = -2.05 if s > 0 else -2.25
        n = 6 if s < 0 else 5
        ww = (3.15 - z0) / n
        for i in range(n): window(k, s, X, rrect(z0 + ww * i + .05, 1.46, z0 + ww * (i + 1) - .05, 2.24, .07))
        for i in range(n): k.box('chrome', (s * (X + .02), 1.88, z0 + ww * (i + .5)), (.01, .018, ww - .1), '#8f9499')      # the sliding halves
        if s < 0: window(k, s, X, [(-3.12, 1.46), (-2.42, 1.46), (-2.42, 2.24), (-3.0, 2.24)])
        for z in (-2.25, 2.0): arch(k, s, X, z, .46, .53)
        m = T(s * (X + .012), .74, .45) @ RY(s * math.pi / 2)
        k.text('solid', 'LÍNEA DEL VALLE', .23, .0, CREAM, m=m, font=FONT)
        k.box('TailLight', (s * .86, .92, 3.5), (.2, .3, .05), '#b0141a', r=.02)
        k.box('amber', (s * .98, .98, -3.5), (.1, .12, .05), '#ff9a2a', r=.02)
        k.box('solid', (s * .62, .92, 3.52), (.12, .3, .03), '#e8e6dc', r=.01)
        # mirror
        k.path('rubber', [Vector((s * 1.05, 2.25, -3.3)), Vector((s * 1.27, 2.22, -3.42)), Vector((s * 1.27, 2.02, -3.42))], .016, '#17181a')
        k.box('rubber', (s * 1.27, 1.9, -3.42), (.17, .3, .05), '#17181a', r=.02)
    # the door on the right: two glazed leaves and a step
    panel(k, 'rubber', side(1, X + .006, rrect(-3.14, .5, -2.12, 2.34, .06)), '#17181a')
    for z in (-3.08, -2.6):
        panel(k, 'Paint', side(1, X + .012, rrect(z, .56, z + .42, 1.12, .03)), '#ffffff')
        panel(k, 'glass', side(1, X + .014, rrect(z, 1.16, z + .42, 2.28, .05)), '#0c1114')
    k.box('chrome', (X + .03, 1.3, -2.61), (.025, .5, .025), '#cfd3d6')
    k.box('rubber', (X - .1, .42, -2.63), (.3, .05, .95), '#17181a')
    # windscreen in two panes, wipers
    zf = lambda y: -3.52 + (y - 1.26) * .16 / 1.08 - .012
    panel(k, 'rubber', [Vector((x, y, zf(y) + .004)) for x, y in ((.99, 1.36), (-.99, 1.36), (-.93, 2.3), (.93, 2.3))], '#17181a')
    for a, b, c, d in ((-.95, -.03, -.9, -.03), (.03, .95, .03, .9)):
        panel(k, 'glass', [Vector((x, y, zf(y) - .006)) for x, y in ((b, 1.41), (a, 1.41), (c, 2.26), (d, 2.26))], '#0c1114')
    for x in (-.45, .5): k.tube('rubber', (x, 1.38, zf(1.38) - .02), (x + .34, 1.78, zf(1.78) - .02), .01, '#101113')
    # back window
    panel(k, 'rubber', [Vector((x, y, 3.5 - (y - 1.2) * .1 / 1.16 + .006)) for x, y in ((-.84, 1.42), (.84, 1.42), (.8, 2.2), (-.8, 2.2))], '#17181a')
    panel(k, 'glass', [Vector((x, y, 3.5 - (y - 1.2) * .1 / 1.16 + .014)) for x, y in ((-.8, 1.46), (.8, 1.46), (.76, 2.16), (-.76, 2.16))], '#0c1114')
    # the route, lit
    k.box('rubber', (0, 2.48, -3.36), (1.5, .27, .16), '#101113', r=.03)
    k.text('sign', 'CENTRO - PLAZA', .19, .0, '#ffd27a', m=T(0, 2.415, -3.445) @ RY(math.pi), font=FONT_UP)
    # nose: grille, lamps, bumpers, plate
    k.box('rubber', (0, .86, -3.51), (1.16, .32, .03), '#101113', r=.01)
    for i in range(5): k.box('chrome', (0, .74 + .06 * i, -3.535), (1.14, .022, .02), '#cfd3d6')
    lamps(k, .8, .86, -3.52, .115)
    for z, f in ((-3.58, -1), (3.56, 1)):
        k.box('chrome', (0, .52, z), (2.16, .2, .13), '#c8ccd0', r=.04)
        k.box('solid', (0, .55, z + f * .07), (.34, .16, .01), '#f2f0ea')
    # the rack with luggage
    for x in (-.86, .86):
        k.tube('chrome', (x, 2.98, -1.5), (x, 2.98, 2.7), .018, '#b9bec4')
        for i in range(7): k.tube('chrome', (x, 2.76, -1.5 + .7 * i), (x, 2.98, -1.5 + .7 * i), .014, '#b9bec4', n=5)
    for i in range(7): k.tube('chrome', (-.86, 2.84, -1.5 + .7 * i), (.86, 2.84, -1.5 + .7 * i), .014, '#b9bec4', n=5)
    for z in (-1.5, 2.7): k.tube('chrome', (-.86, 2.98, z), (.86, 2.98, z), .018, '#b9bec4')
    z = -1.2
    for c, L in (('#8a5a34', .7), ('#b5323a', .5), ('#d9c79c', .85), ('#2f5d8a', .55), ('#c98a2b', .6)):
        k.box('solid', (rng.uniform(-.25, .25), 2.84 + .17, z + L / 2), (rng.uniform(.9, 1.3), .32, L), c, r=.07, yaw=rng.uniform(-.12, .12)); z += L + .08
    # ladder at the back
    for x in (-.98, -.72): k.tube('chrome', (x, 1.0, 3.55), (x, 2.8, 3.4), .014, '#b9bec4', n=5)
    for i in range(6): k.tube('chrome', (-.98, 1.15 + .3 * i, 3.54 - .024 * i), (-.72, 1.15 + .3 * i, 3.54 - .024 * i), .012, '#b9bec4', n=5)
    ws = [wheel(.42, .24, '#e4e2d8', '#d4d8db') for _ in range(2)] + [wheel(.42, .24, '#e4e2d8', '#d4d8db', dual=True) for _ in range(2)]
    export_car('microbus', k, ws, [(-.99, .42, -2.25), (.99, .42, -2.25), (-1.0, .42, 2.0), (1.0, .42, 2.0)])


def camion_redilas():
    """The cargo truck: a round-nosed cab and a bed with wooden rails, loaded with crates of oranges and sacks."""
    k = Kit(); rng = random.Random(9)
    W, X = 2.0, 1.0
    prof = [(-3.18, .58), (-3.3, .78), (-3.28, 1.2), (-3.14, 1.4), (-2.25, 1.56), (-1.78, 2.28), (-1.55, 2.4), (-.72, 2.42), (-.52, 2.3), (-.46, 1.5), (-.46, .58)]
    def mats(z, y): return ('Paint', '#ffffff') if z is None or y > .6 else ('rubber', '#17181a')
    shell(k, prof, W, mats, sh=.13)
    for s in (-1, 1):
        window(k, s, X, [(-1.98, 1.62), (-.8, 1.62), (-.8, 2.14), (-1.66, 2.14)])
        k.box('rubber', (s * (X + .012), 1.88, -1.62), (.016, .52, .035), '#17181a')
        for q in ([(-2.0, .72), (-2.02, 1.55)], [(-.72, .72), (-.72, 2.2)]):                               # the door's lines
            k.box('rubber', (s * (X + .002), (q[0][1] + q[1][1]) / 2, q[0][0]), (.008, q[1][1] - q[0][1], .014), '#141516')
        k.box('chrome', (s * (X + .025), 1.42, -.92), (.03, .03, .15), '#cfd3d6', r=.01)
        k.box('chrome', (s * (X + .004), 1.2, -1.8), (.014, .035, 2.6), '#cfd3d6')
        arch(k, s, X, -2.35, .48, .54)
        k.box('rubber', (s * .93, .52, -1.2), (.24, .05, .95), '#1d1f22', r=.02)                            # step
        k.path('chrome', [Vector((s * .98, 1.72, -1.95)), Vector((s * 1.24, 1.8, -2.05)), Vector((s * 1.24, 2.06, -2.05)), Vector((s * .98, 2.1, -1.75))], .013, '#b9bec4', n=5)
        k.box('chrome', (s * 1.24, 1.93, -2.06), (.16, .27, .04), '#b9bec4', r=.02)
        k.box('amber', (s * .84, .93, -3.33), (.13, .09, .04), '#ff9a2a', r=.015)
        k.box('TailLight', (s * .82, .84, 3.28), (.2, .13, .05), '#b0141a', r=.02)
        k.box('rubber', (s * .82, .55, 2.55), (.5, .42, .02), '#17181a')                                  # mud flaps
        k.lathe('chrome', [(.001, -.42), (.24, -.42), (.25, -.36), (.25, .36), (.24, .42), (.001, .42)], '#a9aeb3', 14, m=T(s * .72, .72, .35) @ RX(math.pi / 2))      # fuel tanks
    zf = lambda y: -2.25 + (y - 1.56) * .47 / .72 - .02
    panel(k, 'rubber', [Vector((x, y, zf(y) + .0)) for x, y in ((.88, 1.6), (-.88, 1.6), (-.8, 2.24), (.8, 2.24))], '#17181a')
    for a, b, c, d in ((-.84, -.02, -.77, -.02), (.02, .84, .02, .77)):
        panel(k, 'glass', [Vector((x, y, zf(y) - .012)) for x, y in ((b, 1.64), (a, 1.64), (c, 2.2), (d, 2.2))], '#0c1114')
    panel(k, 'glass', [Vector((x, y, -.47 + .0)) for x, y in ((-.6, 1.65), (.6, 1.65), (.6, 2.1), (-.6, 2.1))], '#0c1114')
    # nose
    k.box('rubber', (0, 1.02, -3.31), (1.08, .42, .04), '#101113', r=.02)
    for i in range(6): k.box('chrome', (0, .86 + .065 * i, -3.34), (1.1, .026, .025), '#cfd3d6')
    lamps(k, .76, 1.08, -3.3, .12)
    k.box('chrome', (0, .64, -3.4), (2.04, .22, .12), '#c8ccd0', r=.04)
    k.box('solid', (0, .66, -3.465), (.34, .16, .01), '#f2f0ea'); k.box('solid', (0, .7, 3.33), (.34, .16, .01), '#f2f0ea')
    k.box('solid', (0, 2.57, -1.32), (1.5, .24, .05), '#f3e9cf', r=.02)                                        # its name over the cab
    k.text('solid', 'EL CONSENTIDO', .2, .0, '#b5242c', m=T(0, 2.505, -1.348) @ RY(math.pi), font=FONT_UP)
    for x in (-.6, -.3, 0, .3, .6): k.box('amber', (x, 2.74, -1.32), (.09, .06, .06), '#ffb13a', r=.015)
    # chassis and bed
    for x in (-.42, .42): k.box('rubber', (x, .74, 1.0), (.1, .2, 4.6), '#1b1d20')
    k.box('wood', (0, .98, 1.46), (2.2, .1, 3.66), '#7a5634')
    k.box('rubber', (0, .9, 1.46), (2.24, .08, 3.7), '#232528')
    k.box('chrome', (0, .62, 3.3), (2.1, .14, .1), '#7d8288', r=.02)
    red, plank = '#a3322b', '#a57a4a'
    for s in (-1, 1):
        for i in range(6): k.box('solid', (s * 1.09, 1.62, -.32 + .714 * i), (.07, 1.3, .08), red)
        for j in range(5): k.box('wood', (s * 1.05, 1.18 + .25 * j, 1.46), (.03, .15, 3.62), plank if j != 4 else red)
    for z, f in ((-.35, 1), (3.27, -1)):
        for x in (-.72, 0, .72): k.box('solid', (x, 1.62, z), (.08, 1.3, .07), red)
        for j in range(5): k.box('wood', (0, 1.18 + .25 * j, z + f * .04), (2.1, .15, .03), plank if j != 4 else red)
    k.text('solid', 'YA LLEGUÉ', .26, .0, '#fff3d6', m=T(0, 1.83, 3.247), font=FONT)
    for a in range(3):                                                                                # crates of oranges
        for b in range(2):
            c = Vector((-.5 + b * 1.0, 1.03, .1 + a * .85))
            for t in range(2):
                y = c.y + .42 * t
                for sx in (-1, 1): k.box('wood', (c.x + sx * .42, y + .19, c.z), (.02, .3, .72), '#c79a5e')
                for sz in (-1, 1): k.box('wood', (c.x, y + .19, c.z + sz * .36), (.84, .3, .02), '#c79a5e')
            for i in range(4):
                for j in range(3):
                    k.lathe('solid', [(.001, -.095), (.08, -.05), (.095, .01), (.06, .075), (.001, .095)], rng.choice(['#f08a1c', '#f39a22', '#e87a12']), 7,
                            c=(c.x - .29 + .195 * i, y + .33 + rng.uniform(-.01, .04), c.z - .24 + .24 * j))
    for i in range(5):                                                                                 # sacks at the back
        k.box('solid', (-.7 + .35 * i, 1.2 + .0, 2.86), (.33, .36, .62), ['#d8c8a2', '#cdbb90', '#e0d2b0'][i % 3], r=.12, yaw=rng.uniform(-.1, .1))
    for i in range(4): k.box('solid', (-.52 + .35 * i, 1.52, 2.84), (.33, .32, .6), ['#cdbb90', '#d8c8a2'][i % 2], r=.12, yaw=rng.uniform(-.15, .15))
    ws = [wheel(.44, .24, '#b5242c', '#d4d8db') for _ in range(2)] + [wheel(.44, .24, '#b5242c', '#d4d8db', dual=True) for _ in range(2)]
    export_car('camion_redilas', k, ws, [(-.92, .44, -2.35), (.92, .44, -2.35), (-.97, .44, 1.75), (.97, .44, 1.75)])


def taxi_sign():
    k = Kit()                                              # on the roof, across the car: TAXI in front and behind
    k.box('solid', (0, .02, 0), (.5, .04, .16), '#202226', r=.015)
    k.box('light', (0, .11, 0), (.46, .15, .13), '#ffe9b0', 0, r=.03)
    for f in (1, -1): k.text('solid', 'TAXI', .13, .0, '#16171a', m=T(0, .066, f * .068) @ RY(0 if f > 0 else math.pi), font=FONT_UP)
    k.export('taxi_sign', os.path.join(ROOT, 'assets', 'models', 'festival'))


if __name__ == '__main__':
    jobs = sys.argv[1:] or ['banca', 'taxi_sign', 'microbus', 'camion_redilas']
    for j in jobs: globals()[j]()
