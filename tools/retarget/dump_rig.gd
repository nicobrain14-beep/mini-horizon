extends SceneTree
## Writes the UAL2 skeleton (bone names, parents, rest pose, the reference T-pose of the "A_TPose" clip and the
## relaxed hands of the "Idle" clip) to tools/retarget/ual2_rig.json, for cmu_retarget.py.
##   godot --headless --path . -s res://tools/retarget/dump_rig.gd
func _initialize() -> void:
	var node: Node = (load("res://assets/models/characters/ual2_animations.glb") as PackedScene).instantiate()
	root.add_child(node)
	await process_frame
	var ap: AnimationPlayer = node.find_children("*", "AnimationPlayer", true, false)[0]
	var sk: Skeleton3D = node.find_children("*", "Skeleton3D", true, false)[0]
	var out := {"bones": [], "prefix": String(ap.get_node(ap.root_node).get_path_to(sk))}
	ap.add_animation_library("npc", load("res://assets/models/characters/npc_animations.res"))
	var ref := _pose(ap, sk, "A_TPose")
	var idle := _pose(ap, sk, "npc/Idle")
	for b in sk.get_bone_count():
		var g: Transform3D = ref[b]
		var r := sk.get_bone_rest(b)
		var il: Quaternion = idle[b][1]
		out["bones"].append({"name": sk.get_bone_name(b), "parent": sk.get_bone_parent(b),
			"ref_global_basis": _m(g.basis), "ref_global_origin": [g.origin.x, g.origin.y, g.origin.z],
			"rest_local_quat": _q(r.basis.get_rotation_quaternion()), "idle_local_quat": _q(il)})
	var f := FileAccess.open("res://tools/retarget/ual2_rig.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	print("bones ", sk.get_bone_count())
	quit()

func _pose(ap: AnimationPlayer, sk: Skeleton3D, anim: String) -> Array:
	ap.play(anim); ap.seek(0.0, true); ap.advance(0.0); sk.force_update_all_bone_transforms()
	var out := []
	for b in sk.get_bone_count():
		out.append([sk.get_bone_global_pose(b), sk.get_bone_pose_rotation(b)])
	return out.map(func(x): return x) if anim != "A_TPose" else out.map(func(x): return x[0])

func _m(b: Basis) -> Array:
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z]

func _q(q: Quaternion) -> Array:
	return [q.x, q.y, q.z, q.w]
