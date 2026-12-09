"""Fits one scanned person (Sketchfab, CC BY: Renderpeople, in3D, ...) onto the skeleton of the town people's
animations (the Quaternius "Universal Animation Library" rig of assets/models/characters/ual2_animations.glb), so the
~300 clips of npc_animations.res play on it unchanged. Run with the bpy module (see tools/people/build_people.py):

    python -I prep_person.py SRC/scene.gltf UAL.glb OUT.glb INFO.json [HEIGHT]

1. the person stands on the ground at the origin, facing the way the mannequin faces, in metres (HEIGHT tall when
   given, else as scanned unless that is not a human size);
2. its own skeleton (Renderpeople, Mixamo or SMPL-like names) is posed limb by limb into the mannequin's T-pose
   (each bone turned to point where the mannequin's does, the hands also rolled to match), and the body is baked
   in that pose;
3. a new skeleton is made with the mannequin's bones, names and bone axes, each joint moved to where the person's
   joint now is (so tall and short people keep their own proportions; the clips only turn the bones, and the hip
   height is scaled in Godot with Skeleton3D.motion_scale);
4. the skin weights go to the matching new bones (twist, face and other extra bones to their nearest matching
   parent), at most 4 per vertex; all parts joined into one mesh (one material where the scan has one), at most
   MAX_TRIS triangles, textures at most TEX_MAX px;
5. OUT.glb or OUT.gltf (+ .bin and textures beside it; no animations) and INFO.json (height, hip height, triangles, bones found).
"""
import bpy, bmesh, sys, json, math, os, re, struct
from mathutils import Vector, Matrix, Quaternion

src, ual_path, out_path, info_path = sys.argv[1:5]
want_height = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
TEX_MAX = 1024
MAX_TRIS = 24000

FAMILIES = {
    'renderpeople': ({'hip', 'upperleg_l'}, {
        'root': 'root', 'hip': 'pelvis', 'spine_01': 'spine_01', 'spine_02': 'spine_02', 'spine_03': 'spine_03', 'neck': 'neck_01', 'head': 'Head',
        **{f'{a}_{s}': f'{b}_{s}' for s in 'lr' for a, b in (('shoulder', 'clavicle'), ('upperarm', 'upperarm'), ('lowerarm', 'lowerarm'), ('hand', 'hand'),
                                                              ('upperleg', 'thigh'), ('lowerleg', 'calf'), ('foot', 'foot'), ('ball', 'ball'))},
        **{f'{f}_0{k}_{s}': f'{f}_0{k}_{s}' for s in 'lr' for f in ('thumb', 'index', 'middle', 'ring', 'pinky') for k in (1, 2, 3)},
        **{f'{f}_end_{s}': f'{f}_04_leaf_{s}' for s in 'lr' for f in ('thumb', 'index', 'middle', 'ring', 'pinky')},
        **{f'foot_end_{s}': f'ball_leaf_{s}' for s in 'lr'}}),
    'mixamo': ({'hips', 'leftupleg'}, {
        'hips': 'pelvis', 'spine': 'spine_01', 'spine1': 'spine_02', 'spine2': 'spine_03', 'neck': 'neck_01', 'head': 'Head',
        **{f'{side}{a}': f'{b}_{s}' for side, s in (('left', 'l'), ('right', 'r')) for a, b in (('shoulder', 'clavicle'), ('arm', 'upperarm'), ('forearm', 'lowerarm'),
                                                                                             ('hand', 'hand'), ('upleg', 'thigh'), ('leg', 'calf'), ('foot', 'foot'), ('toebase', 'ball'))},
        **{f'{side}hand{f}{k}': f'{f}_0{k}_{s}' for side, s in (('left', 'l'), ('right', 'r')) for f in ('thumb', 'index', 'middle', 'ring', 'pinky') for k in (1, 2, 3)},
        **{f'{side}hand{f}4': f'{f}_04_leaf_{s}' for side, s in (('left', 'l'), ('right', 'r')) for f in ('thumb', 'index', 'middle', 'ring', 'pinky')},
        **{f'{side}hand{f}3_end': f'{f}_04_leaf_{s}' for side, s in (('left', 'l'), ('right', 'r')) for f in ('thumb', 'index', 'middle', 'ring', 'pinky')},
        **{f'{side}toe_end': f'ball_leaf_{s}' for side, s in (('left', 'l'), ('right', 'r'))},
        **{f'{side}toebase_end': f'ball_leaf_{s}' for side, s in (('left', 'l'), ('right', 'r'))}}),
    'smpl': ({'pelvis', 'left_hip'}, {                               # its "root" sits at the hip: left to the pelvis
        'pelvis': 'pelvis', 'spine1': 'spine_01', 'spine2': 'spine_02', 'spine3': 'spine_03', 'neck': 'neck_01', 'head': 'Head',
        **{f'{side}_{a}': f'{b}_{s}' for side, s in (('left', 'l'), ('right', 'r')) for a, b in (('collar', 'clavicle'), ('shoulder', 'upperarm'), ('elbow', 'lowerarm'),
                                                                                              ('wrist', 'hand'), ('hip', 'thigh'), ('knee', 'calf'), ('ankle', 'foot'))}}),
}
# the bone each one points at in the mannequin (its direction is matched); the hands are also rolled
AIM = {'pelvis': 'spine_01', 'spine_01': 'spine_02', 'spine_02': 'spine_03', 'spine_03': 'neck_01', 'neck_01': 'Head',
       **{f'{b}_{s}': f'{c}_{s}' for s in 'lr' for b, c in (('clavicle', 'upperarm'), ('upperarm', 'lowerarm'), ('lowerarm', 'hand'), ('hand', 'middle_01'),
                                                          ('thigh', 'calf'), ('calf', 'foot'), ('foot', 'ball'), ('ball', 'ball_leaf'))},
       **{f'{f}_0{k}_{s}': (f'{f}_0{k + 1}_{s}' if k < 3 else f'{f}_04_leaf_{s}') for s in 'lr' for f in ('thumb', 'index', 'middle', 'ring', 'pinky') for k in (1, 2, 3)}}


