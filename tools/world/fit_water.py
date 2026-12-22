"""Puts the water where the land says it is. Run after build_godot_world.py and smooth_roads.py.

- The lake: its surface was 42 m high while Tlacotal, the town on its shore, stands at 28-40 m (it rose like a wall of
  glass over the roofs). Now it is at LEVEL, just below the town's lowest street, with a shore that follows the
  ground, a bed that gets deeper, a sandy edge, and it goes on past the built area's west side.
- The streams: where one crosses a road its surface goes under it (a stream coming down steeply cut over the road).

Running it twice changes nothing."""
import json, math, os
import numpy as np
from scipy import ndimage as nd
W = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'world'); G = os.path.join(W, 'godot')
LEVEL = 26.8
SEED = (-1960.0, -850.0)            # a point in the lake
DEEP, SHELF = 10.0, 150.0           # metres deep in the middle, metres from the shore where it is that deep
CELL = 12.0                         # the surface's squares
WEST = 700.0                        # metres of lake beyond the area's edge
UNDER = 1.9                         # a stream passes this far under a road's surface
n = 2000
A = json.load(open(os.path.join(G, 'area_a.json'))); x0, z0 = A['area']['x0'], A['area']['z0']; T = A['textures']
H = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n); ctl = np.fromfile(os.path.join(G, 'control_a.bin'), '<u4').reshape(n, n)
old = A['lake_level']


def lake_of(h, i, j):
    lab, _ = nd.label(h < LEVEL); return lab == lab[i, j]


lake = lake_of(H, int((SEED[1] - z0) / 2), int((SEED[0] - x0) / 2))
if abs(old - LEVEL) > .01:
    d = nd.distance_transform_edt(np.pad(lake, 1, mode='edge'))[1:-1, 1:-1] * 2.0; t = np.clip(d / SHELF, 0, 1)
    H = np.where(lake, np.minimum(H, LEVEL - .1 - DEEP * t ** .8), H).astype('<f4')
    # the edge: sand, with mud showing through
    rng = np.random.default_rng(9); nz = nd.gaussian_filter(rng.normal(0, 1, (n, n)), 4); nz /= nz.std()
    near = nd.binary_dilation(lake, iterations=40)
    shore = near & (H > LEVEL - 2.5) & (H < LEVEL + .9 + .45 * nz) & ((ctl >> 27) < 10)
    blend = np.clip(110 + 55 * nd.gaussian_filter(rng.normal(0, 1, (n, n)), 2) / .14 * .5, 0, 255).astype(np.uint32)
    ctl = np.where(shore, (np.uint32(T.index('sand')) << 27) | (np.uint32(T.index('mud')) << 22) | (blend << 14) | (ctl & np.uint32(0x3C00)), ctl).astype('<u4')
    H.tofile(os.path.join(G, 'height_a.bin')); ctl.tofile(os.path.join(G, 'control_a.bin'))
    print('lake', old, '->', LEVEL, '|', int(lake.sum() * 4 / 1e4), 'ha | shore texels', int(shore.sum()))

