class_name MissionChase
extends Node3D
## A car that runs away along a line of the roads (races.json "routes") in a story mission. The player has to get
## close and stay on its tail: `hold` fills up while the gap is under `reach` (a bump counts for a good piece), and
## empties slowly when it opens. The runaway drives like a rival, a little slower when the player is far behind and
## when it gets tired, so it can always be caught. Emits caught, or lost(why).

signal caught
signal lost(reason: String)

@export var near_pace: float = 0.86               ## how it drives with the player on its tail
@export var far_pace: float = 0.48                ## and with the player far behind
@export var far_metres: float = 120.0
@export var tired_after: float = 70.0             ## seconds until it starts to slow down
@export var tired_pace: float = 0.85
@export var bump_share: float = 0.25              ## of the hold, for each hit
@export var lost_seconds: float = 7.0             ## farther than `lost` for this long: it got away

@export var traffic_share: float = 0.35            ## of the usual traffic while it lasts

var car: CarController
var route: RaceRoute
var share: float = 0.0                            ## 0..1 of being caught
var gap: float = 0.0
var done: bool = false

var _player: CarController
var _driver: RivalDriver
var _step: Dictionary = {}
var _d: float = 0.0
var _clock: float = 0.0
var _away: float = 0.0
var _bump_wait: float = 0.0


func setup(step: Dictionary, player: CarController) -> void:
	_step = step
	_player = player
	var line: Dictionary = RaceManager.lines[String(step["route"])]
	route = RaceRoute.from_dict(line, RaceManager.step)
	var spec := CarCatalog.get_car(String(step["car"]))
	car = load("res://scenes/vehicles/car.tscn").instantiate()
	car.name = "Runaway"
	car.add_to_group(&"race_cars")                       # the traffic keeps clear of it
	CarTuning.get_default().apply(car, spec, String(step.get("skin", CarSkins.DEFAULT_SKIN)))
	car.player_controlled = false
	var share_of_grip := clampf(0.74 + float(RaceManager.level()["grip"]), 0.55, 0.95)
	_driver = RivalDriver.new(car, route, String(line["surface"]), float(spec.get("top_kmh", 220)) / 3.6, share_of_grip)
	_driver.others = [_player]
	_d = route.project(_player.global_position) + float(step.get("ahead", 70.0))
	var t := route.transform_at(_d, 0.0, 0.9)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(t.origin + Vector3.UP * 6.0, t.origin + Vector3.DOWN * 12.0, NpcManager.GROUND_LAYER))
	if hit:
		t.origin.y = float(hit["position"].y) + 0.8
	car.transform = t
	add_child(car)
	_add_sign(String(step.get("name", "")))
	_driver.start(1.2)
	get_tree().call_group(&"traffic", &"thin_out", traffic_share)


func _exit_tree() -> void:
	get_tree().call_group(&"traffic", &"thin_out", 1.0)


## A red arrow and the name over the car, seen from far.
func _add_sign(text: String) -> void:
	var tag := Label3D.new()
	tag.text = "▼\n" + text if text != "" else "▼"
	tag.font = MenuTheme.FONT_BOLD
	tag.font_size = 46
	tag.pixel_size = 0.0011
	tag.fixed_size = true
	tag.no_depth_test = true
	tag.outline_size = 12
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color("#ff5a4a")
	tag.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	tag.position = Vector3(0.0, 2.6, 0.0)
	car.add_child(tag)


func bumped() -> void:
	if not done and gap < 9.0 and _bump_wait <= 0.0:
		_bump_wait = 1.0
		share += bump_share


func _physics_process(delta: float) -> void:
	if car == null or _player == null:
		return
	_d = route.project(car.global_position, _d)
	_driver.drive(delta, _d)
	gap = car.global_position.distance_to(_player.global_position)
	if done:
		return
	_clock += delta
	_bump_wait -= delta
	var tired := clampf((_clock - tired_after) / 40.0, 0.0, 1.0)
	_driver.pace = lerpf(near_pace, far_pace, clampf((gap - 25.0) / far_metres, 0.0, 1.0)) * lerpf(1.0, tired_pace, tired)
	if gap < float(_step.get("reach", 12.0)):
		share += delta / float(_step.get("hold", 5.0))
	else:
		share = maxf(share - delta * 0.05, 0.0)
	_away = _away + delta if gap > float(_step.get("lost", 400.0)) else 0.0
	if share >= 1.0:
		share = 1.0
		done = true
		_driver.cool_down()
		caught.emit()
	elif _away > lost_seconds:
		done = true
		lost.emit("Se te escapó")
	elif _d > float(RaceManager.lines[String(_step["route"])]["finish_d"]):
		done = true
		lost.emit("Se perdió entre las calles de San Lucero")
