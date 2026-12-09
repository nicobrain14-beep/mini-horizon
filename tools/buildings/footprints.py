"""Where each building model meets the ground: the x/z extent of its vertices in the lowest `BAND` metres.

    python3 tools/buildings/footprints.py

Writes assets/models/buildings/footprints.json ({res path: [x0, z0, x1, z1]}, model space, metres). The game puts a
stone plinth of that size under every building (TownModels), so where the ground runs lower than the building's base
(far away, where the terrain is coarser) the house stands on a foundation instead of floating. The roof's eaves and
balconies are left out: a plinth as wide as the roof would stick out around the walls.
"""
import json, os, struct
import numpy as np

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), '..', '..'))
LIB = os.path.join(ROOT, 'assets', 'models', 'buildings', 'library.json')
OUT = os.path.join(ROOT, 'assets', 'models', 'buildings', 'footprints.json')
BAND = 0.6          # metres above the model's lowest point that count as "on the ground"


def positions(path):
    """All vertex positions of a .gltf (external buffers) or .glb (the models have no node transforms)."""
    if path.endswith('.glb'):
        b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]
        j = json.loads(b[20:20 + n]); bins = [b[20 + n + 8:]]
    else:
        j = json.load(open(path)); base = os.path.dirname(path)
        bins = [open(os.path.join(base, buf['uri']), 'rb').read() for buf in j['buffers']]
    out = []
    for msh in j['meshes']:
        for p in msh['primitives']:
            a = j['accessors'][p['attributes']['POSITION']]
            bv = j['bufferViews'][a['bufferView']]
            data = bins[bv.get('buffer', 0)]
            off = bv.get('byteOffset', 0) + a.get('byteOffset', 0); stride = bv.get('byteStride', 12)
            raw = np.frombuffer(data, np.uint8, count=(a['count'] - 1) * stride + 12, offset=off)
            idx = (np.arange(a['count'])[:, None] * stride + np.arange(12)[None, :])
            out.append(raw[idx].copy().view('<f4').reshape(-1, 3))
    return np.concatenate(out)


def main():
    lib = json.load(open(LIB))['models']
    res = {}
    for m in lib:
        f = os.path.join(ROOT, m['path'].replace('res://', ''))
        if not os.path.exists(f):
            continue
        P = positions(f)
        low = P[P[:, 1] < P[:, 1].min() + BAND]
        res[m['path']] = [round(float(v), 3) for v in (low[:, 0].min(), low[:, 2].min(), low[:, 0].max(), low[:, 2].max())]
        full = [P[:, 0].min(), P[:, 2].min(), P[:, 0].max(), P[:, 2].max()]
        shrink = max(full[2] - full[0] - (res[m['path']][2] - res[m['path']][0]), full[3] - full[1] - (res[m['path']][3] - res[m['path']][1]))
        if shrink > 0.3:
            print(f"{os.path.basename(f)}: ground footprint {shrink:.2f} m narrower than the whole model")
    json.dump(dict(note='x0, z0, x1, z1 of each building model where it meets the ground (tools/buildings/footprints.py)',
                   footprints=res), open(OUT, 'w'), indent=1)
    print(len(res), 'footprints ->', os.path.relpath(OUT, ROOT))


if __name__ == '__main__':
    main()
