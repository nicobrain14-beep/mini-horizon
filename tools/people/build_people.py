"""The town's people: realistic scanned people from Sketchfab (CC BY), fitted onto the skeleton of the people's
~300 animation clips (see prep_person.py). Writes assets/models/characters/people/<name>/<name>.gltf (+ .bin, textures) and people.json.

    python3 tools/people/build_people.py BPY_PYTHON CACHE_DIR [name ...]

BPY_PYTHON is a Python with the `bpy` module (pip install bpy). CACHE_DIR keeps the downloads
(CACHE_DIR/<uid>/src/scene.gltf); missing ones are downloaded with the Sketchfab API (token in the
SKETCHFAB_API_TOKEN environment variable). Downloads are run through prep_person.py in an isolated Python (-I).

Left out on purpose: avatars made with Ready Player Me or Adobe Fuse (those apps have their own terms), and
skeletons prep_person.py cannot read (Daz-like). Heights are set by hand (the scans come in any size): men around 1.70 m, women around 1.62 m, as on the street.
Credits for every model are in CREDITS.md (CC BY 4.0 asks for them).
"""
import json, os, shutil, subprocess, sys, time, urllib.error, urllib.request, zipfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
OUT = os.path.join(ROOT, 'assets', 'models', 'characters', 'people')
UAL = os.path.join(ROOT, 'assets', 'models', 'characters', 'ual2_animations.glb')
PREP = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'prep_person.py')
# name: (Sketchfab uid, sex m/f, height in m, title, author)
PEOPLE = {
    'eric': ('a46bc9f67aaa415bb4f3241eef900e7f', 'm', 1.75, 'Eric Rigged 001 - Rigged 3D Business Man', 'Renderpeople'),
    'nathan': ('143a2b1ea5eb4385ae90a73657aca3bc', 'm', 1.76, 'Nathan Animated 003 - Walking 3D Man', 'Renderpeople'),
    'manuel': ('e65e0fef4e0743868c8d5bff36d61116', 'm', 1.72, 'Manuel Animated 001 - 3D Dancing Man', 'Renderpeople'),
    'man_polo_shorts': ('73e467dfc8a04914bb314a9410077858', 'm', 1.73, 'Human 3D model scanned with iPhone X', 'in3D'),
    'man_tshirt_cargo': ('ba278d0f7800428a9f243d1d8b555234', 'm', 1.78, '3D body + head scan done with smartphone', 'in3D'),
    'man_bald_jacket': ('e77a26778dc14b3c8f4838fe6a827dc3', 'm', 1.68, 'Just man', 'vrimen'),
    'sophia': ('dc448c3be0e74f96a55fb475a13433cf', 'f', 1.64, 'Sophia Animated 003 - Animated 3D Woman', 'Renderpeople'),
    'carla': ('acf520f450d14dd799f98a6fede3edf5', 'f', 1.63, 'Carla Rigged 001 - Rigged 3D Business Women', 'Renderpeople'),
    'claudia': ('c659bd0accab47c6bbe390cf822a2b92', 'f', 1.60, 'Claudia Rigged 002 - 3D Rigged Business Women', 'Renderpeople'),
    'ariadna': ('019bb9695162464886824f050792a4e5', 'f', 1.62, 'Ariadna', 'Palooka Drake'),
    'valery': ('1cce3c0410634a9497fec3afc1fb8eda', 'f', 1.66, 'Valery tpose blender rigged woman', 'xander.dice'),
}


def download(uid, cache):
    src = os.path.join(cache, uid, 'src')
    if os.path.exists(os.path.join(src, 'scene.gltf')):
        return os.path.join(src, 'scene.gltf')
    os.makedirs(src, exist_ok=True)
    req = urllib.request.Request('https://api.sketchfab.com/v3/models/%s/download' % uid)
    if os.environ.get('SKETCHFAB_API_TOKEN'):
        req.add_header('Authorization', 'Token ' + os.environ['SKETCHFAB_API_TOKEN'])
    for attempt in range(10):
        try:
            meta = json.load(urllib.request.urlopen(req, timeout=60))
            break
        except urllib.error.HTTPError as e:                            # 429: too many downloads, wait
            if e.code != 429 or attempt == 9:
                raise
            time.sleep(20 * (attempt + 1))
    z = os.path.join(cache, uid, 'model.zip')
    urllib.request.urlretrieve(meta['gltf']['url'], z)
    with zipfile.ZipFile(z) as f:
        for n in f.namelist():
            if n.startswith('/') or '..' in n.split('/'):
                raise RuntimeError('bad path in archive ' + n)
        f.extractall(src)
    os.remove(z)
    return os.path.join(src, 'scene.gltf')


def main():
    bpy_python, cache = sys.argv[1], sys.argv[2]
    only = set(sys.argv[3:])
    os.makedirs(OUT, exist_ok=True)
    listing = os.path.join(OUT, 'people.json')
    info_all = json.load(open(listing)) if os.path.exists(listing) else {}
    for name, (uid, sex, height, title, author) in PEOPLE.items():
        if only and name not in only:
            continue
        gltf = download(uid, cache)
        info = os.path.join(cache, uid, 'info.json')
        folder = os.path.join(OUT, name)                                # one folder each: the textures sit beside the model
        if os.path.isdir(folder):
            shutil.rmtree(folder)
        os.makedirs(folder)
        r = subprocess.run([bpy_python, '-I', PREP, gltf, UAL, os.path.join(folder, name + '.gltf'), info, str(height)],
                           cwd=cache, capture_output=True, text=True)
        ok = [l for l in r.stdout.splitlines() if l.startswith('OK')]
        if r.returncode != 0 or not ok:
            print('FAILED', name, r.stdout[-2000:], r.stderr[-2000:])
            continue
        print(name, ok[0])
        i = json.load(open(info))
        info_all[name] = dict(sex=sex, height=i['height'], hip=i['hip'], triangles=i['triangles'], title=title, author=author,
                              url='https://sketchfab.com/3d-models/' + uid, license='CC BY 4.0')
    info_all = {k: info_all[k] for k in PEOPLE if k in info_all}
    json.dump(info_all, open(listing, 'w'), indent=1)


if __name__ == '__main__':
    main()
