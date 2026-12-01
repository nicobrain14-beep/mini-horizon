"""Removes vertex data the materials never read (extra UV sets, vertex colours) from the building .gltf
files and rewrites their .bin with only what is used. Safe to run again."""
import glob, json, os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', os.environ.get('MODELS', 'buildings'))
before = after = 0
for g in sorted(glob.glob(os.path.join(ROOT, '*', '*.gltf'))):
    j = json.load(open(g)); d = os.path.dirname(g)
    binf = os.path.join(d, j['buffers'][0]['uri']); data = open(binf, 'rb').read(); before += len(data)
    used_uv = {0}
    for m in j.get('materials', []):
        for t in [m.get('pbrMetallicRoughness', {}).get('baseColorTexture'), m.get('pbrMetallicRoughness', {}).get('metallicRoughnessTexture'),
                  m.get('normalTexture'), m.get('occlusionTexture'), m.get('emissiveTexture')]:
            if t: used_uv.add(t.get('texCoord', 0))
    for msh in j['meshes']:
        for p in msh['primitives']:
            for k in list(p['attributes']):
                keep_col = p.get('material') is not None and j['materials'][p['material']].get('name') == 'flat_colors'
                if (k.startswith('TEXCOORD_') and int(k[9:]) not in used_uv) or (k.startswith('COLOR_') and not keep_col):
                    del p['attributes'][k]
    used = set()
    for msh in j['meshes']:
        for p in msh['primitives']:
            used.update(p['attributes'].values())
            if 'indices' in p: used.add(p['indices'])
    for sk in j.get('skins', []):
        if 'inverseBindMatrices' in sk: used.add(sk['inverseBindMatrices'])
    for an in j.get('animations', []):
        for s in an['samplers']: used.update([s['input'], s['output']])
    amap = {}; accs = []; views = []; out = bytearray()
    for ai, acc in enumerate(j['accessors']):
        if ai not in used: continue
        acc = dict(acc)
        if 'bufferView' in acc:
            bv = j['bufferViews'][acc['bufferView']]
            start = bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
            comp = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[acc['type']]
            bpc = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}[acc['componentType']]
            elem = comp * bpc; stride = bv.get('byteStride', elem)
            chunk = b''.join(data[start + i * stride: start + i * stride + elem] for i in range(acc['count'])) if stride != elem else data[start: start + elem * acc['count']]
            while len(out) % 4: out.append(0)
            nv = dict(buffer=0, byteOffset=len(out), byteLength=len(chunk))
            if 'target' in bv: nv['target'] = bv['target']
            out += chunk; acc['bufferView'] = len(views); acc.pop('byteOffset', None); views.append(nv)
        amap[ai] = len(accs); accs.append(acc)
    for msh in j['meshes']:
        for p in msh['primitives']:
            p['attributes'] = {k: amap[v] for k, v in p['attributes'].items()}
            if 'indices' in p: p['indices'] = amap[p['indices']]
    for sk in j.get('skins', []):
        if 'inverseBindMatrices' in sk: sk['inverseBindMatrices'] = amap[sk['inverseBindMatrices']]
    for an in j.get('animations', []):
        for s in an['samplers']: s['input'] = amap[s['input']]; s['output'] = amap[s['output']]
    j['accessors'] = accs; j['bufferViews'] = views; j['buffers'][0]['byteLength'] = len(out)
    open(binf, 'wb').write(out); after += len(out)
    json.dump(j, open(g, 'w'), separators=(',', ':'))
print('geometry %.1f MB -> %.1f MB' % (before / 1e6, after / 1e6))
