class_name WorldVegetation
extends Node3D
## Trees, palms, cacti, magueys and bushes of the whole area, placed by biome by tools/world/build_godot_world.py
## (assets/world/godot/veg_a.bin: plant kind, x, y, z, yaw, scale) with the real models of
## assets/models/vegetation/library.json (Sketchfab, CC BY, see CREDITS.md).
## - Near the camera each plant is its full model: one MultiMesh per kind, refilled when the camera has moved
##   `refresh_step` metres with the plants inside that kind's `near` distance (heavy models hand over sooner).
## - Farther away each plant is an impostor: two crossed quads with its picture from one atlas, one MultiMesh per
##   chunk (one draw call for all the plants there). The two cross-fade with a dither around the near distance.
## - The wind bends the crowns (foliage.gdshader, impostor.gdshader), stronger at the top, never in step.
## - Trunks collide (a cylinder per tree, only in the cells around the car); bushes, magueys and small yuccas
##   do not (the car drives through them).

const FOLIAGE_SHADER: Shader = preload("res://assets/shaders/foliage.gdshader")
const IMPOSTOR_SHADER: Shader = preload("res://assets/shaders/impostor.gdshader")
const STRIDE: int = 6                           # floats per plant in veg_a.bin

@export_group("Distances")
@export var near_scale: float = 1.0             ## multiplies every kind's full-model distance (lower = faster)
@export var far_scale: float = 1.0              ## multiplies every kind's impostor distance
@export var crossfade: float = 8.0              ## metres over which model and impostor dissolve into each other
@export var refresh_step: float = 6.0           ## the near models are refilled after the camera moves this far
@export var chunk_size: float = 256.0           ## impostor groups (one draw call each)
@export var cell_size: float = 48.0             ## grid for the near search and the trunk colliders
@export_group("Wind")
@export var wind_direction: Vector2 = Vector2(1.0, 0.35)
@export_range(0.0, 3.0) var wind_strength: float = 1.0
@export_range(0.0, 3.0) var wind_speed: float = 1.0
@export_group("Collisions")
@export var target_path: NodePath               ## the car: trunk colliders exist only in the cells around it
@export var collision_cells_around: int = 2
@export var trunk_height: float = 5.0
@export_group("Shadows")
@export var near_shadows: bool = true
@export var shadow_min_height: float = 2.5      ## smaller plants (bushes, magueys) cast no shadow: cheaper

var _plants: Array = []                         # library entries
var _data := PackedFloat32Array()
var _cells: Dictionary = {}                     # Vector2i -> PackedInt32Array of plant indices
var _near_mm: Array[MultiMesh] = []
var _near_r2 := PackedFloat32Array()            # per kind: (near + crossfade / 2 + refresh_step)^2
var _last_refresh := Vector3(INF, INF, INF)
var _trunk_shapes: Array[CylinderShape3D] = []  # per kind (null for plants without a trunk)
var _bodies: Dictionary = {}                    # Vector2i -> RID
var _body_cell := Vector2i(1 << 30, 1 << 30)


