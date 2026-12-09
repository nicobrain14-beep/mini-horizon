class_name RaceCrowd
extends Node3D
## People watching at a race start: they stand on both sides of the road around the start line, chat,
## wave and dance while the rivals wait, and cheer hard during the countdown and when the cars go.
## Same people as the town (Npc: bodies, clothes, the shared animation library); a car that hits one
## sends them flying as a rag doll, and they get up again. A few at most (the Mac's budget).

const LIBRARY := "res://assets/models/characters/npc_animations.res"
## While waiting: idle, chatting, waving at the cars, a little dance.
const WAITING: Array[String] = ["Idle", "Idle_FoldArms", "Idle_Talking", "Idle_TalkingPhone", "Yes", "cmu_141_16", "Dance", "Idle"]
## Cheering: jumps, waves, fists up, dances.
const CHEERING: Array[String] = ["Yes", "Jump", "cmu_113_27", "cmu_111_37", "cmu_141_16", "Dance", "cmu_113_04", "Yes"]

@export var people: int = 14
@export var spread_back: float = 34.0          ## metres of road before the start line with people
@export var spread_ahead: float = 14.0         ## ...and after it
@export var step_back_from_road: Vector2 = Vector2(2.6, 6.5)   ## metres from the road's edge (min, max)
@export var change_seconds: Vector2 = Vector2(2.0, 5.0)

var _npcs: Array[Npc] = []
var _timers: PackedFloat32Array = PackedFloat32Array()
var _cheering: bool = false
var _rng := RandomNumberGenerator.new()


## Places the crowd along `route` around distance start_d.
func setup(route: RaceRoute, start_d: float, seed_value: int) -> void:
	_rng.seed = seed_value
	var lib: AnimationLibrary = load(LIBRARY)
	var space := get_world_3d().direct_space_state
	for i in people:
		var side := -1.0 if i % 2 == 0 else 1.0
		var d := 0.0
		var p := Vector3.ZERO
		var found := false
		for _try in 6:                                          # a free spot on the ground by the road
			d = start_d - spread_back + (spread_back + spread_ahead) * (float(i) + _rng.randf()) / float(people)
			var off := side * (route.half_width_at(d) + _rng.randf_range(step_back_from_road.x, step_back_from_road.y))
			var edge := route.position_at(d) + route.right_at(d) * side * route.half_width_at(d) * 0.9   # beside the cars
			p = route.position_at(d) + route.right_at(d) * off
			found = _free_spot(space, edge, p)
			if found:
				p = _ground
				break
		if not found:
			continue
		var npc := Npc.new()
		npc.name = "Fan%d" % i
		add_child(npc)
		npc.setup(seed_value + i, lib, seed_value * 31 + i * 7)
		npc.global_position = p
		var look := route.position_at(d) - p                     # turned to the road (the people face +Z)
		npc.rotation.y = atan2(look.x, look.z) + _rng.randf_range(-0.5, 0.5)
		npc.state = Npc.State.STAND
		_npcs.append(npc)
		_timers.append(_rng.randf_range(0.0, 1.5))


var _ground: Vector3


## True if a person can stand at p beside the road's edge: ground about as high as the road (not a roof or
## a ditch) and no wall between them and the road. The spot found is left in _ground.
func _free_spot(space: PhysicsDirectSpaceState3D, road: Vector3, p: Vector3) -> bool:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p + Vector3.DOWN * 4.0, 1))
	if hit.is_empty():
		return false
	var g: Vector3 = hit["position"]
	if absf(g.y - road.y) > 1.6:
		return false
	var chest := Vector3.UP * 1.2
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(road + chest, g + chest, 1)).is_empty():
		return false
	_ground = g
	return true


## Everyone cheers (countdown, start) or goes back to waiting.
func cheer(on: bool) -> void:
	_cheering = on
	for i in _timers.size():
		_timers[i] = _rng.randf_range(0.0, 0.5)


func _process(delta: float) -> void:
	for i in _npcs.size():
		var npc := _npcs[i]
		if npc.state == Npc.State.RAGDOLL or npc.state == Npc.State.GET_UP:
			npc.tick(delta)                                         # flying, lying, getting up
			continue
		npc.state = Npc.State.STAND
		_timers[i] -= delta
		if _timers[i] > 0.0 and npc.anim.is_playing():
			continue
		var pool: Array[String] = CHEERING if _cheering else WAITING
		var clip := pool[_rng.randi() % pool.size()]
		npc.play(clip, 0.25, _rng.randf_range(0.9, 1.1))
		_timers[i] = _rng.randf_range(change_seconds.x, change_seconds.y) * (0.6 if _cheering else 1.0)
