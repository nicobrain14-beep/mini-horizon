class_name RoadLine
extends MeshInstance3D
## The line of arrows on the road ahead, Horizon style. In a race it follows the racing line and its colour says what
## to do with your speed: blue, keep going; yellow, ease off; red, brake. Driving free with a destination on the map, it
## shows the GPS route on the asphalt. The strip is built a few metres at a time on the real ground (rays), and the
## shader does the rest (arrows, colour by speed, fading). Settings: "race_line" (0 no, 1 only when braking, 2 always)
## and "gps_line".

@export var car_path: NodePath
@export_group("Strip")
@export var reach: float = 130.0                   ## metres shown ahead of the car
@export var spacing: float = 3.0
@export var width: float = 1.15
@export var lift: float = 0.05
@export_group("Racing line")
@export_range(0.3, 1.2) var grip_share: float = 0.86     ## how close to your tyres' limit the colours judge the corners
@export var brake_decel: float = 8.5
@export var cut_share: float = 0.55                ## how much of the road's half width the line uses to open the corners
@export_group("Colours")
@export var gps_color: Color = Color(0.72, 0.36, 1.0)
@export var event_color: Color = Color(1.0, 0.78, 0.2)

var _car: CarController
var _mat: ShaderMaterial
var _line := PackedVector3Array()                  # the path every `spacing` metres (y only a hint)
var _speed := PackedFloat32Array()                 # m/s wanted at each point (race)
var _closed: bool = false
var _race: bool = false
var _from: int = -1                                # first point of the strip built now
var _ground: Dictionary = {}                       # point -> its place on the road
var _at: int = 0
var _length: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as CarController
	add_to_group(&"road_line")
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/road_line.gdshader")
	_mat.render_priority = 1
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	extra_cull_margin = 200.0
	MapData.waypoint_changed.connect(_on_route_changed)
	_on_route_changed()


## The racing line of a race for the player's car (RaceSession, when the lights go out).
func start_race(route: RaceRoute, surface: String, from_d: float, to_d: float) -> void:
	var n := int((to_d - from_d) / spacing) if not route.closed else int(route.length / spacing)
	var gap := (route.length / n) if route.closed else spacing
	_line.resize(n)
	var side := PackedFloat32Array()
	side.resize(n)
	var right := PackedVector3Array()
	var mid := PackedVector3Array()
	var room := PackedFloat32Array()
	for i in n:
		var d := from_d + i * gap
		mid.append(route.position_at(d))
		right.append(route.right_at(d))
		room.append(maxf(route.half_width_at(d) * cut_share, 0.4))
		_line[i] = mid[i]
	# opens the corners: every point moves towards the middle of its neighbours, staying on the road
	for reach_n: int in [12, 8, 5, 3, 3, 2]:
		for _pass in 5:
			for i in n:
				if not route.closed and (i < reach_n or i >= n - reach_n):
					continue
				var want := (_line[posmod(i - reach_n, n)] + _line[(i + reach_n) % n]) * 0.5 - _line[i]
				side[i] = clampf(side[i] + want.dot(right[i]) * 0.6, -room[i], room[i])
				_line[i] = mid[i] + right[i] * side[i]
	_closed = route.closed
	_race = true
	_length = n * gap
	var mu := minf(_car.front_grip, _car.rear_grip) * _car._surface_grip(StringName(surface))
	var accel := mu * 9.81 * grip_share
	_speed.resize(n)
	for i in n:
		_speed[i] = minf(sqrt(accel * _radius(i, n)), 120.0)
	for _pass in (2 if _closed else 1):
		for i in range(n - 1, -1, -1):
			var nxt := _speed[(i + 1) % n] if _closed or i < n - 1 else 120.0
			_speed[i] = minf(_speed[i], sqrt(nxt * nxt + 2.0 * minf(brake_decel, accel) * gap))
	_reset()


func stop_race() -> void:
	_race = false
	_on_route_changed()


func _radius(i: int, n: int) -> float:
	var best := 10000.0
	for s: int in [3, 6]:
		if not _closed and (i < s or i >= n - s):
			continue
		var a := _line[posmod(i - s, n)]
		var b := _line[i]
		var c := _line[(i + s) % n]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var bc := Vector2(c.x - b.x, c.z - b.z)
		var ac := ab + bc
		var cross := absf(ab.cross(ac))
		if cross > 0.001:
			best = minf(best, ab.length() * bc.length() * ac.length() / (2.0 * cross))
	return maxf(best, 5.0)


