"""Finds the window openings that are just holes in a building's walls (no glass: through them one sees the
inside of the wall at the back, so the window looks like a blank white patch) and writes a glass pane for
each one to assets/models/buildings/glass.json. The game (scripts/world/town_models.gd) draws the panes of
all the buildings in a chunk as one mesh with one glass material (one draw call per chunk).

    python3 tools/buildings/find_windows.py [--res 0.04] [--recess 0.1] [--only name_part]

How: the triangles of every vertical wall are grouped by plane; each plane is drawn into a small grid
(`--res` metres per cell) and the empty pockets fully surrounded by wall are the openings. An opening counts
as a window when it is the size of one (0.08 to 9 m2, at least 0.25 m wide and 0.3 m tall, not touching the
bottom of the wall: doorways reach the ground) and nothing closes it a little behind the wall (a recessed
panel already is a window). Its pane is the opening's rectangle set into the wall, halfway through its thickness (at most 0.18 m in;
a wall with no thickness: `--recess` metres behind it); the same opening seen in the frame and in both faces of
the wall gives one pane. Market stalls, kiosks and
market halls are left alone (open structures). Safe to run again.
"""
import argparse, glob, json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
DIR = os.path.join(ROOT, 'assets', 'models', 'buildings')
SKIP_KINDS = ('stall', 'kiosk', 'market_hall')                # open structures: their gaps are not windows
CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def primitives(path):
    """The model's primitives as (material index, triangles n x 3 x 3, has vertex colours), as Godot places them
    (the files have no node transforms)."""
    j = json.load(open(path)); base = os.path.dirname(path)
    bufs = [open(os.path.join(base, b['uri']), 'rb').read() for b in j['buffers']]
    def acc(i):
        a = j['accessors'][i]; bv = j['bufferViews'][a['bufferView']]
        off = bv.get('byteOffset', 0) + a.get('byteOffset', 0); n = NC[a['type']]; dt = np.dtype(CT[a['componentType']])
        stride = bv.get('byteStride', 0)
        if stride and stride != dt.itemsize * n:
            raw = np.frombuffer(bufs[bv['buffer']], np.uint8, count=stride * a['count'], offset=off).reshape(a['count'], stride)
            return raw[:, :dt.itemsize * n].copy().view(dt).reshape(a['count'], n)
        arr = np.frombuffer(bufs[bv['buffer']], dt, count=a['count'] * n, offset=off)
        return arr.reshape(a['count'], n) if n > 1 else arr
    out = []
    for m in j['meshes']:
        for p in m['primitives']:
            if p.get('mode', 4) != 4: continue
            P = acc(p['attributes']['POSITION']).astype(np.float64)
            I = acc(p['indices']).astype(np.int64).reshape(-1, 3) if 'indices' in p else np.arange(len(P)).reshape(-1, 3)
            out.append((p.get('material', -1), P[I], 'COLOR_0' in p['attributes']))
    return out


def triangles(path):
    """All the model's triangles (n x 3 x 3)."""
    T = [t for _, t, _ in primitives(path)]
    return np.concatenate(T) if T else np.zeros((0, 3, 3))


def ray_hits(T, origin, direction, max_t):
    """Distances (< max_t) at which a ray meets the triangles T (two-sided)."""
    e1 = T[:, 1] - T[:, 0]; e2 = T[:, 2] - T[:, 0]
    h = np.cross(direction, e2); a = (e1 * h).sum(1)
    ok = np.abs(a) > 1e-9
    f = np.where(ok, 1.0 / np.where(ok, a, 1.0), 0.0)
    s = origin - T[:, 0]; u = f * (s * h).sum(1)
    q = np.cross(s, e1); v = f * (q * direction).sum(1)
    t = f * (e2 * q).sum(1)
    hit = ok & (u >= 0) & (u <= 1) & (v >= 0) & (u + v <= 1) & (t > 1e-4) & (t < max_t)
    return t[hit]


