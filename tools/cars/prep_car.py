"""Prepares one car of the low-poly series (Sketchfab, DanielZhabotinsky, CC BY) for the game (run with the bpy
module, see tools/cars/build_cars.py, which runs it for every car of tools/cars/cars.json):

    python prep_car.py SRC/scene.gltf OUT_DIR CAR_ID ['{"flip": true, "paint": "^body$"}']

- every part baked in world space (the FBX root scale and rotation applied), metres;
- the four wheels (parts named like "wheel", one car spells it "Whell"; grouped by position) as Wheel_FL, Wheel_FR,
  Wheel_RL, Wheel_RR with their origin at the wheel centre, labelled by where they really are (front = +Y in
  Blender = -Z in Godot, left = -X);
- everything else joined into one "Body" mesh, origin on the ground between the axles;
- materials renamed for the game: the paint ("..Bodymat") -> "Paint" (recoloured by the skins), the brake lights ->
  "TailLight" and the headlights -> "HeadLight" (they glow);
- textures at most 1024 px (the series shares most of them: build_cars.py keeps one copy of each);
- OUT_DIR/CAR_ID/CAR_ID.gltf (+ .bin, textures) and info.json (size, wheels, triangles).
"""
import bpy, sys, json, math, os, re
from mathutils import Vector, Matrix

src, out_dir, car_id = sys.argv[1], sys.argv[2], sys.argv[3]
opts = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}     # {"flip": true, "paint": "regex of the paint material"}
PAINT = re.compile(opts.get('paint', r'bodymat'), re.I)
TEX_MAX = 1024
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
dg = bpy.context.evaluated_depsgraph_get()

# 1. every mesh baked into world space as a plain object (named after its Sketchfab parent: "Object_12" says nothing)
baked = []
for o in [o for o in bpy.data.objects if o.type == 'MESH']:
    e = o.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(e, preserve_all_data_layers=True, depsgraph=dg)
    me.transform(e.matrix_world)
    name = o.parent.name if (o.parent and re.match(r'Object_\d+', o.name)) else o.name
    n = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(n)
    baked.append(n)
for o in list(bpy.data.objects):
    if o not in baked:
        bpy.data.objects.remove(o, do_unlink=True)


def bounds(objs):
    bpy.context.view_layer.update()
    pts = [o.matrix_world @ v.co for o in objs for v in o.data.vertices]
    return Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)])


def mid(objs):
    a, b = bounds(objs); return (a + b) / 2


# 2. lights get their own materials (copies), so the game can make them glow
def own_material(objs, new_name):
    for o in objs:
        for slot in o.material_slots:
            if slot.material is None: continue
            m = bpy.data.materials.get(new_name)
            if m is None:
                m = slot.material.copy(); m.name = new_name
            slot.material = m


heads = [o for o in baked if re.search(r'headlight', o.name, re.I) and not re.search(r'headlights?_glass', o.name, re.I)]
tails = [o for o in baked if re.search(r'brakelight|taillight(?!s?_glass)', o.name, re.I)]
own_material(heads, 'HeadLight')
own_material(tails, 'TailLight')
for o in baked:
    for slot in o.material_slots:
        if slot.material and PAINT.search(slot.material.name):
            slot.material.name = 'Paint'

# 3. the wheels: every part named like a wheel (not the steering wheel); they are grouped by where they are,
#    because some models label a wheel twice (two RL, no RR) or only number them
WHEEL = re.compile(r'whe+l+', re.I)
LABEL = re.compile(r'whe+l+.*?_(FL|FR|RL|RR|LF|RF|LR)\d*(?:\b|_|\.|$)', re.I)
wheel_objs = [o for o in baked if WHEEL.search(o.name) and 'steer' not in o.name.lower()]
others = [o for o in baked if o not in wheel_objs]
assert len(wheel_objs) >= 4, 'wheels not found: %s' % sorted(o.name for o in baked)

# 4. orientation: front (headlights, else the wheels labelled F) to +Y; "flip" in the options turns it around
if heads and tails:
    fwd = mid(heads) - mid(tails)
else:
    lab = [(o, LABEL.search(o.name)) for o in wheel_objs]
    front = [o for o, m in lab if m and 'F' in m.group(1).upper()]
    rear = [o for o, m in lab if m and 'F' not in m.group(1).upper()]
    if front and rear:
        fwd = mid(front) - mid(rear)
    else:                                         # nothing tells the front: the long side, flip if it is backwards
        a, b = bounds(baked)
        fwd = Vector((0.0, 1.0, 0.0)) if b.y - a.y >= b.x - a.x else Vector((1.0, 0.0, 0.0))
