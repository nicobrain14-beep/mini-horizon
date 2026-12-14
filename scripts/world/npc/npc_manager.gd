class_name NpcManager
extends Node3D
## People in the towns: a fixed pool of persons (never created or freed while playing) placed on the
## sidewalks around the car, mostly where it is heading, so the street the player looks at has people on it:
## nearer than `spawn_in_view` only where the camera cannot see the spot (off screen or behind a wall), farther
## in plain view while fading in. People left out of sight behind the car go back to the pool and come out
## ahead again; beyond `despawn_distance` everyone does. At most `max_people` at a time (the Mac's budget); the
## far ones animate every 2nd or 3rd frame, and their feet follow the ground (a ray every `ground_ray_seconds`).
## Random events keep the streets alive: friends stop to talk, someone takes a call, waters the plants, fixes
## something, nods to a neighbour, a kid runs; people step aside from a slow car that comes at them (a fast
## one can catch them: they fly as rag dolls and get up again) and cheer when it drifts past.

@export var car_path: NodePath
@export_group("Crowd")
@export var max_people: int = 28                                  ## in the pool; about 8 of them in view at a time, 20 at most (CLAUDE.md: 10-20)
@export var spawn_min: float = 16.0                               ## nearest a person appears where the camera cannot see
@export var spawn_in_view: float = 55.0                           ## nearest a person appears in plain view (fading in)
@export var spawn_max: float = 85.0
@export var despawn_distance: float = 130.0
@export var despawn_behind: float = 40.0                          ## out of sight behind the car this far: back to the pool, to appear ahead
@export var ahead_bias: float = 2.0                               ## how strongly people are put where the car is heading
@export var fade_seconds: float = 0.7                             ## a person appearing fades in over this
@export var spawn_per_check: int = 3
@export var spread_tries: int = 10                                 ## candidates compared for each person put out
@export var check_seconds: float = 0.4
@export_group("Cost")
@export var anim_full_distance: float = 35.0                      ## nearer than this: animation every frame
@export var anim_half_distance: float = 75.0                      ## nearer: every 2nd frame; farther: every 3rd
@export var ground_ray_seconds: float = 0.12                      ## how often each person looks for the ground under their feet
@export_group("Events")
@export var event_seconds: Vector2 = Vector2(2.5, 6.0)            ## time between random events
@export var dodge_look_ahead: float = 1.8                        ## seconds of car travel people watch for
@export var dodge_half_width: float = 2.6                        ## metres either side of the car's path
@export var dodge_chance_fast: float = 0.35                      ## chance to get away from a car over 50 km/h
@export var cheer_drift_angle: float = 18.0                      ## degrees of slide that counts as a drift
@export_group("Running")
@export var dodge_run_speed: float = 3.0                         ## m/s running out of a car's way (Sprint clip)
@export var dodge_distance: float = 3.5                          ## metres to the side they get away
@export var dodge_wall_gap: float = 0.45                         ## they stop this far before a wall, a post or a parked car
@export var hurry_jog_speed: float = 2.2                         ## m/s finishing a crossing at a jog
@export var kid_run_speed: Vector2 = Vector2(2.2, 3.2)           ## m/s of someone running down the block (jog..sprint)
@export var kid_run_seconds: Vector2 = Vector2(3.0, 7.0)
@export_group("Smarter people")
@export var look_before_crossing: float = 4.0                    ## seconds: a car that reaches the crossing sooner makes them wait
@export var pass_distance: float = 2.2                           ## people walking at each other step aside within this
@export var witness_radius: float = 18.0                         ## people this close stop and look when someone is hit
@export var curious_radius: float = 9.0                          ## a slow car this close gets looked at

const LIBRARY := "res://assets/models/characters/npc_animations.res"
const CATALOG := "res://assets/models/characters/npc_catalog.json"
const CELL := 50.0
const GROUND_LAYER: int = 1 << 4                                  ## physics layer 5: what people stand on (ground, roads, sidewalks)