def canon(name):
    n = re.sub(r'_\d+$', '', name)                                     # the numbers the Sketchfab export adds
    n = re.sub(r'^(mixamorig\d*:|Character\d*_|CC_Base_|rp_[a-z]+_(animated|rigged)_\d+_[a-z]+_)', '', n)
    return n.lower()


bpy.ops.wm.read_factory_settings(use_empty=True)

# ---------------------------------------------------------------- the mannequin's skeleton (world space, Z up)
bpy.ops.import_scene.gltf(filepath=ual_path)
A = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
UAL = {}
for b in A.data.bones:
    m = A.matrix_world @ b.matrix_local
    UAL[b.name] = dict(parent=b.parent.name if b.parent else None, head=(A.matrix_world @ b.head_local).copy(), rot=m.to_3x3().normalized(), length=b.length * A.matrix_world.to_scale()[1])
UAL_ORDER = [b.name for b in A.data.bones]
ual_mesh_z = [(o.matrix_world @ Vector(c))[2] for o in bpy.data.objects if o.type == "MESH" for c in o.bound_box]
UAL_HEIGHT = max(ual_mesh_z) - min(ual_mesh_z)
for o in list(bpy.data.objects):
    bpy.data.objects.remove(o, do_unlink=True)
for coll in (bpy.data.meshes, bpy.data.armatures, bpy.data.actions, bpy.data.materials, bpy.data.images):
    for d in list(coll):
        coll.remove(d)

# ---------------------------------------------------------------- the person
bpy.ops.import_scene.gltf(filepath=src)
arms = [o for o in bpy.data.objects if o.type == 'ARMATURE']
meshes = [o for o in bpy.data.objects if o.type == 'MESH' and any(md.type == 'ARMATURE' for md in o.modifiers)]
B = max(arms, key=lambda a: sum(1 for m in meshes if any(md.type == 'ARMATURE' and md.object == a for md in m.modifiers)))
meshes = [m for m in meshes if any(md.type == 'ARMATURE' and md.object == B for md in m.modifiers)]
B.animation_data_clear()                                               # the pose stays as the file shows it: some scans are
bpy.context.view_layer.update()                                        # bound in another pose (rest pose = a 30 cm doll)
for o in [B] + meshes:                                                 # free of the Sketchfab root nodes, same place
    mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