func build(library_path: String, data_path: String) -> void:
	var lib: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(library_path))
	_plants = lib["plants"]
	_data = FileAccess.get_file_as_bytes(data_path).to_float32_array()
	var count := _data.size() / STRIDE
	_set_wind()
	# the grid for the near search and the colliders, and the impostor chunks
	var cells: Dictionary = {}
	var chunks: Dictionary = {}
	for i in count:
		var x := _data[i * STRIDE + 1]
		var z := _data[i * STRIDE + 3]
		var c := Vector2i(floori(x / cell_size), floori(z / cell_size))
		if not cells.has(c):
			cells[c] = []
		(cells[c] as Array).append(i)
		var k := Vector2i(floori(x / chunk_size), floori(z / chunk_size))
		if not chunks.has(k):
			chunks[k] = []
		(chunks[k] as Array).append(i)
	for c: Vector2i in cells:
		_cells[c] = PackedInt32Array(cells[c])
	# near models, one MultiMesh per kind
	for k in _plants.size():
		var p: Dictionary = _plants[k]
		var r := float(p["near"]) * near_scale + crossfade * 0.5 + refresh_step
		_near_r2.append(r * r)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _plant_mesh(p)
		_near_mm.append(mm)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Near_" + String(p["name"])
		mmi.multimesh = mm
		var tall := float(p["height"]) >= shadow_min_height
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near_shadows and tall else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		var shape: CylinderShape3D = null
		if float(p["trunk"]) > 0.0:
			shape = CylinderShape3D.new()
			shape.radius = float(p["trunk"])
			shape.height = trunk_height
		_trunk_shapes.append(shape)
	# far impostors, one MultiMesh per chunk
	var mat := _impostor_material()
	var quad := _crossed_quads()
	var max_far := 0.0
	for p: Dictionary in _plants:
		max_far = maxf(max_far, float(p["far"]) * far_scale)
	for key: Vector2i in chunks:
		var list: Array = chunks[key]
		var buf := PackedFloat32Array()
		buf.resize(list.size() * 16)
		var o := 0
		for i: int in list:
			var b := i * STRIDE
			var kind := int(_data[b])
			var size: Array = (_plants[kind]["impostor"] as Dictionary)["size"]
			var s := _data[b + 5]
			var w := float(size[0]) * s
			var h := float(size[1]) * s
			var cy := cos(_data[b + 4])
			var sy := sin(_data[b + 4])
			buf[o] = cy * w; buf[o + 1] = 0.0; buf[o + 2] = sy * w; buf[o + 3] = _data[b + 1]
			buf[o + 4] = 0.0; buf[o + 5] = h; buf[o + 6] = 0.0; buf[o + 7] = _data[b + 2]
			buf[o + 8] = -sy * w; buf[o + 9] = 0.0; buf[o + 10] = cy * w; buf[o + 11] = _data[b + 3]
			buf[o + 12] = float(kind); buf[o + 13] = 0.0; buf[o + 14] = 0.0; buf[o + 15] = 0.0
			o += 16
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = list.size()
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Impostors_%d_%d" % [key.x, key.y]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = max_far + chunk_size * 0.75
		add_child(mmi)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var pos := cam.global_position
	RenderingServer.global_shader_parameter_set(&"veg_camera", pos)
	if pos.distance_squared_to(_last_refresh) > refresh_step * refresh_step:
		_last_refresh = pos
		_refresh_near(pos)
	var target := get_node_or_null(target_path) as Node3D
	var tp := target.global_position if target != null else pos
	var c := Vector2i(floori(tp.x / cell_size), floori(tp.z / cell_size))
	if c != _body_cell:
		_body_cell = c
		_refresh_colliders(c)


func _exit_tree() -> void:
	for c: Vector2i in _bodies:
		PhysicsServer3D.free_rid(_bodies[c])
	_bodies.clear()


func _set_wind() -> void:
	var d := wind_direction.normalized()
	RenderingServer.global_shader_parameter_set(&"veg_wind", Vector4(d.x, d.y, wind_strength, wind_speed))


## Every plant within its kind's near distance (plus the cross-fade and the refresh step) gets its full model.
func _refresh_near(pos: Vector3) -> void:
	var lists: Array = []
	for k in _plants.size():
		lists.append([])
	var r_max := 0.0
	for r2 in _near_r2:
		r_max = maxf(r_max, sqrt(r2))
	var c0 := Vector2i(floori((pos.x - r_max) / cell_size), floori((pos.z - r_max) / cell_size))
	var c1 := Vector2i(floori((pos.x + r_max) / cell_size), floori((pos.z + r_max) / cell_size))
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var idx: PackedInt32Array = _cells.get(Vector2i(cx, cz), PackedInt32Array())
			for i in idx:
				var b := i * STRIDE
				var k := int(_data[b])
				var dx := _data[b + 1] - pos.x
				var dy := _data[b + 2] - pos.y
				var dz := _data[b + 3] - pos.z
				if dx * dx + dy * dy + dz * dz < _near_r2[k]:
					(lists[k] as Array).append(i)
	for k in _plants.size():
		var list: Array = lists[k]
		var buf := PackedFloat32Array()
		buf.resize(list.size() * 12)
		var o := 0
		for i: int in list:
			var b := i * STRIDE
			var s := _data[b + 5]
			var cy := cos(_data[b + 4]) * s
			var sy := sin(_data[b + 4]) * s
			buf[o] = cy; buf[o + 1] = 0.0; buf[o + 2] = sy; buf[o + 3] = _data[b + 1]
			buf[o + 4] = 0.0; buf[o + 5] = s; buf[o + 6] = 0.0; buf[o + 7] = _data[b + 2]
			buf[o + 8] = -sy; buf[o + 9] = 0.0; buf[o + 10] = cy; buf[o + 11] = _data[b + 3]
			o += 12
		var mm := _near_mm[k]
		if mm.instance_count != list.size():
			mm.instance_count = list.size()
		if list.size() > 0:
			mm.buffer = buf


