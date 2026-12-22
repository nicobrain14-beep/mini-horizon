"""Prepares one downloaded plant (tree, palm, cactus, bush) for Godot (run with the bpy module):
joins the meshes, real height (1 unit = 1 m), the base of the trunk at the origin, fewer triangles where the
model is solid (never on leaf cards: they would break), textures at most `tex_max` px (PNG where they have
alpha cut-outs), exported as .gltf + .bin + textures, and an impostor: the plant seen from the front on a
transparent background, used for the plants far away (two crossed quads in Godot: 4 triangles a plant).

usage: python prep_plant.py SRC.gltf OUT_DIR NAME '{"h": 14, "max_tris": 4000, "tex_max": 1024, "decimate": ["Trunk"]}'
  h          height in metres
  max_tris   triangle budget; only materials listed in "decimate" (solid parts) are reduced to reach it
  even       true for crowns made of cards with round normals: the leaves' picture keeps an even light (Godot adds the round one)
  drop       materials to remove (e.g. tiny fruit or needles that cost a lot and are not seen from a car)
Writes OUT_DIR/NAME/NAME.gltf (+ .bin, textures), OUT_DIR/impostors/NAME.png and OUT_DIR/NAME/info.json.
"""
import bpy, sys, json, math, os
import numpy as np
from mathutils import Vector

src, out_dir, name, opts = sys.argv[1], sys.argv[2], sys.argv[3], json.loads(sys.argv[4])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)

meshes = [o for o in bpy.data.objects if o.type == 'MESH']
for o in bpy.data.objects:
    o.select_set(o.type == 'MESH')
bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
for o in list(bpy.data.objects):
    if o.type != 'MESH':
        bpy.data.objects.remove(o, do_unlink=True)
bpy.ops.object.select_all(action='SELECT')
bpy.context.view_layer.objects.active = meshes[0]
for o in meshes:
    if o.data.shape_keys:
        o.shape_key_clear()
bpy.ops.object.make_single_user(object=True, obdata=True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active
me = ob.data

# materials to drop
drop = set(opts.get('drop', []))
if drop:
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='DESELECT'); bpy.ops.object.mode_set(mode='OBJECT')
    for p in me.polygons:
        m = me.materials[p.material_index]
        p.select = m is not None and m.name.split('.')[0] in drop
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.delete(type='FACE'); bpy.ops.object.mode_set(mode='OBJECT')


def verts():
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get('co', co); return co.reshape(-1, 3)


if opts.get('trim'):                                                   # stray bits far from the plant (other variants, rocks)
    co = verts(); mid = np.median(co[:, :2], 0); r = opts['trim'] * float(co[:, 2].max() - co[:, 2].min())
    for p in me.polygons:
        c = np.mean([co[v][:2] for v in p.vertices], 0)
        p.select = bool(np.hypot(*(c - mid)) > r)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.delete(type='FACE'); bpy.ops.object.mode_set(mode='OBJECT')


co = verts(); lo, hi = co.min(0), co.max(0)
s = opts['h'] / max(float(hi[2] - lo[2]), 1e-6)
base = co[co[:, 2] < lo[2] + 0.04 * (hi[2] - lo[2])]                 # the foot of the trunk, not the crown's middle
cx, cy = float(base[:, 0].mean()), float(base[:, 1].mean())
ob.location = (-cx * s, -cy * s, -lo[2] * s); ob.scale = (s, s, s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

tris_in = sum(len(p.vertices) - 2 for p in me.polygons)
dec = set(opts.get('decimate', []))
if dec and tris_in > opts['max_tris']:
    solid = [i for i, m in enumerate(me.materials) if m and m.name.split('.')[0] in dec]
    n_solid = sum(len(p.vertices) - 2 for p in me.polygons if p.material_index in solid)
    keep = tris_in - n_solid                                           # leaf cards stay as they are
    ratio = max(0.08, min(1.0, (opts['max_tris'] - keep) / max(n_solid, 1)))
    vg = ob.vertex_groups.new(name='solid')
    idx = sorted({v for p in me.polygons if p.material_index in solid for v in p.vertices})
    vg.add(idx, 1.0, 'REPLACE')
    m = ob.modifiers.new('dec', 'DECIMATE'); m.ratio = ratio; m.vertex_group = 'solid'; m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier='dec')
tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)

# materials: alpha cut-out (never blended: sorting thousands of leaves costs too much), textures smaller
alpha_imgs = set()
for mat in me.materials:
    if not (mat and mat.node_tree):
        continue
    mat.blend_method = 'CLIP' if hasattr(mat, 'blend_method') else None
    for n in mat.node_tree.nodes:
        if n.type == 'BSDF_PRINCIPLED':
            for l in n.inputs['Alpha'].links:
                img = getattr(l.from_node, 'image', None)
                if img:
                    alpha_imgs.add(img.name)
    mat.use_backface_culling = False
