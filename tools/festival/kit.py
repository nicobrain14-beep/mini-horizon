"""Small modelling kit on top of bpy for the game's own models (tools/festival/build_models.py).

Everything is written in the game's axes (x right, y up, z towards the viewer; 1 unit = 1 m) and exported to .glb
without textures: colours are vertex colours with baked ambient occlusion, and the materials are only names
("solid", "cloth", "light", "wood", "screen", "concrete") that scripts/world/festival/kit_materials.gd swaps for
the game's shaders. In "solid" the colour's alpha is how metallic it is; in "light" it is the blink group.
"""
import math, os
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
FONT = os.path.join(ROOT, 'assets', 'fonts', 'BarlowCondensed-ExtraBoldItalic.ttf')
FONT_UP = os.path.join(ROOT, 'assets', 'fonts', 'BarlowCondensed-SemiBold.ttf')


def lin(c):
    """'#rrggbb' or 0..1 sRGB -> linear."""
    if isinstance(c, str):
        c = [int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c[:3])


ORANGE, PINK, YELLOW, TEAL, PURPLE = '#ff5a1f', '#f23a82', '#ffbe2e', '#12b5b0', '#5f3bd6'
WHITE, CREAM, BLACK, GREY, STEEL = '#f2f0ea', '#efe3c8', '#17181b', '#6f747a', '#b9bec4'
PARTY = [ORANGE, PINK, YELLOW, TEAL, PURPLE]


