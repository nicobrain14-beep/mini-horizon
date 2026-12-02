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
    ('grass', 'leafy_grass'), ('forest', 'forest_ground_04'), ('rock', 'rock_face_03'), ('dry', 'dry_ground_rocks'),
    ('farm', 'farm_furrows'), ('sand', 'sand_01'), ('snow', 'snow_field_aerial'), ('ash', 'cracked_red_ground'),
    ('mud', 'aerial_mud_1'), ('gravel', 'grass_path_2'),
    ('concrete', 'dirty_concrete'), ('pavers', 'square_concrete_pavers'),     # the city: lots and plazas
]
_UNUSED = """[remap]

importer="texture"
type="CompressedTexture2D"
metadata={{
"vram_texture": true
}}

[deps]

source_file="res://assets/textures/terrain/{f}"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/size_limit=0
detect_3d/compress_to=0
"""
def find(pid, kind):
    for ext in ('jpg', 'png'):
        p = os.path.join(SRC, f'{pid}_{kind}.{ext}')
        if os.path.exists(p): return p
    return None
os.makedirs(OUT, exist_ok=True)
for name, pid in TEXTURES:
    if not find(pid, 'Diffuse'):
        print(name, 'skipped (no source in this folder)'); continue
    d = np.asarray(Image.open(find(pid, 'Diffuse')).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)
    dp = find(pid, 'Displacement')
    hgt = np.asarray(Image.open(dp).convert('L').resize((1024, 1024), Image.LANCZOS) if dp else Image.fromarray(d).convert('L'), np.uint8)
    n = np.asarray(Image.open(find(pid, 'nor_gl')).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)
    ap = find(pid, 'arm')
    rough = np.asarray(Image.open(ap).convert('RGB').resize((1024, 1024), Image.LANCZOS), np.uint8)[..., 1] if ap else np.full((1024, 1024), 200, np.uint8)
    for f, arr in ((f'{name}_alb_h.webp', np.dstack([d, hgt])), (f'{name}_nrm_r.webp', np.dstack([n, rough]))):
        Image.fromarray(arr, 'RGBA').save(os.path.join(OUT, f), quality=92, method=6)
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
    strip.save(os.path.join(ARR, out), quality=92, method=6)
    imp = os.path.join(ARR, out + '.import')
    if not os.path.exists(imp): open(imp, 'w').write(ARRAY_IMPORT.format(f=out, n=len(TEXTURES)))
    print(out, 'ok')
