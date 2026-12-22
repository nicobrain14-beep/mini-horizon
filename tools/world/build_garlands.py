"""Papel picado across the streets of the towns (scripts/world/street_garlands.gd): strings from facade to facade,
in stretches, where there is a house on both sides. Run after restyle_houses.py -> assets/world/garlands.json"""
import json, math, os
import numpy as np

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
W = os.path.join(ROOT, 'assets', 'world')
A = json.load(open(os.path.join(W, 'godot', 'area_a.json')))
TOWNS = [(-1690.0, 1330.0, 430.0, .62), (-1246.0, -707.0, 260.0, .5)]          # x, z, radius, share of the stretches
LOW, HIGH, REACH = 5.6, 6.6, 15.0                                             # metres over the street; farthest facade
rng = np.random.default_rng(16)
boxes, grid = [], {}
for m, x, y, z, yaw, sc in A['buildings']:
    if not any(math.hypot(x - tx, z - tz) < r + 40 for tx, tz, r, _ in TOWNS): continue
    mn, mx = A['models'][m]['min'], A['models'][m]['max']
    b = (x, z, math.cos(yaw), math.sin(yaw), mn[0] * sc, mx[0] * sc, mn[2] * sc, mx[2] * sc, y + mx[1] * sc)
    i = len(boxes); boxes.append(b); R = math.hypot(mx[0] - mn[0], mx[2] - mn[2]) / 2 * sc + 2
    for gx in range(int((x - R) // 20), int((x + R) // 20) + 1):
        for gz in range(int((z - R) // 20), int((z + R) // 20) + 1): grid.setdefault((gx, gz), []).append(i)


def wall(x, z, dx, dz, top):
    """Metres to the first house along (dx, dz) that reaches higher than `top`."""
    for k in range(4, int(REACH * 4)):
        d = k * .25; px, pz = x + dx * d, z + dz * d
        for i in grid.get((int(px // 20), int(pz // 20)), ()):
            bx, bz, c, s, x0, x1, z0, z1, h = boxes[i]
            u, v = (px - bx) * c - (pz - bz) * s, (px - bx) * s + (pz - bz) * c
            if x0 <= u <= x1 and z0 <= v <= z1: return d if h > top + .3 else None
    return None


out, chunks = 0, {}
for r in json.load(open(os.path.join(W, 'roads.json')))['roads']:
    if r['kind'] not in ('street', 'calle', 'avenue') or r['hw'] > 6.5: continue
    P = np.array(r['pts'], float); seg = np.hypot(*np.diff(P[:, [0, 2]], axis=0).T); D = np.concatenate([[0], np.cumsum(seg)])
    t = 6.0; on, left = False, 0.0
    while t < D[-1] - 6:
        p = [np.interp(t, D, P[:, k]) for k in range(3)]; q = [np.interp(t + 1.5, D, P[:, k]) for k in range(3)]
        if left <= 0:
            share = max([s for tx, tz, rad, s in TOWNS if math.hypot(p[0] - tx, p[2] - tz) < rad], default=0)
            on = rng.random() < share; left = rng.uniform(45, 110)
        step = rng.uniform(6.5, 9.5)
        v = np.array([q[0] - p[0], q[2] - p[2]]); n = np.linalg.norm(v)
        if on and n > .1:
            nx, nz = -v[1] / n, v[0] / n; y = p[1] + rng.uniform(LOW, HIGH)
            a, b = wall(p[0], p[2], nx, nz, y), wall(p[0], p[2], -nx, -nz, y)
            if a and b and a + b > r['hw'] * 1.7:
                s = [round(c, 2) for c in (p[0] + nx * a, y + rng.uniform(-.2, .2), p[2] + nz * a, p[0] - nx * b, y + rng.uniform(-.2, .2), p[2] - nz * b)]
                chunks.setdefault((int(p[0] // 90), int(p[2] // 90)), []).append(s); out += 1
        t += step; left -= step
json.dump({'groups': list(chunks.values())}, open(os.path.join(W, 'garlands.json'), 'w'), separators=(',', ':'))
print(out, 'strings in', len(chunks), 'groups')