class Kit:
    def __init__(self):
        self.parts = {}                                   # material -> [verts, faces, colours, uvs, smooth]

    def _p(self, mat):
        return self.parts.setdefault(mat, [[], [], [], [], []])

    def add(self, mat, verts, faces, color, metal=0.0, smooth=False, uvs=None, m=None):
        p = self._p(mat)
        n = len(p[0])
        col = (*lin(color), metal) if not callable(color) else None
        for i, v in enumerate(verts):
            v = Vector(v)
            p[2].append(col if col else (*lin(color(v)), metal))
            p[0].append(m @ v if m else v)
            p[3].append(uvs[i] if uvs else (0.0, 0.0))
        for f in faces:
            p[1].append(tuple(n + i for i in f))
            p[4].append(smooth)

    # -------------------------------------------------- primitives
    def box(self, mat, c, s, color, metal=0.0, yaw=0.0, r=0.0, m=None):
        """A box (each face its own vertices), with chamfered edges when r > 0."""
        h = [x / 2 for x in s]
        T = Matrix.Translation(Vector(c)) @ Matrix.Rotation(yaw, 4, 'Y')
        if m: T = m @ T
        V, F = [], []
        if r <= 0:
            for ax in range(3):
                for sg in (-1, 1):
                    a, b = (ax + 1) % 3, (ax + 2) % 3
                    q = []
                    for u, w in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                        v = [0, 0, 0]; v[ax] = sg * h[ax]; v[a] = u * h[a]; v[b] = w * h[b]; q.append(v)
                    if sg < 0: q.reverse()
                    F.append(tuple(range(len(V), len(V) + 4))); V += q
        else:
            r = min(r, *[x * 0.49 for x in h])
            corner = {}
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        sgn = (sx, sy, sz)
                        for ax in range(3):
                            v = [sgn[k] * (h[k] - (0 if k == ax else r)) for k in range(3)]
                            corner[(sgn, ax)] = v
            def quad(pts, out):
                a, b, c_ = Vector(pts[0]), Vector(pts[1]), Vector(pts[2])
                if (b - a).cross(c_ - a).dot(Vector(out)) < 0: pts = pts[::-1]
                F.append(tuple(range(len(V), len(V) + len(pts)))); V.extend(pts)
            for ax in range(3):
                a, b = (ax + 1) % 3, (ax + 2) % 3
                for sg in (-1, 1):
                    pts = []
                    for u, w in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                        s3 = [0, 0, 0]; s3[ax] = sg; s3[a] = u; s3[b] = w; pts.append(corner[(tuple(s3), ax)])
                    o = [0, 0, 0]; o[ax] = sg; quad(pts, o)
                for u in (-1, 1):                          # the edges along `ax`
                    for w in (-1, 1):
                        s0 = [0, 0, 0]; s0[ax] = -1; s0[a] = u; s0[b] = w
                        s1 = list(s0); s1[ax] = 1
                        o = [0, 0, 0]; o[a] = u; o[b] = w
                        quad([corner[(tuple(s0), a)], corner[(tuple(s1), a)], corner[(tuple(s1), b)], corner[(tuple(s0), b)]], o)
            for sx in (-1, 1):
                for sy in (-1, 1):
                    for sz in (-1, 1):
                        quad([corner[((sx, sy, sz), k)] for k in range(3)], (sx, sy, sz))
        self.add(mat, V, F, color, metal, m=T)

    def tube(self, mat, a, b, r, color, metal=0.0, n=6, r2=None, caps=False, m=None):
        a, b = Vector(a), Vector(b)
        d = b - a
        if d.length < 1e-5: return
        d.normalize()
        u = d.cross(Vector((0, 1, 0)) if abs(d.y) < 0.95 else Vector((1, 0, 0))).normalized()
        w = d.cross(u)
        r2 = r if r2 is None else r2
        V, F = [], []
        for i in range(n):
            t = math.tau * i / n
            o = u * math.cos(t) + w * math.sin(t)
            V += [a + o * r, b + o * r2]
        for i in range(n):
            j = (i + 1) % n
            F.append((2 * i, 2 * j, 2 * j + 1, 2 * i + 1))
        self.add(mat, V, F, color, metal, True, m=m)
        if caps:
            for p, rr, rev in ((a, r, True), (b, r2, False)):
                if rr < 1e-4: continue
                ring = [p + (u * math.cos(math.tau * i / n) + w * math.sin(math.tau * i / n)) * rr for i in range(n)]
                self.add(mat, ring, [tuple(range(n))[::-1] if rev else tuple(range(n))], color, metal, m=m)

    def path(self, mat, pts, r, color, metal=0.0, n=6):
        for a, b in zip(pts, pts[1:]): self.tube(mat, a, b, r, color, metal, n)

    def truss(self, a, b, w, color=STEEL, bay=None, r=0.035, metal=0.9, up=(0, 1, 0), tri=False):
        """An aluminium truss from a to b: four chords, rungs and diagonals."""
        a, b = Vector(a), Vector(b)
        d = (b - a); L = d.length; d.normalize()
        up = Vector(up)
        if abs(d.dot(up)) > 0.95: up = Vector((1, 0, 0))
        s = d.cross(up).normalized(); u = s.cross(d)
        cs = [(-1, -1), (1, -1), (1, 1), (-1, 1)] if not tri else [(-1, -0.6), (1, -0.6), (0, 1)]
        off = [(s * x + u * y) * (w / 2) for x, y in cs]
        for o in off: self.tube('solid', a + o, b + o, r, color, metal, 5)
        n = max(1, round(L / (bay or w * 1.2)))
        for i in range(n + 1):
            p = a + d * (L * i / n)
            for k in range(len(off)):
                q = off[(k + 1) % len(off)]
                if i in (0, n): self.tube('solid', p + off[k], p + q, r * 0.7, color, metal, 4)
                if i < n:
                    p2 = a + d * (L * (i + 1) / n)
                    x, y = (off[k], q) if i % 2 == 0 else (q, off[k])
                    self.tube('solid', p + x, p2 + y, r * 0.6, color, metal, 4)

    def lathe(self, mat, profile, color, n=16, c=(0, 0, 0), metal=0.0, m=None, smooth=True, gores=None):
        """profile: [(radius, y)...]; gores(i, n, k) -> colour of a column (balloons, parasols)."""
        c = Vector(c)
        for i in range(n):
            t0, t1 = math.tau * i / n, math.tau * (i + 1) / n
            V, F = [], []
            for (r, y) in profile:
                V += [c + Vector((r * math.cos(t0), y, r * math.sin(t0))), c + Vector((r * math.cos(t1), y, r * math.sin(t1)))]
            for k in range(len(profile) - 1):
                f = (2 * k, 2 * k + 2, 2 * k + 3, 2 * k + 1)
                F.append(f)
            self.add(mat, V, F, gores(i, n) if gores else color, metal, smooth, m=m)

    def sheet(self, mat, rows, color, two=True, smooth=True, m=None, uv=None, metal=0.0):
        """A surface through rows of points (all the same length)."""
        nr, nc = len(rows), len(rows[0])
        V = [p for r in rows for p in r]
        U = [uv(j / (nc - 1), i / (nr - 1)) if uv else (j / (nc - 1), i / (nr - 1)) for i in range(nr) for j in range(nc)]
        F = [(i * nc + j, i * nc + j + 1, (i + 1) * nc + j + 1, (i + 1) * nc + j) for i in range(nr - 1) for j in range(nc - 1)]
        self.add(mat, V, F, color, metal, smooth, U, m)

    def text(self, mat, s, size, depth, color, m=None, align='CENTER', font=FONT, metal=0.0, fatten=0.0, colors=None):
        """Letters standing up (facing +z, bottom at y = 0, x centred). colors: one per letter."""
        chunks = [(s, 0.0, color)]
        if colors:
            chunks, x = [], 0.0
            for i, ch in enumerate(s):
                w = self._advance(ch, size, font)
                chunks.append((ch, x, colors[i % len(colors)])); x += w
            chunks = [(ch, cx - x / 2 if align == 'CENTER' else cx, c) for ch, cx, c in chunks]
            align = 'LEFT'
        for ch, x, col in chunks:
            if ch.strip() == '': continue
            cu = bpy.data.curves.new('t', 'FONT')
            cu.body = ch; cu.size = size; cu.extrude = depth / 2 if depth > 0.035 else 0.0; cu.align_x = align; cu.offset = fatten
            cu.resolution_u = 3 if size > 0.5 else 2
            cu.font = bpy.data.fonts.load(font, check_existing=True)
            o = bpy.data.objects.new('t', cu); bpy.context.collection.objects.link(o)
            me = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
            V = [Vector((v.co.x + x, v.co.y, v.co.z)) for v in me.vertices]
            F = [tuple(p.vertices) for p in me.polygons]
            # flat faces need their own vertices (front, back and sides)
            V2, F2 = [], []
            for f in F:
                F2.append(tuple(range(len(V2), len(V2) + len(f)))); V2 += [V[i] for i in f]
            self.add(mat, V2, F2, col, metal, m=m)
            bpy.data.objects.remove(o)

    def _advance(self, ch, size, font):
        def width(t):
            cu = bpy.data.curves.new('t', 'FONT'); cu.body = t; cu.size = size
            cu.font = bpy.data.fonts.load(font, check_existing=True)
            o = bpy.data.objects.new('t', cu); bpy.context.collection.objects.link(o)
            bpy.context.view_layer.update()
            w = o.dimensions.x; bpy.data.objects.remove(o); return w
        return width('H' + ch + 'H') - width('HH')

    def bulbs(self, pts, r=0.07, color='#ffd9a0', group=None):
        for i, p in enumerate(pts):
            g = (i % 4) / 4 if group is None else group
            V = [(r, 0, 0), (-r, 0, 0), (0, r, 0), (0, -r, 0), (0, 0, r), (0, 0, -r)]
            F = [(2, 4, 0), (2, 0, 5), (2, 5, 1), (2, 1, 4), (3, 0, 4), (3, 5, 0), (3, 1, 5), (3, 4, 1)]
            self.add('light', V, F, color, g, m=Matrix.Translation(Vector(p)))

    def sun(self, c, R, z, m=None, mat='solid', glow=False):
        """The festival's emblem: a sun on the horizon in stripes, with rays."""
        cols = [YELLOW, '#ffa126', ORANGE, '#f9455a', PINK]
        c = Vector(c)
        bands = 5
        for b in range(bands):
            y0, y1 = b / bands, (b + 0.8 + 0.2 * b / bands) / bands
            V, F = [], []
            n = 5
            for i in range(n + 1):
                y = (y0 + (y1 - y0) * i / n) * R
                x = math.sqrt(max(R * R - y * y, 0))
                for zz in (z / 2, -z / 2): V += [c + Vector((-x, y, zz)), c + Vector((x, y, zz))]
            for i in range(n):
                k = i * 4
                F += [(k, k + 1, k + 5, k + 4), (k + 3, k + 2, k + 6, k + 7), (k + 1, k + 3, k + 7, k + 5), (k + 2, k, k + 4, k + 6)]
            F += [(2, 3, 1, 0), (n * 4, n * 4 + 1, n * 4 + 3, n * 4 + 2)]
            V2, F2 = [], []
            for f in F:
                F2.append(tuple(range(len(V2), len(V2) + 4))); V2 += [V[i] for i in f]
            self.add(mat, V2, F2, cols[bands - 1 - b], 0.0, m=m)
        for k in range(9):
            t = math.pi * (k + 0.5) / 9
            d = Vector((math.cos(t), math.sin(t), 0)); s = Vector((-d.y, d.x, 0))
            q = [c + d * R * 1.12 - s * R * 0.05, c + d * R * 1.12 + s * R * 0.05, c + d * R * 1.42]
            f = [Vector((0, 0, z / 2)), Vector((0, 0, -z / 2))]
            V = [p + f[0] for p in q] + [p + f[1] for p in q]
            F = [(0, 2, 1), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)]
            V2, F2 = [], []
            for ff in F:
                F2.append(tuple(range(len(V2), len(V2) + len(ff)))); V2 += [V[i] for i in ff]
            self.add(mat, V2, F2, YELLOW if k % 2 else ORANGE, 0.0, m=m)

    # -------------------------------------------------- finish
    def bake_ao(self, reach=2.5, rays=20, floor=True, strength=0.75):
        """Darkens corners and undersides: rays from each vertex over its hemisphere."""
        V, F = [], []
        for mat, p in self.parts.items():
            if mat in ('light',): continue
            o = len(V); V += p[0]; F += [tuple(o + i for i in f) for f in p[1]]
        if not F: return
        tree = BVHTree.FromPolygons(V, F)
        dirs = []
        for i in range(rays):
            z = 1 - (i + 0.5) / rays; t = i * 2.399963
            s = math.sqrt(1 - z * z); dirs.append(Vector((s * math.cos(t), s * math.sin(t), z)))
        for mat, p in self.parts.items():
            if mat in ('light', 'screen'): continue
            nrm = [Vector((0, 0, 0)) for _ in p[0]]
            for f in p[1]:
                a, b, c = p[0][f[0]], p[0][f[1]], p[0][f[2]]
                n = (b - a).cross(c - a)
                for i in f: nrm[i] += n
            memo = {}
            for i, v in enumerate(p[0]):
                n = nrm[i]
                if n.length < 1e-9: continue
                n.normalize()
                key = (round(v.x, 2), round(v.y, 2), round(v.z, 2), round(n.x, 1), round(n.y, 1), round(n.z, 1))
                if key not in memo:
                    q = n.to_track_quat('Z', 'Y')
                    hit = 0.0
                    for d in dirs:
                        w = q @ d
                        if mat == 'cloth' and w.dot(n) < 0.2: continue
                        r = tree.ray_cast(v + n * 0.03, w, reach)
                        if r[3] is not None: hit += 1 - r[3] / reach
                        elif floor and w.y < -0.05:
                            dist = v.y / -w.y
                            if 0 <= dist < reach: hit += (1 - dist / reach) * 0.7
                    memo[key] = 1 - strength * hit / rays
                k = memo[key]
                c = p[2][i]
                p[2][i] = (c[0] * k, c[1] * k, c[2] * k, c[3])

    def export(self, name, out, ao=True, floor=True, origin=(0, 0, 0)):
        if ao: self.bake_ao(floor=floor)
        bpy.ops.wm.read_factory_settings(use_empty=True)
        me = bpy.data.meshes.new(name)
        V, F, C, U, S, M = [], [], [], [], [], []
        mats = list(self.parts)
        for k, mat in enumerate(mats):
            p = self.parts[mat]; o = len(V)
            V += p[0]; F += [tuple(o + i for i in f) for f in p[1]]
            C += p[2]; U += p[3]; S += p[4]; M += [k] * len(p[1])
        og = Vector(origin)
        me.from_pydata([(v.x - og.x, -(v.z - og.z), v.y - og.y) for v in V], [], F)
        for mat in mats:
            mm = bpy.data.materials.new(mat); mm.use_nodes = True
            if mat in ('cloth',): mm.use_backface_culling = False
            me.materials.append(mm)
        me.polygons.foreach_set('material_index', M)
        me.polygons.foreach_set('use_smooth', S)
        ca = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT')
        ca.data.foreach_set('color', [x for c in C for x in c])
        me.color_attributes.active_color = ca
        uv = me.uv_layers.new(name='UVMap')
        for l in me.loops: uv.data[l.index].uv = U[l.vertex_index]
        me.update()
        o = bpy.data.objects.new(name, me); bpy.context.collection.objects.link(o)
        path = os.path.join(out, name + '.glb')
        bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, export_vertex_color='ACTIVE',
                export_all_vertex_colors=False, export_materials='EXPORT', export_animations=False)
        tris = sum(len(f) - 2 for f in F)
        lo = [round(min(v[i] for v in V), 2) for i in range(3)]; hi = [round(max(v[i] for v in V), 2) for i in range(3)]
        print(f'{name:22s} {tris:6d} tris  {lo} {hi}  {os.path.getsize(path) // 1024} KB  {mats}', flush=True)
