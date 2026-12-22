"""The volcano's top: a real crater. The generator left a cone standing in the middle of the summit (a nub on a flat
hill from everywhere on the map); here it becomes a bowl with a broken, uneven rim. Moves the stones and plants up
there with the ground. Run once after build_godot_world.py (area_a.json remembers it).

    python3 tools/world/shape_volcano.py
"""
import json, os
import numpy as np
from scipy import ndimage as nd
G = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'world', 'godot')
CX, CZ = 652.0, 1752.0
RIM, FOOT = 104.0, 196.0             # metres from the middle: the rim's crest, and where the old slope is left alone
CREST, FLOOR, BREACH = 1068.0, 978.0, 26.0      # the rim's height, the crater's floor, how much lower the broken side is

A = json.load(open(os.path.join(G, 'area_a.json')))
if A.get('volcano'):
    raise SystemExit('already shaped')
n = 2000; x0, z0 = A['area']['x0'], A['area']['z0']
H = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n)
iz, ix = np.mgrid[0:n, 0:n]; dx, dz = ix * 2.0 + x0 - CX, iz * 2.0 + z0 - CZ
r = np.hypot(dx, dz); a = np.arctan2(dz, dx); m = r < FOOT + 4
rng = np.random.default_rng(6)
wave = lambda ks, amp: sum(np.cos(a * k + rng.uniform(0, 6.283)) * amp / (1 + k * .22) for k in ks)
crest = CREST + wave((2, 3, 5, 8, 13), 6.0) - BREACH * np.exp(-((np.angle(np.exp(1j * (a - 2.4)))) / .5) ** 2)
rr = r + wave((2, 3, 4, 7), 5.0)     # the rim is no circle
rough = nd.gaussian_filter(rng.normal(0, 1, (n, n)), 2.2); rough /= rough.std()
ss = lambda t: np.clip(t, 0, 1) ** 2 * (3 - 2 * np.clip(t, 0, 1))
out = H + np.maximum(crest - H, 0) * (1 - ss((rr - RIM) / (FOOT - RIM))) ** 1.5 + rough * 1.1 * (1 - ss((rr - RIM) / (FOOT - RIM)))
bowl = FLOOR + (crest - FLOOR) * ss((rr - 34) / (RIM - 34)) ** .8 + rough * (1.6 + 2.2 * np.abs(np.sin(a * 11 + rr * .03)) * ss((rr - 40) / 40))
new = np.where(rr < RIM, bowl, out); edge = ss((FOOT - r) / 26)
new = np.where(m, H + (new - H) * edge, H)
print('peak', H.max().round(), '->', new.max().round(), 'floor', new[r < 20].mean().round())


def ground(h, x, z):
    fx, fz = (x - x0) / 2, (z - z0) / 2; i, j = int(fz), int(fx); u, v = fx - j, fz - i
    return float((h[i, j] * (1 - u) + h[i, j + 1] * u) * (1 - v) + (h[i + 1, j] * (1 - u) + h[i + 1, j + 1] * u) * v)


moved = 0
p = os.path.join(G, 'roadside.json'); R = json.load(open(p))
for v in R.values():
    for o in v:
        if isinstance(o, list) and len(o) >= 3 and np.hypot(o[0] - CX, o[2] - CZ) < FOOT:
            o[1] = round(o[1] + ground(new, o[0], o[2]) - ground(H, o[0], o[2]), 2); moved += 1
open(p, 'w').write('{\n' + ',\n'.join('"%s": %s' % (k, json.dumps(v, separators=(',', ':'), ensure_ascii=False)) for k, v in R.items()) + '\n}\n')
V = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, 6)
for k in np.nonzero(np.hypot(V[:, 1] - CX, V[:, 3] - CZ) < FOOT)[0]:
    V[k, 2] += ground(new, V[k, 1], V[k, 3]) - ground(H, V[k, 1], V[k, 3]); moved += 1
V.tofile(os.path.join(G, 'veg_a.bin'))
new.astype('<f4').tofile(os.path.join(G, 'height_a.bin'))
for e in A['ground_chunks']:
    cx, cz = int(e[0]), int(e[1]); h = new[cz * 128:cz * 128 + 129, cx * 128:cx * 128 + 129]
    e[2], e[3] = round(float(h.min()), 2), round(float(h.max()), 2)
A['volcano'] = 1
json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
print(moved, 'things moved with the ground')