if opts.get('flip'):
    fwd = -fwd
fwd.z = 0.0
ang = math.atan2(fwd.x, fwd.y)
for o in baked:
    o.data.transform(Matrix.Rotation(ang, 4, 'Z'))

# wheel parts within a few tens of cm of each other are one wheel; the front pair and the next pair back are the
# four wheels of the physics, any other (a truck's second rear axle) stays fixed in the body
b0, b1 = bounds(baked)
near = 0.12 * (b1.y - b0.y)
groups = []
for o in wheel_objs:
    cen = mid([o])
    for g in groups:
        if (g['c'] - cen).length < near:
            g['objs'].append(o); g['c'] = mid(g['objs']); break
    else:
        groups.append(dict(c=cen, objs=[o]))
groups.sort(key=lambda g: -g['c'].y)
assert len(groups) >= 4, 'only %d wheels: %s' % (len(groups), [o.name for o in wheel_objs])
four = groups[:4]
for g in groups[4:]:
    others.extend(g['objs'])
mid_x = sum(g['c'].x for g in four) / 4          # some models are not centred on x
assert (four[0]['c'].x - mid_x) * (four[1]['c'].x - mid_x) < 0 and (four[2]['c'].x - mid_x) * (four[3]['c'].x - mid_x) < 0, 'wheels not in pairs'

# 5. scale (a car is 2.4-9 m long; the series is in metres once the FBX root is applied) and origin on the ground
#    between the axles
s = 1.0 if 2.4 < b1.y - b0.y < 9.0 else 4.4 / (b1.y - b0.y)
wb0, _ = bounds([o for g in four for o in g['objs']])
mid_y = (four[0]['c'].y + four[1]['c'].y + four[2]['c'].y + four[3]['c'].y) / 4
xf = Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-mid_x, -mid_y, -wb0.z)))
for o in baked:
    o.data.transform(xf)


def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = name; o.data.name = name
    return o


# 6. wheels relabelled by position, origin at their centre; the rest is the Body
wheels = []
for k, g in enumerate(four):
    o = join(g['objs'], 'tmp_%d' % k)
    cen = mid([o]); o.data.transform(Matrix.Translation(-cen)); o.location = cen
    wheels.append(o)
wheels.sort(key=lambda o: -o.location.y)
for o, lab in zip(sorted(wheels[:2], key=lambda o: o.location.x) + sorted(wheels[2:], key=lambda o: o.location.x), ['FL', 'FR', 'RL', 'RR']):
    o.name = o.data.name = 'Wheel_' + lab
body = join(others, 'Body')

# 7. lighter files: every texture of the series reads the first UV set only, and Godot ignores the glTF
#    specular maps
for me in bpy.data.meshes:
    while len(me.uv_layers) > 1:
        me.uv_layers.remove(me.uv_layers[-1])
for m in bpy.data.materials:
    if m.use_nodes:
        for n in m.node_tree.nodes:
            if n.type == 'BSDF_PRINCIPLED':
                for inp in n.inputs:
                    if inp.name.startswith('Specular') and inp.is_linked:
                        for l in list(inp.links):
                            m.node_tree.links.remove(l)

# textures: at most TEX_MAX px, power-of-two sides
for img in bpy.data.images:
    if img.size[0] == 0: continue
    w, h = img.size; k = min(1.0, TEX_MAX / max(w, h))
    p2 = lambda v: 2 ** max(2, int(round(math.log2(max(v, 4)))))
    if k < 1.0 or p2(w) != w or p2(h) != h:
        img.scale(p2(w * k), p2(h * k))

tris = sum(len(p.vertices) - 2 for o in bpy.data.objects if o.type == 'MESH' for p in o.data.polygons)
bb0, bb1 = bounds([body] + wheels)
wl = {o.name: [round(v, 4) for v in o.location] for o in wheels}
d = os.path.join(out_dir, car_id); os.makedirs(d, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=os.path.join(d, car_id + '.gltf'), export_format='GLTF_SEPARATE', export_texture_dir='textures',
                          export_image_format='AUTO', export_jpeg_quality=88, export_apply=True, export_animations=False, export_yup=True)
info = dict(id=car_id, length=round(bb1.y - bb0.y, 3), width=round(bb1.x - bb0.x, 3), height=round(bb1.z - bb0.z, 3),
            wheels=wl, wheel_radius=round(max(o.dimensions.z for o in wheels) / 2, 3), tris=tris, scale=s,
            materials=sorted({s_.material.name for o in [body] + wheels for s_ in o.material_slots if s_.material}))
json.dump(info, open(os.path.join(d, 'info.json'), 'w'), indent=1)
print('CAR', json.dumps(info))
