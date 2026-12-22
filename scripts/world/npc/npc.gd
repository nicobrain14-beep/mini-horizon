class_name Npc
extends Node3D
## One person in town. A scanned body (NpcLook), the shared animation library, and a small state
## machine that NpcManager drives:
## WALK along a sidewalk (own pace and walk style; some carry things, some are in a hurry), CROSS the street
## at a corner, STAND for a while doing something (phone call, arms folded, eating, watering plants, fixing
## something, nodding...), TALK with someone, DODGE a car (jog or roll out of the way, then shake the head at
## the driver), CHEER when a car drifts by. In their PLACE they stay put: sitting on a bench or at a café table,
## selling at a cart, waiting for the bus (NpcPlaces). Some walk with a friend beside them (`leader`).
## If a car does hit them, they fly as a rag doll (real physics, no
## blood), lie there a few seconds, get up and walk on, annoyed.

enum State { WALK, CROSS, STAND, TALK, DODGE, CHEER, RAGDOLL, GET_UP, PLACE }

signal knocked_down(npc: Npc)

const LIB := "npc/"
## Walk styles and their speed in m/s (the animation is sped up or slowed down to match the feet).
const WALKS: Dictionary = {"Walk": 1.3, "Walk_Formal": 1.25, "Walk_Carry": 1.1}
## Running clips and how fast their feet go at normal playback, in m/s (measured: the planted foot slides back
## at that speed). The clip is sped up or slowed down to the speed the person really moves, so the feet grip
## the ground instead of sliding. Roll is not a loop: it plays once, whole.
const RUNS: Dictionary = {"Jog_Fwd": 2.15, "Sprint": 3.0, "Roll": 2.6}
## How fast people turn (per second, smoothed): walking, and while getting out of a car's way.
const TURN_RATE := 8.0
const DODGE_TURN_RATE := 16.0
## Things to do when stopping (looping ones last a while, the others play once).
const ACTIVITIES: Array[String] = ["Idle", "Idle_FoldArms", "Idle_TalkingPhone", "Idle_TalkingPhone", "Consume", "Idle_Rail",
		"Idle_Rail_Call", "Interact", "PickUp_Table", "Farm_Watering", "Fixing_Kneeling", "Crouch_Idle", "Chest_Open", "Yes", "Idle_No"]

var state: State = State.WALK
var walk_anim: String = "Walk"
var speed: float = 1.3
var path: PackedVector3Array
var path_id: int = -1
var next_i: int = 0
var dir: int = 1
var timer: float = 0.0
var partner: Npc
var target: Vector3
var face_to: Vector3
var anim: AnimationPlayer
var rng := RandomNumberGenerator.new()
var style_clip: String = ""                  # a motion-capture walk playing right now (its own pace)
var style_speed: float = 1.3
var talk_clips: Array = []                   # gestures to take turns with while talking
var lane: float = 0.0                       # metres to the right of the sidewalk's middle (passing other people)
var lane_target: float = 0.0
var hurrying: bool = false                   # crossing in a hurry (a car is coming)
var hurry_speed: float = 2.2                 # m/s while hurrying across
var style_left: float = INF                  # seconds the styled walk or run goes on (INF: until its clip ends)
var dodge_clip: String = ""
var dodge_speed: float = 3.0                 # m/s while getting out of a car's way
var snap_ground: bool = false                # true: the feet follow `ground_y` (NpcManager casts a ray down now and then)
var ground_y: float = 0.0
var ray_t: float = 0.0                       # seconds to the next ground ray (NpcManager)
var anim_acc: float = 0.0                    # animation time not played yet (NpcManager advances far people less often)
var leader: Npc = null                       # the friend this person walks beside (null: on their own)
var beside: float = 0.7                      # metres to the friend's right
var lane_home: float = 0.0                   # where they walk on the sidewalk when nobody comes the other way
var place: int = -1                          # the bench, cart... they are at (NpcPlaces); -1: none
var place_clips: Array = []                  # what they do there, by turns
var place_left: float = 0.0                  # seconds until they get up and walk on
var covered: bool = false                                          ## behind a wall now, seen from the camera
var far_shadow: bool = true
var fade: float = 1.0                        # 0..1 while appearing (a dithered fade-in: alpha hash while it lasts)
var _mats: Array[BaseMaterial3D] = []        # this person's own copies of the body's materials
var _mat_alpha := PackedFloat32Array()       # their own alpha and transparency, back once the fade is over
var _mat_mode := PackedInt32Array()
var _current: String = ""
var _ragdoll: PhysicalBoneSimulator3D
var _hitbox: Area3D
var _skeleton: Skeleton3D
var _meshes: Array[MeshInstance3D] = []

