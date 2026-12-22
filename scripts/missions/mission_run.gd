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
##   one breaks at zero and the mission fails; a taxi's tip just gets smaller);
## - plane: reach `at` before Toña's plane, which follows the road through the air (MissionFlyer);
## - chase: catch a car that runs away (MissionChase); a "stop" after it can be beside that car (at.ref = "chase");
## - photo: take a picture with the Photo Mode near `at`;
## - comet: a light crosses the sky and falls; get to it before `time` runs out;
## - show: fireworks for `seconds`.
## A step can move the clock (`hour`, and `hour_to` when its time is up) and a mission can bring its own `weather`.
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
var _flyer: MissionFlyer
var _chase: MissionChase
var _route: RaceRoute
var _route_d: float = 0.0
var _day: DayNight
var _weather: Weather
var _hour: float = -1.0                         # the hour now, when the mission sets it
var _hour_wait: float = 0.0


func setup(m: Dictionary, car: CarController, hud: MissionHud) -> void:
	mission = m
	_car = car
	_hud = hud
	if not _car.crashed.is_connected(_on_crashed):
		_car.crashed.connect(_on_crashed)


func begin(with_intro: bool = true) -> void:
	_clear_actors()
	running = true
	total_time = 0.0
	tips = 0
	_hour = -1.0
	_day = get_tree().get_first_node_in_group(&"day_night") as DayNight
	_weather = get_tree().get_first_node_in_group(&"weather") as Weather
	if _weather and mission.has("weather"):
		_weather.hold(String(mission["weather"]))
	_hud.show_mission(String(MapData.event_by_id(String(mission["id"])).get("name", mission["id"])))
	_hud.clear_lines()
	if with_intro:
		for line: String in mission.get("intro", []):
			_hud.say(String(mission.get("giver", "")), line)
	_start_step(0)


## done: finished well (the last line stays on screen, the hour and the weather go on from here).
func stop(done: bool = false) -> void:
	running = false
	_clear_markers()
	_hud.hide_mission()
	if not done:
		_hud.clear_lines()
		_clear_actors()
	MapData.clear_waypoint()
	if _day and _hour >= 0.0:
		if done:
			_day.let_go()
		else:
			_day.release()
	if _weather and mission.has("weather"):
		if done:
			_weather.let_go()
		else:
			_weather.release()
	_hour = -1.0


## The plane, the comet or the runaway of the last mission.
func _clear_actors() -> void:
	for n: Node in [_flyer, _chase]:
		if is_instance_valid(n):
			n.queue_free()
	_flyer = null
	_chase = null
	_route = null


## The step's hour: at once on the first step that has one, then little by little.
func _move_clock(delta: float) -> void:
	if _day == null or not _step.has("hour"):
		return
	var goal := float(_step["hour"])
	if _step.has("hour_to"):
		goal = lerpf(goal, float(_step["hour_to"]), clampf(clock / maxf(float(_step.get("time", 60.0)), 1.0), 0.0, 1.0))
	_hour_wait -= delta
	if _hour >= 0.0 and (_hour_wait > 0.0 or is_equal_approx(_hour, goal)):
		return
	_hour = goal if _hour < 0.0 else move_toward(_hour, goal, maxf(0.06 * (0.4 - _hour_wait), 0.004))
	_hour_wait = 0.4
	_day.hold(_hour)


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
			if not (_step["at"] as Dictionary).has("ref"):
				_add_marker(_step["at"], float(_step.get("radius", 7.0)), true)
				_route_to(_step["at"])
		"plane":
			_add_marker(_step["at"], float(_step["radius"]), true)
			_route_to(_step["at"])
			_route = RaceRoute.from_dict(RaceManager.lines[String(_step["route"])], RaceManager.step)
			_fly("plane", float(RaceManager.lines[String(_step["route"])]["finish_d"]) / _route.length)
		"comet":
			MapData.clear_waypoint()
			_fly("comet", 1.0)
			_flyer.landed.connect(func() -> void:
				if running and String(_step["type"]) == "comet":
					_add_marker(_step["at"], float(_step["radius"]), true)
					_route_to(_step["at"])
					_hud.set_objective(String(_step.get("text_fallen", "Llega antes de que se apague"))))
		"chase":
			MapData.clear_waypoint()
			_chase = MissionChase.new()
			_chase.name = "Chase"
			add_child(_chase)
			_chase.setup(_step, _car)
			_chase.caught.connect(func() -> void:
				if running and String(_step["type"]) == "chase":
					_complete_step())
			_chase.lost.connect(func(why: String) -> void:
				if running:
					_fail(why))
		"photo":
			_route_to(_step["at"])
			var photo := get_tree().get_first_node_in_group(&"photo_mode") as PhotoMode
			if photo and not photo.photo_taken.is_connected(_on_photo):
				photo.photo_taken.connect(_on_photo)
		"show":
			MapData.clear_waypoint()
			get_tree().call_group(&"fireworks", &"show_of", int(_step.get("rockets", 20)))
		"collect":
			_left = (_step["items"] as Array).duplicate()
			for item: Dictionary in _left:
				var mk := _add_marker(item, 2.2, false)
				mk.set_meta(&"item", item)
				mk.add_child(_crate(String(_step.get("model", "caja_piezas"))))
			_route_to(_nearest_item())
		_:
			MapData.clear_waypoint()
	if _step.has("cargo") and String(_step["cargo"]) != "":
		_hud.set_cargo(String(_step["cargo"]), health)


