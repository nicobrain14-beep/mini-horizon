"""The fishermen's shore of Tlacotal: piers, boats, palm shelters, nets and people. Run after fit_water.py.
Writes assets/world/godot/shore.json (LakeShore builds it); the models come from tools/festival/build_lake.py."""
import json, math, os
import numpy as np
from scipy import ndimage as nd
G = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'world', 'godot')
A = json.load(open(os.path.join(G, 'area_a.json'))); n = A['vertices']; x0, z0 = A['area']['x0'], A['area']['z0']; L = A['lake_level']
h = np.fromfile(os.path.join(G, 'height_a.bin'), '<f4').reshape(n, n); rng = np.random.default_rng(12)
H = lambda x, z: float(nd.map_coordinates(h, [[(z - z0) / 2], [(x - x0) / 2]], order=1)[0])
WEST = math.pi / 2                                          # the models' front (-z) towards the lake


def shore_x(z):
    x = -1700.0
    while H(x, z) < L: x += .5
    return x


things, people = [], []
def put(model, x, z, yaw, y=None, **more): things.append(dict(model=model, x=round(x, 2), y=round(H(x, z) if y is None else y, 2), z=round(z, 2), yaw=round(yaw, 4), **more))
PIERS = (-852.0, -690.0, -560.0); boats = ('lancha_a', 'lancha_c', 'lancha_b')
for q, pz in enumerate(PIERS):
    sx = shore_x(pz); px = sx + 3.0; put('muelle', px, pz, WEST, L)
    for i, (out, side) in enumerate(((8.5, 1), (16.5, -1), (24.0, 1), (31.0, -1))):          # moored along both sides (the one with nets farther off: they reached over the pier)
        if (q, i) in ((1, 0), (2, 3)): continue
        put(boats[(i + q) % 3], px - out, pz + side * ((2.95 if i < 2 else 4.6) + (1.4 if boats[(i + q) % 3] == 'lancha_c' else 0)), WEST + rng.uniform(-.06, .06) + (math.pi if (i + q) % 4 == 3 else 0), L, afloat=True)
for x, z, y in ((-118, -790, .7), (-150, -640, -.4), (-86, -612, 1.9), (-190, -735, 1.2)): put(boats[int(abs(z)) % 3], shore_x(z) + x, z, WEST + y, L, afloat=True)      # out fishing
for z, t in ((-872, .5), (-866, .3), (-712, -.4), (-672, .25), (-580, .5), (-574, .35), (-541, -.3)):          # pulled up on the sand
    x = shore_x(z) + 3.6; put(boats[int(abs(z)) % 3 if z != -866 else 0], x, z, WEST + t, H(x, z) + .1, afloat=False)
for z, t in ((-832, .3), (-722, .1), (-592, -.2)):
    x = shore_x(z) + 17; ys = [H(x + a, z + b) for a in (-2.5, 0, 2.5) for b in (-2.5, 0, 2.5)]; put('palapa', x, z, t, min(ys) + .05)
    for a in (.5, 2.2, 4.0)[:3 if z != -722 else 2]:                                     # people talking in front of it, looking at each other
        cx, cz = x - 5.0, z + 1.0; ex, ez = cx + math.sin(a) * .75, cz + math.cos(a) * .75; people.append([round(ex, 2), round(H(ex, ez), 2), round(ez, 2), round(math.atan2(cx - ex, cz - ez), 3)])
for z, t in ((-812, .15), (-806, .1), (-664, -.1), (-606, .2)):
    x = shore_x(z) + 11; put('redes', x, z, WEST + t, min(H(x, z - 3), H(x, z), H(x, z + 3)) + .02)
for pz in PIERS:                                          # and at the end of each pier
    x = shore_x(pz) + 3.0 - 28.5
    for s in (-1, 1): people.append([round(x, 2), round(L + .85, 2), round(pz + s * .5, 2), 0.0 if s < 0 else round(math.pi, 3)])
V = np.fromfile(os.path.join(G, 'veg_a.bin'), '<f4').reshape(-1, 6); T = np.array([[t['x'], t['z'], 5.5 if t['model'] == 'palapa' else 4.0] for t in things if t['model'] != 'muelle'])
near = np.zeros(len(V), bool)
for x, z, r in T: near |= np.hypot(V[:, 1] - x, V[:, 3] - z) < r
if near.any():
    w = A['vegetation'].get('wild', len(V)); A['vegetation'].update(wild=int(w - near[:w].sum()), count=int((~near).sum())); V[~near].tofile(os.path.join(G, 'veg_a.bin')); json.dump(A, open(os.path.join(G, 'area_a.json'), 'w'), indent=1)
json.dump(dict(things=things, people=people), open(os.path.join(G, 'shore.json'), 'w'), indent=1)
print(len(things), 'things |', len(people), 'people | plants moved out of the way', int(near.sum()))