## The animation catalog (npc_catalog.json), shared: category -> clips.
static var catalog: Dictionary = {}


## `person`: which of NpcLook.PEOPLE (wraps around).
func setup(person: int, lib: AnimationLibrary, seed_value: int) -> void:
	rng.seed = seed_value
	var body := NpcLook.make_body(person)
	body.name = "Body"
	body.scale = Vector3.ONE * rng.randf_range(0.97, 1.03)     # the scans already have everyday heights
	add_child(body)
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	body.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("npc", lib)
	var style := rng.randf()
	walk_anim = "Walk" if style < 0.6 else ("Walk_Formal" if style < 0.85 else "Walk_Carry")
	speed = WALKS[walk_anim] * rng.randf_range(0.9, 1.1)
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_meshes.append(mi)
		mi.visibility_range_end = 160.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s) as BaseMaterial3D
			if m != null:
				_mats.append(m)
				_mat_alpha.append(m.albedo_color.a)
				_mat_mode.append(m.transparency)
	_skeleton = body.find_children("*", "Skeleton3D", true, false)[0]
	# the hitbox: notices a car touching the person (it blocks nothing)
	_hitbox = Area3D.new()
	_hitbox.collision_layer = 0
	_hitbox.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 1.75
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	_hitbox.add_child(shape)
	add_child(_hitbox)
	_hitbox.body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	var car := body as RigidBody3D
	if car == null or state == State.RAGDOLL or not visible:
		return
	if car.linear_velocity.length() > 2.5:
		knock_down(car.linear_velocity)


## Hit by a car: becomes a rag doll moving with the car's speed.
func knock_down(velocity: Vector3) -> void:
	state = State.RAGDOLL
	timer = rng.randf_range(4.0, 6.0)
	partner = null
	leader = null
	style_clip = ""
	_hitbox.set_deferred("monitoring", false)
	_ragdoll = NpcRagdoll.start(_skeleton, velocity, rng)
	knocked_down.emit(self)


## Gets up where the body came to rest.
func _get_up() -> void:
	var pelvis := _skeleton.find_bone("pelvis")
	var p := (_skeleton.global_transform * _skeleton.get_bone_global_pose(pelvis)).origin
	NpcRagdoll.stop(_ragdoll)
	_ragdoll = null
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, p + Vector3.DOWN * 4.0, 1))
	global_position = hit["position"] if hit else Vector3(p.x, global_position.y, p.z)
	ground_y = global_position.y
	state = State.GET_UP
	timer = 2.6
	play("LayToIdle", 0.0)
	_hitbox.set_deferred("monitoring", true)


## Back to normal at once (when sent back to the pool).
func reset_physics() -> void:
	if _ragdoll != null:
		NpcRagdoll.stop(_ragdoll)
		_ragdoll = null
	_hitbox.set_deferred("monitoring", true)


func play(name: String, blend: float = 0.3, rate: float = 1.0) -> void:
	if name == _current and anim.is_playing():
		return
	_current = name
	anim.play(LIB + name, blend, rate)


## 0 = not there yet, 1 = fully there (appearing fades in instead of popping up).
func set_fade(f: float) -> void:
	fade = f
	for i in _mats.size():
		var m := _mats[i]
		var mode: int = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH if f < 1.0 else _mat_mode[i]
		if m.transparency != mode:
			m.transparency = mode as BaseMaterial3D.Transparency
		m.albedo_color.a = _mat_alpha[i] * f


## Behind a house (NpcManager looks): not drawn at all.
func set_covered(on: bool) -> void:
	if on == covered:
		return
	covered = on
	for m in _meshes:
		m.visible = not on


