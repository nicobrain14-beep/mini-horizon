"""Sets the import options of the building textures (assets/models/buildings): VRAM compressed with mipmaps,
normal maps marked as such. Run after adding models, then let Godot reimport (open the editor, or
`godot --headless --path . --import`)."""
import glob, json, os, re
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
normal = set()
for g in glob.glob(os.path.join(ROOT, 'assets/models/' + os.environ.get('MODELS', 'buildings') + '/*/*.gltf')):
    j = json.load(open(g))
    for m in j.get('materials', []):
        t = m.get('normalTexture')
        if t is not None:
            src = j['textures'][t['index']]['source']; normal.add(os.path.join(os.path.dirname(g), j['images'][src]['uri']))
n = 0
for f in glob.glob(os.path.join(ROOT, 'assets/models/' + os.environ.get('MODELS', 'buildings') + '/*/*_tex*.*')):
    if f.endswith('.import'): continue
    imp = f + '.import'
    s = open(imp).read() if os.path.exists(imp) else '[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
    def setp(s, k, v):
        return re.sub(r'^%s=.*$' % re.escape(k), '%s=%s' % (k, v), s, flags=re.M) if re.search(r'^%s=' % re.escape(k), s, re.M) else s.rstrip('\n') + '\n%s=%s\n' % (k, v)
    s = setp(s, 'compress/mode', '2'); s = setp(s, 'mipmaps/generate', 'true'); s = setp(s, 'detect_3d/compress_to', '0')
    s = setp(s, 'compress/normal_map', '1' if f in normal else '0')
    open(imp, 'w').write(s); n += 1
print('textures', n, 'normal maps', len(normal))
