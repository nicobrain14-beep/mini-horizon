"""Keeps the building textures small (assets/models/buildings/*/*.gltf): colour at most `--color` px
(less when a model has many colour textures), normal maps at most `--normal`, roughness/metal/occlusion at most
`--other`; JPEG quality `--quality`. PNGs stay PNG only when they really use transparency. Safe to run again."""
import argparse, glob, io, json, math, os
import numpy as np
from PIL import Image
ap = argparse.ArgumentParser()
ap.add_argument('--color', type=int, default=1024); ap.add_argument('--normal', type=int, default=512)
ap.add_argument('--other', type=int, default=512); ap.add_argument('--quality', type=int, default=78)
a = ap.parse_args()
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', os.environ.get('MODELS', 'buildings'))
before = after = 0
for g in sorted(glob.glob(os.path.join(ROOT, '*', '*.gltf'))):
    j = json.load(open(g)); d = os.path.dirname(g)
    role = {}
    def mark(t, r):
        if t is None: return
        src = j['textures'][t['index']]['source']
        if role.get(src) != 'color': role[src] = r
    for m in j.get('materials', []):
        pbr = m.get('pbrMetallicRoughness', {})
        mark(pbr.get('baseColorTexture'), 'color'); mark(m.get('emissiveTexture'), 'color')
        mark(m.get('normalTexture'), 'normal'); mark(pbr.get('metallicRoughnessTexture'), 'other'); mark(m.get('occlusionTexture'), 'other')
    n_color = max(1, sum(1 for r in role.values() if r == 'color'))
    color_lim = a.color if n_color <= 3 else max(256, int(a.color * math.sqrt(3.0 / n_color)))
    changed = False
    for k, im in enumerate(j.get('images', [])):
        f = os.path.join(d, im['uri']); before += os.path.getsize(f)
        lim = {'color': color_lim, 'normal': a.normal, 'other': a.other}.get(role.get(k, 'other'))
        I = Image.open(f); I.load()
        alpha = I.mode in ('RGBA', 'LA', 'P') and np.asarray(I.convert('RGBA'))[..., 3].min() < 250
        s = min(1.0, lim / max(I.size))
        if s < 1.0: I = I.resize((max(4, round(I.size[0] * s)), max(4, round(I.size[1] * s))), Image.LANCZOS)
        if alpha:
            out = os.path.splitext(f)[0] + '.png'; I.convert('RGBA').save(out, optimize=True)
        else:
            out = os.path.splitext(f)[0] + '.jpg'; I.convert('RGB').save(out, quality=a.quality, optimize=True)
        if out != f:
            os.remove(f); im['uri'] = os.path.basename(out); changed = True
            if os.path.exists(f + '.import'): os.remove(f + '.import')
        after += os.path.getsize(out)
    if changed: json.dump(j, open(g, 'w'), separators=(',', ':'))
print('textures %.1f MB -> %.1f MB' % (before / 1e6, after / 1e6))