## Trunk cylinders in the cells around the car (static bodies straight on the physics server: no nodes).
func _refresh_colliders(centre: Vector2i) -> void:
	var n := collision_cells_around
	var wanted: Dictionary = {}
	for dz in range(-n, n + 1):
		for dx in range(-n, n + 1):
			wanted[centre + Vector2i(dx, dz)] = true
	for c: Vector2i in _bodies.keys():
		if not wanted.has(c):
			PhysicsServer3D.free_rid(_bodies[c])
			_bodies.erase(c)
	var space := get_world_3d().space
	for c: Vector2i in wanted:
		if _bodies.has(c) or not _cells.has(c):
			continue
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_space(body, space)
		var any := false
		for i in (_cells[c] as PackedInt32Array):
			var b := i * STRIDE
			var shape := _trunk_shapes[int(_data[b])]
			if shape == null:
				continue
			var t := Transform3D(Basis(), Vector3(_data[b + 1], _data[b + 2] + trunk_height * 0.5, _data[b + 3]))
			PhysicsServer3D.body_add_shape(body, shape.get_rid(), t)
			any = true
		if any:
			_bodies[c] = body
		else:
			PhysicsServer3D.free_rid(body)


## The plant's model with its materials turned into the foliage shader (wind, cross-fade, tint).
func _plant_mesh(p: Dictionary) -> Mesh:
	var scene := load(String(p["path"])) as PackedScene
	if scene == null:
		return null
	var node := scene.instantiate()
	var mis := node.find_children("*", "MeshInstance3D", true, false)
	var src: Mesh = (mis[0] as MeshInstance3D).mesh if not mis.is_empty() else null
	node.free()
	if src == null:
		return null
	var mesh := src.duplicate() as Mesh
	for s in mesh.get_surface_count():
		mesh.surface_set_material(s, _foliage_material(mesh.surface_get_material(s), p))
	return mesh


func _foliage_material(src: Material, p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FOLIAGE_SHADER
	var sm := src as BaseMaterial3D
	if sm != null:
		m.set_shader_parameter(&"albedo_color", sm.albedo_color)
		if sm.albedo_texture != null:
			m.set_shader_parameter(&"albedo_tex", sm.albedo_texture)
			m.set_shader_parameter(&"has_albedo_tex", true)
		if sm.normal_enabled and sm.normal_texture != null:
			m.set_shader_parameter(&"normal_tex", sm.normal_texture)
			m.set_shader_parameter(&"has_normal_tex", true)
		m.set_shader_parameter(&"roughness", clampf(sm.roughness, 0.55, 1.0))
		if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			var cut := sm.alpha_scissor_threshold if sm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.4
			m.set_shader_parameter(&"alpha_cut", clampf(cut, 0.2, 0.7))
	var tint: Array = p.get("tint", [1.0, 1.0, 1.0, 0.0])
	m.set_shader_parameter(&"tint", Vector4(tint[0], tint[1], tint[2], tint[3]))
	m.set_shader_parameter(&"wind_amount", float(p["wind"]))
	m.set_shader_parameter(&"plant_height", float(p["height"]))
	if p.has("crown"):
		var crown: Array = p["crown"]
		var h := float(p["height"])
		m.set_shader_parameter(&"round_crown", true)
		m.set_shader_parameter(&"crown", Vector3(float(crown[0]) * h, float(crown[1]) * h, float(p["width"]) * 0.5))
	m.set_shader_parameter(&"near_dist", float(p["near"]) * near_scale)
	m.set_shader_parameter(&"crossfade", crossfade)
	return m


func _impostor_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = IMPOSTOR_SHADER
	var lib_atlas := "res://assets/models/vegetation/impostors/atlas.png"
	m.set_shader_parameter(&"atlas", load(lib_atlas))
	var rects := PackedVector4Array()
	var params := PackedVector4Array()
	rects.resize(16)
	params.resize(16)
	for k in _plants.size():
		var p: Dictionary = _plants[k]
		var r: Array = (p["impostor"] as Dictionary)["rect"]
		rects[k] = Vector4(r[0], r[1], r[2], r[3])
		params[k] = Vector4(float(p["near"]) * near_scale, float(p["far"]) * far_scale, float(p["wind"]), 0.0)
	m.set_shader_parameter(&"rects", rects)
	m.set_shader_parameter(&"params", params)
	m.set_shader_parameter(&"crossfade", crossfade)
	return m


## Two quads crossed at right angles, 1 m wide and 1 m tall from the ground (scaled per plant), UV v down.
func _crossed_quads() -> ArrayMesh:
	var v := PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0), Vector3(0.5, 1, 0), Vector3(-0.5, 1, 0),
			Vector3(0, 0, -0.5), Vector3(0, 0, 0.5), Vector3(0, 1, 0.5), Vector3(0, 1, -0.5)])
	var uv := PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0),
			Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	var nrm := PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK,
			Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	var idx := PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
