"""Lawns in the squares: the open ground around the kiosk of San Lucero and in front of the churches is grass, not bare
paving earth. Only repaints ground that is not under a road, a sidewalk or a building's edge; safe to run again.
Run after build_festival.py and before build_grass_mask.py.   python3 tools/world/paint_gardens.py"""
import json, os
import numpy as np
from scipy import ndimage as nd
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
G = os.path.join(ROOT, 'assets', 'world', 'godot')
A = json.load(open(os.path.join(G, 'area_a.json'))); n = A['vertices']; ar = A['area']; sp = ar['spacing']
CTL = os.path.join(G, 'control_a.bin')
ctl = np.fromfile(CTL, '<u4').reshape(n, n).copy()
tex = {t: i for i, t in enumerate(A['textures'])}
GARDENS = [(-1657.8, 1368.1, 34.0),                        # x, z, radius: the kiosk of San Lucero,
           (-1640.9, 1312.7, 26.0), (-1686.1, 1394.0, 24.0),  # the town hall and the church beside it,
           (-1759.7, 1345.0, 24.0), (-1744.4, 1253.1, 24.0),  # its other churches,
           (-1359.3, -726.3, 26.0)]                         # and the one of Tlacotal
rng = np.random.default_rng(11)
noise = nd.gaussian_filter(rng.standard_normal((n, n)).astype(np.float32), 2.5); noise /= noise.std()
X, Z = np.meshgrid(ar['x0'] + np.arange(n) * sp, ar['z0'] + np.arange(n) * sp)
total = 0
for x, z, r in GARDENS:
    d = np.hypot(X - x, Z - z) + noise * 1.5
    base = (ctl >> 27) & 31
    m = (d < r) & np.isin(base, [tex['pavers'], tex['concrete'], tex['dry'], tex['grass']])
    blend = np.clip(40 + 45 * noise + np.clip(d - r + 5, 0, 5) * 34, 0, 255).astype(np.uint32)      # drier toward the edge
    new = (tex['grass'] << 27) | (tex['dry'] << 22) | (blend << 14) | (ctl & 0x3FFF)
    ctl[m] = new[m].astype(np.uint32); total += int(m.sum())
ctl.astype('<u4').tofile(CTL)
print('garden points', total)
