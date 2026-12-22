class_name StreetProps
extends Node3D
## Street furniture you can knock over. Chairs, pots, bins, crates, bikes, carts... fly as soon as the car
## touches them; posts (signs, hydrants, phones, street lamps) hold up to a certain speed and then break. A thing
## that is hit leaves its MultiMesh and becomes a real physics body from a small pool, takes a little speed from
## the car according to its weight, sounds like what it is made of and scores a skill. It is back in its place
## once the player is far away.

signal broke(kind: String, where: Vector3, heavy: bool)
signal lamp_broken(where: Vector3, broken: bool)

## Kilos by kind; posts also need this many km/h to give way.
const MASS: Dictionary = {"prop_chair": 5.0, "prop_seat": 9.0, "prop_pot": 9.0, "prop_clutter": 10.0, "prop_shop": 14.0, "prop_yard": 13.0,
	"prop_table": 22.0, "prop_barrel": 22.0, "prop_bin": 14.0, "prop_bench": 45.0, "prop_bike": 14.0, "prop_moto": 95.0, "prop_vendor": 160.0,
	"prop_cart": 120.0, "prop_cafe": 30.0, "prop_picnic": 55.0, "prop_umbrella": 14.0, "prop_works": 9.0, "prop_shrub": 6.0,
	"prop_sign": 30.0, "prop_hydrant": 80.0, "prop_phone": 120.0, "prop_lamp": 110.0, "prop_traffic_light": 170.0}
const HOLDS: Dictionary = {"prop_sign": 22.0, "prop_hydrant": 35.0, "prop_phone": 32.0, "prop_lamp": 42.0, "prop_traffic_light": 55.0,
	"prop_bench": 14.0, "prop_vendor": 16.0, "prop_cart": 16.0, "prop_moto": 12.0, "prop_picnic": 14.0}
const CELL: float = 8.0

@export var car_path: NodePath
@export var skills_path: NodePath
@export var pool_size: int = 26
@export var rest_seconds: float = 14.0           ## a body lies around this long before its slot can be used again
@export var restore_distance: float = 230.0
@export var points: int = 40                     ## skill points, more for heavy things
@export var slow_share: float = 0.55             ## share of the real momentum the car loses

var _car: CarController
var _skills: SkillChain
var _town: TownModels
var _cells: Dictionary = {}                      # Vector2i -> PackedInt32Array of entries in _town.loose_*
var _gone: Dictionary = {}                       # entry -> true while knocked over
var _pool: Array[Dictionary] = []                # body, mesh, shape, entry, age
var _check: float = 0.0
var _last_sound: float = 0.0


## True for the things that can be knocked over (TownModels asks when it places them).
static func is_loose(kit: String, _path: String) -> bool:
	return MASS.has(kit)


func setup(town: TownModels) -> void:
	_town = town
	_car = get_node(car_path) as CarController
	_skills = get_node_or_null(skills_path) as SkillChain
	for i in town.loose_at.size():
		var p := town.loose_at[i].origin
		var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not _cells.has(c):
			_cells[c] = []
		(_cells[c] as Array).append(i)
	for i in pool_size:
		var b := RigidBody3D.new()
		b.collision_layer = 0                          # nothing bumps into it: the car already paid for the hit
		b.collision_mask = 1
		b.angular_damp = 0.9
		b.linear_damp = 0.25
		b.freeze = true
		b.visible = false
		var mi := MeshInstance3D.new()
		b.add_child(mi)
		var cs := CollisionShape3D.new()
		cs.shape = BoxShape3D.new()
		b.add_child(cs)
		add_child(b)
		_pool.append({"body": b, "mesh": mi, "shape": cs, "entry": -1, "age": INF})


func _physics_process(delta: float) -> void:
	if _town == null:
		return
	_last_sound += delta
	for s: Dictionary in _pool:
		if int(s["entry"]) >= 0:
			s["age"] = float(s["age"]) + delta
	_check -= delta
	if _check <= 0.0:
		_check = 1.0
		_restore_far()
	var v := _car.linear_velocity
	var ms := v.length()
	if ms < 1.2:
		return
	var xf := _car.global_transform
	var inv := xf.affine_inverse()
	var flat := v / ms
	var ahead := ms * 0.035
	var hl := _car.half_length()
	var hw := _car.track_width * 0.5 + 0.16
	var c := Vector2i(floori(xf.origin.x / CELL), floori(xf.origin.z / CELL))
	for x in range(-1, 2):
		for z in range(-1, 2):
			for i: int in _cells.get(c + Vector2i(x, z), []):
				if _gone.has(i):
					continue
				var at := _town.loose_at[i]
				var m: Dictionary = _town.models_info[_town.loose_model[i]]
				var p := inv * at.origin
				if absf(p.y) > 2.2:
					continue
				var r := _radius(m)
				var front := hl + (ahead if v.dot(-xf.basis.z) > 0.0 else 0.0)
				var back := hl + (ahead if v.dot(-xf.basis.z) < 0.0 else 0.0)
				if absf(p.x) > hw + r or p.z < -front - r or p.z > back + r:
					continue
				if (at.origin - xf.origin).dot(flat) < -0.4:         # already behind
					continue
				if ms * 3.6 < float(HOLDS.get(m["kit"], 0.0)):
					continue
				_hit(i, m, at, v, p.x)


