"""Joins all the plain-colour (untextured, opaque) parts of each building into one surface: their colour goes
into the vertices (COLOR_0) and they share one material. A tower made of 60 coloured materials becomes one
draw call. Textured parts stay as they are. Run before strip_unused.py (which then drops the old data)."""
import glob, json, os, struct
import numpy as np
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', os.environ.get('MODELS', 'buildings'))
DT = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}
NC = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
def read(j, data, ai):
    a = j['accessors'][ai]; bv = j['bufferViews'][a['bufferView']]
    n = NC[a['type']]; dt = np.dtype(DT[a['componentType']]); start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = bv.get('byteStride', n * dt.itemsize)
    if stride == n * dt.itemsize:
        arr = np.frombuffer(data, dt, a['count'] * n, start).reshape(a['count'], n)
    else:
        raw = np.frombuffer(data, np.uint8, stride * (a['count'] - 1) + n * dt.itemsize, start)
        arr = np.stack([np.frombuffer(raw[i * stride: i * stride + n * dt.itemsize].tobytes(), dt) for i in range(a['count'])])
    if a.get('normalized') and dt != np.float32: arr = arr.astype(np.float32) / np.iinfo(dt).max
    return arr.astype(np.float32) if dt == np.float32 or a.get('normalized') else arr
merged_models = 0; before = after = 0
for g in sorted(glob.glob(os.path.join(ROOT, '*', '*.gltf'))):
    j = json.load(open(g)); d = os.path.dirname(g)
    binf = os.path.join(d, j['buffers'][0]['uri']); data = bytearray(open(binf, 'rb').read())
    mats = j.get('materials', [])
    def flat(p):
        if p.get('mode', 4) != 4: return False
        if p.get('material') is None: return True
        m = mats[p['material']]; pbr = m.get('pbrMetallicRoughness', {})
        return not pbr.get('baseColorTexture') and m.get('alphaMode', 'OPAQUE') == 'OPAQUE' and not m.get('emissiveTexture')
    for msh in j['meshes']:
        prims = msh['primitives']; before += len(prims)
        fl = [p for p in prims if flat(p)]
        if len(fl) < 2: after += len(prims); continue
        P, N, UV, COL, IDX = [], [], [], [], []; base = 0; rough = []; metal = []; two = False
        for p in fl:
            pos = read(j, data, p['attributes']['POSITION'])
            nor = read(j, data, p['attributes']['NORMAL']) if 'NORMAL' in p['attributes'] else np.tile([0, 1, 0], (len(pos), 1)).astype(np.float32)
            uv = read(j, data, p['attributes']['TEXCOORD_0']) if 'TEXCOORD_0' in p['attributes'] else np.zeros((len(pos), 2), np.float32)
            m = mats[p['material']] if p.get('material') is not None else {}
            pbr = m.get('pbrMetallicRoughness', {})
            c = np.array(pbr.get('baseColorFactor', [1, 1, 1, 1]), np.float32)
            idx = read(j, data, p['indices']).reshape(-1).astype(np.uint32) if 'indices' in p else np.arange(len(pos), dtype=np.uint32)
            P.append(pos); N.append(nor); UV.append(uv); COL.append(np.tile(c, (len(pos), 1))); IDX.append(idx + base); base += len(pos)
            rough.append((pbr.get('roughnessFactor', 1.0), len(idx))); metal.append((pbr.get('metallicFactor', 1.0), len(idx)))
            two = two or m.get('doubleSided', False)
        P, N, UV, COL, IDX = np.concatenate(P), np.concatenate(N), np.concatenate(UV), np.concatenate(COL), np.concatenate(IDX)
        w = sum(n for _, n in rough)
        mat = dict(name='flat_colors', doubleSided=two, pbrMetallicRoughness=dict(baseColorFactor=[1, 1, 1, 1],
                   roughnessFactor=round(sum(r * n for r, n in rough) / w, 3), metallicFactor=round(min(0.2, sum(r * n for r, n in metal) / w), 3)))
        j.setdefault('materials', []).append(mat); mi = len(j['materials']) - 1
        def add(arr, typ, comp, target, minmax=False):
            while len(data) % 4: data.append(0)
            b = arr.astype(DT[comp]).tobytes(); j['bufferViews'].append(dict(buffer=0, byteOffset=len(data), byteLength=len(b), target=target)); data.extend(b)
            acc = dict(bufferView=len(j['bufferViews']) - 1, componentType=comp, count=len(arr), type=typ)
            if minmax: acc['min'] = arr.min(0).tolist(); acc['max'] = arr.max(0).tolist()
            j['accessors'].append(acc); return len(j['accessors']) - 1
        prim = dict(attributes=dict(POSITION=add(P, 'VEC3', 5126, 34962, True), NORMAL=add(N, 'VEC3', 5126, 34962),
                                    TEXCOORD_0=add(UV, 'VEC2', 5126, 34962), COLOR_0=add(COL, 'VEC4', 5126, 34962)),
                    indices=add(IDX, 'SCALAR', 5125, 34963), material=mi, mode=4)
        msh['primitives'] = [p for p in prims if not flat(p)] + [prim]
        after += len(msh['primitives']); merged_models += 1
    j['buffers'][0]['byteLength'] = len(data)
    open(binf, 'wb').write(data); json.dump(j, open(g, 'w'), separators=(',', ':'))
print('models merged', merged_models, 'surfaces', before, '->', after)