## People far away cast no shadow (a few pixels, but every shadow is drawn again).
func set_shadow(on: bool) -> void:
	if on == far_shadow:
		return
	far_shadow = on
	for mi in _meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Takes a place (a seat, behind a cart...) at `at`, turned to `yaw`, for `seconds`; walks on afterwards along `points`
## (the sidewalk nearest to it; empty: they never leave).
func take_place(index: int, at: Vector3, yaw: float, clips: Array, seconds: float, points: PackedVector3Array, id: int, i: int) -> void:
	state = State.PLACE
	place = index
	place_clips = clips
	place_left = seconds
	leader = null
	hurrying = false
	style_clip = ""
	path = points
	path_id = id
	dir = 1 if rng.randf() < 0.5 else -1
	next_i = i
	global_position = at
	ground_y = at.y
	rotation.y = yaw
	timer = rng.randf_range(4.0, 14.0)
	play(clips[rng.randi() % clips.size()], 0.0)
	anim.seek(rng.randf() * anim.current_animation_length, true)


func is_sitting() -> bool:
	return state == State.PLACE and _current.begins_with("Sitting")


## Walks beside `friend`, going where they go; talks with them when they stop.
func walk_with(friend: Npc) -> void:
	leader = friend
	beside = rng.randf_range(0.62, 0.8)
	friend.lane_home = -0.3
	walk_on(friend.path, friend.path_id, clampi(friend.next_i - friend.dir, 0, friend.path.size() - 1), friend.dir)
	rotation.y = friend.rotation.y


## One step beside the friend. False when they lost each other: from there on they walk alone.
func _follow(delta: float) -> bool:
	if leader == null or leader.state in [State.RAGDOLL, State.GET_UP, State.PLACE, State.DODGE] or leader.leader != null:
		return false
	path = leader.path
	path_id = leader.path_id
	next_i = leader.next_i
	dir = leader.dir
	var goal := leader.global_position + Basis(Vector3.UP, leader.rotation.y) * Vector3(-beside, 0.0, 0.0)    # they face +Z: right is -X
	var to := goal - global_position
	to.y = 0.0
	if to.length() > 9.0:
		return false
	var walking := leader.state in [State.WALK, State.CROSS] and (leader.style_clip == "" or not RUNS.has(leader.style_clip))
	if walking or to.length() > 0.5:
		var pace := leader.hurry_speed if leader.hurrying else (leader.style_speed if leader.style_clip != "" else leader.speed)
		var v := minf(to.length() * 3.0, pace * 1.5)
		if walking:
			v = maxf(v, pace * 0.6)
		global_position += to.normalized() * minf(v * delta, to.length())
		if leader.hurrying:
			play("Jog_Fwd", 0.15, leader.hurry_speed / RUNS["Jog_Fwd"])
		else:
			play(walk_anim, 0.25, pace / WALKS[walk_anim])
		rotation.y = lerp_angle(rotation.y, leader.rotation.y, 1.0 - exp(-TURN_RATE * delta))
	else:
		_turn_to(leader.global_position, delta)
		if not anim.is_playing() or _current == walk_anim or _current == "Jog_Fwd":
			play("Idle_Talking" if rng.randf() < 0.4 else "Idle")
	return true


## Starts walking along `points` from index `i` in direction `d` (+1 or -1).
func walk_on(points: PackedVector3Array, id: int, i: int, d: int) -> void:
	path = points
	path_id = id
	dir = d
	global_position = points[i]
	ground_y = points[i].y
	next_i = clampi(i + d, 0, points.size() - 1)
	state = State.WALK
	hurrying = false
	style_clip = ""
	place = -1
	lane = lane_home
	play(walk_anim, 0.2, speed / WALKS[walk_anim])
	anim.seek(rng.randf() * anim.current_animation_length, true)


func stand(activity: String, seconds: float) -> void:
	state = State.STAND
	timer = seconds
	play(activity)


func talk_with(other: Npc, seconds: float, leads: bool, opener: String = "") -> void:
	state = State.TALK
	partner = other
	face_to = other.global_position
	timer = seconds
	style_clip = ""
	talk_clips = Npc.catalog.get("talk_names", [])
	if opener != "":
		play(opener, 0.25)                                              # a handshake or a high-five first
	else:
		play("Idle_Talking" if leads else "Idle")