for img in bpy.data.images:
    if img.size[0] == 0:
        continue
    w, h_ = img.size
    lim = opts.get('tex_max', 1024) if img.colorspace_settings.name != 'Non-Color' else opts.get('tex_max', 1024) // 2
    k = min(1.0, lim / max(w, h_))
    p2 = lambda v: 2 ** max(2, int(round(math.log2(max(v, 4)))))         # power of two sides (mipmaps, VRAM compression)
    img.scale(p2(w * k), p2(h_ * k))
    img.file_format = 'PNG' if img.name in alpha_imgs else 'JPEG'

co = verts(); lo, hi = co.min(0), co.max(0)
d = os.path.join(out_dir, name); os.makedirs(d, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(d, name + '.gltf'), export_format='GLTF_SEPARATE', export_texture_dir='textures',
                          export_image_format='AUTO', export_jpeg_quality=85, export_apply=True, export_animations=False, export_yup=True)

# impostor: front view, orthographic, transparent, soft light (the far plants are lit by the scene in Godot)
w_m = 2.0 * float(max(abs(lo[0]), abs(hi[0]), abs(lo[1]), abs(hi[1]))) * 1.04   # centred on the trunk, like the quads
h_m = float(hi[2]) * 1.02
sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.samples = 24; sc.cycles.use_denoising = False; sc.cycles.device = 'CPU'
sc.render.film_transparent = True
px = opts.get('impostor_px', 512)
sc.render.resolution_x = px if w_m >= h_m else max(16, int(px * w_m / h_m) // 4 * 4)
sc.render.resolution_y = px if h_m >= w_m else max(16, int(px * h_m / w_m) // 4 * 4)
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs[0].default_value = (0.8, 0.82, 0.85, 1); world.node_tree.nodes['Background'].inputs[1].default_value = 0.9
sun = bpy.data.lights.new('sun', 'SUN'); sun.energy = 2.5
so = bpy.data.objects.new('sun', sun); sc.collection.objects.link(so); so.rotation_euler = (math.radians(40), 0, math.radians(-20))
cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'; cam.ortho_scale = max(w_m, h_m)
camo = bpy.data.objects.new('c', cam); sc.collection.objects.link(camo); sc.camera = camo
camo.location = (0, -200, h_m / 2); camo.rotation_euler = (math.radians(90), 0, 0)
cam.clip_end = 1000
os.makedirs(os.path.join(out_dir, 'impostors'), exist_ok=True)
if opts.get('even'):
    sc.view_settings.view_transform = 'Standard'
    for mat in me.materials:
        nt = mat.node_tree; tex = next(n for n in nt.nodes if n.type == 'TEX_IMAGE'); out_n = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
        if not tex.image.name.split('.')[0].endswith('_spray'): continue
        em = nt.nodes.new('ShaderNodeEmission'); tr = nt.nodes.new('ShaderNodeBsdfTransparent'); mx = nt.nodes.new('ShaderNodeMixShader')
        cut = nt.nodes.new('ShaderNodeMath'); cut.operation = 'GREATER_THAN'; cut.inputs[1].default_value = .4
        # darker towards the inside and the bottom of the crown
        geo = nt.nodes.new('ShaderNodeNewGeometry'); sub = nt.nodes.new('ShaderNodeVectorMath'); sub.operation = 'SUBTRACT'; sub.inputs[1].default_value = (0, 0, h_m * .68)
        ln = nt.nodes.new('ShaderNodeVectorMath'); ln.operation = 'LENGTH'
        mp = nt.nodes.new('ShaderNodeMapRange'); mp.inputs[1].default_value = w_m * .12; mp.inputs[2].default_value = w_m * .42; mp.inputs[3].default_value = .45; mp.inputs[4].default_value = 1.0
        nt.links.new(geo.outputs['Position'], sub.inputs[0]); nt.links.new(sub.outputs[0], ln.inputs[0]); nt.links.new(ln.outputs['Value'], mp.inputs[0])
        nt.links.new(tex.outputs['Color'], em.inputs['Color']); nt.links.new(mp.outputs[0], em.inputs['Strength'])
        nt.links.new(tex.outputs['Alpha'], cut.inputs[0]); nt.links.new(cut.outputs[0], mx.inputs[0])
        nt.links.new(tr.outputs[0], mx.inputs[1]); nt.links.new(em.outputs[0], mx.inputs[2]); nt.links.new(mx.outputs[0], out_n.inputs['Surface'])
sc.render.image_settings.file_format = 'PNG'; sc.render.image_settings.color_mode = 'RGBA'
sc.render.filepath = os.path.join(out_dir, 'impostors', name + '.png')
bpy.ops.render.render(write_still=True)

info = dict(name=name, height=float(hi[2]), width=float(max(hi[0] - lo[0], hi[1] - lo[1])),
            radius=float(np.percentile(np.hypot(co[:, 0], co[:, 1]), 90)), tris_in=tris_in, tris=tris,
            impostor=dict(w=w_m if w_m >= h_m else h_m * sc.render.resolution_x / sc.render.resolution_y,
                          h=h_m if h_m >= w_m else w_m * sc.render.resolution_y / sc.render.resolution_x,
                          px=[sc.render.resolution_x, sc.render.resolution_y]))
json.dump(info, open(os.path.join(d, 'info.json'), 'w'), indent=1)
print('PLANT', json.dumps(info))
