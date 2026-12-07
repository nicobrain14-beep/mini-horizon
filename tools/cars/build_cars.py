"""Builds every car of tools/cars/cars.json for the game:

    python3 tools/cars/build_cars.py CACHE_DIR BLENDER_PYTHON [car_id ...]

1. downloads the car from Sketchfab (API key through the environment's proxy) into CACHE_DIR/<id>/ (each archive in its
   own folder; the downloaded files are only read, never run);
2. prepares it with tools/cars/prep_car.py (bpy): Body + four Wheel_* meshes, metres, front to -Z in Godot;
3. copies it to assets/models/cars/<id>/; textures shared by several cars (the series shares most) go once to
   assets/models/cars/shared/ and the .gltf files point there;
4. writes assets/data/cars.json for the game (name, rarity, stats, model, size) and the credits list
   assets/models/cars/CREDITS_CARS.md.
"""
import hashlib, io, json, os, shutil, subprocess, sys, time, urllib.error, urllib.request, zipfile
from PIL import Image
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
CARS = os.path.join(ROOT, 'assets', 'models', 'cars')
SHARED = os.path.join(CARS, 'shared')
cache, bl_python = os.path.abspath(sys.argv[1]), sys.argv[2]
only = set(sys.argv[3:])
CAT = json.load(open(os.path.join(ROOT, 'tools', 'cars', 'cars.json')))['cars']


def download(c):
    d = os.path.join(cache, c['id']); src = os.path.join(d, 'src')
    if os.path.exists(os.path.join(src, 'scene.gltf')):
        return src
    os.makedirs(src, exist_ok=True)
    for attempt in range(8):                                      # the API allows a few downloads a minute
        try:
            meta = json.load(urllib.request.urlopen('https://api.sketchfab.com/v3/models/%s/download' % c['source']['uid']))
            break
        except urllib.error.HTTPError as e:
            if e.code != 429 or attempt == 7: raise
            time.sleep(20 * (attempt + 1))
    z = os.path.join(d, 'model.zip')
    urllib.request.urlretrieve(meta['gltf']['url'], z)
    time.sleep(3)
    with zipfile.ZipFile(z) as f:
        for n in f.namelist():                                    # no absolute paths or ".." out of the folder
            if n.startswith('/') or '..' in n.split('/'):
                raise RuntimeError('bad path in archive ' + n)
        f.extractall(src)
    os.remove(z)
    return src


def prep(c):
    src = os.path.join(cache, c['id'], 'src')
    out = os.path.join(cache, c['id'], 'out')
    if not os.path.exists(os.path.join(out, c['id'], 'info.json')):
        r = subprocess.run([bl_python, '-I', os.path.join(ROOT, 'tools', 'cars', 'prep_car.py'), os.path.join(src, 'scene.gltf'), out, c['id'],
                            json.dumps(c.get('prep', {}))],
                           cwd='/tmp', capture_output=True, text=True)
        if r.returncode != 0 or not os.path.exists(os.path.join(out, c['id'], 'info.json')):
            print('FAILED', c['id'], r.stdout[-1500:], r.stderr[-1500:]); return None
    return os.path.join(out, c['id'])


todo = [c for c in CAT if not only or c['id'] in only]
for i, c in enumerate(todo):                                      # one download at a time (rate limit)
    download(c); print('downloaded', i + 1, '/', len(todo), c['id'], flush=True)
with ThreadPoolExecutor(4) as ex:
    built = dict(zip([c['id'] for c in todo], ex.map(prep, todo)))

# textures: one copy of each (by content) in shared/, the rest of the car in its own folder
os.makedirs(SHARED, exist_ok=True)
MANIFEST = os.path.join(cache, 'shared_manifest.json')            # source hash -> file in shared/
by_hash = json.load(open(MANIFEST)) if os.path.exists(MANIFEST) else {}
by_hash = {h: f for h, f in by_hash.items() if os.path.exists(os.path.join(SHARED, f))}
for cid, d in built.items():
    if d is None: continue
    dst = os.path.join(CARS, cid); os.makedirs(dst, exist_ok=True)
    g = json.load(open(os.path.join(d, cid + '.gltf')))
    for img in g.get('images', []):
        p = os.path.join(d, img['uri'])
        data = open(p, 'rb').read(); h = hashlib.sha1(data).hexdigest()
        if h not in by_hash:
            name = os.path.basename(p); base, ext = os.path.splitext(name)
            while os.path.exists(os.path.join(SHARED, name)):
                name = '%s_%s%s' % (base, h[:6], ext)
            if ext.lower() in ('.jpg', '.jpeg'):                    # Godot cannot read Blender's JPEGs: write them again
                buf = io.BytesIO(); Image.open(io.BytesIO(data)).convert('RGB').save(buf, 'JPEG', quality=90); data = buf.getvalue()
            open(os.path.join(SHARED, name), 'wb').write(data); by_hash[h] = name
        img['uri'] = '../shared/' + by_hash[h]
    json.dump(g, open(os.path.join(dst, cid + '.gltf'), 'w'))
    shutil.copy(os.path.join(d, cid + '.bin'), os.path.join(dst, cid + '.bin'))
    shutil.copy(os.path.join(d, 'info.json'), os.path.join(dst, 'info.json'))

json.dump(by_hash, open(MANIFEST, 'w'))

# the game's catalogue
cars = []
for c in CAT:
    ip = os.path.join(CARS, c['id'], 'info.json')
    if not os.path.exists(ip): continue
    info = json.load(open(ip))
    cars.append(dict(c, scene='res://assets/models/cars/%s/%s.gltf' % (c['id'], c['id']), length=info['length'], width=info['width'],
                     height=info['height'], wheel_radius=info['wheel_radius'], tris=info['tris']))
os.makedirs(os.path.join(ROOT, 'assets', 'data'), exist_ok=True)
json.dump(dict(cars=cars), open(os.path.join(ROOT, 'assets', 'data', 'cars.json'), 'w'), indent=1, ensure_ascii=False)
lines = ['# Carros (Sketchfab, CC BY 4.0)', '', 'Serie "Low poly model" de DanielZhabotinsky (https://sketchfab.com/DanielZhabotinsky), licencia',
         'CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Cambios: llantas separadas, escala y orientación para Godot,',
         'texturas reducidas, materiales renombrados, nombres del juego propios (tools/cars/).', '']
for c in cars:
    lines.append('- %s %s — "%s" de %s — %s' % (c['brand'], c['model'], c['source']['title'], c['source']['author'], c['source']['url']))
open(os.path.join(CARS, 'CREDITS_CARS.md'), 'w').write('\n'.join(lines) + '\n')
# the same list in CREDITS.md, between the markers (the section is added at the end the first time)
cp = os.path.join(ROOT, 'CREDITS.md'); text = open(cp).read()
block = '<!-- cars:start -->\n## ' + '\n'.join(lines)[2:] + '\n<!-- cars:end -->'
if '<!-- cars:start -->' in text:
    a = text.index('<!-- cars:start -->'); b = text.index('<!-- cars:end -->') + len('<!-- cars:end -->')
    text = text[:a] + block + text[b:]
else:
    text = text.rstrip('\n') + '\n\n' + block + '\n'
open(cp, 'w').write(text)
print('built', sum(1 for v in built.values() if v), 'of', len(todo), '| catalogue', len(cars), '| shared textures', len(os.listdir(SHARED)))
