class_name Traffic
extends Node3D
## Everyday traffic on the paved roads around the player (Stage C).
## - A fixed pool, never created or freed while playing: common cars from the catalogue (`models` of them, a new
##   random colour each time one appears), pink taxis, town buses and cargo trucks (assets/data/traffic.json).
##   How many drive at once depends on the quality setting and on how many roads there are around the player:
##   a few on a country road, many in a town, where taxis and buses are more common too.
## - Cars appear on the road between `spawn_min` and `spawn_max` metres from the player (out of the
##   camera's view when closer than `unseen_within`) and go back to the pool beyond `despawn_distance`.
## - They keep to the right-hand lane, pick a way at each junction, slow down for curves and turns, keep
##   a gap to the car in front (the player's too), stop for people in the street, go around parked cars
##   and road works (and the player's car when it stays stopped in their lane) when the other lane is
##   free, and take turns at junctions: the bigger road goes first, on equal roads the first one there.
## - Cost: only the `quality_physics` nearest (within `physics_radius`) are real physics cars; the rest
##   slide along their lane with no physics at all; the far ones move and think less often and cast no
##   shadow. Nothing runs during a race (the cars go away).

const ROADS := "res://assets/world/roads.json"
const OWN := "res://assets/data/traffic.json"

@export var car_path: NodePath
@export var people_path: NodePath
## The town builder's data (area_a.json): parked cars and road works in it are obstacles.
var world_info: Dictionary = {}
@export_group("Cars")
@export var quality_cars: PackedInt32Array = PackedInt32Array([20, 32, 40])       ## at most, on Baja / Media / Alta
@export var quality_physics: PackedInt32Array = PackedInt32Array([5, 7, 8])       ## of them with real physics
@export var cars_per_spot: Vector2 = Vector2(0.17, 0.36)   ## cars for each spot of road where one can appear nearby: country, town
@export var min_cars: int = 5
@export var models: int = 14                      ## different car models in the pool
## How often each kind appears in town streets and on the roads between towns.
@export var town_mix: Dictionary = {"car": 0.66, "taxi": 0.2, "bus": 0.1, "truck": 0.04}
@export var road_mix: Dictionary = {"car": 0.74, "taxi": 0.05, "bus": 0.08, "truck": 0.13}
@export var big_avoids: PackedStringArray = PackedStringArray(["street"])         ## no buses or trucks in narrow streets
@export var skip_bodies: PackedStringArray = PackedStringArray(["cart"])
@export_range(0.0, 1.0) var own_colour_share: float = 0.2   ## cars that keep their catalogue colour
@export var paint_colors: PackedColorArray = PackedColorArray([Color(0.92, 0.92, 0.91), Color(0.92, 0.92, 0.91),
		Color(0.6, 0.62, 0.64), Color(0.6, 0.62, 0.64), Color(0.05, 0.05, 0.06), Color(0.05, 0.05, 0.06),
		Color(0.3, 0.31, 0.33), Color(0.52, 0.06, 0.06), Color(0.1, 0.2, 0.46), Color(0.74, 0.67, 0.53),
		Color(0.17, 0.3, 0.21), Color(0.8, 0.55, 0.1)])