var walkways: Array[PackedVector3Array] = []
var _cells: Dictionary = {}                                       # Vector2i -> Array[Vector2i(walk, point)]
var _ends: Dictionary = {}                                        # Vector2i (20 m) -> Array[Vector2i(walk, end index)]
var _pool: Array[Npc] = []
var _active: Array[Npc] = []
var _car: RigidBody3D
var _check: float = 0.0
var _event: float = 3.0
var _rng := RandomNumberGenerator.new()
var _pools: Dictionary = {}                                       # what people do, by kind of moment
var _closed: Dictionary = {}                                      # Vector2i(walk, end index) -> true: a way cut by something in the way
var _frame: int = 0


func setup(walkway_data: Array, walkway_ends: Array = []) -> void:
	_rng.seed = 7
	for wi in walkway_data.size():
		var w: Array = walkway_data[wi]
		var pts := PackedVector3Array()
		for p: Array in w:
			pts.append(Vector3(p[0], p[1], p[2]))
		if pts.size() < 3:
			continue
		var id := walkways.size()
		var open: Array = walkway_ends[wi] if wi < walkway_ends.size() else [1, 1]
		walkways.append(pts)
		for i in pts.size():
			var c := Vector2i(floori(pts[i].x / CELL), floori(pts[i].z / CELL))
			if not _cells.has(c):
				_cells[c] = []
			(_cells[c] as Array).append(Vector2i(id, i))
		for k in 2:
			var e := 0 if k == 0 else pts.size() - 1
			if int(open[k]) == 0:
				_closed[Vector2i(id, e)] = true                      # cut by something in the way: nobody crosses from or to it
				continue
			var c2 := Vector2i(floori(pts[e].x / 20.0), floori(pts[e].z / 20.0))
			if not _ends.has(c2):
				_ends[c2] = []
			(_ends[c2] as Array).append(Vector2i(id, e))
	var lib: AnimationLibrary = load(LIBRARY)
	_load_catalog()
	for i in max_people:
		var npc := Npc.new()
		npc.name = "Person%d" % i
		add_child(npc)
		npc.setup(i, lib, 1000 + i * 17)
		npc.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL   # advanced here, less often when far
		npc.snap_ground = true
		npc.knocked_down.connect(_on_knocked_down)
		npc.visible = false
		_pool.append(npc)
	_car = get_node_or_null(car_path) as RigidBody3D


func _load_catalog() -> void:
	var cat: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG)) if FileAccess.file_exists(CATALOG) else null
	if not cat is Dictionary:
		return
	var names := func(key: String, keep: Callable = func(_c: Dictionary) -> bool: return true) -> Array:
		var out := []
		for c: Dictionary in cat.get(key, []):
			if keep.call(c):
				out.append(c["name"])
		return out
	_pools["stand"] = (cat.get("ual_stand", []) as Array) + names.call("wait") + names.call("chore") + names.call("talk")
	_pools["talk"] = names.call("talk")
	_pools["together"] = names.call("together", func(c: Dictionary) -> bool: return c["length"] < 6.0)
	_pools["dance"] = names.call("dance")
	_pools["play"] = names.call("play")
	var walks := []
	for c: Dictionary in (cat.get("walk_style", []) as Array) + (cat.get("walk", []) as Array):
		if c["speed"] > 0.6 and c["speed"] < 2.2:
			walks.append([c["name"], c["speed"]])
	_pools["walk"] = walks
	Npc.catalog = {"talk_names": _pools["talk"]}


func _pick(pool: String, fallback: String = "Idle") -> String:
	var p: Array = _pools.get(pool, [])
	return p[_rng.randi() % p.size()] if not p.is_empty() else fallback


