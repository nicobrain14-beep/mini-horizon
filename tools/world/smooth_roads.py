"""Smooth curves for the roads, and a map of their edges for the ground shader. Run right after build_godot_world.py.

1. meshes_a.bin: the roads come as straight pieces 4 m long, so tight curves looked like polygons (edges and painted
   lines). Every piece of asphalt, sidewalk and bridge that bends is divided along the curve that passes through its
   ends (a cubic with the road's own direction there). Heights stay on the old surface: the car feels no difference.
2. road_map.bin (a PNG inside, 1 pixel per ground vertex): R metres to the asphalt's edge (-4 .. 12, 16 steps per
   metre), G metres across from the middle of the nearest dirt road (+-8.5, 15 per metre), B metres to that middle
   (0 .. 12.7, 20 per metre). The ground shader draws gravel shoulders and wheel ruts from it.

Running it twice changes nothing (area_a.json remembers "smooth_roads")."""
import json, math, os, sys
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world'); G = os.path.join(W, 'godot')
SAG = 0.012                        # metres a straight edge may stay off the curve
MOST = 6                           # pieces at most
A = json.load(open(os.path.join(G, 'area_a.json'))); R = json.load(open(os.path.join(W, 'roads.json')))['roads']


def tangents(P):
    t = np.gradient(P[:, [0, 2]], axis=0); return t / np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-6)


def pieces(c0, c1, t0, t1, hw):
    """How many pieces the stretch between two rows of points needs."""
    bend = abs(math.atan2(t0[0] * t1[1] - t0[1] * t1[0], t0[0] * t1[0] + t0[1] * t1[1]))
    if bend > 1.4: return 1                                       # a corner, not a curve
    chord = math.hypot(c1[0] - c0[0], c1[1] - c0[1]) + hw * bend
    return min(max(math.ceil(math.sqrt(chord * bend / 8 / SAG)), 1), MOST)


def curve(c0, c1, t0, t1, s):
    """Point and direction at s (0..1) of the curve from c0 to c1 (x, z)."""
    L = math.hypot(c1[0] - c0[0], c1[1] - c0[1]); a, b = np.multiply(t0, L), np.multiply(t1, L); c0, c1 = np.asarray(c0), np.asarray(c1)
    p = (2 * s ** 3 - 3 * s ** 2 + 1) * c0 + (s ** 3 - 2 * s ** 2 + s) * a + (3 * s ** 2 - 2 * s ** 3) * c1 + (s ** 3 - s ** 2) * b
    d = (6 * s * s - 6 * s) * c0 + (3 * s * s - 4 * s + 1) * a + (6 * s - 6 * s * s) * c1 + (3 * s * s - 2 * s) * b
    n = math.hypot(*d); return p, (d / n if n > 1e-6 else np.asarray(t0))