@export_group("Where they appear")
@export var spawn_min: float = 170.0
@export var spawn_max: float = 380.0
@export var first_fill_min: float = 45.0          ## for the first seconds cars may appear this close (unseen)
@export var first_fill_seconds: float = 3.0
@export var unseen_within: float = 300.0          ## closer than this a car only appears where the camera does not see it (or behind a wall)
@export var street_bias: float = 1.5              ## cars appear first in the street the player looks down, most of them coming towards you
@export var street_angle_deg: float = 16.0
@export var despawn_distance: float = 450.0
@export var min_spacing: float = 30.0             ## metres from any other traffic car where one appears
@export var spawns_per_check: int = 3
@export var town_spots: Vector2 = Vector2(150, 260)   ## from this many spots nearby on it counts as a town, and fully at the second
@export var town_reach: float = 0.68              ## in a town they appear and leave at this share of the distances
@export var check_seconds: float = 0.4
@export_group("Physics near the player")
@export var physics_radius: float = 120.0
@export var rail_radius: float = 160.0            ## a physics car goes back to sliding beyond this
@export var recover_seconds: float = 6.0          ## stuck or off its lane this long, out of sight: put back
@export var back_off_after: float = 1.5           ## pushing against something without moving this long: it backs up
@export var back_off_seconds: float = 1.6         ## for this long, steering the nose free
@export_group("Roads")
@export var speed_limits_kmh: Dictionary = {"hwy": 100.0, "ring": 80.0, "avenue": 60.0, "road": 70.0, "calle": 45.0, "street": 35.0}
@export var lane_offsets: Dictionary = {"hwy": 4.8, "ring": 4.0, "avenue": 3.0, "road": 2.2, "calle": 1.6, "street": 0.0}
@export var one_way_kinds: PackedStringArray = PackedStringArray(["street"])   ## one lane in the middle, one way
@export var spawn_spacing: Dictionary = {"hwy": 22.0, "ring": 25.0, "avenue": 28.0, "road": 35.0, "calle": 45.0, "street": 60.0}
@export var obstacle_kits: PackedStringArray = PackedStringArray(["prop_car", "prop_barrier", "prop_works"])
@export var grid_clear: float = 3.2               ## metres from a rival waiting on a race grid: that lane is closed for now
@export_group("Driving")
@export var pace_range: Vector2 = Vector2(0.85, 1.1)   ## each driver's share of the speed limit
@export var corner_accel: float = 3.2             ## m/s² of sideways pull drivers accept in a curve
@export var turn_speed_kmh: float = 24.0          ## turning at a junction
@export var turn_angle_deg: float = 35.0          ## a junction turn sharper than this slows to turn_speed
@export var junction_cut: float = 6.5             ## metres of each lane end replaced by the curve through a junction
@export var junction_cut_right: float = 4.0       ## the same for right turns (tighter, to miss the corner)
@export var look_ahead: Vector2 = Vector2(3.5, 0.35)   ## steering aims this many metres + seconds of travel ahead
@export var accel: float = 2.4                    ## m/s² (cars far away)
@export var comfort_decel: float = 3.0
@export var hard_decel: float = 8.0
@export var follow_gap: float = 4.0               ## metres nose to tail, stopped
@export var follow_time: float = 1.3              ## seconds of gap at speed
@export var car_half_size: Vector2 = Vector2(0.95, 2.3)   ## half width, half length of a car (player, rivals, lanes)
@export var side_margin: float = 0.45             ## metres of air it wants beside something it passes
@export var oncoming_margin: float = 0.15         ## and beside a car coming the other way (they squeeze past)
@export var person_half_width: float = 1.7
@export var pass_wait: float = 4.0                ## seconds behind the player's stopped car before going around
@export var pass_clear_seconds: float = 3.5       ## the other lane must be free for this long at road speed (both ways)
@export var pass_speed_kmh: float = 22.0
@export var obstacle_margin: float = 0.3          ## metres of air beside a parked car or a cone
@export var give_up_seconds: float = 25.0         ## held up this long out of sight: it leaves (back to the pool)
@export var give_up_far: float = 160.0            ## or this far away, even in view (a few pixels)
@export var standoff_seconds: float = 3.0         ## two cars each waiting for the other this long: one goes
@export var standoff_ignore_seconds: float = 4.0  ## and drives on for this long as if the other were not there
@export var brain_hz: float = 20.0                ## how often speeds are worked out (steering runs every step)
@export var full_brain_radius: float = 140.0      ## farther away they think 4 times less often
@export var stride_radii: Vector2 = Vector2(110, 230)   ## beyond these they move every 2nd / 4th physics step
@export var shadow_radius: float = 70.0
@export var cover_radius: float = 45.0            ## farther than this, a car behind a house is not drawn
@export_group("Junctions")
@export var yield_distance: float = 28.0          ## metres before a junction it looks at the other cars (more when fast)
@export var look_seconds: float = 5.0             ## a car this many seconds from a junction is seen by the others there
@export var stop_line: float = 8.5                ## where it waits, metres before the junction's middle
@export var commit_distance: float = 6.0          ## closer than this it goes on (and others wait for it)
@export var major_gap_seconds: float = 2.5        ## gap a car on a smaller road wants before it goes
@export var max_wait: float = 7.0                 ## waiting longer than this, it goes anyway

var net := TrafficNetwork.new()
var cars: Array[TrafficCar] = []
var paused: bool = false
var stats: Dictionary = {"spawned": 0, "released": 0, "recovered": 0, "to_physics": 0, "to_rail": 0, "standoffs": 0, "usec": 0, "think": 0, "drive": 0, "ticks": 0}

var _player: CarController
var _people: NpcManager
var _rng := RandomNumberGenerator.new()
var _check: float = 0.0
var _brain: float = 0.0
var _last_pos := Vector3.INF
var _share: float = 1.0                           # of the usual cars (thin_out)
var _kept_out: Dictionary = {}                    # name -> spots no car drives by for now (keep_out)
var _arriving: float = 3.0                        # seconds left (start, fast travel) in which cars may appear in plain view
var _age: float = 0.0
var _obstacles: Array = []                        # [position, velocity, heading, half width, TrafficCar or null, half length]
var _at_node: Dictionary = {}                     # junction -> cars coming to it (this brain step)
var _limit: int = 32
var _physics_limit: int = 7
var _step: int = 0
var _brain_step: int = 0
var _town: float = 0.0                            # 0 out in the country, 1 in the middle of a town