func _process(delta: float) -> void:
	if _car == null:
		return
	var car_pos := _car.global_position
	var cam := get_viewport().get_camera_3d()
	_check -= delta
	if _check <= 0.0:
		_check = check_seconds
		_despawn_far(car_pos, cam)
		_spawn_near(car_pos, cam)
	_keep_apart()
	var vel := _car.linear_velocity
	var spd := Vector2(vel.x, vel.z).length()
	var fwd := -_car.global_basis.z
	var slide := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(vel.x, vel.z))) if spd > 3.0 else 0.0
	_frame += 1
	var space := get_world_3d().direct_space_state
	var eye := cam.global_position if cam != null else car_pos
	for k in _active.size():
		var npc := _active[k]
		_watch_car(npc, car_pos, vel, spd, absf(slide))
		if npc.tick(delta):
			_at_sidewalk_end(npc)
		if npc.fade < 1.0:
			npc.set_fade(minf(npc.fade + delta / fade_seconds, 1.0))
		# the feet on the ground: a short ray down now and then (the ground, roads and sidewalks only)
		npc.ray_t -= delta
		if npc.ray_t <= 0.0 and npc.state != Npc.State.RAGDOLL:
			npc.ray_t = ground_ray_seconds
			var p := npc.global_position
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.2, p + Vector3.DOWN * 3.0, GROUND_LAYER)
			var hit := space.intersect_ray(q)
			if hit:
				npc.ground_y = hit["position"].y
		# the animation: every frame near the camera, every 2nd or 3rd frame farther away
		npc.anim_acc += delta
		var d2 := npc.global_position.distance_squared_to(eye)
		var every := 1 if d2 < anim_full_distance * anim_full_distance else (2 if d2 < anim_half_distance * anim_half_distance else 3)
		if (_frame + k) % every == 0 or npc.state == Npc.State.RAGDOLL:
			npc.anim.advance(npc.anim_acc)
			npc.anim_acc = 0.0
	_event -= delta
	if _event <= 0.0:
		_event = _rng.randf_range(event_seconds.x, event_seconds.y)
		_random_event()


# ---------------------------------------------------------------- crowd
## Where the car is heading (its travel when moving, else where the camera looks), flat.
func _heading(cam: Camera3D) -> Vector3:
	var v := _car.linear_velocity
	v.y = 0.0
	if v.length() > 3.0:
		return v.normalized()
	var f := -cam.global_basis.z if cam != null else -_car.global_basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


