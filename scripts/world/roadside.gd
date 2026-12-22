class_name Roadside
extends Node3D
## Everything beside the roads (data: assets/world/godot/roadside.json, tools/world/build_roadside.py; models:
## tools/festival/build_roadside.py): guardrails you can lean on, chevrons and warnings at the bends, speed limits,
## green boards with the next towns, reflector posts, shrines, boulders; and the landmarks: petrol stations, the
## lighthouse with its turning beam, the radio mast, wind turbines and ranch windmills.

@export_group("How far each thing is seen")
@export var cell: float = 250.0
@export var views: Dictionary = {"guardrail": 420.0, "delineator": 190.0, "shrine": 260.0, "sign_board": 420.0, "sign_name": 320.0, "boulder": 420.0, "sign": 260.0}
@export var text_view: float = 170.0
@export var lava_height: float = 640.0                ## boulders above this are the volcano's
@export var lava_tint: Color = Color(0.36, 0.36, 0.4)
@export_group("Moving things")
@export var turbine_speed: float = 1.1               ## rad/s
@export var windpump_speed: float = 2.4
@export var beam_seconds: float = 9.0                ## one turn of the lighthouse

const SOLID: PackedStringArray = ["shrine", "boulder_a", "boulder_b", "boulder_c"]
var _shapes: Dictionary = {}
var _lava_mat: Material
var _spin: Array[Array] = []                          # [node, rad/s]
var _beam: Node3D
var _beam_mat: ShaderMaterial
var _station_lights: Array[OmniLight3D] = []


func build(path: String) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	var d: Dictionary = data
	for kind: String in d:
		if kind != "landmarks":
			_scatter(kind, d[kind])
	_rail_walls(d.get("guardrail", []))
	for b: Array in d.get("sign_board", []):
		var y := 3.12
		for t: Array in b[4]:
			_text(b, String(t[0]).to_upper(), Vector3(-1.95, y, 0.05), 0.0052, HORIZONTAL_ALIGNMENT_LEFT)
			var km := float(t[1])
			_text(b, ("%.1f" % km) if km < 9.95 and absf(km - roundf(km)) > 0.05 else str(roundi(km)), Vector3(1.95, y, 0.05), 0.0052, HORIZONTAL_ALIGNMENT_RIGHT)
			y -= 0.66
	for b: Array in d.get("sign_name", []):
		_text(b, String(b[4]).to_upper(), Vector3(0, 1.65, 0.04), 0.0046, HORIZONTAL_ALIGNMENT_CENTER)
	for m: Dictionary in d.get("landmarks", []):
		_landmark(m)


func _view_of(kind: String) -> float:
	for k: String in views:
		if kind == k:
			return views[k]
	return views["boulder"] if kind.begins_with("boulder") else views["sign"]


func _place_of(e: Array, kind: String) -> Transform3D:
	var t := Transform3D(Basis(Vector3.UP, float(e[3])), Vector3(e[0], e[1], e[2]))
	if kind == "guardrail":                               # leans with the slope and reaches the next one
		t.basis = t.basis * Basis(Vector3.BACK, atan(float(e[4]))) * Basis.from_scale(Vector3(float(e[5]) * sqrt(1.0 + float(e[4]) * float(e[4])), 1, 1))
	elif kind.begins_with("boulder"):
		t.basis = t.basis.scaled(Vector3.ONE * float(e[4]))
	return t


## One MultiMesh per kind and per square of the map, so each is drawn only near the camera.
func _scatter(kind: String, list: Array) -> void:
	if list.is_empty():
		return
	var cells: Dictionary = {}
	for e: Array in list:
		var key := Vector2i(floori(float(e[0]) / cell), floori(float(e[2]) / cell))
		if not cells.has(key):
			cells[key] = [] as Array[Transform3D]
		(cells[key] as Array[Transform3D]).append(_place_of(e, kind))
	var view := _view_of(kind)
	for key: Vector2i in cells:
		var spots: Array[Transform3D] = cells[key]
		var origin := Vector3((key.x + 0.5) * cell, spots[0].origin.y, (key.y + 0.5) * cell)
		var local: Array[Transform3D] = []
		for t in spots:
			local.append(Transform3D(t.basis, t.origin - origin))
		var mi := KitMaterials.scatter(self, kind, local, view + cell * 0.5)
		mi.position = origin
		if kind.begins_with("boulder") and origin.y > lava_height:            # up the volcano: dark lava, not brown stone
			mi.material_override = _lava()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind in ["guardrail", "sign_board"] or kind in SOLID else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if kind in SOLID:
			_solid(kind, spots)


func _lava() -> Material:
	if _lava_mat == null:
		_lava_mat = KitMaterials.triplanar("rock_face_03", 0.42, lava_tint)
	return _lava_mat


