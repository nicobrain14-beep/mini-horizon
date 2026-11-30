extends SceneTree
## Adds the retargeted CMU clips (tools/retarget/out/cmu_clips.*, from cmu_retarget.py) to the NPC animation
## library, compressed, and writes the catalog of categories the NPCs pick from.
##   godot --headless --path . -s res://tools/retarget/build_cmu_library.gd
const LIB := "res://assets/models/characters/npc_animations.res"
const CATALOG := "res://assets/models/characters/npc_catalog.json"

func _initialize() -> void:
	var lib: AnimationLibrary = load(LIB)
	for n in lib.get_animation_list():
		if String(n).begins_with("cmu_"): lib.remove_animation(n)
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/retarget/out/cmu_clips.json"))
	var blob := FileAccess.get_file_as_bytes("res://tools/retarget/out/cmu_clips.bin")
	var bones: Array = meta["bones"]
	var prefix: String = meta["prefix"] + ":"
	var fps: float = meta["fps"]
	var catalog := {}
	for c: Dictionary in meta["clips"]:
		var frames := int(c["frames"])
		var nb := bones.size()
		var q := blob.slice(int(c["offset"]), int(c["offset"]) + frames * nb * 16).to_float32_array()
		var hp := blob.slice(int(c["offset"]) + frames * nb * 16, int(c["offset"]) + frames * nb * 16 + frames * 12).to_float32_array()
		var a := Animation.new()
		a.length = (frames - 1) / fps
		for b in nb:
			if String(bones[b]) == "root": continue
			var t := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(t, NodePath(prefix + String(bones[b])))
			for f in frames:
				var i := (f * nb + b) * 4
				a.rotation_track_insert_key(t, f / fps, Quaternion(q[i], q[i + 1], q[i + 2], q[i + 3]))
		var pt := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(pt, NodePath(prefix + "pelvis"))
		for f in frames:
			a.position_track_insert_key(pt, f / fps, Vector3(hp[f * 3], hp[f * 3 + 1], hp[f * 3 + 2]))
		a.compress()
		lib.add_animation(c["name"], a)
		var cat: String = c["cat"]
		if not catalog.has(cat): catalog[cat] = []
		catalog[cat].append({"name": c["name"], "desc": c["desc"], "speed": c["speed"], "length": a.length})
	# the Quaternius clips, by what they are good for
	catalog["ual_stand"] = ["Idle", "Idle_FoldArms", "Idle_TalkingPhone", "Consume", "Idle_Rail", "Idle_Rail_Call", "Interact",
			"PickUp_Table", "Farm_Watering", "Fixing_Kneeling", "Crouch_Idle", "Chest_Open", "Yes", "Idle_No", "Farm_Harvest", "Farm_PlantSeed"]
	var err := ResourceSaver.save(lib, LIB, ResourceSaver.FLAG_COMPRESS)
	var f := FileAccess.open(CATALOG, FileAccess.WRITE)
	f.store_string(JSON.stringify(catalog, " "))
	print("library: ", lib.get_animation_list().size(), " animations, saved ", err)
	quit()
