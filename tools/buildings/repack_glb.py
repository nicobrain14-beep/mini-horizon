"""Re-encodes the images inside .glb files so Godot's loaders read them: plain baseline JPEG (RGB, no ICC/EXIF)
unless the image really uses transparency (then PNG). Rewrites the binary chunk and the bufferViews."""
import io, json, struct, sys
import numpy as np
from PIL import Image
def repack(path):
    b = open(path, 'rb').read()
    n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n])
    bin_len = struct.unpack('<I', b[20 + n:24 + n])[0]; bin_ = b[28 + n:28 + n + bin_len]
    img_views = {im['bufferView']: k for k, im in enumerate(j.get('images', [])) if 'bufferView' in im}
    out = bytearray(); changed = 0
    for vi, bv in enumerate(j['bufferViews']):
        data = bin_[bv.get('byteOffset', 0): bv.get('byteOffset', 0) + bv['byteLength']]
        if vi in img_views:
            im = j['images'][img_views[vi]]
            I = Image.open(io.BytesIO(data)); I.load()
            alpha = I.mode in ('RGBA', 'LA', 'P') and np.asarray(I.convert('RGBA'))[..., 3].min() < 250
            buf = io.BytesIO()
            if alpha:
                I.convert('RGBA').save(buf, 'PNG', optimize=True); im['mimeType'] = 'image/png'
            else:
                I.convert('RGB').save(buf, 'JPEG', quality=82, optimize=True); im['mimeType'] = 'image/jpeg'
            data = buf.getvalue(); changed += 1
        while len(out) % 4: out.append(0)
        bv['byteOffset'] = len(out); bv['byteLength'] = len(data); out += data
    while len(out) % 4: out.append(0)
    j['buffers'][0]['byteLength'] = len(out)
    js = json.dumps(j, separators=(',', ':')).encode()
    while len(js) % 4: js += b' '
    total = 12 + 8 + len(js) + 8 + len(out)
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, total)); f.write(struct.pack('<II', len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack('<II', len(out), 0x004E4942)); f.write(out)
    return changed
if __name__ == '__main__':
    t = 0
    for p in sys.argv[1:]: t += repack(p)
    print('files', len(sys.argv) - 1, 'images', t)
