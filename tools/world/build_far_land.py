"""The land beyond the built area, for the horizon (scripts/world/far_land.gd): heights of the whole 8 x 8 km
world every 32 m as metres * 32 in 16 bits (assets/world/godot/height_far.bin). Its colour is the satellite
map (assets/world/map/map_1024.jpg). Also writes where roads leave the area (road_ends.json), for the
barriers. Run after build_roads.py."""
import json, os
import numpy as np
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
h = np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(2001, 2001)[::8, ::8]
# Beyond the built area the coast dropped straight into the sea: the mountains and little islands stood there like
# slabs and pillars. Out there nothing is higher than a natural slope up from the shore allows, with ridges and gullies.
from scipy import ndimage as ndi
lk = np.load(os.path.join(W, 'cache.npz'))['lake'][::8, ::8] > .5
h = np.where(lk & (h < 30), 13.0, h)                                     # the lake's bed, under its new surface (fit_water.py)
A0 = json.load(open(os.path.join(W, 'godot', 'area_a.json')))['area']
gz, gx = np.meshgrid(np.arange(251) * 32.0 - 4000, np.arange(251) * 32.0 - 4000, indexing='ij')
out = np.maximum.reduce([A0['x0'] - gx, gx - A0['x0'] - A0['size'], A0['z0'] - gz, gz - A0['z0'] - A0['size']])
k = np.clip(out / 420.0, 0, 1); k = k * k * (3 - 2 * k)               # 0 at the built area's edge .. 1 out there
rng0 = np.random.default_rng(11)
rough = sum(ndi.zoom(rng0.normal(0, 1, (n, n)), 251 / n, order=3)[:251, :251] * a for n, a in ((9, .5), (19, .32), (41, .2)))
ridge = 1.0 - np.abs(np.clip(sum(ndi.zoom(rng0.normal(0, 1, (n, n)), 251 / n, order=3)[:251, :251] * a for n, a in ((15, .6), (33, .4), (70, .2))), -1, 1))
shore = ndi.distance_transform_edt(h > 0.5) * 32.0
cap = 6 + shore * (.42 + .16 * np.clip(rough, -1, 1)) * (.72 + .5 * ridge ** 2)
low = np.minimum(h, cap)
low = np.where(low > 4, ndi.gaussian_filter(low, .8), low)
low += np.where(low > 60, (ridge - .6) * np.minimum(low, 500) * .16, 0)
h = np.where(h > 0.5, h * (1 - k) + low * k, h)
print(h.shape, h.min(), h.max())
(np.clip(h + 64.0, 0, 2047) * 32).astype('<u2').tofile(os.path.join(W, 'godot', 'height_far.bin'))
A = json.load(open(os.path.join(W, 'godot', 'area_a.json')))['area']
INSET = 26.0
x0, z0 = A['x0'] + INSET, A['z0'] + INSET
x1, z1 = A['x0'] + A['size'] - INSET, A['z0'] + A['size'] - INSET
inside = lambda p: x0 < p[0] < x1 and z0 < p[2] < z1
ends = []
for r in json.load(open(os.path.join(W, 'roads.json')))['roads']:
    P = r['pts']
    for a, b in zip(P, P[1:]):
        if inside(a) == inside(b):
            continue
        i, o = (a, b) if inside(a) else (b, a)
        d = np.array([o[0] - i[0], o[2] - i[2]], float)
        d /= max(np.linalg.norm(d), 1e-6)
        if all((i[0] - e[0]) ** 2 + (i[2] - e[2]) ** 2 > 36 for e in ends):
            ends.append([round(i[0], 2), round(i[1], 2), round(i[2], 2), round(d[0], 4), round(d[1], 4), r['hw'], r['kind']])
json.dump(ends, open(os.path.join(W, 'godot', 'road_ends.json'), 'w'), separators=(',', ':'))
print(len(ends), 'road ends')
# its picture: the satellite map without the roads (from the ground they looked like white stripes on the mountains)
from PIL import Image, ImageDraw
from scipy import ndimage as nd
im = Image.open(os.path.join(W, 'map', 'map_1024.jpg')).convert('RGB')
mask = Image.new('L', im.size, 0)
dr = ImageDraw.Draw(mask)
mp = lambda p: ((p[0] + 4000) / 8000 * im.size[0], (p[2] + 4000) / 8000 * im.size[1])
for r in json.load(open(os.path.join(W, 'roads.json')))['roads']:
    dr.line([mp(p) for p in r['pts']], fill=255, width=15 if r['kind'] in ('street', 'calle') else 5, joint='curve')      # a street takes its houses with it
m = np.asarray(mask) > 0
a = np.asarray(im).astype(float)
hy = nd.zoom(h, (im.size[1] / h.shape[0], im.size[0] / h.shape[1]), order=1)
river = (a[..., 1] > a[..., 0] + 26) & (a[..., 2] > a[..., 0] + 26) & (hy > 6)      # and no blue band painted on a hillside
m |= nd.binary_dilation(river, iterations=3)
good = ~m & (hy > 1.0)                                       # the sea never bleeds into the land
m &= hy > 1.0
near = sum(nd.gaussian_filter(good.astype(float), s) * w for s, w in ((5, 1), (16, .02), (50, .0004)))      # wide gaps: from farther away
fill = np.stack([sum(nd.gaussian_filter(a[..., k] * good, s) * w for s, w in ((5, 1), (16, .02), (50, .0004))) / np.maximum(near, 1e-9) for k in range(3)], -1)
rng = np.random.default_rng(4)
fill *= 1 + nd.gaussian_filter(rng.normal(0, 1, m.shape), 1.0)[..., None] * 0.18
Image.fromarray(np.clip(np.where(m[..., None], fill, a), 0, 255).astype(np.uint8)).save(os.path.join(W, 'map', 'far_1024.jpg'), quality=90)