def smooth_meshes():
    blob = open(os.path.join(G, 'meshes_a.bin'), 'rb').read()
    get = lambda e, k, w: np.frombuffer(blob, '<f4', e[k][1] // 4, e[k][0]).reshape(-1, w)
    # the bridges' rows are found again by the road's own points
    bp, bt, bh = [], [], []
    for r in R:
        if not r['bridge']: continue
        P = np.array(r['pts'], float); t = tangents(P); near = np.zeros(len(P), bool)
        for i in r['bridge']: near[max(i - 1, 0):i + 2] = True
        bp += list(P[near]); bt += list(t[near]); bh += [r['hw']] * int(near.sum())
    bp, bt, bh = np.array(bp), np.array(bt), np.array(bh); tree = cKDTree(bp[:, [0, 2]])
    out = bytearray(); index = []; before = after = 0
    for e in A['meshes']:
        mat = e['material']; pos = get(e, 'pos', 3); uv = get(e, 'uv', 2); col = get(e, 'col', 4)
        uv2 = get(e, 'uv2', 2) if 'uv2' in e else np.zeros((len(pos), 2), np.float32)
        idx = np.frombuffer(blob, '<i4', e['idx'][1] // 4, e['idx'][0]); before += len(idx) // 3
        if mat != 'water':
            Q = idx.reshape(-1, 6)[:, [0, 2, 1, 5]]                # a, b (across), cc, d (the next row)
            assert (Q[:, 1] == Q[:, 0] + 1).all() and (Q[:, 3] == Q[:, 2] + 1).all(), mat
            full = np.concatenate([pos, uv, col, uv2], 1).astype(np.float64)
            new = [full]; count = len(full); tri = []; made = {}

            def frame(row, k):
                """Middle line, direction and half width of the road at a row of vertices."""
                p0, p1 = full[row], full[row + k - 1]
                if mat == 'bridge':
                    m = (p0[[0, 2]] + p1[[0, 2]]) / 2
                    for i in tree.query_ball_point(m, 12.0):
                        d0, d1 = p0[[0, 2]] - bp[i][[0, 2]], p1[[0, 2]] - bp[i][[0, 2]]
                        if abs(d0 @ bt[i]) < .012 and abs(d1 @ bt[i]) < .012 and max(np.hypot(*d0), np.hypot(*d1)) < bh[i] + .02 and abs(p0[1] - bp[i][1]) < 3: return bp[i][[0, 2]], bt[i], bh[i]
                    return None
                w = 10 * p0[8 - 1] if mat == 'asphalt' else 1.0   # COLOR.b * 10 = half width
                o0, o1 = p0[3] * w, p1[3] * w; n = (p1[[0, 2]] - p0[[0, 2]]) / (o1 - o0); n /= np.hypot(*n)
                return p0[[0, 2]] - n * o0, np.array([n[1], -n[0]]), (w if mat == 'asphalt' else min(abs(o0), abs(o1)))
            pairs = {}
            for q, (a, b, cc, d) in enumerate(Q):
                if mat == 'asphalt':
                    k = cc - a; j = int(round((full[a][3] + 1) / 2 * (k - 1)))
                elif mat == 'sidewalk': k = 3; j = a % 3
                else: k = 2; j = a % 2
                pairs.setdefault((a - j, cc - j, k), []).append(j)
            for (r0, r1, k), cols in pairs.items():
                f0, f1 = frame(r0, k), frame(r1, k); n = 1
                if f0 is not None and f1 is not None and np.hypot(*(f1[0] - f0[0])) > .5:
                    t0, t1 = f0[1], f1[1]
                    if (f1[0] - f0[0]) @ t0 < 0: t0, t1 = -t0, -t1
                    n = pieces(f0[0], f1[0], t0, t1, f0[2])
                rows = [r0]
                for i in range(1, n):
                    s = i / n; c, t = curve(f0[0], f1[0], t0, t1, s); v = full[r0:r0 + k] * (1 - s) + full[r1:r1 + k] * s
                    side = np.array([-t[1], t[0]]); s0 = np.array([-t0[1], t0[0]])
                    off = (full[r0:r0 + k][:, [0, 2]] - f0[0]) @ s0
                    v[:, [0, 2]] = c + side[None] * off[:, None]
                    new.append(v); rows.append(count); count += k
                rows.append(r1)
                for u, w in zip(rows, rows[1:]):
                    for j in cols: tri += [u + j, w + j, u + j + 1, u + j + 1, w + j, w + j + 1]
            v = np.concatenate(new); idx = np.array(tri, np.int32); used = np.unique(idx); remap = np.full(len(v), -1); remap[used] = np.arange(len(used))
            v = v[used].astype(np.float32); idx = remap[idx].astype(np.int32); pos, uv, col, uv2 = v[:, :3], v[:, 3:5], v[:, 5:9], v[:, 9:11]
        after += len(idx) // 3
        T = idx.reshape(-1, 3); fn = np.cross(pos[T[:, 1]] - pos[T[:, 0]], pos[T[:, 2]] - pos[T[:, 0]]); nrm = np.zeros((len(pos), 3), np.float64)
        for k in range(3): np.add.at(nrm, T[:, k], fn)
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)
        if mat != 'bridge': nrm[nrm[:, 1] < 0] *= -1
        q = dict(material=mat, chunk=e['chunk'], vertices=len(pos), indices=len(idx))
        arrays = [('pos', pos), ('nrm', nrm), ('uv', uv), ('col', col)] + ([('uv2', uv2)] if mat == 'asphalt' else [])
        for name, arr in arrays: b = np.ascontiguousarray(arr, '<f4').tobytes(); q[name] = [len(out), len(b)]; out += b
        b = idx.astype('<i4').tobytes(); q['idx'] = [len(out), len(b)]; out += b; index.append(q)
    open(os.path.join(G, 'meshes_a.bin'), 'wb').write(out); A['meshes'] = index; A['smooth_roads'] = MOST
    json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
    print('triangles', before, '->', after, '|', len(out) // 1024, 'KB')


def road_map():
    n = A['vertices']; x0, z0, sp = (A['area'][k] for k in ('x0', 'z0', 'spacing'))
    edge = np.full((n, n), 99.0, np.float32); mid = np.full((n, n), 99.0, np.float32); off = np.zeros((n, n), np.float32)
    for r in R:
        P = np.array(r['pts'], float)
        if P[:, 0].max() < x0 - 20 or P[:, 0].min() > x0 + n * sp + 20 or P[:, 2].max() < z0 - 20 or P[:, 2].min() > z0 + n * sp + 20: continue
        t = tangents(P); line = []
        for i in range(len(P) - 1):
            c0, c1 = P[i][[0, 2]], P[i + 1][[0, 2]]; k = pieces(c0, c1, t[i], t[i + 1], r['hw'])
            line += [curve(c0, c1, t[i], t[i + 1], j / k)[0] for j in range(k)]
        line.append(P[-1][[0, 2]]); line = np.array(line); dirt = r['kind'] == 'dirt'; reach = 13.0 + (0 if dirt else r['hw'])
        bridge = set(r['bridge']) if len(r['bridge']) else set()
        for a, b in zip(line, line[1:]):
            i0, k0 = (np.floor((np.minimum(a, b) - reach - (x0, z0)) / sp)).astype(int); i1, k1 = (np.ceil((np.maximum(a, b) + reach - (x0, z0)) / sp)).astype(int) + 1
            i0, k0, i1, k1 = max(i0, 0), max(k0, 0), min(i1, n), min(k1, n)
            if i0 >= i1 or k0 >= k1: continue
            dx = x0 + np.arange(i0, i1)[None] * sp - a[0]; dz = z0 + np.arange(k0, k1)[:, None] * sp - a[1]; d = b - a; L = max(math.hypot(*d), 1e-6); ux, uz = d / L
            s = np.clip(dx * ux + dz * uz, 0, L); dist = np.hypot(dx - s * ux, dz - s * uz).astype(np.float32); box = (slice(k0, k1), slice(i0, i1))
            if dirt:
                m = dist < mid[box]; mid[box] = np.where(m, dist, mid[box]); off[box] = np.where(m, np.where(dx * uz - dz * ux < 0, -dist, dist), off[box])
            else: edge[box] = np.minimum(edge[box], dist - r['hw'])
    img = np.stack([np.clip((edge + 4) * 16, 0, 255), np.clip(off * 15 + 128, 0, 255), np.clip(mid * 20, 0, 255)], -1)
    f = os.path.join(G, 'road_map.bin'); Image.fromarray(np.round(img).astype(np.uint8)).save(f, 'PNG', optimize=True); print('road map', n, os.path.getsize(f) // 1024, 'KB')


if __name__ == '__main__':
    if A.get('smooth_roads'): print('meshes already smooth')
    else: smooth_meshes()
    road_map()
