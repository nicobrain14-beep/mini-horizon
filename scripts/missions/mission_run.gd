class_name MissionRun
extends Node3D
## One story mission being played (data from MapData.missions, tools/world/build_missions.py): its steps one
## after the other, each with a marker in the world, the GPS route and the objective on the MissionHud.
## Steps:
## - speed: reach `kmh`;
## - stop: stop inside the circle at `at` (radius);
## - drift: score `points` drifting (the same points as the skill chain);
## - collect: drive through every item (any order);
## - deliver: get to `at` and stop before `time` runs out; with a cargo, every hit takes some of it (a fragile
##   one breaks at zero and the mission fails; a taxi's tip just gets smaller).
## Emits finished(true) at the end, or finished(false, why) when time runs out or the cargo breaks.

signal finished(success: bool, reason: String)
signal note(kicker: String, text: String, color: Color)

@export var color: Color = Color("#3ddc84")
@export_group("Steps")
@export var stop_kmh: float = 6.0               ## "stopped" for a stop or a delivery
@export var collect_reach: float = 2.0          ## metres added to an item's radius
@export var warn_seconds: float = 15.0          ## the timer turns red
@export_group("Drift")
@export var drift_angle: float = 14.0
@export var drift_min_kmh: float = 30.0
@export var drift_points_per_second: float = 120.0
@export_group("Cargo")
@export var crash_min: float = 2.0              ## m/s of speed lost before a hit hurts the cargo
@export var damage_per_ms: float = 0.06         ## share of the cargo lost per m/s past crash_min
@export var tip_max: int = 1500                 ## credits a passenger tips when nothing was hit

var mission: Dictionary = {}
var running: bool = false
var step_index: int = -1
var clock: float = 0.0                          ## seconds in the current step
var total_time: float = 0.0
var health: float = 1.0
var tips: int = 0
var drift: float = 0.0

var _car: CarController
var _hud: MissionHud
var _step: Dictionary = {}
var _left: Array = []                           # collect: items not picked up yet
var _markers: Array[Node3D] = []


func setup(m: Dictionary, car: CarController, hud: MissionHud) -> void:
	mission = m
	_car = car
	_hud = hud
	if not _car.crashed.is_connected(_on_crashed):
		_car.crashed.connect(_on_crashed)


func begin(with_intro: bool = true) -> void:
	running = true
	total_time = 0.0
	tips = 0
	_hud.show_mission(String(MapData.event_by_id(String(mission["id"])).get("name", mission["id"])))
	_hud.clear_lines()
	if with_intro:
		for line: String in mission.get("intro", []):
			_hud.say(String(mission.get("giver", "")), line)
	_start_step(0)


func stop() -> void:
	running = false
	_clear_markers()
	_hud.hide_mission()
	_hud.clear_lines()
	MapData.clear_waypoint()


static func start_transform(spot: Dictionary, lift: float = 0.6) -> Transform3D:
	var p: Array = spot["pos"]
	return Transform3D(Basis(Vector3.UP, float(spot.get("yaw", 0.0)) + PI), Vector3(p[0], float(p[1]) + lift, p[2]))


static func spot_position(spot: Dictionary) -> Vector3:
	var p: Array = spot["pos"]
	return Vector3(p[0], p[1], p[2])


# ---------------------------------------------------------------- steps
func _start_step(i: int) -> void:
	_clear_markers()
	step_index = i
	_step = (mission["steps"] as Array)[i]
	clock = 0.0
	drift = 0.0
	health = 1.0
	_hud.set_objective(String(_step.get("text", "")))
	_hud.set_info("")
	_hud.set_cargo("", 1.0)
	_hud.set_distance(-1.0)
	if i > 0 or _step.has("line"):
		_hud.say(String(mission.get("giver", "")) if not _step.has("passenger") else String(_step["passenger"]), String(_step.get("line", "")))
	match String(_step["type"]):
		"stop", "deliver":
			_add_marker(_step["at"], float(_step.get("radius", 7.0)), true)
			_route_to(_step["at"])
		"collect":
			_left = (_step["items"] as Array).duplicate()
			for item: Dictionary in _left:
				var mk := _add_marker(item, 2.2, false)
				mk.set_meta(&"item", item)
				mk.add_child(_crate())
			_route_to(_nearest_item())
		_:
			MapData.clear_waypoint()
	if _step.has("cargo") and String(_step["cargo"]) != "":
		_hud.set_cargo(String(_step["cargo"]), health)