# ---------------------------------------------------------------- the surfaces
blob = open(os.path.join(G, 'meshes_a.bin'), 'rb').read()
roads = [r for r in json.load(open(os.path.join(W, 'roads.json')))['roads']]
P = np.concatenate([np.c_[np.array(r['pts'], float), np.full(len(r['pts']), r['hw'])] for r in roads])
P = P[(P[:, 0] > x0 - 20) & (P[:, 0] < x0 + 4020) & (P[:, 2] > z0 - 20) & (P[:, 2] < z0 + 4020)]
from scipy.spatial import cKDTree
tree = cKDTree(P[:, [0, 2]])
keep, streams, sunk = [], [], 0
for e in A['meshes']:
    if e['material'] != 'water': keep.append(e); continue
    pos = np.frombuffer(blob, '<f4', e['pos'][1] // 4, e['pos'][0]).reshape(-1, 3).copy(); uv = np.frombuffer(blob, '<f4', e['uv'][1] // 4, e['uv'][0]).reshape(-1, 2)
    tri = np.frombuffer(blob, '<i4', e['idx'][1] // 4, e['idx'][0]).reshape(-1, 3)
    y = pos[tri][:, :, 1]; flat = ((abs(y - old) < .01) | (abs(y - LEVEL) < .01)).all(1)        # the lake's own squares: made again below
    if (~flat).any():
        used = np.unique(tri[~flat]); q = pos[used]
        for i, v in enumerate(q):
            for k in tree.query_ball_point(v[[0, 2]], 17.0):
                if math.dist(v[[0, 2]], P[k][[0, 2]]) < P[k][3] + 7.0 and abs(v[1] - P[k][1]) < 14 and v[1] > P[k][1] - UNDER + .01: q[i, 1] = v[1] = P[k][1] - UNDER; sunk += 1
        back = np.full(len(pos), -1); back[used] = np.arange(len(used)); streams.append((e['chunk'], q, uv[used], back[tri[~flat]]))
big = np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(2001, 2001); C = np.load(os.path.join(W, 'cache.npz'))['lake'] > .3
far = nd.binary_dilation(C & (big < LEVEL), iterations=2)
nx, nz_ = int((4000 + WEST) / CELL), int(4000 / CELL) + 1; cells = {}
wide = nd.binary_dilation(lake, iterations=3)
for i in range(nz_):
    for j in range(-int(WEST / CELL), int(4000 / CELL)):
        x, z = x0 + j * CELL, z0 + i * CELL; a, b = int((z - z0) / 2), int((x - x0) / 2)
        wet = wide[a:a + 7, b:b + 7].any() if b >= 0 else far[int((z + 4000) / 4):int((z + 4000) / 4) + 4, int((x + 4000) / 4):int((x + 4000) / 4) + 4].any()
        if wet: cells.setdefault((int((x - x0) // A['chunk']), int((z - z0) // A['chunk'])), []).append((x, z))
for ch, L in cells.items():
    ids, pos, tri = {}, [], []
    def at(x, z):
        if (x, z) not in ids: ids[(x, z)] = len(pos); pos.append((x, LEVEL, z))
        return ids[(x, z)]
    for x, z in L:
        a, b, c, d = at(x, z), at(x + CELL, z), at(x, z + CELL), at(x + CELL, z + CELL); tri += [(a, b, c), (b, d, c)]
    streams.append(([ch[0], ch[1]], np.array(pos, np.float32), np.zeros((len(pos), 2), np.float32), np.array(tri)))
end = max(e['idx'][0] + e['idx'][1] for e in keep); first = min(e['pos'][0] for e in A['meshes'] if e['material'] == 'water')
assert first >= end, 'water is written last'
out = bytearray(blob[:end]); merged = {}
for ch, pos, uv, tri in streams: merged.setdefault(tuple(ch), []).append((pos, uv, tri))
for ch, parts in sorted(merged.items()):
    o = np.cumsum([0] + [len(p[0]) for p in parts]); pos = np.concatenate([p[0] for p in parts]); uv = np.concatenate([p[1] for p in parts]); tri = np.concatenate([p[2] + k for p, k in zip(parts, o)])
    fn = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]]); nrm = np.zeros((len(pos), 3))
    for k in range(3): np.add.at(nrm, tri[:, k], fn)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9); nrm[nrm[:, 1] < 0] *= -1
    q = dict(material='water', chunk=list(ch), vertices=len(pos), indices=int(tri.size))
    for name, arr in (('pos', pos), ('nrm', nrm), ('uv', uv), ('col', np.ones((len(pos), 4)))): b = np.ascontiguousarray(arr, '<f4').tobytes(); q[name] = [len(out), len(b)]; out += b
    b = tri.astype('<i4').tobytes(); q['idx'] = [len(out), len(b)]; out += b; keep.append(q)
for e in A['ground_chunks']:
    cx, cz = int(e[0]), int(e[1]); h = H[cz * 128:cz * 128 + 129, cx * 128:cx * 128 + 129]
    e[2], e[3] = round(float(h.min()), 2), round(float(h.max()), 2)
V = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, 6)
iz, ix = np.clip(((V[:, 3] - z0) / 2).astype(int), 0, n - 1), np.clip(((V[:, 1] - x0) / 2).astype(int), 0, n - 1); drowned = lake[iz, ix]
if drowned.any():
    A['vegetation']['count'] = int((~drowned).sum()); A['vegetation']['wild'] = int(A['vegetation'].get('wild', len(V)) - drowned[:A['vegetation'].get('wild', len(V))].sum()); V[~drowned].tofile(os.path.join(G, 'veg_a.bin'))
    print('plants taken out of the lake', int(drowned.sum()))
# the masks the map painters read (the whole world: a piece of the old lake was left north of the area)
C = dict(np.load(os.path.join(W, 'cache.npz'))); r0, c0 = int((z0 + 4000) / 4), int((x0 + 4000) / 4); full = big.copy(); full[r0:r0 + n // 2, c0:c0 + n // 2] = H[::2, ::2]
new = lake_of(full, int((SEED[1] + 4000) / 4), int((SEED[0] + 4000) / 4)); dry = (C['lake'] > .35) & ~new
if dry.any() or (new & (C['lake'] < .35)).any():
    C['lake'] = new.astype(C['lake'].dtype); C['water'] = ((C['water'] & ~dry) | new).astype(C['water'].dtype)
    np.savez_compressed(os.path.join(W, 'cache.npz'), **C); print('map masks: dry land won', int(dry.sum() * 16 / 1e4), 'ha')
A['meshes'] = keep; A['lake_level'] = LEVEL
open(os.path.join(G, 'meshes_a.bin'), 'wb').write(out); json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
print('stream points passed under a road', sunk, '| water pieces', len(merged), '| lake squares', sum(len(v) for v in cells.values()))