func _ready() -> void:
	_player = get_node_or_null(car_path) as CarController
	_people = get_node_or_null(people_path) as NpcManager
	_rng.randomize()
	add_to_group(&"quality")
	add_to_group(&"traffic")
	apply_quality(int(SaveManager.setting("graphics", 1)))
	net.lane_offset = lane_offsets
	net.speed_limit = speed_limits_kmh
	net.spawn_spacing = spawn_spacing
	net.car_half = car_half_size
	net.one_way_kinds = one_way_kinds
	net.obstacle_margin = obstacle_margin
	net.closure_clear = grid_clear
	if not net.load_json(ROADS, world_info.get("models", []), world_info.get("props", []), obstacle_kits):
		set_physics_process(false)
		return
	_build_pool()
	if Engine.has_singleton("RaceManager") or get_node_or_null("/root/RaceManager"):
		var rm := get_node("/root/RaceManager")
		rm.race_started.connect(func(_id: String) -> void: set_paused(true))
		rm.race_ended.connect(func(_id: String) -> void: set_paused(false))
		if rm.is_racing():
			paused = true


func apply_quality(q: int) -> void:
	_limit = quality_cars[clampi(q, 0, quality_cars.size() - 1)]
	_physics_limit = quality_physics[clampi(q, 0, quality_physics.size() - 1)]


## Stops the traffic (all cars back to the pool) or lets it start again.
func set_paused(on: bool) -> void:
	paused = on
	if on:
		for c in cars:
			if c.active:
				_release(c)
	else:
		_age = 0.0


func active_count() -> int:
	return cars.filter(func(c: TrafficCar) -> bool: return c.active).size()


func physics_count() -> int:
	return cars.filter(func(c: TrafficCar) -> bool: return c.active and c.physics).size()


func _build_pool() -> void:
	var specs: Array[Dictionary] = CarCatalog.of_rarity("common").filter(
			func(c: Dictionary) -> bool: return not skip_bodies.has(String(c.get("body", ""))) and c["id"] != "tecolote_taxi")
	if specs.is_empty():
		return
	specs.shuffle()
	specs = specs.slice(0, mini(models, specs.size()))
	var own := {}
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(OWN))
	if raw is Array:
		for e: Dictionary in raw:
			if ResourceLoader.exists(String(e["scene"])):
				own[String(e["role"])] = e
	var scene: PackedScene = load("res://scenes/vehicles/car.tscn")
	var common := 0
	for i in quality_cars[quality_cars.size() - 1]:
		# spread out, so that the first cars of the pool already have some of each
		var role := "taxi" if i % 7 == 3 else ("bus" if i % 12 == 5 else ("truck" if i % 12 == 8 else "car"))
		if own.has(role):
			_make_car(i, role, own[role], scene)
		else:
			_make_car(i, "car", specs[common % specs.size()], scene)
			common += 1