for m in meshes:
    if m.data.shape_keys:
        m.shape_key_clear()
bpy.context.view_layer.update()

names = {canon(b.name): b.name for b in B.data.bones}
family = next((f for f, (need, _) in FAMILIES.items() if need <= set(names)), None)
if family is None:
    raise SystemExit('unknown skeleton: ' + ', '.join(sorted(names)[:40]))
MAP = {}                                                               # mannequin bone -> person bone
for k, v in FAMILIES[family][1].items():
    if k in names and v in UAL:
        MAP[v] = names[k]


def head_w(bone_name):
    return B.matrix_world @ B.pose.bones[bone_name].head


def world_box():
    dg = bpy.context.evaluated_depsgraph_get()
    pts = [m.evaluated_get(dg).matrix_world @ v.co for m in meshes for v in m.evaluated_get(dg).data.vertices]
    return Vector([min(p[i] for p in pts) for i in range(3)]), Vector([max(p[i] for p in pts) for i in range(3)])


# 1. on the ground, facing like the mannequin, a sane size
lo, hi = world_box()
height = hi.z - lo.z
scale = want_height / height if want_height > 0.0 else (1.0 if 1.4 < height < 2.05 else 1.72 / height)
left_b = head_w(MAP['thigh_l']) - head_w(MAP['thigh_r'])
left_a = UAL['thigh_l']['head'] - UAL['thigh_r']['head']
turn = math.atan2(left_a.y, left_a.x) - math.atan2(left_b.y, left_b.x)
centre = (head_w(MAP['thigh_l']) + head_w(MAP['thigh_r'])) * 0.5
G = Matrix.Translation(Vector((0.0, 0.0, 0.0))) @ Matrix.Rotation(turn, 4, 'Z') @ Matrix.Scale(scale, 4) @ Matrix.Translation(Vector((-centre.x, -centre.y, -lo.z)))
for o in [B] + meshes:
    o.matrix_world = G @ o.matrix_world
bpy.context.view_layer.update()

# 2. into the mannequin's T-pose, parents first
binv = B.matrix_world.inverted().to_3x3()


def turn_bone(pb, r_arm):
    h = pb.head.copy()
    pb.matrix = Matrix.Translation(h) @ r_arm.to_matrix().to_4x4() @ Matrix.Translation(-h) @ pb.matrix
    bpy.context.view_layer.update()


for ub in UAL_ORDER:
    tgt = AIM.get(ub)
    if ub not in MAP or tgt is None or tgt not in MAP or tgt not in UAL:
        continue
    pb = B.pose.bones[MAP[ub]]
    d_b = B.pose.bones[MAP[tgt]].head - pb.head
    d_a = (binv @ (UAL[tgt]['head'] - UAL[ub]['head']))
    if d_b.length < 1e-5 or d_a.length < 1e-5:
        continue
    turn_bone(pb, d_b.normalized().rotation_difference(d_a.normalized()))
    if ub.startswith('hand_') and all(f'{f}_01_{ub[-1]}' in MAP for f in ('index', 'pinky')):
        s = ub[-1]                                                     # roll the hand: knuckles across as the mannequin's
        axis = d_a.normalized()
        def across(vb):
            v = vb - axis * vb.dot(axis)
            return v.normalized() if v.length > 1e-6 else None
        cb = across(B.pose.bones[MAP[f'index_01_{s}']].head - B.pose.bones[MAP[f'pinky_01_{s}']].head)
        ca = across(binv @ (UAL[f'index_01_{s}']['head'] - UAL[f'pinky_01_{s}']['head']))
        if cb is not None and ca is not None:
            ang = math.atan2(axis.dot(cb.cross(ca)), cb.dot(ca))

            turn_bone(pb, Quaternion(axis, ang))

