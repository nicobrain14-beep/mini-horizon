class_name NpcLook
extends RefCounted
## What a person looks like: a body (one of the mannequin models) and clothes. The clothes shader colours the
## body by where each vertex sits in the T-pose, so each model's mesh gets the bind-pose positions copied
## into CUSTOM0 once (shared by every person using that model). Clothes, skin and hair are picked at random
## from palettes that read as everyday Mexican streetwear.

const MODELS: Array[String] = ["res://assets/models/characters/ual2_animations.glb", "res://assets/models/characters/mannequin_female.glb"]
const SKIN: Array[Color] = [Color(0.78, 0.6, 0.48), Color(0.67, 0.48, 0.36), Color(0.58, 0.41, 0.3), Color(0.47, 0.33, 0.24), Color(0.38, 0.26, 0.19), Color(0.84, 0.68, 0.57)]
const HAIR: Array[Color] = [Color(0.06, 0.05, 0.04), Color(0.13, 0.09, 0.06), Color(0.24, 0.16, 0.1), Color(0.5, 0.48, 0.45), Color(0.35, 0.22, 0.12)]
const SHIRT: Array[Color] = [Color(0.9, 0.9, 0.88), Color(0.12, 0.13, 0.16), Color(0.7, 0.15, 0.17), Color(0.15, 0.3, 0.6), Color(0.85, 0.55, 0.15),
		Color(0.2, 0.5, 0.35), Color(0.85, 0.4, 0.55), Color(0.55, 0.6, 0.65), Color(0.95, 0.8, 0.3), Color(0.35, 0.25, 0.5), Color(0.6, 0.3, 0.2)]
const TROUSERS: Array[Color] = [Color(0.12, 0.17, 0.3), Color(0.08, 0.08, 0.09), Color(0.35, 0.3, 0.22), Color(0.25, 0.35, 0.5), Color(0.5, 0.45, 0.35), Color(0.3, 0.32, 0.34)]
const SHOES: Array[Color] = [Color(0.08, 0.08, 0.08), Color(0.9, 0.9, 0.9), Color(0.3, 0.2, 0.12), Color(0.15, 0.15, 0.2)]

static var _meshes: Dictionary = {}                     # model path -> Array[ArrayMesh] (with CUSTOM0)
static var _shader: Shader


## A new body for `model` (0 male, 1 female), with random clothes.
static func make_body(model: int, rng: RandomNumberGenerator) -> Node3D:
	var path := MODELS[model]
	var body: Node3D = (load(path) as PackedScene).instantiate()
	for old in body.find_children("*", "AnimationPlayer", true, false):
		old.queue_free()                                   # the people share one animation library instead
	var mat := _clothes(model, rng)
	var mis := body.find_children("*", "MeshInstance3D", true, false)
	for i in mis.size():
		var mi: MeshInstance3D = mis[i]
		mi.mesh = _mesh_with_bind_pose(path, i, mi.mesh as ArrayMesh)
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, mat)
	return body


static func _clothes(model: int, rng: RandomNumberGenerator) -> ShaderMaterial:
	if _shader == null:
		_shader = load("res://assets/shaders/npc_clothes.gdshader")
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("skin", SKIN[rng.randi() % SKIN.size()])
	m.set_shader_parameter("hair", HAIR[rng.randi() % HAIR.size()])
	m.set_shader_parameter("shirt", SHIRT[rng.randi() % SHIRT.size()])
	m.set_shader_parameter("trousers", TROUSERS[rng.randi() % TROUSERS.size()])
	m.set_shader_parameter("shoes", SHOES[rng.randi() % SHOES.size()])
	m.set_shader_parameter("sleeve", [0.15, 0.45, 0.45, 1.0][rng.randi() % 4])
	m.set_shader_parameter("hem", [0.0, 0.0, 0.0, 0.3][rng.randi() % 4] if model == 0 else [0.0, 0.0, 0.25, 0.35][rng.randi() % 4])
	m.set_shader_parameter("skirt", 1.0 if model == 1 and rng.randf() < 0.4 else 0.0)
	m.set_shader_parameter("hair_long", 1.0 if model == 1 and rng.randf() < 0.75 else 0.0)
	return m


## The model's mesh with the bind-pose vertex positions copied into CUSTOM0 (made once per model).
static func _mesh_with_bind_pose(path: String, index: int, src: ArrayMesh) -> ArrayMesh:
	var key := "%s#%d" % [path, index]
	if _meshes.has(key):
		return _meshes[key]
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var custom := PackedFloat32Array()
		custom.resize(verts.size() * 4)
		for i in verts.size():
			custom[i * 4] = verts[i].x
			custom[i * 4 + 1] = verts[i].y
			custom[i * 4 + 2] = verts[i].z
			custom[i * 4 + 3] = 1.0
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		if arrays[Mesh.ARRAY_BONES] != null and (arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size() > verts.size() * 4:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	_meshes[key] = out
	return out
