"""Leaf cut-out textures often hide white (or black) under the transparent part; from a few metres away the smaller
mip levels mix it in and the leaves sparkle white. This spreads the leaves' own colour under the transparency.
Run once over assets/models/vegetation (safe to repeat; the visible pixels do not change)."""
import glob, os, sys
import numpy as np
from PIL import Image
from scipy import ndimage as nd
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', 'vegetation')
for f in sorted(glob.glob(ROOT + '/**/*.png', recursive=True)):
    im = Image.open(f)
    if im.mode != 'RGBA': continue
    a = np.asarray(im).copy(); al = a[..., 3]
    if (al < 13).mean() < 0.02: continue
    solid = al > 200
    if not solid.any(): continue
    gap = np.abs(a[..., :3][al < 13].mean(0) - a[..., :3][solid].mean(0)).max()
    idx = nd.distance_transform_edt(~solid, return_distances=False, return_indices=True)
    col = a[..., :3][idx[0], idx[1]].astype(float)          # the nearest solid pixel's colour...
    mean = a[..., :3][solid].mean(0)
    dist = nd.distance_transform_edt(~solid)[..., None]
    k = np.clip(dist / 24.0, 0, 1)                          # ...towards the leaves' mean farther away
    out = a.copy()
    fill = np.clip(col * (1 - k) + mean * k, 0, 255)
    t = np.clip(al.astype(float) / 200.0, 0, 1)[..., None]
    out[..., :3] = np.where(solid[..., None], a[..., :3], np.round(a[..., :3] * t ** 3 + fill * (1 - t ** 3)))
    Image.fromarray(out).save(f, optimize=True)
    print(os.path.relpath(f, ROOT), im.size, 'clear', round(float((al < 13).mean()), 2), 'was off by', round(float(gap)), 'KB', os.path.getsize(f) // 1024)

# The broadleaf's leaves are cut in the mesh and sit on white paper in a JPG: paint the paper leaf green too, and
# clean the white rims that left in its impostor.
f = os.path.join(ROOT, 'broadleaf', 'textures', 'Material.001_baseColor.jpg')
a = np.asarray(Image.open(f).convert('RGB')).astype(float)
paper = (a.min(-1) > 150) | ((a.max(-1) - a.min(-1) < 40) & (a.max(-1) > 110))
if paper.mean() > 0.3:
    leaf = ~nd.binary_dilation(paper, iterations=2)
    idx = nd.distance_transform_edt(~leaf, return_distances=False, return_indices=True)
    out = np.where(leaf[..., None], a, a[idx[0], idx[1]])
    Image.fromarray(np.round(out).astype(np.uint8)).save(f, quality=95)
    print('broadleaf paper', round(float(paper.mean()), 2))
# its bark is black and white stripes that sparkle red from a few metres: softer and browner
f = os.path.join(ROOT, 'broadleaf', 'textures', 'Material.002_baseColor.jpg')
a = np.asarray(Image.open(f).convert('RGB')).astype(float)
if a.std() > 50:
    g = a @ [0.3, 0.59, 0.11]
    out = np.array([112, 98, 82]) * (0.62 + 0.38 * (g / g.mean()))[..., None]
    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8)).save(f, quality=93)
    print('bark')
import json
lib = json.load(open(os.path.join(ROOT, 'library.json')))
box = next(p for p in lib['plants'] if p['name'] == 'broadleaf')['impostor']['rect']
for name, r in (('atlas', box), ('broadleaf', [0, 0, 1, 1])):
    f = os.path.join(ROOT, 'impostors', name + '.png')
    im = np.asarray(Image.open(f).convert('RGBA')).copy()
    h, w = im.shape[:2]
    y0, y1, x0, x1 = round(r[1] * h), round((r[1] + r[3]) * h), round(r[0] * w), round((r[0] + r[2]) * w)
    p = im[y0:y1, x0:x1]
    c = p[..., :3].astype(float)
    bad = (c.max(-1) - c.min(-1) < 0.30 * c.max(-1)) & (c.max(-1) > 105) & (p[..., 3] > 0)
    print(name, 'pale', round(float(bad.sum() / max((p[..., 3] > 120).sum(), 1)), 3))
    if bad.any():
        idx = nd.distance_transform_edt(bad | (p[..., 3] == 0), return_distances=False, return_indices=True)
        p[..., :3] = np.where((bad)[..., None], p[..., :3][idx[0], idx[1]], p[..., :3])
        im[y0:y1, x0:x1] = p
        Image.fromarray(im).save(f, optimize=True)