func _make_car(i: int, role: String, spec: Dictionary, scene: PackedScene) -> void:
	var car: CarController = scene.instantiate()
	car.name = "Traffic%d" % i
	CarTuning.get_default().apply(car, spec)
	car.player_controlled = false
	add_child(car)
	var c := TrafficCar.new()
	c.id = i
	c.role = role
	c.car = car
	c.net = net
	c.half = Vector2(maxf(float(spec.get("width", 1.9)) * 0.5, car_half_size.x - 0.1), float(spec.get("length", 4.6)) * 0.5)
	var extra := maxf(c.half.y - car_half_size.y, 0.0)
	c.cut = junction_cut + extra
	c.cut_right = junction_cut_right + extra
	if role == "bus" or role == "truck":
		c.avoid_kinds = big_avoids
	c.look_ahead = look_ahead
	c.back_after = back_off_after
	c.back_seconds = back_off_seconds
	c.corner_accel = corner_accel * (0.7 if extra > 0.6 else 1.0)
	c.turn_speed = turn_speed_kmh / 3.6 * (0.75 if extra > 0.6 else 1.0)
	c.turn_angle = deg_to_rad(turn_angle_deg)
	# the origin's height over the road at rest: wheel hub at mount - rest + sag, road one radius below
	c.ride = car.rest_length + car.wheel_radius - car.mount_height - car.car_mass * 9.81 * 0.25 / car.spring_stiffness
	c.colors = PackedColorArray([Color(String(spec.get("color", "#cccccc")))])
	if spec.has("colors"):
		c.colors = PackedColorArray(Array(spec["colors"]).map(func(h: String) -> Color: return Color(h)))
	if role == "taxi":
		_taxi(c, spec)
	c.model = car.get_node_or_null("Body") as Node3D
	for m: Node in car.find_children("*", "GeometryInstance3D", true, false):
		if (m as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			c.meshes.append(m)
	cars.append(c)
	_park(c)


## A taxi always wears the same two colours, and a lit sign on its roof.
func _taxi(c: TrafficCar, spec: Dictionary) -> void:
	var look := CarSkins.shader_params(String(spec.get("skin", CarSkins.DEFAULT_SKIN)), c.colors[0])
	look["paint_color2"] = Color(String(spec.get("color2", "#ffffff")))
	c.car.repaint(look)
	var model := c.car.get_node_or_null("Body") as CarModel
	var sign_mesh := KitMaterials.mesh("taxi_sign")
	if model == null or sign_mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = "TaxiSign"
	mi.mesh = sign_mesh
	mi.position = Vector3(0.0, float(spec.get("height", 1.4)) - 0.01, 0.25)
	mi.visibility_range_end = 160.0
	model.add_child(mi)


func _physics_process(delta: float) -> void:
	if paused or _player == null or cars.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var ppos := _player.global_position
	_age += delta
	_arriving -= delta
	_check -= delta
	if _check <= 0.0:
		_check = check_seconds
		var jumped := _last_pos.distance_squared_to(ppos) > 6400.0
		if jumped:
			_age = 0.0                            # a jump (fast travel): the place fills up at once
			_arriving = first_fill_seconds
		_last_pos = ppos
		_update_closures()
		if not jumped:                            # (the camera needs a moment to get there too)
			_spawn_and_release(ppos)
		_assign_physics(ppos)
	_brain -= delta
	if _brain <= 0.0:
		_brain = 1.0 / brain_hz
		var t1 := Time.get_ticks_usec()
		_think()
		stats["think"] = int(stats["think"]) + Time.get_ticks_usec() - t1
	_step += 1
	for c in cars:
		if not c.active:
			continue
		if c.physics:
			var t2 := Time.get_ticks_usec()
			c.drive(delta)
			stats["drive"] = int(stats["drive"]) + Time.get_ticks_usec() - t2
		else:
			c.debt += delta
			if (_step + c.id) % c.stride != 0:
				continue
			c.move_rail(c.debt, accel, hard_decel if c.target < c.v - 3.0 else comfort_decel)
			c.debt = 0.0
		c.extend(_rng)
	stats["usec"] = int(stats["usec"]) + Time.get_ticks_usec() - t0
	stats["ticks"] = int(stats["ticks"]) + 1


# ---------------------------------------------------------------- appear, go away, physics or rail
func _spawn_and_release(ppos: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	var free: Array[TrafficCar] = []
	var out := 0
	var near := lerpf(1.0, town_reach, _town)     # in a town houses hide what is far: everybody drives closer to you
	for c in cars:
		if not c.active:
			free.append(c)
			continue
		var p := c.position()
		var d := _flat(p, ppos)
		if d > despawn_distance * near and (cam == null or d > despawn_distance * near + 150.0 or not cam.is_position_in_frustum(p)):
			_release(c)
			free.append(c)
		else:
			out += 1
	var cands := net.spawn_candidates(ppos, spawn_max * near)
	var spots := cands.size() / (near * near)
	_town = move_toward(_town, smoothstep(town_spots.x, town_spots.y, spots), 1.0 if _age < first_fill_seconds else 0.1)
	var room := roundi(clampi(roundi(spots * lerpf(cars_per_spot.x, cars_per_spot.y, _town)), min_cars, _limit) * _share) - out
	if free.is_empty() or cands.is_empty() or room <= 0:
		return
	var first := _age < first_fill_seconds
	var min_d := first_fill_min if first else spawn_min * near
	var want := mini(room, free.size()) if first else mini(mini(spawns_per_check, room), free.size())
	var tries := want * 6
	var role := _role()
	var look := _player.linear_velocity
	if look.length() < 3.0:
		look = -cam.global_basis.z if cam != null else -_player.global_basis.z
	var ahead := Vector2(look.x, look.z).normalized()
	var cone := cos(deg_to_rad(street_angle_deg))
	var front: Array = cands.filter(func(e: Vector2i) -> bool:
		var at := net.lane_points(e.x)[e.y]
		return ahead.dot(Vector2(at.x - ppos.x, at.z - ppos.z).normalized()) > cone)
	while want > 0 and tries > 0:
		tries -= 1
		var cand := Vector2i(-1, -1)
		var best := -INF
		for k in 7:                                   # the best of a few places
			var from := front if k % 2 == 0 and not front.is_empty() else cands
			var e: Vector2i = from[_rng.randi() % from.size()]
			var pts := net.lane_points(e.x)
			var at := pts[e.y]
			var d := _flat(at, ppos)
			if d < min_d or d > spawn_max * near:
				continue
			var to := Vector2(at.x - ppos.x, at.z - ppos.z) / d
			var score := _rng.randf()
			if ahead.dot(to) > cone:
				var on := pts[mini(e.y + 1, pts.size() - 1)] - pts[maxi(e.y - 1, 0)]
				score += street_bias * (1.0 if ahead.dot(Vector2(on.x, on.z)) < 0.0 else 0.6)
			if score > best and not (d < unseen_within * near and _arriving <= 0.0 and _in_view(cam, at)) and not net.lane_closed(e.x) and _room_at(at):
				best = score
				cand = e
		if cand.x < 0:
			continue
		var pick := _pick(free, net.kind(cand.x), role)
		if pick < 0:
			continue                              # a bus never starts in a narrow street: somewhere else, then
		_activate(free[pick], cand)
		free.remove_at(pick)
		role = _role()
		want -= 1


## The kind of the next car to appear: taxis and buses in town, trucks outside.
func _role() -> String:
	var roll := _rng.randf()
	for key: String in town_mix:
		roll -= lerpf(float(road_mix.get(key, 0.0)), float(town_mix[key]), _town)
		if roll <= 0.0:
			return key
	return "car"


## A free car of that kind for a road of this kind (its place in `free`), a common car if none is left; -1: not here.
func _pick(free: Array[TrafficCar], kind: String, role: String) -> int:
	var best := -1
	var from := _rng.randi() % free.size()
	for i in free.size():
		var k := (from + i) % free.size()
		if free[k].role == role:
			return -1 if free[k].avoid_kinds.has(kind) else k
		if best < 0 and free[k].role == "car":
			best = k
	return best


## No traffic through the circle of `radius` around `at` until this is called again with radius 0 (call_group "traffic").
func keep_out(key: StringName, at: Vector3, radius: float) -> void:
	if radius <= 0.0:
		_kept_out.erase(key)
		return
	var ring := PackedVector3Array()
	var n := maxi(ceili(TAU * radius / (grid_clear * 1.6)), 6)
	for i in n:
		ring.append(at + Vector3(cos(TAU * i / n), 0.0, sin(TAU * i / n)) * radius)
	_kept_out[key] = ring


## Fewer cars for now (a chase needs room): `share` of the usual ones, 1 = back to normal. The extra ones that
## nobody sees leave at once, the others when they are left behind.
func thin_out(share: float) -> void:
	_share = clampf(share, 0.0, 1.0)
	if _share >= 1.0 or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	for c in cars:
		if c.active and _rng.randf() > _share and (cam == null or not cam.is_position_in_frustum(c.position())):
			_release(c)


## Rivals waiting on a race grid fill the road: the traffic takes other streets until they leave.
func _update_closures() -> void:
	var spots := PackedVector3Array()
	for n: Node in get_tree().get_nodes_in_group(&"race_cars"):
		var rc := n as CarController
		if rc != null and rc.is_inside_tree() and rc.linear_velocity.length() < 1.0:
			spots.append(rc.global_position)
	for key: Variant in _kept_out:
		spots.append_array(_kept_out[key])
	if not net.set_closures(spots):
		return
	var cam := get_viewport().get_camera_3d()
	var ppos := _player.global_position
	for c in cars:
		if c.active and not c.avoid_closures(_rng, c.v * c.v / (2.0 * comfort_decel) + stop_line + 6.0):
			# no other way left: one out of sight leaves now instead of queueing behind the grid
			var p := c.position()
			if cam == null or _flat(p, ppos) > give_up_far or not cam.is_position_in_frustum(p):
				_release(c)


## True if the camera sees a car standing at p (in the picture, and no house or hill in between).
func _in_view(cam: Camera3D, p: Vector3) -> bool:
	if cam == null or not cam.is_position_in_frustum(p + Vector3.UP):
		return false
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, p + Vector3.UP * 1.3, 1)
	q.exclude = [_player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _room_at(p: Vector3) -> bool:
	for c in cars:
		if c.active and c.position().distance_to(p) < min_spacing:
			return false
	return true


func _activate(c: TrafficCar, cand: Vector2i) -> void:
	c.reset(cand.x, cand.y, _rng)
	c.pace = _rng.randf_range(pace_range.x, pace_range.y)
	c.v = c.vmax[0] * c.pace * 0.8
	c.target = c.v
	c.active = true
	c.physics = false
	c.debt = 0.0
	c.dist = _flat(net.lane_points(cand.x)[cand.y], _player.global_position)
	_pace_by_distance(c)
	if c.role != "taxi":
		var colour := c.colors[_rng.randi() % c.colors.size()]
		if c.role == "car" and _rng.randf() > own_colour_share and not paint_colors.is_empty():
			colour = paint_colors[_rng.randi() % paint_colors.size()]
		c.car.repaint(CarSkins.shader_params(CarSkins.DEFAULT_SKIN if c.role != "car" or _rng.randf() < 0.7 else "blanco_nieve", colour))
	c.car.global_transform = c.ground_transform()
	c.car.reset_physics_interpolation()
	c.car.visible = true
	c.set_covered(false)
	stats["spawned"] = int(stats["spawned"]) + 1


## Far cars move and think less often, and cast no shadow.
func _pace_by_distance(c: TrafficCar) -> void:
	c.stride = 1 if c.dist < stride_radii.x else (2 if c.dist < stride_radii.y else 4)
	c.every = 1 if c.dist < full_brain_radius else 4
	c.set_shadow(c.dist < (shadow_radius + 10.0 if c.shadow else shadow_radius))


func _release(c: TrafficCar) -> void:
	c.active = false
	c.physics = false
	_park(c)
	stats["released"] = int(stats["released"]) + 1


func _park(c: TrafficCar) -> void:
	c.car.set_ai_input(0.0, 0.0, 0.0)
	c.car.process_mode = Node.PROCESS_MODE_DISABLED     # out of the physics world, nothing runs
	c.car.visible = false


func _assign_physics(ppos: Vector3) -> void:
	var near: Array = []
	for c in cars:
		if c.active:
			c.dist = _flat(c.position(), ppos)
			_pace_by_distance(c)
			near.append([c.dist, c])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var n := 0
	var cam := get_viewport().get_camera_3d()
	for e: Array in near:
		var d: float = e[0]
		var c: TrafficCar = e[1]
		var want := n < _physics_limit and d < (rail_radius if c.physics else physics_radius)
		if want:
			n += 1
		if want and not c.physics:
			_to_physics(c)
		elif not want and c.physics:
			_to_rail(c)
		elif c.physics:
			var lost := c.stuck > recover_seconds or (c.off_path > 7.0 and c.car.linear_velocity.length() < 3.0)
			if lost and (cam == null or not cam.is_position_in_frustum(c.car.global_position)):
				c.car.place(_on_ground(c))
				c.stuck = 0.0
				c.backing = 0.0
				stats["recovered"] = int(stats["recovered"]) + 1
		c.held = c.held + check_seconds if c.v < 0.5 else 0.0
		if c.held > give_up_seconds and (cam == null or d > give_up_far or not cam.is_position_in_frustum(c.position())):
			_release(c)                               # waited forever (a jam around the player's car): gone


## Where the car stands on its line, at the height of the real road surface there.
func _on_ground(c: TrafficCar) -> Transform3D:
	var t := c.ground_transform()
	var q := PhysicsRayQueryParameters3D.create(t.origin + Vector3.UP * 2.0, t.origin + Vector3.DOWN * 4.0, 1)
	q.exclude = [_player.get_rid(), c.car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		t.origin.y = float(hit["position"].y) + c.ride + 0.05
	return t


func _to_physics(c: TrafficCar) -> void:
	var t := _on_ground(c)
	c.car.process_mode = Node.PROCESS_MODE_INHERIT
	c.car.input_locked = false
	c.car.place(t)
	c.car.linear_velocity = c.forward_at(c.s) * c.v
	c.physics = true
	c.stuck = 0.0
	c.pinned = 0.0
	c.backing = 0.0
	stats["to_physics"] = int(stats["to_physics"]) + 1


func _to_rail(c: TrafficCar) -> void:
	var up := c.car.global_basis.y.y
	if c.off_path < 1.5 and up > 0.9:
		c.ride = clampf(c.car.global_position.y - c.at(c.s).y, 0.2, 1.4)
	c.v = clampf(c.v, 0.0, 40.0)
	c.physics = false
	_park(c)
	c.car.visible = true
	c.car.global_transform = c.ground_transform()
	c.car.reset_physics_interpolation()
	stats["to_rail"] = int(stats["to_rail"]) + 1


# ---------------------------------------------------------------- the speed each car wants
func _think() -> void:
	_obstacles.clear()
	_brain_step += 1
	_look_behind_houses()
	_obstacles.append([_player.global_position, _player.linear_velocity, -_player.global_basis.z, car_half_size.x, null, car_half_size.y])
	for n: Node in get_tree().get_nodes_in_group(&"race_cars"):          # rivals waiting at a race start
		var rc := n as CarController
		if rc != null and rc.is_inside_tree():
			_obstacles.append([rc.global_position, rc.linear_velocity, -rc.global_basis.z, car_half_size.x, null, car_half_size.y])
	_at_node.clear()
	for c in cars:
		if not c.active:
			continue
		var vel := c.car.linear_velocity if c.physics else c.forward_at(c.s) * c.v
		var heading := -c.car.global_basis.z if c.physics else c.forward_at(c.s)
		_obstacles.append([c.position(), vel, heading, c.half.x, c, c.half.y])
		var seen := maxf(yield_distance, c.v * look_seconds)
		for m: Dictionary in c.markers:
			var d := float(m["s"]) - c.s
			if d > seen:
				break
			if d < -12.0:
				continue
			var node: int = m["node"]
			if not _at_node.has(node):
				_at_node[node] = []
			_at_node[node].append({"car": c, "d": d, "eta": d / maxf(c.v, 2.0), "rank": m["rank"], "road": m["road"], "lane": m["lane"]})
	for c in cars:
		if not c.active or (_brain_step + c.id) % c.every != 0:
			continue
		var vt := c.speed_ahead(comfort_decel, INF)
		c.why = "road"
		var fv := _follow(c)
		if fv < vt:
			vt = fv
		var jv := _junction(c)
		if jv < vt:
			vt = jv
			c.why = "junction"
			c.waits_for = null
		c.target = vt
	_end_standoffs()


## Which cars are behind a house or a hill, seen from the camera (rays to the nose, the tail and the roof).
func _look_behind_houses() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var space := get_world_3d().direct_space_state
	for c in cars:
		if not c.active or (_brain_step + c.id) % 2 != 0:
			continue
		var p := c.position() + Vector3.UP * 0.5
		if eye.distance_squared_to(p) < cover_radius * cover_radius:
			c.set_covered(false)
			continue
		var f := (-c.car.global_basis.z if c.physics else c.forward_at(c.s)) * (c.half.y + 0.6)
		c.set_covered(NpcManager.is_covered(cam, space, [p + f, p - f, p + Vector3.UP]))


## Two cars stopped, each waiting for the other (meeting head-on in a narrow street, two noses in a
## junction): after `standoff_seconds` the one with the lower id goes on as if the other were not there.
func _end_standoffs() -> void:
	for c in cars:
		if not c.active:
			continue
		if c.ignore_left > 0.0:
			c.ignore_left -= 1.0 / brain_hz
			if c.ignore_left <= 0.0:
				c.ignore = null
		var o := c.waits_for
		if o == null or not o.active or o.waits_for != c or c.v > 0.5 or o.v > 0.5:
			c.standoff = 0.0
			continue
		c.standoff += 1.0 / brain_hz
		if c.standoff > standoff_seconds and c.id < o.id:
			c.ignore = o
			c.ignore_left = standoff_ignore_seconds
			c.standoff = 0.0
			stats["standoffs"] = int(stats["standoffs"]) + 1


## The speed that keeps a safe gap to whatever is on its line ahead (cars, the player, people).
func _follow(c: TrafficCar) -> float:
	var me := c.position()
	var f := c.forward_at(c.s)
	var reach := 14.0 + c.v * 3.0
	var best := INF
	var block := {}                               # the nearest thing standing in its lane: what to go around
	c.waits_for = null
	var reach2 := (reach + 4.0) * (reach + 4.0)
	for o: Array in _obstacles:
		if me.distance_squared_to(o[0]) > reach2 or o[4] == c or (o[4] != null and o[4] == c.ignore):
			continue
		# its footprint seen along this car's way: a car across the lane is wider and shorter
		var h: Vector3 = o[2]
		var cos_a := absf(h.dot(f))
		var sin_a := sqrt(maxf(1.0 - cos_a * cos_a, 0.0))
		var half_w: float = float(o[3]) * cos_a + float(o[5]) * sin_a
		var half_l: float = float(o[5]) * cos_a + float(o[3]) * sin_a
		var oncoming := h.dot(f) < -0.5
		var need := c.half.x + half_w + (oncoming_margin if oncoming else side_margin)
		var sp := _gap_speed(c, me, f, o[0], o[1], need, c.half.y + half_l, reach)
		if oncoming and sp < INF:
			# meeting in a narrow spot: the one that is not in it yet waits before it; the one in it goes on
			var narrow := c.narrow_ahead((o[0] - me).dot(f))
			if narrow == 0.0:
				sp = INF if (o[0] - me).dot(f) > c.half.y * 2.0 + follow_gap else sp
			elif narrow < INF:
				sp = sqrt(2.0 * comfort_decel * maxf(narrow - c.half.y - 1.0, 0.0))
		if sp < best:
			best = sp
			c.why = "car %s" % (o[4].car.name if o[4] != null else "player/rival")
			c.waits_for = o[4]
		if o[4] == null and sp < 2.0 and (o[1] as Vector3).length() < 1.0:
			_note_block(c, block, o[0], me, f, need, half_l, true)
	for oi: int in net.obstacles_near(me, reach):
		var o: Array = net.obstacles[oi]
		var opos: Vector3 = o[0]
		var size := TrafficNetwork.across(o, c.forward_at(c.s + (opos - me).dot(f)))
		# the lanes already bend around them: this only stops it for one really in the way
		var need := car_half_size.x + size.x - 0.1
		var sp := _gap_speed(c, me, f, opos, Vector3.ZERO, need, c.half.y + size.y, reach)
		if sp < best:
			best = sp
			c.why = "obstacle %d" % oi
			c.waits_for = null
	if c.physics and _people != null:
		for p: Vector3 in _people.people_near(me, reach):
			var pv := _gap_speed(c, me, f, p, Vector3.ZERO, person_half_width, c.half.y + 0.4, reach)
			if pv < best:
				best = pv
				c.why = "person"
				c.waits_for = null
	_go_around(c, block)
	if c.shift_target != 0.0 and pass_speed_kmh / 3.6 < best:
		best = pass_speed_kmh / 3.6
		c.why = "passing"
		c.waits_for = null
	return best


func _note_block(c: TrafficCar, block: Dictionary, pos: Vector3, me: Vector3, f: Vector3, need: float, half_l: float, wait_first: bool) -> void:
	var ahead := (pos - me).dot(f)
	if not block.is_empty() and float(block["ahead"]) <= ahead:
		return
	var lp := c.at(c.s + ahead)
	block["ahead"] = ahead
	block["far"] = ahead + half_l
	block["side"] = (pos - lp).dot(c.right_at(c.s + ahead))
	block["need"] = need
	block["wait"] = wait_first


## True if pos is within half_width of the line (moved over by shift) at its distance ahead.
func _on_line(c: TrafficCar, me: Vector3, f: Vector3, pos: Vector3, half_width: float, shift: float) -> bool:
	var ahead := (pos - me).dot(f)
	var lp := c.at(c.s + ahead) + c.right_at(c.s + ahead) * shift
	return absf(pos.y - lp.y) < 4.0 and Vector2(pos.x - lp.x, pos.z - lp.z).length() < half_width


## Something stands in its lane (a parked car, road works, or the player's car stopped there for
## `pass_wait` seconds): if there is room beside it and nothing in the way over there (nothing coming
## the other way for `pass_clear_seconds`), it moves over to go around it, and back once past.
func _go_around(c: TrafficCar, block: Dictionary) -> void:
	if c.shift_target != 0.0:
		if c.s > c.pass_end:
			c.shift_target = 0.0
		return
	if block.is_empty():
		c.blocked = 0.0
		return
	if block["wait"]:
		if c.v > 1.0:
			c.blocked = 0.0
			return
		c.blocked += c.every / brain_hz
		if c.blocked < pass_wait:
			return
	var side: float = block["side"]
	var shift: float = side - float(block["need"]) if side >= 0.0 else side + float(block["need"])
	var at_d: float = c.s + float(block["ahead"])
	if absf(shift) > c.room_at(at_d, shift) - maxf(c.half.x - car_half_size.x, 0.0):
		return                                    # no room beside it: it waits
	var me := c.position()
	var f := c.forward_at(c.s)
	var zone: float = float(block["far"]) + c.half.y + 4.0
	var clear := maxf(c.vmax[c.index_at(c.s)] * 2.0 * pass_clear_seconds, zone + 10.0)
	for o: Array in _obstacles:
		if o[4] == c:
			continue
		var pos: Vector3 = o[0]
		var ahead := (pos - me).dot(f)
		var moving := (o[1] as Vector3).length() > 0.5
		if ahead < -6.0 or ahead > (clear if moving else zone):
			continue
		if _on_line(c, me, f, pos, c.half.x + float(o[3]) + side_margin + 0.6, shift):
			return                                # something over there: not yet
	for oi: int in net.obstacles_near(me, zone):
		var o: Array = net.obstacles[oi]
		var opos: Vector3 = o[0]
		var ahead := (opos - me).dot(f)
		if ahead < 0.0 or ahead > zone:
			continue
		if _on_line(c, me, f, opos, c.half.x + TrafficNetwork.across(o, f).x + obstacle_margin, shift):
			return                                # parked cars on that side too: no way through here
	c.shift_target = shift
	c.pass_end = c.s + float(block["far"]) + c.half.y + 2.0
	c.blocked = 0.0


## pos, vel: the thing ahead; half_width: how far from the line it is still in the way; length: centre to
## centre distance at which the two touch.
func _gap_speed(c: TrafficCar, me: Vector3, f: Vector3, pos: Vector3, vel: Vector3, half_width: float, length: float, reach: float) -> float:
	var ahead := (pos - me).dot(f)
	if ahead < 0.5 or ahead > reach:
		return INF
	var lp := c.at(c.s + ahead) + c.right_at(c.s + ahead) * c.shift_target
	if absf(pos.y - lp.y) > 4.0:
		return INF                                # on a bridge above or a road below
	if Vector2(pos.x - lp.x, pos.z - lp.z).length() > half_width:
		return INF
	var gap := ahead - length
	var ov := maxf(vel.dot(f), 0.0)
	var allowed := maxf(ov + (gap - follow_gap - c.v * follow_time) * 0.5, 0.0)
	if gap < follow_gap:
		allowed = minf(allowed, ov * 0.5)
	return allowed


## Taking turns at the next junction: INF if it may go, else the speed that stops it at the line.
func _junction(c: TrafficCar) -> float:
	var line := stop_line + maxf(c.half.y - car_half_size.y, 0.0)          # a long one stops earlier
	var reach := maxf(yield_distance, c.v * c.v / (2.0 * comfort_decel) + line + 4.0)
	for m: Dictionary in c.markers:
		var d := float(m["s"]) - c.s
		if d > reach:
			break
		if d < commit_distance or int(m["node"]) == c.forced_node:
			continue
		var mine := d / maxf(c.v, 2.0)
		for e: Dictionary in _at_node.get(int(m["node"]), []):
			if e["car"] == c or int(e["lane"]) == int(m["lane"]):
				continue
			if int(e["road"]) >= 0 and int(e["road"]) == int(m["road"]):
				continue                          # both go straight on along the same road
			var other: TrafficCar = e["car"]
			var give := false
			if float(e["d"]) < commit_distance:
				give = other.v > 0.8                  # in the junction and moving (one stopped there is just in the way)
			elif int(e["rank"]) > int(m["rank"]):
				give = float(e["eta"]) < mine + major_gap_seconds
			elif int(e["rank"]) == int(m["rank"]):
				give = float(e["eta"]) < mine or (is_equal_approx(float(e["eta"]), mine) and other.id < c.id)
			if give:
				if c.v < 0.5:
					c.wait += c.every / brain_hz
					if c.wait > max_wait:
						c.forced_node = int(m["node"])
						c.wait = 0.0
						return INF
				return sqrt(2.0 * comfort_decel * maxf(d - line, 0.0))
		break
	c.wait = 0.0
	return INF


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