## Walks on in the style of a motion-capture clip (angry, jaunty, tired...) at that clip's own pace.
func walk_style(clip: String, clip_speed: float) -> void:
	if state != State.WALK:
		return
	style_clip = clip
	style_speed = clip_speed
	style_left = INF
	play(clip, 0.35)


## Runs along the sidewalk for a while (`clip` from RUNS, at `move_speed` m/s), then walks on.
func run_along(clip: String, move_speed: float, seconds: float) -> void:
	if state != State.WALK:
		return
	style_clip = clip
	style_speed = move_speed
	style_left = seconds
	play(clip, 0.2, move_speed / RUNS[clip])


## Plays a motion-capture clip once while standing (a chore, a gesture, a dance...), then idles until `seconds` pass.
func do_clip(clip: String, seconds: float) -> void:
	state = State.STAND
	timer = seconds
	style_clip = ""
	play(clip, 0.3)


## Gets out of a car's way: runs a few steps to the side at `run_speed`, or dives into a roll when the car is
## close and there is room for it. `away` (sideways) already stops short of walls (NpcManager).
func dodge(away: Vector3, close: bool, run_speed: float) -> void:
	state = State.DODGE
	leader = null
	style_clip = ""
	hurrying = false
	target = global_position + away
	face_to = target
	var room := Vector2(away.x, away.z).length()
	var roll_len := anim.get_animation(LIB + "Roll").length
	if close and room >= RUNS["Roll"] * roll_len * 0.8:
		dodge_clip = "Roll"
		dodge_speed = RUNS["Roll"]
		timer = roll_len                                                # the whole roll: down, over and back up
	else:
		dodge_clip = "Sprint"
		dodge_speed = run_speed
		timer = room / run_speed + 0.1
	play(dodge_clip, 0.1, dodge_speed / RUNS[dodge_clip])


func cheer(car_pos: Vector3) -> void:
	if state in [State.DODGE, State.RAGDOLL, State.GET_UP, State.PLACE]:
		return
	state = State.CHEER
	face_to = car_pos
	timer = rng.randf_range(2.0, 3.5)
	play(["Yes", "Dance", "Idle_Rail_Call"][rng.randi() % 3], 0.15)


