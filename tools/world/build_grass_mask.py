"""Where the 3D grass may grow (scripts/world/grass.gd): one 8-bit value every 2 m, the distance in quarter metres to
the nearest road edge, sidewalk, building, water or cleared ground (0 = none there). Run after build_festival.py."""
import json, math, os
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as nd
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world'); G = os.path.join(W, 'godot')
A = json.load(open(os.path.join(G, 'area_a.json'))); n = A['vertices']; ar = A['area']
F = 2                                                       # drawn at 1 m, measured, then every other point kept
S = n * F
im = Image.new('L', (S, S), 0); d = ImageDraw.Draw(im)
px = lambda x, z: ((x - ar['x0']) * F / ar['spacing'], (z - ar['z0']) * F / ar['spacing'])
blob = open(os.path.join(G, 'meshes_a.bin'), 'rb').read()
for e in A['meshes']:                                       # roads, sidewalks, bridges, water: their own triangles
    p = np.frombuffer(blob, '<f4', e['pos'][1] // 4, e['pos'][0]).reshape(-1, 3)
    i = np.frombuffer(blob, '<i4', e['idx'][1] // 4, e['idx'][0]).reshape(-1, 3)
    q = np.stack([(p[:, 0] - ar['x0']) * F / ar['spacing'], (p[:, 2] - ar['z0']) * F / ar['spacing']], 1)
    for a, b, c in q[i]: d.polygon([tuple(a), tuple(b), tuple(c)], fill=255)
for m, x, y, z, yaw, sc in A['buildings']:
    mn, mx = A['models'][m]['min'], A['models'][m]['max']
    c, s = math.cos(yaw), math.sin(yaw)
    d.polygon([px(x + (u * c + v * s) * sc, z + (-u * s + v * c) * sc) for u, v in ((mn[0], mn[2]), (mx[0], mn[2]), (mx[0], mx[2]), (mn[0], mx[2]))], fill=255)
# every road by its line too: dirt roads are painted on the ground and have no mesh of their own
for r in json.load(open(os.path.join(W, 'roads.json')))['roads']:
    q = np.array(r['pts'], float); wd = 2 * r['hw'] * F / ar['spacing']
    line = [px(x, z) for x, _, z in q]
    if any(-50 < u < S + 50 and -50 < v < S + 50 for u, v in line):
        d.line(line, fill=255, width=max(1, round(wd)), joint='curve')
r = A.get('festival_site')
if r:
    x0, z0, x1, z1 = r['rect']; d.rectangle([px(x0 + 3, z0 + 6), px(x1 - 6, z1 - 4)], fill=255)
blocked = np.asarray(im) > 0
h = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n)
dist = nd.distance_transform_edt(~blocked) * ar['spacing'] / F
dist = dist[::F, ::F]
dist = np.where(h < 0.4, 0, dist)
out = np.clip(np.round(dist * 4), 0, 255).astype(np.uint8)
F_OUT = os.path.join(G, 'grass_mask.bin')                    # a PNG inside (not imported as a texture by the editor)
Image.fromarray(out).save(F_OUT, 'PNG', optimize=True)
print('free', round(float((out > 2).mean()), 3), os.path.getsize(F_OUT) // 1024, 'KB')
