"""Turns a .glb into .gltf + .bin + one image file per texture (in the same folder), so Godot imports the
textures as normal files (compressed, with mipmaps) and nothing is stored twice."""
import json, os, struct, sys
def convert(path):
    b = open(path, 'rb').read()
    n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n])
    bin_len = struct.unpack('<I', b[20 + n:24 + n])[0]; bin_ = b[28 + n:28 + n + bin_len]
    stem = os.path.splitext(path)[0]; base = os.path.basename(stem)
    img_views = {}
    for k, im in enumerate(j.get('images', [])):
        if 'bufferView' not in im: continue
        bv = j['bufferViews'][im['bufferView']]; data = bin_[bv.get('byteOffset', 0): bv.get('byteOffset', 0) + bv['byteLength']]
        ext = '.png' if im.get('mimeType') == 'image/png' else '.jpg'
        fn = '%s_tex%d%s' % (base, k, ext); open(os.path.join(os.path.dirname(path), fn), 'wb').write(data)
        img_views[im['bufferView']] = True
        del im['bufferView']; im.pop('mimeType', None); im['uri'] = fn
    remap = {}; views = []; out = bytearray()
    for vi, bv in enumerate(j['bufferViews']):
        if vi in img_views: continue
        data = bin_[bv.get('byteOffset', 0): bv.get('byteOffset', 0) + bv['byteLength']]
        while len(out) % 4: out.append(0)
        bv = dict(bv); bv['byteOffset'] = len(out); out += data
        remap[vi] = len(views); views.append(bv)
    j['bufferViews'] = views
    for a in j.get('accessors', []):
        if 'bufferView' in a: a['bufferView'] = remap[a['bufferView']]
        sp = a.get('sparse')
        if sp:
            sp['indices']['bufferView'] = remap[sp['indices']['bufferView']]; sp['values']['bufferView'] = remap[sp['values']['bufferView']]
    open(stem + '.bin', 'wb').write(out)
    j['buffers'] = [dict(byteLength=len(out), uri=base + '.bin')]
    json.dump(j, open(stem + '.gltf', 'w'), separators=(',', ':'))
    os.remove(path)
if __name__ == '__main__':
    for p in sys.argv[1:]: convert(p)
    print('converted', len(sys.argv) - 1)