## Free driving: the GPS route, even points along the roads.
func _on_route_changed() -> void:
	if _race:
		return
	_line.clear()
	_speed.clear()
	_closed = false
	if MapData.has_waypoint and not MapData.route_locked and MapData.route.size() > 1:
		var left := 0.0
		for i in MapData.route.size() - 1:
			var a := MapData.route[i]
			var b := MapData.route[i + 1]
			var l := a.distance_to(b)
			while left < l:
				var p := a.lerp(b, left / l)
				_line.append(Vector3(p.x, NAN, p.y))
				left += spacing
			left -= l
		for _pass in 3:                                    # rounds the corners where one road meets the next
			for i in range(1, _line.size() - 1):
				_line[i].x = (_line[i - 1].x + _line[i].x * 2.0 + _line[i + 1].x) * 0.25
				_line[i].z = (_line[i - 1].z + _line[i].z * 2.0 + _line[i + 1].z) * 0.25
	_reset()


func _reset() -> void:
	_from = -1
	_ground.clear()
	_at = _nearest(0, _line.size())
	visible = false


func _nearest(from: int, count: int) -> int:
	var best := 0
	var best_d := INF
	var p := _car.global_position
	for k in count:
		var i := from + k
		if _closed:
			i = posmod(i, _line.size())
		elif i < 0 or i >= _line.size():
			continue
		var d := Vector2(_line[i].x - p.x, _line[i].z - p.z).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


func _physics_process(_delta: float) -> void:
	var mode := int(SaveManager.setting("race_line", 2)) if _race else (2 if bool(SaveManager.setting("gps_line", true)) else 0)
	if _line.size() < 4 or mode == 0:
		visible = false
		return
	_at = _nearest(_at - 6, 24)
	var first := _at + 2
	if first != _from:
		_from = first
		_build()
	visible = true
	_mat.set_shader_parameter(&"car_speed", _car.linear_velocity.length())
	_mat.set_shader_parameter(&"car_position", _car.global_position)
	_mat.set_shader_parameter(&"racing", _race)
	_mat.set_shader_parameter(&"only_braking", mode == 1)
	_mat.set_shader_parameter(&"plain_color", event_color if MapData.waypoint_event != "" else gps_color)


func _build() -> void:
	var n := _line.size()
	var count := int(reach / spacing)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var custom := PackedColorArray()
	var idx := PackedInt32Array()
	var y := _car.global_position.y
	var kept: Dictionary = {}
	for k in count:
		var i := _from + k
		if _closed:
			i = posmod(i, n)
		elif i >= n:
			break
		if not _ground.has(i):
			_ground[i] = _on_road(_line[i], y)
		var p: Vector3 = _ground[i]
		kept[i] = p
		y = p.y
		var a := _line[posmod(i - 1, n) if _closed else maxi(i - 1, 0)]
		var b := _line[(i + 1) % n if _closed else mini(i + 1, n - 1)]
		var f := Vector2(b.x - a.x, b.z - a.z).normalized()
		var r := Vector3(-f.y, 0.0, f.x) * width * 0.5
		var v := _speed[i] if _race else 0.0
		var c := Color(v / 128.0, float(k) / count, 0.0)
		verts.append(p - r + Vector3.UP * lift)
		verts.append(p + r + Vector3.UP * lift)
		uvs.append(Vector2(0.0, (_from + k) * spacing))
		uvs.append(Vector2(1.0, (_from + k) * spacing))
		custom.append(c)
		custom.append(c)
		if k > 0:
			var q := k * 2
			idx.append_array(PackedInt32Array([q - 2, q, q - 1, q - 1, q, q + 1]))
	_ground = kept
	var am := mesh as ArrayMesh
	if am == null:
		am = ArrayMesh.new()
		mesh = am
	am.clear_surfaces()
	if idx.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = custom
	arrays[Mesh.ARRAY_INDEX] = idx
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


## The road under a point: from a little above the last height, so a bridge overhead never counts.
func _on_road(p: Vector3, near_y: float) -> Vector3:
	var y := p.y if not is_nan(p.y) and absf(p.y - near_y) < 6.0 else near_y
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, y + 3.0, p.z), Vector3(p.x, y - 6.0, p.z), NpcManager.GROUND_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if hit else Vector3(p.x, y, p.z)
