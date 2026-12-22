"""Packs Poly Haven textures (1k JPG: Diffuse, nor_gl, arm, Displacement) for the world's ground:
tools/terrain_textures/<name>_alb_h.webp = albedo RGB + height A, <name>_nrm_r.webp = OpenGL normal RGB + roughness A,
then assets/textures/terrain/terrain_albedo_array.webp and terrain_normal_array.webp: all of them stacked in a
vertical strip that Godot imports as a Texture2DArray (one layer per texture, VRAM compressed, mipmaps).
Usage: python3 tools/world/pack_terrain_textures.py <folder with the raw downloads>
A texture whose sources are not in the folder keeps its packed copy. The list order is the texture id the
world exporter writes in the control map."""
import os, sys
import numpy as np
from PIL import Image

SRC = sys.argv[1]
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
OUT = os.path.join(ROOT, 'tools', 'terrain_textures')
ARR = os.path.join(ROOT, 'assets', 'textures', 'terrain')
TEXTURES = [  # (terrain id name, Poly Haven id)
    ('grass', 'forrest_ground_01'), ('forest', 'brown_mud_leaves_01'), ('rock', 'rock_face_03'), ('dry', 'withered_grass'),
    ('farm', 'brown_mud_02'), ('sand', 'aerial_beach_01'), ('snow', 'snow_02'), ('ash', 'burned_ground_01'),
    ('mud', 'brown_mud_02'), ('gravel', 'gravel_floor'),
    ('concrete', 'dirty_concrete'), ('pavers', 'square_concrete_pavers'),     # the city: lots and plazas
]
ALIAS = {'Diffuse': 'diff', 'Displacement': 'disp', 'arm': 'rough'}
# average colour each texture is brought to (sRGB), so the tints in valle_alto.gd mean the same for all of them
MEAN = {'grass': (124, 128, 78), 'forest': (104, 98, 68), 'rock': (146, 130, 112), 'dry': (164, 142, 104), 'farm': (104, 82, 60),
        'sand': (186, 166, 132), 'snow': (222, 226, 234), 'ash': (74, 66, 62), 'mud': (92, 80, 62), 'gravel': (136, 124, 104)}


def find(pid, kind):
    for ext in ('jpg', 'png'):
        p = next((q for q in (os.path.join(SRC, f'{pid}_{k}.{ext}') for k in (kind, ALIAS.get(kind, kind))) if os.path.exists(q)), '')
        if os.path.exists(p): return p
    return None
os.makedirs(OUT, exist_ok=True)
for name, pid in TEXTURES:
    if not find(pid, 'Diffuse'):
        print(name, 'skipped (no source in this folder)'); continue
    d = np.asarray(Image.open(find(pid, 'Diffuse')).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)
    if name in MEAN:
        f = d.astype(float)
        f *= np.array(MEAN[name]) / f.reshape(-1, 3).mean(0) * .75 + .25 * np.mean(MEAN[name]) / f.mean()
        if name == 'farm':                                    # ploughed: rows of earth, light on one side
            f *= 1.0 + .28 * np.sin(np.arange(1024) / 1024 * 2 * np.pi * 10)[None, :, None]
        d = np.clip(f, 0, 255).astype(np.uint8)
    dp = find(pid, 'Displacement')
    hgt = np.asarray(Image.open(dp).convert('L').resize((1024, 1024), Image.LANCZOS) if dp else Image.fromarray(d).convert('L'), np.uint8)
    n = np.asarray(Image.open(find(pid, 'nor_gl')).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)
    ap = find(pid, 'arm')
    rough = np.asarray(Image.open(ap).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)[..., 1] if ap else np.full((1024, 1024), 200, np.uint8)
    for f, arr in ((f'{name}_alb_h.webp', np.dstack([d, hgt])), (f'{name}_nrm_r.webp', np.dstack([n, rough]))):
        Image.fromarray(arr, 'RGBA').save(os.path.join(OUT, f), quality=92, method=3)
    print(name, 'ok')
ARRAY_IMPORT = '''[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[deps]

source_file="res://assets/textures/terrain/{f}"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=1
slices/vertical={n}
'''
for kind, out in (('alb_h', 'terrain_albedo_array.webp'), ('nrm_r', 'terrain_normal_array.webp')):
    strip = Image.new('RGBA', (1024, 1024 * len(TEXTURES)))
    for k, (name, _) in enumerate(TEXTURES):
        strip.paste(Image.open(os.path.join(OUT, f'{name}_{kind}.webp')).convert('RGBA').resize((1024, 1024)), (0, 1024 * k))
    strip.save(os.path.join(ARR, out), quality=92, method=3)
    imp = os.path.join(ARR, out + '.import')
    if not os.path.exists(imp): open(imp, 'w').write(ARRAY_IMPORT.format(f=out, n=len(TEXTURES)))
    print(out, 'ok')
