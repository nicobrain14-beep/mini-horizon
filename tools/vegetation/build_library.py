"""Vegetation library for the world (run after prep_plant.py for every plant):

    python3 tools/vegetation/build_library.py

- Fills the colour under the transparent pixels of the leaf textures (no halos in the distance).
- Packs the impostors (assets/models/vegetation/impostors/*.png) into one atlas (impostors/atlas.png), so all
  far plants of a chunk are one draw call. Transparent pixels get the colour of the nearest leaf, so mipmaps
  have no dark halo around the plants.
- Writes assets/models/vegetation/library.json: each plant with its model, size, trunk radius for collisions,
  how far the full model is drawn (then the impostor takes over), how much the wind moves it, its credit.
"""
import json, os
import numpy as np
from PIL import Image

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
VEG = os.path.join(ROOT, 'assets', 'models', 'vegetation')
CELL = 512
# name: (trunk radius for collisions (0 = drive through), full-model distance in m, wind, source title, author, url)
# The full model is drawn up to `near` metres: the heavier the model, the sooner the impostor takes over (the
# Mac's GPU budget). Impostors are drawn up to FAR[name] metres. TINT recolours a plant (models and impostor
# alike): (r, g, b, amount) of the plant's own brightness, e.g. the blue-grey of a real maguey.
ROUND = {'jacaranda': (.62, .36), 'tabachin': (.74, .3), 'huizache': (.72, .32), 'bugambilia': (.55, .48)}     # own trees (build_trees.py): crown's middle and half height / the plant's height
FAR = {'jacaranda': 1500, 'tabachin': 1500, 'huizache': 1300, 'bugambilia': 800, 'pine': 2200, 'spruce': 2200, 'broadleaf': 2000, 'palm_coco': 1800, 'palm_fan': 1800, 'fig': 1200,
       'yucca_tall': 900, 'cactus_column': 900, 'maguey': 700, 'bush': 600, 'yucca': 400}
TINT = {'maguey': (0.42, 0.56, 0.52, 0.6), 'spruce': (0.95, 1.4, 0.62, 0.85)}       # the model (its photo is nearly black)
TINT_FAR = {'spruce': (0.62, 0.86, 0.44, 0.8)}                       # its far picture, where it differs
PLANTS = {
    'pine': (0.35, 130, 0.5, 'Pine Tree [Game-ready]', 'Oskar "K1TT3N" Adamczyk', 'https://sketchfab.com/3d-models/pine-tree-game-ready-dc3fbd9205cf4027a4455d1f415e0478'),
    'spruce': (0.35, 110, 0.4, 'Low-Poly Game-Ready Spruce Tree', 'Dark_Knife15', 'https://sketchfab.com/3d-models/low-poly-game-ready-spruce-tree-ef06bbc949b64e81a5016e18d3263416'),
    'broadleaf': (0.3, 70, 0.7, 'Realistic Tree', 'PropShop (syedabbas0815)', 'https://sketchfab.com/3d-models/realistic-tree-07844825706d4d86bd36302ece765ee8'),
    'fig': (0.15, 50, 0.8, 'Realistic HD Common fig tree (21/30)', 'PlantCatalog', 'https://sketchfab.com/3d-models/realistic-hd-common-fig-tree-2130-06e6138cbbf145479399c100f448890f'),
    'palm_coco': (0.25, 90, 0.9, 'Realistic Palm Tree 4 Free', 'Next Spring', 'https://sketchfab.com/3d-models/realistic-palm-tree-4-free-917c18d6b2d04d33950dea6e20bc074f'),
    'palm_fan': (0.35, 110, 0.7, 'Mexican Palm Tree', 'OONiel', 'https://sketchfab.com/3d-models/mexican-palm-tree-ce5808b73d6740e59c3fbe5422193c18'),
    'maguey': (0.0, 45, 0.1, 'MAGUEY', 'manuelgutierrezabreu', 'https://sketchfab.com/3d-models/maguey-399736e6a96b4129ac3c40c9155e1154'),
    'yucca_tall': (0.3, 50, 0.3, 'Realistic HD Joshua tree (16/30)', 'PlantCatalog', 'https://sketchfab.com/3d-models/realistic-hd-joshua-tree-1630-dfc4e44979254dc8853f06e06bc8f24a'),
    'yucca': (0.0, 30, 0.2, 'Realistic HD Beaked yucca (26/30)', 'PlantCatalog', 'https://sketchfab.com/3d-models/realistic-hd-beaked-yucca-2630-091ee06326c24326acc65344ad4dd4cf'),
    'cactus_column': (0.25, 50, 0.0, 'Realistic HD Saguaro cactus (16/30)', 'PlantCatalog', 'https://sketchfab.com/3d-models/realistic-hd-saguaro-cactus-1630-5b3c008df0bb4410b1596b5483605a8b'),
    'bush': (0.0, 35, 0.5, 'Bush', 'KarlDufresne', 'https://sketchfab.com/3d-models/bush-7948b8511df14cf393c081bb24eac833'),
    'jacaranda': (0.25, 95, 0.6, 'Jacaranda', 'Mini Horizon', ''), 'tabachin': (0.25, 90, 0.6, 'Tabachin', 'Mini Horizon', ''),
    'huizache': (0.18, 80, 0.6, 'Huizache', 'Mini Horizon', ''), 'bugambilia': (0.0, 60, 0.6, 'Bugambilia', 'Mini Horizon', ''),
}


