class_name StreetLamps
extends Node3D
## The street lamps at night. The nearest ones are real lights (a small pool that follows the camera, no
## shadows), the others a glare and a patch of light on the ground (MultiMesh: one draw call per group). By day
## nothing here is drawn or updated.

@export var max_lights: int = 14
@export var light_range: float = 13.0
@export var light_energy: float = 3.4
@export var light_color: Color = Color(1.0, 0.76, 0.46)
@export var light_reach: float = 85.0            ## metres from the camera with real lights
@export var bulb_height: float = 3.27            ## of the lamp model
@export var glare_size: float = 1.5
@export var pool_radius: float = 7.5
@export var group_size: float = 260.0
@export var view_distance: float = 900.0
@export var check_seconds: float = 0.25

var _lamps := PackedVector3Array()               # bulbs
var _cells: Dictionary = {}                      # Vector2i (60 m) -> PackedInt32Array
var _lights: Array[OmniLight3D] = []
var _holds := PackedInt32Array()                 # lamp of each light, -1 free
var _far: Node3D
var _check: float = 0.0
var _broken: Dictionary = {}                     # lamp -> true (knocked over)
var _place: Array = []                           # lamp -> [glares MultiMesh, patches MultiMesh, index]
const CELL: float = 60.0


func build(bases: PackedVector3Array) -> void:
	_far = Node3D.new()
	_far.name = "Far"
	add_child(_far)
	var groups: Dictionary = {}
	for k in bases.size():
		var b := bases[k]
		add_bulb(b + Vector3.UP * bulb_height)
		var g := Vector2i(floori(b.x / group_size), floori(b.z / group_size))
		if not groups.has(g):
			groups[g] = PackedInt32Array()
		var ids: PackedInt32Array = groups[g]
		ids.append(k)
		groups[g] = ids
	var glare := quad_mesh("res://assets/shaders/glow.gdshader")
	var pool := PlaneMesh.new()
	pool.size = Vector2.ONE * pool_radius * 2.0
	var pm := ShaderMaterial.new()
	pm.shader = load("res://assets/shaders/light_pool.gdshader")
	pm.set_shader_parameter("tint", light_color)
	pool.material = pm
	_place.resize(bases.size())
	for g: Vector2i in groups:
		var ids: PackedInt32Array = groups[g]
		var pts := PackedVector3Array()
		for id in ids:
			pts.append(bases[id])
		var a := MultiMesh.new()
		a.transform_format = MultiMesh.TRANSFORM_3D
		a.use_colors = true
		a.use_custom_data = true
		a.mesh = glare
		a.instance_count = pts.size()
		var b := MultiMesh.new()
		b.transform_format = MultiMesh.TRANSFORM_3D
		b.mesh = pool
		b.instance_count = pts.size()
		for i in pts.size():
			_place[ids[i]] = [a, b, i]
			a.set_instance_transform(i, Transform3D(Basis(), pts[i] + Vector3.UP * bulb_height))
			a.set_instance_color(i, light_color)
			a.set_instance_custom_data(i, Color(0, 0, glare_size, 1.0))
			b.set_instance_transform(i, Transform3D(Basis(), pts[i] + Vector3.UP * 0.12))
		_add_group(a, view_distance)
		_add_group(b, view_distance * 0.5)
	for i in max_lights:
		var l := OmniLight3D.new()
		l.omni_range = light_range
		l.omni_attenuation = 1.3
		l.light_color = light_color
		l.light_energy = 0.0
		l.light_specular = 0.6
		l.shadow_enabled = false
		l.visible = false
		add_child(l)
		_lights.append(l)
		_holds.append(-1)
	_far.visible = false


func add_bulb(p: Vector3) -> void:
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _cells.has(c):
		_cells[c] = PackedInt32Array()
	var list: PackedInt32Array = _cells[c]
	list.append(_lamps.size())
	_cells[c] = list
	_lamps.append(p)


## A lamp was knocked over (or is back): its light goes with it.
func set_broken(base: Vector3, broken: bool) -> void:
	var p := base + Vector3.UP * bulb_height
	for i: int in _cells.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), PackedInt32Array()):
		if _lamps[i].distance_squared_to(p) < 0.04:
			if broken:
				_broken[i] = true
			else:
				_broken.erase(i)
			for k in _holds.size():
				if _holds[k] == i:
					_holds[k] = -1
					_lights[k].light_energy = 0.0
			if i < _place.size():
				var e: Array = _place[i]
				var s := 0.001 if broken else 1.0
				(e[0] as MultiMesh).set_instance_custom_data(e[2], Color(0, 0, glare_size, 0.0 if broken else 1.0))
				(e[1] as MultiMesh).set_instance_transform(e[2], Transform3D(Basis().scaled(Vector3.ONE * s), base + Vector3.UP * 0.12))
			return


func _add_group(mm: MultiMesh, view: float) -> void:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = view
	_far.add_child(mi)


static func quad_mesh(shader_path: String) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var m := ShaderMaterial.new()
	m.shader = load(shader_path)
	q.material = m
	return q


func _process(delta: float) -> void:
	var on := DayNight.night > 0.04
	if _far.visible != on:
		_far.visible = on
	if not on:
		if _lights[0].visible or _holds[0] >= 0:
			for i in _lights.size():
				_lights[i].visible = false
				_holds[i] = -1
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position - cam.global_basis.z * 18.0        # a little ahead of the camera
	_check -= delta
	if _check <= 0.0:
		_check = check_seconds
		_assign(eye)
	for i in _lights.size():
		var l := _lights[i]
		var want := 0.0
		if _holds[i] >= 0:
			var d := _lamps[_holds[i]].distance_to(eye)
			want = light_energy * DayNight.night * (1.0 - smoothstep(light_reach * 0.6, light_reach, d))
		l.light_energy = move_toward(l.light_energy, want, light_energy * delta * 3.0)
		l.visible = l.light_energy > 0.01


func _assign(eye: Vector3) -> void:
	var near: Array[Vector2] = []
	var c := Vector2i(floori(eye.x / CELL), floori(eye.z / CELL))
	var n := ceili(light_reach / CELL)
	for x in range(-n, n + 1):
		for z in range(-n, n + 1):
			for i: int in _cells.get(c + Vector2i(x, z), PackedInt32Array()):
				var d := _lamps[i].distance_squared_to(eye)
				if d < light_reach * light_reach and not _broken.has(i):
					near.append(Vector2(d, i))
	near.sort()
	var wanted := {}
	for k in mini(near.size(), max_lights):
		wanted[int(near[k].y)] = true
	for i in _lights.size():
		if _holds[i] >= 0:
			if wanted.has(_holds[i]):
				wanted.erase(_holds[i])
			elif _lights[i].light_energy < 0.05 or _lamps[_holds[i]].distance_to(eye) > light_reach:
				_holds[i] = -1
	for id: int in wanted:
		for i in _lights.size():
			if _holds[i] < 0:
				_holds[i] = id
				_lights[i].global_position = _lamps[id]
				_lights[i].light_energy = 0.0
				break
