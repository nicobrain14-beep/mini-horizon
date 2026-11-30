extends SceneTree
## Bakes every animation the NPCs use into one AnimationLibrary for the UAL2 skeleton (the rig of the male
## and female mannequins), run headless:
##   godot --headless --path . -s res://tools/retarget/bake_animations.gd
## - UAL2 animations are copied as they are.
## - UAL1 animations (another rig) are retargeted: for every frame, each bone's rotation relative to a shared
##   reference pose (the "A_TPose" clip of each library, so the two rest poses do not matter) is carried over
##   in global space and turned back into local rotations of the target rig; the hips height is scaled.
## Output: res://assets/models/characters/npc_animations.res

const SRC_UAL1 := "res://assets/models/characters/ual1_animations.glb"
const SRC_UAL2 := "res://assets/models/characters/ual2_animations.glb"
const OUT := "res://assets/models/characters/npc_animations.res"
const FPS := 30.0
const SKIP := ["A_TPose", "Pistol", "Sword", "Spell", "Punch", "Shield", "Melee", "Zombie", "NinjaJump", "Death", "Hit_", "_RM", "Torch", "Lantern", "Swim", "Driving"]
const MAP := {
	"DEF-hips": "pelvis", "DEF-spine.001": "spine_01", "DEF-spine.002": "spine_02", "DEF-spine.003": "spine_03",
	"DEF-neck": "neck_01", "DEF-head": "Head",
	"DEF-shoulder.L": "clavicle_l", "DEF-upper_arm.L": "upperarm_l", "DEF-forearm.L": "lowerarm_l", "DEF-hand.L": "hand_l",
	"DEF-shoulder.R": "clavicle_r", "DEF-upper_arm.R": "upperarm_r", "DEF-forearm.R": "lowerarm_r", "DEF-hand.R": "hand_r",
	"DEF-thigh.L": "thigh_l", "DEF-shin.L": "calf_l", "DEF-foot.L": "foot_l", "DEF-toe.L": "ball_l",
	"DEF-thigh.R": "thigh_r", "DEF-shin.R": "calf_r", "DEF-foot.R": "foot_r", "DEF-toe.R": "ball_r",
	"DEF-thumb.01.L": "thumb_01_l", "DEF-thumb.02.L": "thumb_02_l", "DEF-thumb.03.L": "thumb_03_l",
	"DEF-f_index.01.L": "index_01_l", "DEF-f_index.02.L": "index_02_l", "DEF-f_index.03.L": "index_03_l",
	"DEF-f_middle.01.L": "middle_01_l", "DEF-f_middle.02.L": "middle_02_l", "DEF-f_middle.03.L": "middle_03_l",
	"DEF-f_ring.01.L": "ring_01_l", "DEF-f_ring.02.L": "ring_02_l", "DEF-f_ring.03.L": "ring_03_l",
	"DEF-f_pinky.01.L": "pinky_01_l", "DEF-f_pinky.02.L": "pinky_02_l", "DEF-f_pinky.03.L": "pinky_03_l",
	"DEF-thumb.01.R": "thumb_01_r", "DEF-thumb.02.R": "thumb_02_r", "DEF-thumb.03.R": "thumb_03_r",
	"DEF-f_index.01.R": "index_01_r", "DEF-f_index.02.R": "index_02_r", "DEF-f_index.03.R": "index_03_r",
	"DEF-f_middle.01.R": "middle_01_r", "DEF-f_middle.02.R": "middle_02_r", "DEF-f_middle.03.R": "middle_03_r",
	"DEF-f_ring.01.R": "ring_01_r", "DEF-f_ring.02.R": "ring_02_r", "DEF-f_ring.03.R": "ring_03_r",
	"DEF-f_pinky.01.R": "pinky_01_r", "DEF-f_pinky.02.R": "pinky_02_r", "DEF-f_pinky.03.R": "pinky_03_r",
}


func _initialize() -> void:
	var src := _load(SRC_UAL1)
	var dst := _load(SRC_UAL2)
	root.add_child(src["node"])
	root.add_child(dst["node"])
	await process_frame                            # the rigs must be inside the tree to be posed
	var lib := AnimationLibrary.new()
	var dst_player: AnimationPlayer = dst["player"]
	var dst_skel: Skeleton3D = dst["skeleton"]
	var track_prefix := String(dst_player.get_node(dst_player.root_node).get_path_to(dst_skel)) + ":"
	# UAL2 clips as they are
	for name in dst_player.get_animation_list():
		if _skip(name): continue
		lib.add_animation(_clean(name), dst_player.get_animation(name).duplicate(true))
	# reference poses (the A_TPose clip of each rig)
	var ref_src := _global_pose(src, "A_TPose", 0.0)
	var ref_dst := _global_pose(dst, "A_TPose", 0.0)
	var hips_ratio := ref_dst[dst_skel.find_bone("pelvis")].origin.y / ref_src[(src["skeleton"] as Skeleton3D).find_bone("DEF-hips")].origin.y
	var src_player: AnimationPlayer = src["player"]
	var baked := 0
	for name in src_player.get_animation_list():
		if _skip(name) or lib.has_animation(_clean(name)): continue
		lib.add_animation(_clean(name), _retarget(src, dst, name, ref_src, ref_dst, hips_ratio, track_prefix))
		baked += 1
	var err := ResourceSaver.save(lib, OUT, ResourceSaver.FLAG_COMPRESS)
	print("animations: ", lib.get_animation_list().size(), " (retargeted ", baked, ") saved: ", err)
	quit()