# 3. the body baked in that pose, in world space
dg = bpy.context.evaluated_depsgraph_get()
parts = []
for m in meshes:
    e = m.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(e, preserve_all_data_layers=True, depsgraph=dg)
    me.transform(e.matrix_world)
    n = bpy.data.objects.new('part', me)
    bpy.context.scene.collection.objects.link(n)
    for vg in m.vertex_groups:
        n.vertex_groups.new(name=vg.name)
    parts.append(n)
joints = {ub: (B.matrix_world @ B.pose.bones[bn].head).copy() for ub, bn in MAP.items()}
zs = [v.co.z for p in parts for v in p.data.vertices]                  # standing straight now: the exact height, feet at 0
fix = want_height / (max(zs) - min(zs)) if want_height > 0.0 else 1.0
T = Matrix.Scale(fix, 4) @ Matrix.Translation(Vector((0.0, 0.0, -min(zs))))
for p in parts:
    p.data.transform(T)
joints = {ub: T @ v for ub, v in joints.items()}
scale *= fix
b_parent = {b.name: (b.parent.name if b.parent else None) for b in B.data.bones}
for o in list(bpy.data.objects):                                       # everything but the baked parts (an empty called
    if o not in parts:                                                 # "Armature" would rename the new skeleton)
        bpy.data.objects.remove(o, do_unlink=True)
for a in list(bpy.data.armatures):
    bpy.data.armatures.remove(a)

# 4. the new skeleton: the mannequin's bones and axes at the person's joints
s_size = (joints['Head'].z - joints['pelvis'].z) / (UAL['Head']['head'].z - UAL['pelvis']['head'].z) if 'Head' in joints else scale
arm_data = bpy.data.armatures.new('Armature')
N = bpy.data.objects.new('Armature', arm_data)
bpy.context.scene.collection.objects.link(N)
assert N.name == 'Armature', N.name                                    # the clips' tracks are "Armature/Skeleton3D:<bone>"
bpy.context.view_layer.objects.active = N
bpy.ops.object.mode_set(mode='EDIT')
heads = {}
for ub in UAL_ORDER:
    u = UAL[ub]
    if ub in joints:
        h = joints[ub]
    elif u['parent'] is not None:
        h = heads[u['parent']] + (u['head'] - UAL[u['parent']]['head']) * s_size
    else:
        h = Vector((0.0, 0.0, 0.0))
    heads[ub] = h
    eb = arm_data.edit_bones.new(ub)
    eb.head = (0.0, 0.0, 0.0)
    eb.tail = (0.0, max(u['length'] * s_size, 0.01), 0.0)                # a length first: a zero-length bone loses its axes
    m4 = u['rot'].to_4x4()
    m4.translation = h
    eb.matrix = m4
for ub in UAL_ORDER:
    if UAL[ub]['parent']:
        arm_data.edit_bones[ub].parent = arm_data.edit_bones[UAL[ub]['parent']]
bpy.ops.object.mode_set(mode='OBJECT')

# 5. one mesh, the weights on the new bones
bpy.ops.object.select_all(action='DESELECT')
for p in parts:
    p.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
if len(parts) > 1:
    bpy.ops.object.join()
body = bpy.context.view_layer.objects.active
body.name = 'Body'
inv = {bn: ub for ub, bn in MAP.items()}


def target(bn):
    while bn is not None and bn not in inv:
        bn = b_parent.get(bn)
    return inv.get(bn, 'pelvis')


old = {vg.index: target(vg.name) for vg in body.vertex_groups}
acc = [dict() for _ in body.data.vertices]
for v in body.data.vertices:
    for g in v.groups:
        t = old.get(g.group)
        if t is not None and g.weight > 0.0:
            acc[v.index][t] = acc[v.index].get(t, 0.0) + g.weight
