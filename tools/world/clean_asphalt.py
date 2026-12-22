"""Fills the long cracks of the Poly Haven asphalt (asphalt_02, CC0) so roads look freshly laid: what is clearly darker
than its surroundings and forms a line is replaced by the same picture shifted elsewhere, with a soft edge; the hairline
that is left keeps `KEEP` of the crack. Same patch for the normal and the AO/roughness maps.

    python3 tools/world/clean_asphalt.py      -> assets/textures/road_clean/asphalt_{diff,nor_gl,arm}.jpg
"""
import os
import numpy as np
from PIL import Image
from scipy import ndimage as nd

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
SRC = os.path.join(ROOT, 'assets', 'textures', 'polyhaven', 'asphalt_02', 'asphalt_02_%s_2k.jpg')
OUT = os.path.join(ROOT, 'assets', 'textures', 'road_clean'); os.makedirs(OUT, exist_ok=True)
KEEP = .08
im = {k: np.asarray(Image.open(SRC % k).convert('RGB')).astype(np.float32) for k in ('diff', 'nor_gl', 'arm')}
g = im['diff'].mean(-1); wrap = dict(mode='wrap')
ratio = nd.gaussian_filter(g, 2.2, **wrap) / nd.gaussian_filter(g, 40, **wrap)
dark = ratio < .84
lab, n = nd.label(nd.binary_dilation(dark, iterations=4)); size = nd.sum(dark, lab, np.arange(n + 1))
mask = np.isin(lab, np.nonzero(size > 450)[0])                      # long ones only: the grain stays
mask = nd.gaussian_filter(nd.binary_dilation(mask, iterations=6).astype(np.float32), 3, **wrap); mask = np.clip(mask * 1.5, 0, 1)
print('repaired', round(float((mask > .5).mean()), 3), 'of the picture;', n, 'marks')
# a donor: the shift of the picture whose own cracks fall least on ours
best, bs = None, 9e9
rng = np.random.default_rng(3)
for _ in range(80):
    s = tuple(rng.integers(200, 1848, 2)); v = float((np.roll(mask, s, (0, 1)) * mask).mean())
    if v < bs: best, bs = s, v
left = np.roll(mask, best, (0, 1)) * mask
low = lambda a: np.stack([nd.gaussian_filter(a[..., k] * (1 - mask), 40, **wrap) / nd.gaussian_filter(1 - mask, 40, **wrap) for k in range(3)], -1)
for k, a in im.items():
    d = np.roll(a, best, (0, 1)); base = low(a)
    if k == 'diff': d = d / np.roll(base, best, (0, 1)) * base       # its grain, our tone
    d = d * (1 - left[..., None]) + base * left[..., None]
    m = (mask * (1 - KEEP))[..., None]
    Image.fromarray(np.clip(a * (1 - m) + d * m, 0, 255).astype(np.uint8)).save(os.path.join(OUT, 'asphalt_%s.jpg' % k), quality=90)