def find(path, res, recess, deep=0.18):
    T = triangles(path)
    if len(T) == 0: return []
    lo = T.reshape(-1, 3).min(0); hi = T.reshape(-1, 3).max(0); centre = (lo + hi) / 2
    n = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); area = np.linalg.norm(n, axis=1) / 2
    good = area > 1e-6
    n[good] /= (2 * area[good])[:, None]
    wall = good & (np.abs(n[:, 1]) < 0.25)                       # vertical walls
    # a plane per wall, whichever way its triangles face: direction folded into [0, 180) degrees
    az = np.degrees(np.arctan2(n[:, 2], n[:, 0]))
    flip = (az < -0.5) | (az >= 179.5)
    nn = np.where(flip[:, None], -n, n); az = np.degrees(np.arctan2(nn[:, 2], nn[:, 0]))
    off = (nn * T.mean(1)).sum(1)
    panes = []
    idx = np.nonzero(wall)[0]
    abin = np.round(az[idx] / 2.0).astype(int)                  # 2 degree bins
    for b in np.unique(abin):
        sel = idx[abin == b]
        # planes along this direction: offsets 3 cm apart
        order = sel[np.argsort(off[sel])]; groups = []; cur = [order[0]]
        for k in order[1:]:
            if off[k] - off[cur[-1]] < 0.03: cur.append(k)
            else: groups.append(cur); cur = [k]
        groups.append(cur)
        for g in groups:
            g = np.array(g)
            if area[g].sum() < 1.5: continue
            N = nn[g].mean(0); N[1] = 0; N /= np.linalg.norm(N)
            U = np.array([-N[2], 0.0, N[0]]); V = np.array([0.0, 1.0, 0.0])
            d0 = float(np.median(off[g]))
            uv = np.stack([(T[g] * U).sum(2), (T[g] * V).sum(2)], 2)      # g x 3 x 2
            u0, v0 = uv.reshape(-1, 2).min(0) - 2 * res; u1, v1 = uv.reshape(-1, 2).max(0) + 2 * res
            W_, H_ = int((u1 - u0) / res) + 1, int((v1 - v0) / res) + 1
            if W_ * H_ > 4e6: continue
            img = Image.new('L', (W_, H_), 0); dr = ImageDraw.Draw(img)
            for tri in uv:
                dr.polygon([((p[0] - u0) / res, (v1 - p[1]) / res) for p in tri], fill=255, outline=255)
            solid = np.asarray(img) > 0
            holes, nh = ndimage.label(~solid)
            if nh == 0: continue
            edge = set(np.unique(np.concatenate([holes[0], holes[-1], holes[:, 0], holes[:, -1]]))) | {0}
            rows = np.nonzero(solid.any(1))[0]
            wall_bottom = rows.max() if len(rows) else H_                # lowest row with wall (image y grows down)
            for lab, sl in enumerate(ndimage.find_objects(holes), start=1):
                if lab in edge or sl is None: continue
                cells = int((holes[sl] == lab).sum())
                h_ = (sl[0].stop - sl[0].start) * res; w_ = (sl[1].stop - sl[1].start) * res
                a_ = cells * res * res
                if not (0.06 <= a_ <= 9.0 and 0.25 <= w_ <= 4.0 and h_ <= 4.0 and (h_ >= 0.3 or (h_ >= 0.12 and w_ >= 0.5))): continue
                if cells < 0.6 * (sl[0].stop - sl[0].start) * (sl[1].stop - sl[1].start): continue
                if (wall_bottom - sl[0].stop) * res < 0.15: continue      # reaches the bottom of the wall: a doorway
                ua = u0 + sl[1].start * res; ub = u0 + sl[1].stop * res
                vb = v1 - sl[0].start * res; va = v1 - sl[0].stop * res
                # which way is in: towards the middle of the building
                cu, cv = (ua + ub) / 2, (va + vb) / 2
                p_mid = U * cu + V * cv + N * d0
                inward = -N if np.dot(centre - p_mid, N) < 0 else N
                # closed a little behind (a recessed panel)? then it already looks like a window
                behind = ray_hits(T, p_mid + inward * 0.01, inward, 0.6)
                if len(behind): continue
                # corners as seen from outside: bottom left, bottom right, top right, top left
                right = np.cross(inward, V)
                ul, ur = (ua, ub) if np.dot(U, right) > 0 else (ub, ua)
                corners = [U * u_ + V * v_ + N * d0 for u_, v_ in ((ul, va), (ur, va), (ur, vb), (ul, vb))]   # on the plane
                panes.append(dict(c=np.array(corners), out=-inward, size=w_ * h_,
                                  key=(int(b), cu, cv, float(np.dot(p_mid, -inward)))))
    # one pane per opening: the same opening shows in the frame, the wall's outer face and its inner face. The
    # pane goes into the wall, halfway through it but at most `deep` behind the outermost of those (one face
    # only, a thin wall: `recess` behind it), with the biggest of their outlines (the rest hides behind the frame).
    panes.sort(key=lambda p: -p['key'][3])
    clusters = []
    for p in panes:
        b_, cu, cv, depth = p['key']
        for c in clusters:
            q = c[0]
            if q['key'][0] == b_ and abs(q['key'][1] - cu) < 0.3 and abs(q['key'][2] - cv) < 0.3 and abs(q['key'][3] - depth) < 0.9 and np.dot(p['out'], q['out']) > 0.9:
                c.append(p); break
        else:
            clusters.append([p])
    out = []
    for c in clusters:
        d_out = max(p['key'][3] for p in c); d_in = min(p['key'][3] for p in c)
        depth = d_out - (min(deep, 0.5 * (d_out - d_in)) if d_out - d_in > 0.02 else recess)
        big = max(c, key=lambda p: p['size'])
        o = big['out']
        corners = [q + o * (depth - float(np.dot(q, o))) for q in big['c']]
        out.append(dict(c=[[round(float(x), 3) for x in q] for q in corners], n=[round(float(x), 3) for x in o]))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--res', type=float, default=0.04)
    ap.add_argument('--recess', type=float, default=0.1)
    ap.add_argument('--only', default='')
    a = ap.parse_args()
    lib = [m for m in json.load(open(os.path.join(DIR, 'library.json')))['models'] if m['kind'] not in SKIP_KINDS]
    out_path = os.path.join(DIR, 'glass.json')
    out = json.load(open(out_path))['panes'] if os.path.exists(out_path) and a.only else {}
    total = 0
    for m in lib:
        if a.only and a.only not in m['path']: continue
        f = os.path.join(ROOT, m['path'][len('res://'):])
        panes = find(f, a.res, a.recess)
        if panes: out[m['path']] = [p['c'] for p in panes]
        else: out.pop(m['path'], None)
        total += len(panes)
        if panes: print(f"{len(panes):4d}  {m['kind']:10s} {m['title']}")
    json.dump(dict(note='Glass panes for the window openings that are holes in the walls (tools/buildings/find_windows.py): '
                        'model path -> list of panes, each the 4 corners in model space (bottom left, bottom right, top right, top left as seen from outside).', panes=out), open(out_path, 'w'), separators=(',', ':'))
    print('panes', total, 'models', len(out))


if __name__ == '__main__':
    main()