## True if the camera can see a person standing at p (in the picture and not behind a wall).
func _seen_from(cam: Camera3D, p: Vector3) -> bool:
	if cam == null:
		return false
	var chest := p + Vector3.UP * 1.2
	if not cam.is_position_in_frustum(chest) and not cam.is_position_in_frustum(p + Vector3.UP * 0.1):
		return false
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, chest, 1)
	q.exclude = [_car.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _spawn_near(car_pos: Vector3, cam: Camera3D) -> void:
	if _pool.is_empty():
		return
	var cx := floori(car_pos.x / CELL)
	var cz := floori(car_pos.z / CELL)
	var r := int(ceil(spawn_max / CELL))
	var candidates: Array[Vector2i] = []
	for i in range(-r, r + 1):
		for j in range(-r, r + 1):
			for wp: Vector2i in _cells.get(Vector2i(cx + i, cz + j), []):
				var d := walkways[wp.x][wp.y].distance_to(car_pos)
				if d > spawn_min and d < spawn_max:
					candidates.append(wp)
	if candidates.is_empty():
		return
	var heading := _heading(cam)
	for k in mini(spawn_per_check, _pool.size()):                     # a few per check: no crowds popping in
		var wp := _pick_spot(candidates, car_pos, heading, cam)
		if wp.x < 0:
			return
		var npc: Npc = _pool.pop_back()
		npc.visible = true
		npc.set_fade(0.0)
		npc.anim_acc = 0.0
		npc.ray_t = _rng.randf() * ground_ray_seconds                 # spread the rays over the frames
		npc.walk_on(walkways[wp.x], wp.x, wp.y, 1 if _rng.randf() < 0.5 else -1)
		_active.append(npc)
		if _rng.randf() < 0.25:                                       # some arrive already doing something
			npc.do_clip(_pick("stand"), _rng.randf_range(4.0, 12.0))


## Of a few random sidewalk points, the best place to put someone: ahead of the car rather than behind it, away
## from the people already out (they spread along the street instead of bunching up), and never popping up in
## plain view nearer than `spawn_in_view`. Vector2i(-1, -1) if none of them will do.
func _pick_spot(candidates: Array[Vector2i], car_pos: Vector3, heading: Vector3, cam: Camera3D) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_s := -INF
	var eye := cam.global_position if cam != null else car_pos
	for t in spread_tries:
		var wp: Vector2i = candidates[_rng.randi() % candidates.size()]
		var p: Vector3 = walkways[wp.x][wp.y]
		var near := INF
		for other in _active:
			near = minf(near, other.global_position.distance_squared_to(p))
		if near < 16.0:
			continue                                                  # someone is already right there
		var to := p - car_pos
		to.y = 0.0
		var s := ahead_bias * heading.dot(to.normalized()) + minf(sqrt(near), 30.0) / 30.0 + _rng.randf() * 0.3
		if s <= best_s:
			continue
		if p.distance_to(eye) < spawn_in_view and _seen_from(cam, p):
			continue                                                  # would pop up in front of the player
		best_s = s
		best = wp
	return best


func _despawn_far(car_pos: Vector3, cam: Camera3D) -> void:
	var heading := _heading(cam)
	for i in range(_active.size() - 1, -1, -1):
		var npc := _active[i]
		var p := npc.global_position
		var d := p.distance_to(car_pos)
		var behind := heading.dot(p - car_pos) < 0.0
		var in_picture := cam != null and (cam.is_position_in_frustum(p + Vector3.UP * 1.2) or cam.is_position_in_frustum(p + Vector3.UP * 0.1))
		if d > despawn_distance or (behind and d > despawn_behind and not in_picture):
			npc.visible = false
			npc.partner = null
			npc.reset_physics()
			_active.remove_at(i)
			_pool.append(npc)


## Where the people out on the street within `radius` of p are (traffic stops for them).
func people_near(p: Vector3, radius: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var r2 := radius * radius
	for npc in _active:
		if npc.global_position.distance_squared_to(p) < r2:
			out.append(npc.global_position)
	return out


func _at_sidewalk_end(npc: Npc) -> void:
	# cross the street to the nearest other sidewalk end within 24 m, or turn back (always where the way was cut
	# by something standing on the sidewalk)
	if _closed.has(Vector2i(npc.path_id, npc.next_i)):
		npc.turn_around()
		return
	var here := npc.global_position
	var best: Vector2i = Vector2i(-1, -1)
	var best_d := 24.0
	var c := Vector2i(floori(here.x / 20.0), floori(here.z / 20.0))
	for i in range(-1, 2):
		for j in range(-1, 2):
			for e: Vector2i in _ends.get(c + Vector2i(i, j), []):
				if e.x == npc.path_id:
					continue
				var d := walkways[e.x][e.y].distance_to(here)
				if d < best_d and d > 2.0:
					best_d = d
					best = e
	if best.x >= 0 and _rng.randf() < 0.85:
		var pts := walkways[best.x]
		# look both ways: a car that would reach the crossing soon makes them wait at the curb
		if _car != null and _car_reaches(here, pts[best.y], look_before_crossing):
			npc.wait_at_curb(_car.global_position, _rng.randf_range(1.0, 2.0))
			return
		npc.cross_to(pts[best.y], pts, best.x, best.y, 1 if best.y == 0 else -1)
	else:
		npc.turn_around()


## True if the car, at its speed, gets near the segment a-b (the crossing) within `seconds`.
func _car_reaches(a: Vector3, b: Vector3, seconds: float) -> bool:
	var cp := _car.global_position
	var v := _car.linear_velocity
	v.y = 0.0
	var mid := (a + b) * 0.5
	var d := Vector2(mid.x - cp.x, mid.z - cp.z)
	if d.length() < 9.0:
		return v.length() > 1.5
	if v.length() < 2.0:
		return false
	var closing := Vector2(v.x, v.z).dot(d.normalized())
	return closing > 1.0 and d.length() / closing < seconds


# ---------------------------------------------------------------- the car
func _watch_car(npc: Npc, car_pos: Vector3, vel: Vector3, spd: float, slide: float) -> void:
	var rel := npc.global_position - car_pos
	rel.y = 0.0
	if rel.length() > 30.0:
		return
	if npc.state in [Npc.State.RAGDOLL, Npc.State.GET_UP]:
		return
	if npc.state == Npc.State.CROSS and spd > 3.0 and rel.length() < spd * 3.0 + 8.0 and rel.dot(vel) > 0.0:
		npc.hurry(hurry_jog_speed)                                    # a car is coming: finish crossing at a jog
	if spd < 2.5 and rel.length() < curious_radius and npc.state == Npc.State.WALK and _rng.randf() < 0.004:
		npc.look_at_point(car_pos, _rng.randf_range(1.5, 3.0))      # a car stopped beside them: they look
	if spd > 2.0 and npc.state != Npc.State.DODGE:
		var vdir := Vector3(vel.x, 0.0, vel.z).normalized()
		var ahead := rel.dot(vdir)
		var side := vdir.cross(Vector3.UP).dot(rel)
		if ahead > -1.0 and ahead < spd * dodge_look_ahead + 4.0 and absf(side) < dodge_half_width:
			# people see a slow car coming; a fast one is often too quick for them
			if spd < 14.0 or _rng.randf() < dodge_chance_fast * 0.02:
				var out := vdir.cross(Vector3.UP) * (signf(side) if side != 0.0 else 1.0)
				npc.dodge(out * _room(npc.global_position, out, dodge_distance), ahead < 7.0, dodge_run_speed)
			return
	if slide > cheer_drift_angle and spd > 9.0 and rel.length() < 25.0 and npc.state in [Npc.State.WALK, Npc.State.STAND] and _rng.randf() < 0.04:
		npc.cheer(car_pos)


## How far a person can run from `p` along `dir` (up to `most` metres) before a wall, a post or a parked car.
func _room(p: Vector3, dir: Vector3, most: float) -> float:
	var from := p + Vector3.UP * 0.9                                   # about waist high: curbs don't count
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (most + dodge_wall_gap), 1 | CarCamera.BLOCK_LAYER)
	q.exclude = [_car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return most
	return maxf(from.distance_to(hit["position"]) - dodge_wall_gap, 0.0)


## People walking at each other on the same sidewalk each step to their right to pass.
func _keep_apart() -> void:
	for a in _active:
		if a.state != Npc.State.WALK:
			continue
		var target := 0.0
		for b in _active:
			if b == a or b.state != Npc.State.WALK or b.path_id != a.path_id:
				continue
			if a.global_position.distance_to(b.global_position) < pass_distance * 2.0 and b.dir != a.dir:
				target = 0.55
		a.lane_target = target


## Someone was hit: people around stop and look (some shake their heads, a few step back).
func _on_knocked_down(victim: Npc) -> void:
	for n in _active:
		if n == victim or n.global_position.distance_to(victim.global_position) > witness_radius:
			continue
		n.look_at_point(victim.global_position, _rng.randf_range(2.5, 5.0), "Idle_No" if _rng.randf() < 0.5 else "Idle")


# ---------------------------------------------------------------- random events
func _random_event() -> void:
	var walking: Array[Npc] = []
	for n in _active:
		if n.state == Npc.State.WALK and n.style_clip == "":
			walking.append(n)
	if walking.is_empty():
		return
	var a: Npc = walking[_rng.randi() % walking.size()]
	var roll := _rng.randf()
	if roll < 0.3:
		# two people near each other meet: a handshake or a high-five now and then, then they talk
		for b in walking:
			if b != a and b.global_position.distance_to(a.global_position) < 9.0:
				var t := _rng.randf_range(8.0, 22.0)
				var opener := _pick("together", "") if _rng.randf() < 0.5 else ""
				a.talk_with(b, t, true, opener)
				b.talk_with(a, t, false, opener)
				return
		a.stand("Idle_TalkingPhone", _rng.randf_range(6.0, 14.0))
	elif roll < 0.55:
		# someone stops for something: a chore, a stretch, a wave to someone, a long wait
		a.do_clip(_pick("stand"), _rng.randf_range(4.0, 11.0))
	elif roll < 0.8:
		# walks on in a different mood: angry, jaunty, tired, proud, marching...
		var w: Array = _pools.get("walk", [])
		if not w.is_empty():
			var pick: Array = w[_rng.randi() % w.size()]
			a.walk_style(pick[0], pick[1])
	elif roll < 0.88:
		# two friends play catch, or someone dances
		for b in walking:
			if b != a and b.global_position.distance_to(a.global_position) < 12.0:
				a.do_clip(_pick("play"), _rng.randf_range(5.0, 9.0))
				b.do_clip(_pick("play"), _rng.randf_range(5.0, 9.0))
				a.face_to = b.global_position
				b.face_to = a.global_position
				return
		a.do_clip(_pick("dance"), _rng.randf_range(5.0, 9.0))
	else:
		# a kid in a hurry: runs to the end of the block
		var run := _rng.randf_range(kid_run_speed.x, kid_run_speed.y)
		a.run_along("Sprint" if run > 2.7 else "Jog_Fwd", run, _rng.randf_range(kid_run_seconds.x, kid_run_seconds.y))