func _physics_process(delta: float) -> void:
	if _car == null or get_tree().paused:
		return
	if not running:
		_after(delta)
		return
	if is_instance_valid(_flyer) and not String(_step["type"]) in ["plane", "comet"]:
		_flyer.advance(delta)
	clock += delta
	total_time += delta
	_move_clock(delta)
	var p := _car.global_position
	var kmh := _car.speed_kmh()
	match String(_step["type"]):
		"speed":
			var goal := float(_step["kmh"])
			_hud.set_info("%d / %d km/h" % [int(kmh), int(goal)])
			if kmh >= goal:
				_complete_step()
		"stop":
			var at := spot_position(_step["at"])
			if (_step["at"] as Dictionary).has("ref") and is_instance_valid(_chase):
				at = _chase.car.global_position
			var d := _flat(p, at)
			_hud.set_distance(d)
			if d < float(_step.get("radius", 7.0)) and kmh < stop_kmh:
				_complete_step()
		"plane":
			_update_plane(p, delta)
		"comet":
			_update_comet(p, kmh, delta)
		"chase":
			_hud.set_cargo("Alcanzado", _chase.share)
			_hud.set_distance(_chase.gap)
		"photo":
			var d := _flat(p, spot_position(_step["at"]))
			_hud.set_distance(d if d > float(_step["radius"]) else -1.0)
		"show":
			if clock >= float(_step["seconds"]):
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
				_fail(String(_step.get("fail", "Se acabó el tiempo")))


func _fly(kind: String, finish_share: float) -> void:
	_flyer = MissionFlyer.new()
	_flyer.name = "Flyer"
	add_child(_flyer)
	_flyer.setup(kind, _step["path"], float(_step["seconds"]), finish_share)
	_flyer.start()


## Against the plane: metres ahead or behind; it wins if it gets there first.
func _update_plane(p: Vector3, delta: float) -> void:
	var finish := float(RaceManager.lines[String(_step["route"])]["finish_d"])
	var d := _route.project(p, -1.0 if clock < 1.0 else _route_d, 90.0)
	_route_d = d
	var lead := d - _flyer.share * finish
	_flyer.advance(delta, float(RaceManager.level()["pace"]) * lerpf(0.8, 1.1, clampf((lead + 260.0) / 420.0, 0.0, 1.0)))
	_hud.set_info(("+%d m" if lead >= 0.0 else "%d m") % int(lead), lead < 0.0)
	_hud.set_distance(maxf(finish - d, 0.0))
	if _flat(p, spot_position(_step["at"])) < float(_step["radius"]) or d >= finish:
		_complete_step()
	elif _flyer.share >= 1.0:
		_fail("La avioneta llegó primero")


func _update_comet(p: Vector3, kmh: float, delta: float) -> void:
	_flyer.advance(delta)
	var left := float(_step["time"]) - clock
	_flyer.set_life(left / float(_step["time"]))
	_hud.set_info(_clock_text(maxf(left, 0.0)), left < warn_seconds)
	if _flyer.flying:
		return
	var d := _flat(p, spot_position(_step["at"]))
	_hud.set_distance(d)
	if d < float(_step["radius"]) and kmh < stop_kmh * 3.0:
		_complete_step()
	elif left <= 0.0:
		_fail(String(_step.get("fail", "Se acabó el tiempo")))


func _on_photo(_path: String) -> void:
	if running and String(_step.get("type", "")) == "photo" \
			and _flat(_car.global_position, spot_position(_step["at"])) < float(_step["radius"]):
		_complete_step()


## Things that go on by themselves after a mission: the plane flies away, the comet's stone stays until you leave.
func _after(delta: float) -> void:
	if is_instance_valid(_flyer):
		_flyer.advance(delta)
		if (_flyer.kind == "plane" and _flyer.is_gone()) or (_flyer.kind == "comet" and _flat(_flyer.global_position, _car.global_position) > 500.0):
			_flyer.queue_free()
			_flyer = null
	if is_instance_valid(_chase) and _chase.gap > 160.0:
		_chase.queue_free()
		_chase = null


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
			note.emit("%s  %d DE %d" % [String(_step.get("word", "PIEZA")), total - _left.size(), total], String(item.get("name", "")), color)
			if _left.is_empty():
				_complete_step()
				return
			_route_to(_nearest_item())
	var near := _nearest_item()
	var count := "%d de %d" % [total - _left.size(), total]
	if _step.has("time"):
		var left := float(_step["time"]) - clock
		_hud.set_info("%s  ·  %s" % [_clock_text(maxf(left, 0.0)), count], left < warn_seconds)
		if left <= 0.0:
			_fail(String(_step.get("fail", "Se acabó el tiempo")))
			return
	else:
		_hud.set_info(count)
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
	if running and is_instance_valid(_chase):
		_chase.bumped()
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


## What the player drives through: a crate (assets/models/festival) with a ring of light around it.
func _crate(model: String) -> Node3D:
	var root := Node3D.new()
	KitMaterials.place(root, model, Transform3D(Basis(Vector3.UP, 0.4), Vector3.ZERO), 400.0, false)
	var glow := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.6
	torus.outer_radius = 1.9
	glow.mesh = torus
	glow.material_override = RaceProps.solid_material(color, 3.0)
	glow.scale = Vector3(1.0, 0.25, 1.0)
	glow.position.y = 0.06
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	return root


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _clock_text(t: float) -> String:
	var s := int(ceil(t))
	return "%d:%02d" % [s / 60, s % 60]