## Boulders worth a crash and the shrines are solid (small stones are not).
func _solid(kind: String, spots: Array[Transform3D]) -> void:
	var body := StaticBody3D.new()
	body.set_meta(&"surface", "asphalt")
	for t in spots:
		var s := t.basis.get_scale().x
		if kind != "shrine" and s < 0.55:
			continue
		var cs := CollisionShape3D.new()
		var r := snappedf(s, 0.2)
		if not _shapes.has([kind, r]):
			if kind == "shrine":
				var box := BoxShape3D.new()
				box.size = Vector3(1.4, 2.0, 1.1)
				_shapes[[kind, r]] = box
			else:
				_shapes[[kind, r]] = KitMaterials.mesh(kind).create_convex_shape(true, true)
		cs.shape = _shapes[[kind, r]]
		body.add_child(cs)
		cs.transform = Transform3D(t.basis, t.origin) if kind != "shrine" else Transform3D(t.basis, t.origin + Vector3.UP)
	if body.get_child_count() > 0:
		add_child(body)                                     # last: a body in the tree rebuilds itself for every shape
	else:
		body.free()


## The guardrails' walls: a thin ribbon per square of the map.
func _rail_walls(list: Array) -> void:
	var cells: Dictionary = {}
	for e: Array in list:
		var key := Vector2i(floori(float(e[0]) / cell), floori(float(e[2]) / cell))
		if not cells.has(key):
			cells[key] = PackedVector3Array()
		var t := _place_of(e, "guardrail")
		var a := t * Vector3(-2.0, -0.4, 0.06)
		var b := t * Vector3(2.0, -0.4, 0.06)
		var c := t * Vector3(2.0, 1.0, 0.06)
		var d := t * Vector3(-2.0, 1.0, 0.06)
		var f: PackedVector3Array = cells[key]
		f.append_array(PackedVector3Array([a, b, c, a, c, d]))
		cells[key] = f
	for key: Vector2i in cells:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(cells[key])
		shape.backface_collision = true
		var body := StaticBody3D.new()
		body.set_meta(&"surface", "asphalt")
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		add_child(body)


func _text(e: Array, text: String, at: Vector3, size: float, align: HorizontalAlignment) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = MenuTheme.FONT_BOLD
	l.font_size = 96
	l.pixel_size = size
	l.outline_size = 0
	l.modulate = Color(0.96, 0.97, 0.95)
	l.shaded = true
	l.double_sided = false
	l.horizontal_alignment = align
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.visibility_range_end = text_view
	add_child(l)
	l.transform = _place_of(e, "") * Transform3D(Basis(), at)


func _landmark(m: Dictionary) -> void:
	var t := Transform3D(Basis(Vector3.UP, float(m["yaw"])), Vector3(m["x"], m["y"], m["z"]))
	match String(m["model"]):
		"gas_station":
			KitMaterials.place(self, "gas_station", t, 900.0)
			for x: float in [-5.5, 5.5]:
				var o := OmniLight3D.new()
				o.light_color = Color(1.0, 0.95, 0.84)
				o.omni_range = 13.0
				o.distance_fade_enabled = true
				o.distance_fade_begin = 140.0
				o.distance_fade_length = 40.0
				add_child(o)
				o.global_position = t * Vector3(x, 4.4, 2.6)
				_station_lights.append(o)
		"turbine":
			KitMaterials.place(self, "turbine_tower", t, 4200.0)
			_rotor("turbine_rotor", t * Transform3D(Basis(), Vector3(0, 46.0, 1.95)), turbine_speed * randf_range(0.8, 1.15), 4200.0)
		"windpump":
			KitMaterials.place(self, "windpump_tower", t, 700.0)
			_rotor("windpump_rotor", t * Transform3D(Basis(), Vector3(0, 9.25, 0.42)), windpump_speed * randf_range(0.7, 1.3), 500.0)
		"radio_mast":
			KitMaterials.place(self, "radio_mast", t, 3500.0)
		"lighthouse":
			KitMaterials.place(self, "lighthouse", t, 3500.0)
			_build_beam(t * Vector3(0, 19.2, 0))


func _rotor(model: String, t: Transform3D, speed: float, view: float) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.transform = t
	var r := KitMaterials.place(holder, model, Transform3D(Basis(Vector3.BACK, randf() * TAU), Vector3.ZERO), view, false)
	_spin.append([r, speed])


func _build_beam(at: Vector3) -> void:
	_beam = Node3D.new()
	add_child(_beam)
	_beam.global_position = at
	var cone := CylinderMesh.new()
	cone.top_radius = 9.0
	cone.bottom_radius = 0.5
	cone.height = 160.0
	cone.cap_top = false
	cone.cap_bottom = false
	cone.radial_segments = 20
	cone.rings = 1
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = load("res://assets/shaders/light_beam.gdshader")
	cone.material = _beam_mat
	for s: float in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_instance_shader_parameter(&"beam_color", Color(1.0, 0.93, 0.72))
		_beam.add_child(mi)
		mi.basis = Basis(Vector3.BACK, -s * PI * 0.5)
		mi.position = Vector3(s * 80.0, 0, 0)


func _process(delta: float) -> void:
	for s in _spin:
		(s[0] as Node3D).rotate_object_local(Vector3.BACK, float(s[1]) * delta)
	var night := DayNight.night
	if _beam:
		_beam.visible = night > 0.3
		_beam.rotate_y(TAU / beam_seconds * delta)
	for o in _station_lights:
		o.visible = night > 0.03
		o.light_energy = 2.6 * night
