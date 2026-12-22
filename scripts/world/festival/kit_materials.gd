class_name KitMaterials
extends RefCounted
## The game's materials for its own models (assets/models/festival, made by tools/festival): the .glb files only
## carry the names "solid", "cloth", "light", "wood", "concrete" and "screen". Shared by every copy.

const DIR: String = "res://assets/models/festival/"
const PH: String = "res://assets/textures/polyhaven/"

static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}
static var _grime: Texture2D


static func grime() -> Texture2D:
	if _grime == null:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.018
		noise.fractal_octaves = 5
		var t := NoiseTexture2D.new()
		t.width = 256
		t.height = 256
		t.seamless = true
		t.generate_mipmaps = true
		t.noise = noise
		_grime = t
	return _grime


static func get_material(name: String) -> Material:
	if _mats.has(name):
		return _mats[name]
	var m: Material
	match name:
		"wood":
			m = triplanar("weathered_plank_siding", 0.55, Color(1.0, 0.94, 0.85))
		"concrete":
			m = triplanar("concrete_pavement_02", 0.35, Color(0.95, 0.94, 0.92))
		"rock":
			m = triplanar("rock_face_03", 0.42, Color(0.92, 0.95, 1.0))
		"screen":
			m = _shader("res://assets/shaders/stage_screen.gdshader")
		"light", "cloth":
			m = _shader("res://assets/shaders/kit_%s.gdshader" % name)
		_:
			m = _shader("res://assets/shaders/kit_solid.gdshader")
	if m is ShaderMaterial and name in ["solid", "cloth"]:
		(m as ShaderMaterial).set_shader_parameter("grime", grime())
	_mats[name] = m
	return m


static func _shader(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m


static func triplanar(id: String, scale: float, tint: Color) -> ShaderMaterial:
	var m := _shader("res://assets/shaders/triplanar_wet.gdshader")
	m.set_shader_parameter("albedo_tex", load(PH + "%s/%s_diff_1k.jpg" % [id, id]))
	m.set_shader_parameter("orm_tex", load(PH + "%s/%s_arm_1k.jpg" % [id, id]))
	m.set_shader_parameter("normal_tex", load(PH + "%s/%s_nor_gl_1k.jpg" % [id, id]))
	m.set_shader_parameter("scale", scale)
	m.set_shader_parameter("tint", tint)
	return m


## A model's mesh with the game's materials on it (its name in assets/models/festival, or a whole path).
static func mesh(name: String) -> ArrayMesh:
	if _meshes.has(name):
		return _meshes[name]
	var root: Node = (load(name if name.begins_with("res://") else DIR + name + ".glb") as PackedScene).instantiate()
	var mi: MeshInstance3D = root if root is MeshInstance3D else root.find_children("*", "MeshInstance3D", true, false)[0]
	var out: ArrayMesh = mi.mesh
	for s in out.get_surface_count():
		var old := out.surface_get_material(s)
		out.surface_set_material(s, get_material((old.resource_name if old else "solid").get_slice(".", 0)))
	root.free()
	_meshes[name] = out
	return out


static func surface_of(m: ArrayMesh, s: int) -> String:
	for k: String in _mats:
		if _mats[k] == m.surface_get_material(s):
			return k
	return ""


## The model in the world: mesh, how far it is seen, and (solid = true) walls made of its hard parts.
static func place(parent: Node3D, name: String, t: Transform3D, view: float = 700.0, solid: bool = true, shadows: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh(name)
	mi.visibility_range_end = view
	mi.visibility_range_end_margin = view * 0.06
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.transform = t
	if solid:
		var faces := PackedVector3Array()
		var am := mi.mesh as ArrayMesh
		for s in am.get_surface_count():
			if surface_of(am, s) in ["cloth", "light", "screen"]:
				continue
			var a := am.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			for i: int in a[Mesh.ARRAY_INDEX]:
				faces.append(v[i])
		if not faces.is_empty():
			var body := StaticBody3D.new()
			body.set_meta(&"surface", "asphalt")
			body.collision_layer = 1 | NpcManager.GROUND_LAYER
			var cs := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(faces)
			cs.shape = shape
			body.add_child(cs)
			mi.add_child(body)
	return mi


## Many copies of a model in one draw call per material; colors tint them (white cloth).
static func scatter(parent: Node3D, name: String, spots: Array[Transform3D], view: float = 350.0, colors: PackedColorArray = PackedColorArray()) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh(name)
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i % colors.size()].srgb_to_linear())
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name + "s"
	mmi.multimesh = mm
	mmi.visibility_range_end = view
	parent.add_child(mmi)
	return mmi