body.vertex_groups.clear()
groups = {ub: body.vertex_groups.new(name=ub) for ub in UAL_ORDER}
for i, w in enumerate(acc):
    top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
    tot = sum(x for _, x in top)
    if tot <= 0.0:
        groups['pelvis'].add([i], 1.0, 'REPLACE')
        continue
    for ub, x in top:
        groups[ub].add([i], x / tot, 'REPLACE')
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
if tris > MAX_TRIS:
    dm = body.modifiers.new('fewer', 'DECIMATE')
    dm.ratio = MAX_TRIS / tris
    bpy.ops.object.modifier_apply(modifier=dm.name)
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
body.parent = N
md = body.modifiers.new('Armature', 'ARMATURE')
md.object = N

# 6. textures at most TEX_MAX px
for img in bpy.data.images:
    if img.size[0] > TEX_MAX or img.size[1] > TEX_MAX:
        f = TEX_MAX / max(img.size[0], img.size[1])
        img.scale(max(int(img.size[0] * f), 1), max(int(img.size[1] * f), 1))

bpy.ops.object.select_all(action='DESELECT')
N.select_set(True)
body.select_set(True)
bpy.ops.export_scene.gltf(filepath=out_path, export_format='GLTF_SEPARATE' if out_path.endswith('.gltf') else 'GLB', use_selection=True, export_animations=False, export_morph=False,
                          export_yup=True, export_image_format='JPEG', export_jpeg_quality=88, export_skins=True)


def strip_jpeg(src_):
    out_, i = src_[:2], 2
    while i + 4 <= len(src_):
        mk, ln = src_[i + 1], src_[i + 2] * 256 + src_[i + 3]
        if mk == 0xDA:
            return out_ + src_[i:]
        if mk not in (0xE1, 0xE2):
            out_ += src_[i:i + 2 + ln]
        i += 2 + ln
    return src_


def clean_jpegs(path):
    """Godot's JPEG reader refuses the colour-profile header Blender writes into some images: drop APP1/APP2."""
    if path.endswith('.gltf'):
        j = json.load(open(path))
        for im in j.get('images', []):
            if im.get('uri', '').lower().endswith(('.jpg', '.jpeg')):
                f = os.path.join(os.path.dirname(path), im['uri'])
                data = open(f, 'rb').read()
                open(f, 'wb').write(strip_jpeg(data))
        return
    d = open(path, 'rb').read()
    jl = struct.unpack('<I', d[12:16])[0]
    j = json.loads(d[20:20 + jl])
    b0 = 20 + jl + 8
    views = [bytes(d[b0 + v.get('byteOffset', 0):b0 + v.get('byteOffset', 0) + v['byteLength']]) for v in j['bufferViews']]
    for im in j.get('images', []):
        if im.get('mimeType') != 'image/jpeg':
            continue
        views[im['bufferView']] = strip_jpeg(views[im['bufferView']])
    blob = b''
    for v, data in zip(j['bufferViews'], views):
        blob += b'\0' * (-len(blob) % 4)
        v['byteOffset'] = len(blob)
        v['byteLength'] = len(data)
        blob += data
    blob += b'\0' * (-len(blob) % 4)
    j['buffers'][0]['byteLength'] = len(blob)
    js = json.dumps(j, separators=(',', ':')).encode()
    js += b' ' * (-len(js) % 4)
    with open(path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)))
        f.write(struct.pack('<II', len(js), 0x4E4F534A) + js)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + blob)


clean_jpegs(out_path)
lo = Vector([min((body.matrix_world @ v.co)[i] for v in body.data.vertices) for i in range(3)])
hi = Vector([max((body.matrix_world @ v.co)[i] for v in body.data.vertices) for i in range(3)])
json.dump(dict(family=family, height=round(hi.z - lo.z, 3), hip=round(heads['pelvis'].z, 3), triangles=tris, materials=len(body.data.materials),
               found=sorted(MAP), missing=sorted(set(UAL) - set(MAP)), ual_height=round(UAL_HEIGHT, 3)), open(info_path, 'w'), indent=1)
print('OK', family, 'height', round(hi.z - lo.z, 2), 'tris', tris, 'bones found', len(MAP))
