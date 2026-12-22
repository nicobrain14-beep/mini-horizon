"""The land beyond the built area, for the horizon (scripts/world/far_land.gd): heights of the whole 8 x 8 km
world every 32 m as metres * 32 in 16 bits (assets/world/godot/height_far.bin). Its colour is the satellite
map (assets/world/map/map_1024.jpg). Also writes where roads leave the area (road_ends.json), for the
barriers. Run after build_roads.py."""
import json, os
import numpy as np
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
h = np.fromfile(os.path.join(W, 'height_roads.bin'), '<f4').reshape(2001, 2001)[::8, ::8]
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
    if r['kind'] not in ('street', 'calle'):
        dr.line([mp(p) for p in r['pts']], fill=255, width=5, joint='curve')
m = np.asarray(mask) > 0
a = np.asarray(im).astype(float)
near = nd.gaussian_filter((~m).astype(float), 5)
fill = np.stack([nd.gaussian_filter(a[..., k] * ~m, 5) / np.maximum(near, 1e-3) for k in range(3)], -1)
rng = np.random.default_rng(4)
fill *= 1 + nd.gaussian_filter(rng.normal(0, 1, m.shape), 1.0)[..., None] * 0.18
Image.fromarray(np.clip(np.where(m[..., None], fill, a), 0, 255).astype(np.uint8)).save(os.path.join(W, 'map', 'far_1024.jpg'), quality=90)
