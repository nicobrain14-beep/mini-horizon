class_name Npc
extends Node3D
## One person in town. A body with clothes (NpcLook), the shared animation library, and a small state
## machine that NpcManager drives:
## WALK along a sidewalk (own pace and walk style; some carry things, some are in a hurry), CROSS the street
## at a corner, STAND for a while doing something (phone call, arms folded, eating, watering plants, fixing
## something, nodding...), TALK with someone, DODGE a car (jog or roll out of the way, then shake the head at
## the driver), CHEER when a car drifts by. People are never hit: they have no collider and always get away.

enum State { WALK, CROSS, STAND, TALK, DODGE, CHEER }

const LIB := "npc/"
## Walk styles and their speed in m/s (the animation is sped up or slowed down to match the feet).
const WALKS: Dictionary = {"Walk": 1.3, "Walk_Formal": 1.25, "Walk_Carry": 1.1}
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
var _current: String = ""


func setup(model: int, lib: AnimationLibrary, seed_value: int) -> void:
	rng.seed = seed_value
	var body := NpcLook.make_body(model, rng)
	body.name = "Body"
	body.scale = Vector3.ONE * rng.randf_range(0.93, 1.05)
	add_child(body)
	anim = AnimationPlayer.new()
	anim.name = "Anim"
	body.add_child(anim)
	anim.root_node = NodePath("..")
	anim.add_animation_library("npc", lib)
	var style := rng.randf()
	walk_anim = "Walk" if style < 0.6 else ("Walk_Formal" if style < 0.85 else "Walk_Carry")
	speed = WALKS[walk_anim] * rng.randf_range(0.9, 1.1)
	for mi: GeometryInstance3D in find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 150.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func play(name: String, blend: float = 0.3, rate: float = 1.0) -> void:
	if name == _current and anim.is_playing():
		return
	_current = name
	anim.play(LIB + name, blend, rate)


## Starts walking along `points` from index `i` in direction `d` (+1 or -1).
func walk_on(points: PackedVector3Array, id: int, i: int, d: int) -> void:
	path = points
	path_id = id
	dir = d
	global_position = points[i]
	next_i = clampi(i + d, 0, points.size() - 1)
	state = State.WALK
	play(walk_anim, 0.2, speed / WALKS[walk_anim])
	anim.seek(rng.randf() * anim.current_animation_length, true)


func stand(activity: String, seconds: float) -> void:
	state = State.STAND
	timer = seconds
	play(activity)


func talk_with(other: Npc, seconds: float, leads: bool) -> void:
	state = State.TALK
	partner = other
	face_to = other.global_position
	timer = seconds
	play("Idle_Talking" if leads else "Idle")


func dodge(away: Vector3, close: bool) -> void:
	state = State.DODGE
	target = global_position + away
	face_to = target
	timer = 0.9 if close else 1.2
	play("Roll" if close else "Jog_Fwd", 0.1)


func cheer(car_pos: Vector3) -> void:
	if state == State.DODGE:
		return
	state = State.CHEER
	face_to = car_pos
	timer = rng.randf_range(2.0, 3.5)
	play(["Yes", "Dance", "Idle_Rail_Call"][rng.randi() % 3], 0.15)


## Called by NpcManager. Returns true when the walk reached the end of its sidewalk (the manager then finds
## a crossing or turns the person around).
func tick(delta: float) -> bool:
	match state:
		State.WALK:
			var to := path[next_i] - global_position
			to.y = 0.0
			var step := speed * delta
			if to.length() <= step:
				global_position = path[next_i]
				if next_i + dir < 0 or next_i + dir >= path.size():
					return true
				next_i += dir
			else:
				global_position += to.normalized() * step
				global_position.y = lerpf(global_position.y, path[next_i].y, 0.1)
			_turn_to(global_position + to, delta)
		State.CROSS, State.DODGE:
			var to := target - global_position
			to.y = 0.0
			var v := (3.2 if state == State.DODGE else speed) * delta
			if to.length() <= v:
				global_position = Vector3(target.x, global_position.y, target.z)
				if state == State.CROSS:
					state = State.WALK
					play(walk_anim, 0.2, speed / WALKS[walk_anim])
			else:
				global_position += to.normalized() * v
				global_position.y = lerpf(global_position.y, target.y, 0.05)
			_turn_to(face_to, delta)
			if state == State.DODGE:
				timer -= delta
				if timer <= 0.0:
					stand("Idle_No", rng.randf_range(1.5, 2.5))           # shakes the head at the driver
		State.STAND, State.TALK, State.CHEER:
			timer -= delta
			if state != State.STAND:
				_turn_to(face_to, delta)
			if state == State.TALK and partner != null and rng.randf() < delta * 0.35:
				play(["Idle_Talking", "Idle", "Yes", "Idle_No"][rng.randi() % 4])   # take turns, nod, disagree
			if not anim.is_playing():
				play("Idle")
			if timer <= 0.0:
				partner = null
				state = State.WALK
				play(walk_anim, 0.3, speed / WALKS[walk_anim])
	return false


## Crosses the street to `to` (the start of another sidewalk), then walks on along `points`.
func cross_to(to_point: Vector3, points: PackedVector3Array, id: int, i: int, d: int) -> void:
	state = State.CROSS
	target = to_point
	face_to = to_point
	path = points
	path_id = id
	dir = d
	next_i = clampi(i + d, 0, points.size() - 1)
	play(walk_anim, 0.2, speed / WALKS[walk_anim])


func turn_around() -> void:
	dir = -dir
	next_i = clampi(next_i + dir, 0, path.size() - 1)


func _turn_to(p: Vector3, delta: float) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() < 0.05:
		return
	var yaw := atan2(d.x, d.z)                                          # the mannequins face +Z
	rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-8.0 * delta))