## Called by NpcManager. Returns true when the walk reached the end of its sidewalk (the manager then finds
## a crossing or turns the person around).
func tick(delta: float) -> bool:
	match state:
		State.PLACE:
			place_left -= delta
			timer -= delta
			if place_left <= 0.0 and not path.is_empty():
				var sat := is_sitting()
				state = State.STAND                                       # gets up and walks on
				timer = 1.0 if sat else 0.2
				play("Sitting_Exit" if sat else "Idle", 0.15)
			elif timer <= 0.0 or not anim.is_playing():
				timer = rng.randf_range(4.0, 14.0)
				play(place_clips[rng.randi() % place_clips.size()], 0.45)
			return false                                                 # they stay where the seat is
		State.WALK:
			if path.is_empty():
				stand("Idle", 8.0)
				return false
			if leader != null:
				if not _follow(delta):
					leader = null
				if snap_ground:
					global_position.y = lerpf(global_position.y, ground_y, 1.0 - exp(-14.0 * delta))
				return false
			if style_clip != "":
				style_left -= delta
				if _current != style_clip:
					style_clip = ""                                          # something else took over (a crossing, a stop...)
				elif not anim.is_playing() or style_left <= 0.0:
					style_clip = ""                                          # the styled walk or run ended: back to the usual walk
					play(walk_anim, 0.35, speed / WALKS[walk_anim])
			lane = move_toward(lane, lane_target, delta * 0.8)
			var seg := path[next_i] - path[clampi(next_i - dir, 0, path.size() - 1)]
			seg.y = 0.0
			var side := Vector3(-seg.z, 0.0, seg.x).normalized() * float(dir) if seg.length() > 0.01 else Vector3.ZERO
			var goal := path[next_i] + side * lane
			var to := goal - global_position
			to.y = 0.0
			var step := (style_speed if style_clip != "" else speed) * delta
			if to.length() <= step:
				global_position = goal
				if next_i + dir < 0 or next_i + dir >= path.size():
					return true
				next_i += dir
			else:
				global_position += to.normalized() * step
				if not snap_ground:
					global_position.y = lerpf(global_position.y, path[next_i].y, 0.1)
			_turn_to(global_position + to, delta)
		State.CROSS, State.DODGE:
			var to := target - global_position
			to.y = 0.0
			var v := (dodge_speed if state == State.DODGE else (hurry_speed if hurrying else speed)) * delta
			var arrived := to.length() <= v
			if arrived:
				global_position = Vector3(target.x, global_position.y, target.z)
				if state == State.CROSS:
					state = State.WALK
					hurrying = false
					play(walk_anim, 0.2, speed / WALKS[walk_anim])
			else:
				global_position += to.normalized() * v
				if not snap_ground:
					global_position.y = lerpf(global_position.y, target.y, 0.05)
			_turn_to(face_to, delta, DODGE_TURN_RATE if state == State.DODGE else TURN_RATE)
			if state == State.DODGE:
				timer -= delta
				# a run stops where it got to (no running on the spot); a roll plays out and ends standing
				if timer <= 0.0 or (arrived and dodge_clip != "Roll"):
					stand("Idle_No", rng.randf_range(1.5, 2.5))           # shakes the head at the driver
		State.RAGDOLL:
			timer -= delta
			if timer <= 0.0:
				_get_up()
		State.GET_UP:
			timer -= delta
			if timer <= 0.0:
				stand("Idle_No", rng.randf_range(1.5, 2.5))                 # shakes the head: you could look where you go
		State.STAND, State.TALK, State.CHEER:
			timer -= delta
			if state != State.STAND:
				_turn_to(face_to, delta)
			if state == State.TALK and partner != null and (not anim.is_playing() or rng.randf() < delta * 0.12):
				var pool: Array = talk_clips if not talk_clips.is_empty() else ["Idle_Talking", "Yes", "Idle_No"]
				play(pool[rng.randi() % pool.size()] if rng.randf() < 0.75 else "Idle")   # take turns: gesture, listen
			if not anim.is_playing():
				play("Idle")
			if timer <= 0.0:
				partner = null
				state = State.WALK
				play(walk_anim, 0.3, speed / WALKS[walk_anim])
	if snap_ground and state != State.RAGDOLL:
		global_position.y = lerpf(global_position.y, ground_y, 1.0 - exp(-14.0 * delta))   # onto a curb in a step, not a jump
	return false


## Crosses the street to `to` (the start of another sidewalk), then walks on along `points`.
func cross_to(to_point: Vector3, points: PackedVector3Array, id: int, i: int, d: int) -> void:
	state = State.CROSS
	hurrying = false
	style_clip = ""
	target = to_point
	face_to = to_point
	path = points
	path_id = id
	dir = d
	next_i = clampi(i + d, 0, points.size() - 1)
	play(walk_anim, 0.2, speed / WALKS[walk_anim])


## Crosses the rest of the street at a jog (a car is coming), at `jog_speed` m/s.
func hurry(jog_speed: float) -> void:
	if state != State.CROSS or hurrying:
		return
	hurrying = true
	hurry_speed = jog_speed
	play("Jog_Fwd", 0.15, jog_speed / RUNS["Jog_Fwd"])


## Waits at the curb, looking at the car coming, before crossing.
func wait_at_curb(car_pos: Vector3, seconds: float) -> void:
	state = State.STAND
	timer = seconds
	face_to = car_pos
	play("Idle", 0.25)


## Stops to look at something (a person hit by a car, a car that stopped beside them).
func look_at_point(p: Vector3, seconds: float, clip: String = "Idle") -> void:
	if state in [State.RAGDOLL, State.GET_UP, State.DODGE, State.CROSS, State.PLACE]:
		return
	state = State.CHEER                          # stands turned towards it (CHEER turns to face_to)
	face_to = p
	timer = seconds
	play(clip, 0.25)


func turn_around() -> void:
	dir = -dir
	next_i = clampi(next_i + dir, 0, path.size() - 1)


func _turn_to(p: Vector3, delta: float, rate: float = TURN_RATE) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() < 0.05:
		return
	var yaw := atan2(d.x, d.z)                                          # the people face +Z
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-rate * delta))
