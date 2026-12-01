"""Prepares one downloaded building for Godot (run with the bpy module):
joins the meshes, real scale (1 unit = 1 m), base centre at the origin, optional turn so the street
front faces +Z (glTF), fewer triangles, textures at most `tex_max` px (JPEG unless they need alpha),
and renders four small views (front/right/back/left) with a 1.75 m person for checking.
usage: python prep_building.py SRC.glb OUT.glb INFO.json RENDER_PREFIX '{"h":[min,max,default],"turn":0,"max_tris":15000,"tex_max":1024}'
"""
import bpy, sys, json, math, os
import numpy as np
from mathutils import Vector

src, dst, info_path, render_prefix, opts = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], json.loads(sys.argv[5])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)

if opts.get('keep'):                                           # a set with several variants: keep only these parts
    for o in list(bpy.data.objects):
        if o.type == 'MESH' and o.name not in opts['keep']:
            bpy.data.objects.remove(o, do_unlink=True)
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
# shape keys and modifiers would stop the join / apply
for o in meshes:
    if o.data.shape_keys:
        o.shape_key_clear()
bpy.ops.object.make_single_user(object=True, obdata=True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active
me = ob.data

def bounds():
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
    return co.min(0), co.max(0)

lo, hi = bounds()
size = hi - lo
h0 = float(size[2])
hmin, hmax, hdef = opts['h']
s = (1.0 if hmin <= h0 <= hmax else hdef / max(h0, 1e-6)) * opts.get('mul', 1.0)
# move the base centre to the origin, scale, turn (Blender -Y is the glTF +Z front)
cx, cy = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
ob.location = (-cx * s, -cy * s, -lo[2] * s)
ob.scale = (s, s, s)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
turn = opts.get('turn', 0)
if turn:
    ob.rotation_mode = 'XYZ'                                      # glTF imports use quaternions
    ob.rotation_euler = (0, 0, math.radians(turn))
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
    lo, hi = bounds()
    cx, cy = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    ob.location = (-cx, -cy, 0); bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

# fewer triangles
tris = sum(len(p.vertices) - 2 for p in me.polygons)
if tris > opts['max_tris']:
    m = ob.modifiers.new('dec', 'DECIMATE'); m.ratio = opts['max_tris'] / tris; m.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier='dec')
tris_out = sum(len(p.vertices) - 2 for p in ob.data.polygons)

# textures: smaller, JPEG when no transparency is used
alpha_imgs = set()
for mat in me.materials:
    if mat and mat.node_tree:
        for n in mat.node_tree.nodes:
            if n.type == 'BSDF_PRINCIPLED':
                a = n.inputs['Alpha']
                for l in a.links:
                    if hasattr(l.from_node, 'image') and l.from_node.image:
                        alpha_imgs.add(l.from_node.image.name)
imgs = [i for i in bpy.data.images if i.size[0] > 0]
n_color = max(1, sum(1 for i in imgs if i.colorspace_settings.name != 'Non-Color'))
budget = opts['tex_max'] if n_color <= 3 else max(256, int(opts['tex_max'] * math.sqrt(3.0 / n_color)))
for img in imgs:
    w, h = img.size
    lim = budget if img.colorspace_settings.name != 'Non-Color' else max(256, budget // 2)
    k = min(1.0, lim / max(w, h))
    if k < 1.0:
        img.scale(max(4, int(w * k)), max(4, int(h * k)))
    img.file_format = 'PNG' if img.name in alpha_imgs else 'JPEG'

lo, hi = bounds()
size = hi - lo
os.makedirs(os.path.dirname(dst), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', use_selection=False, export_image_format='JPEG',
                          export_jpeg_quality=80, export_apply=True, export_animations=False, export_yup=True)
info = dict(src_height=h0, scale=s, size=[float(size[0]), float(size[2]), float(size[1])],  # x, height, depth (Godot axes)
            tris_in=tris, tris=tris_out, materials=len(me.materials), bytes=os.path.getsize(dst))
json.dump(info, open(info_path, 'w'))

# four small views with a person for scale
if render_prefix != '-':
    bpy.ops.mesh.primitive_cylinder_add(radius=0.25, depth=1.75, location=(hi[0] + 1.0, lo[1] - 0.5, 0.875))
    person = bpy.context.active_object
    pm = bpy.data.materials.new('p'); pm.diffuse_color = (1, 0.1, 0.1, 1); person.data.materials.append(pm)
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'; sc.cycles.samples = 12; sc.cycles.use_denoising = False; sc.cycles.device = 'CPU'
    sc.render.resolution_x = sc.render.resolution_y = 200; sc.render.film_transparent = False
    world = bpy.data.worlds.new('w'); sc.world = world; world.color = (0.75, 0.78, 0.82)
    sun = bpy.data.lights.new('sun', 'SUN'); sun.energy = 3.0
    so = bpy.data.objects.new('sun', sun); sc.collection.objects.link(so); so.rotation_euler = (math.radians(50), 0, math.radians(30))
    cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'
    co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
    r = float(max(size[0], size[1], size[2])) * 0.62 + 1.5
    cam.ortho_scale = r * 2.0
    mid = Vector((0, 0, float(size[2]) * 0.45))
    for k, (name, d) in enumerate((('front', (0, -1)), ('right', (1, 0)), ('back', (0, 1)), ('left', (-1, 0)))):
        p = mid + Vector((d[0], d[1], 0.35)).normalized() * (r * 3)
        co.location = p
        co.rotation_euler = (mid - p).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = '%s_%d.png' % (render_prefix, k)
        bpy.ops.render.render(write_still=True)