def bleed(im):
    """Colour of the nearest opaque pixel into the transparent ones (alpha untouched)."""
    a = np.asarray(im).astype(np.float32)
    rgb, al = a[..., :3], a[..., 3] > 8
    acc = rgb * al[..., None]; w = al.astype(np.float32)
    for _ in range(24):
        k = [np.roll(acc, s, ax) for ax in (0, 1) for s in (-1, 1)]; kw = [np.roll(w, s, ax) for ax in (0, 1) for s in (-1, 1)]
        nacc = acc + sum(k); nw = w + sum(kw)
        grow = (w == 0) & (nw > 0)
        acc = np.where(grow[..., None], nacc / np.maximum(nw, 1e-6)[..., None], acc); w = np.where(grow, 1.0, w)
    out = np.where(al[..., None], rgb, acc / np.maximum(w, 1e-6)[..., None] * (w > 0)[..., None])
    return Image.fromarray(np.dstack([np.clip(out, 0, 255), a[..., 3]]).astype(np.uint8), 'RGBA')


# leaf textures too: under the transparent pixels some models have white or black, which shows as a pale or dark
# halo once the texture is mipmapped (plants a few metres away). Done in place, so it can run again.
import glob
for f in glob.glob(os.path.join(VEG, '*', 'textures', '*.png')):
    im = Image.open(f)
    if im.mode == 'RGBA' and (np.asarray(im)[..., 3] < 20).any():
        bleed(im).save(f, optimize=True)
names = [n for n in PLANTS if os.path.exists(os.path.join(VEG, 'impostors', n + '.png'))]
cols = 4; rows = (len(names) + cols - 1) // cols
W, H = cols * CELL, 1 << (rows * CELL - 1).bit_length()
atlas = Image.new('RGBA', (W, H), (0, 0, 0, 0))
lib = dict(atlas='res://assets/models/vegetation/impostors/atlas.png', plants=[])
for i, n in enumerate(names):
    im = Image.open(os.path.join(VEG, 'impostors', n + '.png')).convert('RGBA')
    k = min(CELL / im.width, CELL / im.height); im = im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.LANCZOS)
    x0 = (i % cols) * CELL + (CELL - im.width) // 2; y0 = (i // cols) * CELL + (CELL - im.height)
    if n in TINT:
        a = np.asarray(im).astype(np.float32); tr, tg, tb, amt = TINT_FAR.get(n, TINT[n])
        lum = (a[..., 0] * 0.3 + a[..., 1] * 0.59 + a[..., 2] * 0.11)[..., None] * 2.0
        a[..., :3] = a[..., :3] * (1 - amt) + lum * np.array([tr, tg, tb]) * amt
        im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), 'RGBA')
    atlas.paste(im, (x0, y0))
    info = json.load(open(os.path.join(VEG, n, 'info.json')))
    r, near, wind, title, author, url = PLANTS[n]
    lib['plants'].append(dict(name=n, path='res://assets/models/vegetation/%s/%s.gltf' % (n, n), height=round(info['height'], 2),
                              width=round(info['width'], 2), tris=info['tris'], trunk=r, near=near, far=FAR[n], wind=wind,
                              tint=list(TINT.get(n, (1.0, 1.0, 1.0, 0.0))),
                              impostor=dict(rect=[x0 / W, y0 / H, im.width / W, im.height / H],
                                            size=[round(info['impostor']['w'], 3), round(info['impostor']['h'], 3)]),
                              title=title, author=author, url=url, license='CC BY 4.0' if url else 'own'))
    if n in ROUND: lib['plants'][-1]['crown'] = list(ROUND[n])
bleed(atlas).save(os.path.join(VEG, 'impostors', 'atlas.png'), optimize=True)
json.dump(lib, open(os.path.join(VEG, 'library.json'), 'w'), indent=1)
print(len(names), 'plants, atlas', W, 'x', H)