func _skip(name: String) -> bool:
	for s in SKIP:
		if name.contains(s): return true
	return false


func _clean(name: String) -> String:
	return name.get_slice("/", name.get_slice_count("/") - 1)


func _load(path: String) -> Dictionary:
	var node: Node = (load(path) as PackedScene).instantiate()
	var player: AnimationPlayer = node.find_children("*", "AnimationPlayer", true, false)[0]
	var skel: Skeleton3D = node.find_children("*", "Skeleton3D", true, false)[0]
	return {"node": node, "player": player, "skeleton": skel}


func _pose_at(rig: Dictionary, anim: String, t: float) -> void:
	var p: AnimationPlayer = rig["player"]
	p.play(anim)
	p.seek(t, true)
	p.advance(0.0)
	(rig["skeleton"] as Skeleton3D).force_update_all_bone_transforms()


func _global_pose(rig: Dictionary, anim: String, t: float) -> Array[Transform3D]:
	_pose_at(rig, anim, t)
	var sk: Skeleton3D = rig["skeleton"]
	var out: Array[Transform3D] = []
	for b in sk.get_bone_count():
		out.append(sk.get_bone_global_pose(b))
	return out


func _retarget(src: Dictionary, dst: Dictionary, anim_name: String, ref_src: Array[Transform3D], ref_dst: Array[Transform3D], hips_ratio: float, prefix: String) -> Animation:
	var sp: AnimationPlayer = src["player"]
	var src_anim := sp.get_animation(anim_name)
	var ss: Skeleton3D = src["skeleton"]
	var ds: Skeleton3D = dst["skeleton"]
	var out := Animation.new()
	out.length = src_anim.length
	out.loop_mode = src_anim.loop_mode if src_anim.loop_mode != Animation.LOOP_NONE else (Animation.LOOP_LINEAR if anim_name.contains("Loop") else Animation.LOOP_NONE)
	var tgt_bones: Array[int] = []
	var src_of: Dictionary = {}
	for s_name in MAP:
		var sb := ss.find_bone(s_name)
		var tb := ds.find_bone(MAP[s_name])
		if sb >= 0 and tb >= 0:
			src_of[tb] = sb
	var rot_track: Dictionary = {}
	for b in ds.get_bone_count():
		if src_of.has(b):
			var tr := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(tr, NodePath(prefix + ds.get_bone_name(b)))
			rot_track[b] = tr
	var pelvis := ds.find_bone("pelvis")
	var pos_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pos_track, NodePath(prefix + "pelvis"))
	var frames := maxi(int(ceil(src_anim.length * FPS)), 1)
	for f in frames + 1:
		var t := minf(f / FPS, src_anim.length)
		var g_src := _global_pose(src, anim_name, t)
		var g_dst: Array[Basis] = []
		g_dst.resize(ds.get_bone_count())
		for b in ds.get_bone_count():              # parents come before children in the bone list
			var parent := ds.get_bone_parent(b)
			var parent_g := g_dst[parent] if parent >= 0 else Basis()
			if src_of.has(b):
				var sb: int = src_of[b]
				var delta := g_src[sb].basis.orthonormalized() * ref_src[sb].basis.orthonormalized().inverse()
				g_dst[b] = delta * ref_dst[b].basis.orthonormalized()
				var local := (parent_g.inverse() * g_dst[b]).orthonormalized()
				out.rotation_track_insert_key(rot_track[b], t, local.get_rotation_quaternion())
			else:
				g_dst[b] = parent_g * ds.get_bone_rest(b).basis
		var hips_src: Vector3 = g_src[src_of[pelvis]].origin * hips_ratio
		var parent_rest := ds.get_bone_global_rest(ds.get_bone_parent(pelvis)) if ds.get_bone_parent(pelvis) >= 0 else Transform3D()
		out.position_track_insert_key(pos_track, t, parent_rest.affine_inverse() * hips_src)
	return out