func _physics_process(delta: float) -> void:
	if not running or _car == null or get_tree().paused:
		return
	clock += delta
	total_time += delta
	var p := _car.global_position
	var kmh := _car.speed_kmh()
	match String(_step["type"]):
		"speed":
			var goal := float(_step["kmh"])
			_hud.set_info("%d / %d km/h" % [int(kmh), int(goal)])
			if kmh >= goal:
				_complete_step()
		"stop":
			var d := _flat(p, spot_position(_step["at"]))
			_hud.set_distance(d)
			if d < float(_step.get("radius", 7.0)) and kmh < stop_kmh:
				_complete_step()
		"drift":
			if absf(_car.slip_angle_deg()) >= drift_angle and kmh >= drift_min_kmh:
				drift += SkillChain.drift_points(absf(_car.slip_angle_deg()), kmh, delta, drift_points_per_second)
			var goal := float(_step["points"])
			_hud.set_info("%s / %s pts" % [MenuTheme.format_credits(int(drift)), MenuTheme.format_credits(int(goal))])
			if drift >= goal:
				_complete_step()
		"collect":
			_update_collect(p)
		"deliver":
			var left := float(_step["time"]) - clock
			_hud.set_info(_clock_text(maxf(left, 0.0)), left < warn_seconds)
			var d := _flat(p, spot_position(_step["at"]))
			_hud.set_distance(d)
			if d < float(_step.get("radius", 8.0)) and kmh < stop_kmh:
				_complete_step()
			elif left <= 0.0:
				_fail("Se acabó el tiempo")


func _update_collect(p: Vector3) -> void:
	var total := (_step["items"] as Array).size()
	for mk in _markers.duplicate():
		if not mk.has_meta(&"item"):
			continue
		var item: Dictionary = mk.get_meta(&"item")
		if _flat(p, spot_position(item)) < float(_step.get("radius", 7.0)) + collect_reach:
			_left.erase(item)
			_markers.erase(mk)
			mk.queue_free()
			note.emit("PIEZA  %d DE %d" % [total - _left.size(), total], String(item.get("name", "")), color)
			if _left.is_empty():
				_complete_step()
				return
			_route_to(_nearest_item())
	var near := _nearest_item()
	_hud.set_info("%d de %d" % [total - _left.size(), total])
	_hud.set_distance(_flat(p, spot_position(near)) if not near.is_empty() else -1.0)


func _complete_step() -> void:
	if _step.has("passenger"):
		var tip := int(round(tip_max * health / 50.0)) * 50
		tips += tip
		_hud.say(String(_step["passenger"]), String(_step.get("thanks", "")))
		note.emit("PROPINA", "%s  ·  +%s CR" % [_step["passenger"], MenuTheme.format_credits(tip)], color)
	var next := step_index + 1
	if next >= (mission["steps"] as Array).size():
		running = false
		_clear_markers()
		MapData.clear_waypoint()
		_hud.set_objective("")
		_hud.set_info("")
		_hud.set_cargo("", 1.0)
		_hud.set_distance(-1.0)
		_hud.say(String(mission.get("giver", "")), String(mission.get("outro", "")))
		finished.emit(true, "")
	else:
		_start_step(next)


func _fail(reason: String) -> void:
	running = false
	_clear_markers()
	MapData.clear_waypoint()
	finished.emit(false, reason)


func _on_crashed(impact: float) -> void:
	if not running or not _step.has("cargo") or String(_step["cargo"]) == "":
		return
	if impact <= crash_min:
		return
	health = maxf(health - (impact - crash_min) * damage_per_ms, 0.0)
	_hud.set_cargo(String(_step["cargo"]), health)
	if health <= 0.0 and bool(_step.get("fragile", false)):
		_fail("Se rompió el %s" % String(_step["cargo"]).to_lower())


# ---------------------------------------------------------------- helpers
func _nearest_item() -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for item: Dictionary in _left:
		var d := _flat(_car.global_position, spot_position(item))
		if d < best_d:
			best_d = d
			best = item
	return best


func _route_to(spot: Dictionary) -> void:
	if spot.is_empty():
		MapData.clear_waypoint()
		return
	var p: Array = spot["pos"]
	MapData.set_waypoint(Vector2(p[0], p[2]), String(mission["id"]))


func _add_marker(spot: Dictionary, radius: float, ring: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Target"
	add_child(root)
	root.global_position = spot_position(spot) + Vector3.UP * 0.05
	root.add_child(RaceProps.beacon(color, 140.0, 1.4))
	if ring:
		root.add_child(RaceProps.ring(color, radius))
	_markers.append(root)
	return root


func _clear_markers() -> void:
	for mk in _markers:
		if is_instance_valid(mk):
			mk.queue_free()
	_markers.clear()


## A wooden crate with the part in it (what the player drives through).
func _crate() -> Node3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.1, 0.8, 0.8)
	mi.mesh = box
	mi.material_override = ChallengeProps.textured("weathered_plank_siding", 1.0, Color(0.95, 0.85, 0.7))
	mi.position.y = 0.45
	var glow := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.6
	torus.outer_radius = 1.9
	glow.mesh = torus
	glow.material_override = RaceProps.solid_material(color, 3.0)
	glow.scale = Vector3(1.0, 0.25, 1.0)
	glow.position.y = 0.06
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root := Node3D.new()
	root.add_child(mi)
	root.add_child(glow)
	return root


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _clock_text(t: float) -> String:
	var s := int(ceil(t))
	return "%d:%02d" % [s / 60, s % 60]
