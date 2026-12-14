# Prepares a Sketchfab traffic light (CC BY 4.0) for the town props (assets/models/props/library.json):
# real size, the foot of the pole at the origin, the lights facing glTF +Z (the game turns +Z towards the cars),
# smaller textures, and one lamp lit: `green` or `red` (the others dark, as on a real signal; the pedestrian
# signal shows the opposite). Run with a Python that has the `bpy` module (pip install bpy):
#   python -I prep_traffic_light.py SRC/scene.gltf OUT_DIR ID KIND LIT
#     KIND  pole: "Traffic Light / semaforo" (NEB-ART): yellow pole, LED lamps, pedestrian signal
#           arm:  "Stoplight from Chile - Decayed" (Felipe Carvajal Brown): curved arm over the street
#     LIT   green | red
import bpy, bmesh, mathutils, sys, os
import numpy as np

SRC, OUT, ID, KIND, LIT = sys.argv[-5:]
# metres per model unit: the pole model is half size (2.15 units: a 4.3 m pole with a 0.9 m signal head),
# the arm model is in centimetres (a 5.7 m pole, the head 4.6 m over the street)
SCALE = {'pole': 2.0, 'arm': 0.01}[KIND]
TEX = {'pole': 1024, 'arm': 1024}[KIND]             # largest texture side kept
EMIT = 4.0                                           # emission strength of the lit lamp (glow in daylight too)
LENS = {'red': (1.0, 0.08, 0.04), 'yellow': (1.0, 0.62, 0.05), 'green': (0.1, 1.0, 0.35)}
DARK = 0.16                                          # unlit lenses: their colour this dark

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)

# 1. one mesh in world space, in metres
meshes = [o for o in bpy.data.objects if o.type == 'MESH']
world = {o: o.matrix_world.copy() for o in meshes}
for o in meshes:
    o.parent = None                                  # unparented first: deleting a parent later would move it
    o.matrix_world = mathutils.Matrix()
    o.data.transform(world[o])
for o in list(bpy.data.objects):
    if o.type != 'MESH':
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action='DESELECT')
for o in meshes:
    o.select_set(True)
bpy.context.view_layer.objects.active = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active
ob.name = ob.data.name = ID
me = ob.data
me.transform(mathutils.Matrix.Scale(SCALE, 4))

# 2. the foot of the pole at the origin (the middle of the lowest 5 cm)
zs = [v.co.z for v in me.vertices]
z0 = min(zs)
foot = [v.co for v in me.vertices if v.co.z < z0 + 0.05]
cx = sum(c.x for c in foot) / len(foot)
cy = sum(c.y for c in foot) / len(foot)
me.transform(mathutils.Matrix.Translation((-cx, -cy, -z0)))
# both models already face Blender -Y (= glTF +Z) with their lamps


