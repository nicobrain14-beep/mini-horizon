"""Import settings of every texture used in the 3D world: mipmaps (no sparkling leaves or shimmering roads) and
compression in video memory (a quarter of the memory). Godot only sets these by itself for textures it sees in the
editor's 3D view, and this world is built by code. Run after adding textures or models, then let Godot import.

    python3 tools/fix_texture_imports.py [--check]
"""
import os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
# pictures of the interface, the map's tiles, data read by scripts and the sky keep their own settings
SKIP = ('assets/ui/', 'assets/world/', 'assets/icons/', 'assets/fonts/', 'assets/textures/sky/', 'assets/hdri/', 'assets/audio/', 'assets/textures/terrain/')
NORMAL = re.compile(r'(nor_gl|_nor[_.]|normal|_nrm|_n\.)', re.I)
check = '--check' in sys.argv
fixed = 0
for folder, _, files in os.walk(os.path.join(ROOT, 'assets')):
    for f in files:
        if not f.endswith('.import'): continue
        path = os.path.join(folder, f); rel = os.path.relpath(path, ROOT)
        if rel.startswith(SKIP) or '/impostors/' in rel and not f.startswith('atlas') or f.startswith(('menu', 'icon')): continue
        s = open(path).read()
        if 'importer="texture"' not in s or not os.path.exists(path[:-7]): continue
        new = re.sub(r'compress/mode=\d', 'compress/mode=2', s)
        new = re.sub(r'mipmaps/generate=\w+', 'mipmaps/generate=true', new)
        new = re.sub(r'detect_3d/compress_to=\d', 'detect_3d/compress_to=0', new)
        if NORMAL.search(f): new = re.sub(r'compress/normal_map=\d', 'compress/normal_map=1', new)
        if new != s:
            fixed += 1
            if check: print(rel)
            else: open(path, 'w').write(new)
print(fixed, 'textures', 'to fix' if check else 'fixed')