func _radius(m: Dictionary) -> float:
	if String(m["kit"]) in ["prop_lamp", "prop_sign", "prop_traffic_light"]:
		return 0.12
	var mn: Array = m["min"]
	var mx: Array = m["max"]
	return minf(float(mx[0]) - float(mn[0]), float(mx[2]) - float(mn[2])) * 0.5


func _hit(i: int, m: Dictionary, at: Transform3D, v: Vector3, side: float) -> void:
	var kit := String(m["kit"])
	var mass := float(MASS[kit])
	var slot := _free_slot()
	_hide(i, true)
	_car.linear_velocity *= 1.0 - mass / (_car.mass + mass) * slow_share
	var ms := v.length()
	var where := at.origin + Vector3.UP * 0.4
	_sound(String(m["path"]), mass, where, ms)
	broke.emit(kit, where, mass > 60.0)
	if _skills and ms > 5.0:
		_skills.add_skill("DESTROZO", points + int(mass * 0.8))
	if slot.is_empty():
		return
	slot["entry"] = i
	slot["age"] = 0.0
	var body: RigidBody3D = slot["body"]
	var mn := Vector3(m["min"][0], m["min"][1], m["min"][2])
	var mx := Vector3(m["max"][0], m["max"][1], m["max"][2])
	var sc := at.basis.get_scale().x
	var centre := (mn + mx) * 0.5 * sc
	var turn := at.basis.orthonormalized()
	(slot["mesh"] as MeshInstance3D).mesh = _town.loose_mesh[i].mesh
	(slot["mesh"] as MeshInstance3D).transform = Transform3D(Basis().scaled(Vector3.ONE * sc), -centre)
	((slot["shape"] as CollisionShape3D).shape as BoxShape3D).size = ((mx - mn) * sc).max(Vector3.ONE * 0.06) * 0.92
	body.mass = mass
	body.freeze = false
	body.visible = true
	body.global_transform = Transform3D(turn, at.origin + turn * centre + Vector3.UP * 0.06)
	body.reset_physics_interpolation()
	var post := HOLDS.has(kit) and mx.y - mn.y > 1.8
	var push := v * (0.35 if post else randf_range(0.75, 1.0)) / (1.0 + mass / 260.0)
	var out := _car.global_basis.x * signf(side) * minf(ms * 0.16, 4.0)
	body.linear_velocity = push + out + Vector3.UP * minf(1.0 + ms * (0.06 if post else 0.15), 5.5)
	var spin := Vector3.UP.cross(v.normalized())
	body.angular_velocity = spin * minf(ms * (0.22 if post else 0.45), 9.0) + Vector3(randf_range(-1, 1), randf_range(-2, 2), randf_range(-1, 1)) * minf(ms * 0.12, 2.5)


func _hide(i: int, gone: bool) -> void:
	if gone:
		_gone[i] = true
	else:
		_gone.erase(i)
	var at := _town.loose_at[i]
	_town.loose_mesh[i].set_instance_transform(_town.loose_index[i], Transform3D(Basis().scaled(Vector3.ONE * 0.001), at.origin + Vector3.DOWN * 40.0) if gone else at)
	var shape := _town.loose_shape[i]
	if shape:
		shape.set_deferred(&"disabled", gone)
	if String((_town.models_info[_town.loose_model[i]] as Dictionary)["kit"]) == "prop_lamp":
		lamp_broken.emit(at.origin, gone)


func _free_slot() -> Dictionary:
	var oldest: Dictionary = {}
	for s: Dictionary in _pool:
		if int(s["entry"]) < 0:
			return s
		if float(s["age"]) > rest_seconds * 0.25 and (oldest.is_empty() or float(s["age"]) > float(oldest["age"])):
			oldest = s
	return oldest


func _restore_far() -> void:
	if _gone.is_empty():
		return
	var me := _car.global_position
	for s: Dictionary in _pool:
		var b: RigidBody3D = s["body"]
		if int(s["entry"]) >= 0 and (b.global_position.distance_to(me) > restore_distance or b.global_position.y < me.y - 80.0):
			s["entry"] = -1
			s["age"] = INF
			b.freeze = true
			b.visible = false
	for i: int in _gone.keys():
		if _town.loose_at[i].origin.distance_to(me) > restore_distance:
			_hide(i, false)


func _sound(path: String, mass: float, where: Vector3, ms: float) -> void:
	if _last_sound < 0.07:
		return
	_last_sound = 0.0
	var name := "soft_hit"
	var f := path.get_file()
	for k: String in ["wood", "crate", "chair_0", "stool", "pallet", "ladder", "table", "bench", "wicker", "chalk"]:
		if k in f and "plastic" not in f:
			name = "wood_break"
	for k: String in ["metal", "barrel", "lamp", "senal", "traffic", "bicycle", "moto", "scooter", "lpg", "jerrycan_g", "dumpster", "hydrant", "rim", "tank", "cart", "phone", "truck"]:
		if k in f:
			name = "metal_fall"
	for k: String in ["vase", "pot", "plant", "planter"]:
		if k in f:
			name = "glass"
	AudioManager.play_at(name, where, clampf(-10.0 + ms * 0.35 + mass * 0.02, -12.0, 3.0), 1.05 - minf(mass / 600.0, 0.25))