def img_of(mat, socket):
    """The image feeding a Principled BSDF input (through a normal map node too), or None."""
    bs = next((n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if bs is None or not bs.inputs[socket].is_linked:
        return None
    n = bs.inputs[socket].links[0].from_node
    while n.type != 'TEX_IMAGE' and n.inputs and any(i.is_linked for i in n.inputs):
        n = next(i for i in n.inputs if i.is_linked).links[0].from_node
    return n.image if n.type == 'TEX_IMAGE' else None


def pixels(im):
    a = np.empty(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(a)
    return a.reshape(im.size[1], im.size[0], 4)


def set_pixels(im, a):
    im.pixels.foreach_set(a.astype(np.float32).ravel())
    im.update()


def components(mask):
    """Connected parts of a boolean mask (8-neighbours, on a coarse grid of 4 px cells), biggest first."""
    h, w = mask.shape
    cell = 4
    g = mask[:h - h % cell, :w - w % cell].reshape(h // cell, cell, w // cell, cell).any(axis=(1, 3))
    lab = np.zeros(g.shape, np.int32)
    parts = []
    for y0, x0 in zip(*np.nonzero(g)):
        if lab[y0, x0]:
            continue
        k = len(parts) + 1
        stack = [(y0, x0)]
        lab[y0, x0] = k
        n = 0
        while stack:
            y, x = stack.pop()
            n += 1
            for dy in (-2, -1, 0, 1, 2):                         # 2 cells: the LED dots of one lamp are apart
                for dx in (-2, -1, 0, 1, 2):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < g.shape[0] and 0 <= xx < g.shape[1] and g[yy, xx] and not lab[yy, xx]:
                        lab[yy, xx] = k
                        stack.append((yy, xx))
        parts.append((n, k))
    parts.sort(reverse=True)
    full = np.kron(lab, np.ones((cell, cell), np.int32))
    full = np.pad(full, ((0, h - full.shape[0]), (0, w - full.shape[1])))
    return [(full == k) & mask for _, k in parts]


# 3. textures smaller
for im in bpy.data.images:
    if len(im.pixels) == 0:                             # loads it (an image not loaded yet says size 0)
        continue
    if im.size[0] > TEX:
        im.scale(TEX, TEX)
    elif KIND == 'arm' and im.size[0] > TEX // 2 and not im.name.startswith('Poste'):
        im.scale(TEX // 2, TEX // 2)

# 4. one lamp lit
if KIND == 'pole':
    mat = me.materials[0]
    em_im = img_of(mat, 'Emission Color')
    base_im = img_of(mat, 'Base Color')
    em = pixels(em_im)
    base = pixels(base_im)
    r, g = em[..., 0], em[..., 1]
    lit = em[..., :3].max(axis=2) > 0.15
    red = lit & (r > 2.0 * g)
    green = lit & (g > 1.5 * r)
    yellow = lit & ~red & ~green
    reds, greens, yellows = components(red), components(green), components(yellow)
    lamps = {'red': reds[0], 'green': greens[0], 'yellow': yellows[0]}   # the round lamps are the big parts
    walkers = {'red': reds[1], 'green': greens[1]}                      # the pedestrian figures
    keep = lamps[LIT] | walkers['red' if LIT == 'green' else 'green']
    em[~keep, :3] = 0.0
    for name, m in list(lamps.items()) + [('ped_' + k, v) for k, v in walkers.items()]:
        if m is keep or (keep & m).any():
            continue
        col = LENS[name.replace('ped_', '')]
        grow = m.copy()                                                 # the dot edges too
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            grow |= np.roll(m, (dy, dx), axis=(0, 1))
        base[grow, 0] = col[0] * DARK
        base[grow, 1] = col[1] * DARK
        base[grow, 2] = col[2] * DARK
    set_pixels(em_im, em)
    set_pixels(base_im, base)
    bs = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    bs.inputs['Emission Strength'].default_value = EMIT
else:
    names = {'LuzRoja': 'red', 'LuzAmarilla': 'yellow', 'LuzVerde': 'green'}
    for mat in me.materials:
        if mat.name not in names:
            continue
        bs = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
        im = img_of(mat, 'Base Color')
        a = pixels(im)
        if names[mat.name] == LIT:
            bs.inputs['Emission Color'].default_value = (*LENS[LIT], 1.0)
            bs.inputs['Emission Strength'].default_value = EMIT
            a[..., :3] = np.clip(a[..., :3] * 1.6, 0.0, 1.0)
        else:
            a[..., :3] *= 0.35
        set_pixels(im, a)

# 5. name the textures after the model and write it (glTF with separate files, like the other props)
os.makedirs(OUT, exist_ok=True)
images = [im for im in bpy.data.images if im.users > 0]     # a list first: renaming reorders bpy.data.images
for i, im in enumerate(images):
    # a fresh image with the pixels as they are now: the imported ones are packed, and saving a packed image
    # writes the original (full size, unchanged) file
    sharp = any(w in im.name.lower() for w in ('normal', 'emissive'))   # normals and LED dots stay PNG
    ext = '.png' if sharp else '.jpg'
    name = '%s_tex%d' % (ID, i)
    new = bpy.data.images.new(name, im.size[0], im.size[1], alpha=False)
    new.colorspace_settings.name = im.colorspace_settings.name
    a = np.empty(im.size[0] * im.size[1] * 4, np.float32)
    im.pixels.foreach_get(a)
    new.pixels.foreach_set(a)
    new.file_format = 'PNG' if sharp else 'JPEG'
    new.filepath_raw = os.path.join(OUT, name + ext)
    new.save()
    for mat in bpy.data.materials:
        if mat.node_tree:
            for n in mat.node_tree.nodes:
                if n.type == 'TEX_IMAGE' and n.image == im:
                    n.image = new
    bpy.data.images.remove(im)
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, ID + '.gltf'), export_format='GLTF_SEPARATE',
                          export_image_format='AUTO', export_yup=True, use_selection=False)
me.calc_loop_triangles()
mn = [min(v.co[k] for v in me.vertices) for k in range(3)]
mx = [max(v.co[k] for v in me.vertices) for k in range(3)]
# Godot axes: x, up, z (= -Blender y)
print('PREP %s size %.3f %.3f %.3f tris %d' % (ID, mx[0] - mn[0], mx[2] - mn[2], mx[1] - mn[1], len(me.loop_triangles)))

# 6. textures the same as another version's (normal maps, the pole...) point to that file instead of a copy
import hashlib, json, glob
path = os.path.join(OUT, ID + '.gltf')
g = json.load(open(path))
digest = lambda f: hashlib.sha1(open(f, 'rb').read()).hexdigest()
others = {}
for f in sorted(glob.glob(os.path.join(OUT, '*_tex*'))):
    if not os.path.basename(f).startswith(ID + '_'):
        others.setdefault(digest(f), os.path.basename(f))
for img in g.get('images', []):
    own = os.path.join(OUT, img['uri'])
    twin = others.get(digest(own))
    if twin:
        os.remove(own)
        img['uri'] = twin
json.dump(g, open(path, 'w'), indent=1)
