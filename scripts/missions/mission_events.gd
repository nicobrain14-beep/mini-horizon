class_name MissionEvents
extends Node3D
## The story missions of Valle Alto (MapData.missions, from tools/world/build_missions.py), in order:
## each one finished opens the next (the map shows the locked ones with what they need).
## - an open mission has a green column of light and a circle where its giver waits; stopping in the circle
##   shows the mission card (ACEPTAR / RECHAZAR);
## - accepted, a MissionRun plays its steps; finished, it pays credits and Fama (a replay pays a share of
##   the credits only), says the giver's last line and opens the next mission;
## - failed (time out, broken cargo), a card offers REINTENTAR (back to the start) or SALIR;
## - the pause menu restarts or leaves it (this node is in the group "activity" while a mission runs).

signal announce(text: String, sub: String, color: Color, stars: int)
signal note(kicker: String, text: String, color: Color)
signal mission_started(mission_id: String)
signal mission_ended(mission_id: String)

const FAIL_PREFIX: String = "fallo:"

@export var car_path: NodePath
@export_group("Start")
@export var join_radius: float = 7.0
@export var join_max_kmh: float = 35.0
@export var check_seconds: float = 0.25
@export_group("Rewards")
@export var replay_share: float = 0.2           ## share of the credits a finished mission pays again

var current: String = ""                        ## the mission being played ("" when none)

var _car: CarController
var _hud: MissionHud
var _card: RaceOfferCard
var _run: MissionRun
var _markers: Dictionary = {}                   # mission id -> Node3D
var _declined: String = ""
var _timer: float = 0.0
var _color: Color


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	_color = MapData.TYPES["historia"]["color"]
	_hud = MissionHud.new()
	_hud.name = "MissionHud"
	_hud.accent = _color
	add_child(_hud)
	_card = RaceOfferCard.new()
	_card.name = "MissionCard"
	add_child(_card)
	_card.accepted.connect(_on_card_accepted)
	_card.declined.connect(_on_card_declined)
	_run = MissionRun.new()
	_run.name = "Run"
	_run.color = _color
	add_child(_run)
	_run.finished.connect(_on_finished)
	_run.note.connect(func(k: String, t: String, c: Color) -> void: note.emit(k, t, c))
	refresh_status()
	RaceManager.race_started.connect(func(_id: String) -> void:
		if current != "":
			_quit())


## Which missions are open, done or locked (from the save), and their markers.
func refresh_status() -> void:
	for id: String in MapData.mission_order:
		var m: Dictionary = MapData.missions[id]
		var e := MapData.event_by_id(id)
		var after := String(m.get("after", ""))
		if SaveManager.mission_done(id):
			e["status"] = "completed"
		elif after == "" or SaveManager.mission_done(after):
			e["status"] = "available"
			e.erase("requires")
		else:
			e["status"] = "locked"
			e["requires"] = "Completa «%s»" % String(MapData.event_by_id(after).get("name", after))
		var want: bool = e["status"] != "locked"
		if want and not _markers.has(id):
			_build_marker(id)
		elif not want and _markers.has(id):
			(_markers[id] as Node3D).queue_free()
			_markers.erase(id)
	# "Completa la historia": the events that wait for the whole story
	var all_done := true
	for id: String in MapData.mission_order:
		all_done = all_done and SaveManager.mission_done(id)
	for e in MapData.events:
		if all_done and e.get("requires", "") == "Completa la historia" and MapData.play_area.has_point(MapData.event_position(e)):
			e["status"] = "available"


func _build_marker(id: String) -> void:
	var m: Dictionary = MapData.missions[id]
	var root := Node3D.new()
	root.name = "Mission_" + id
	add_child(root)
	root.global_transform = MissionRun.start_transform(m["start"], 0.05)
	root.add_child(RaceProps.beacon(_color, 170.0 if not SaveManager.mission_done(id) else 60.0))
	root.add_child(RaceProps.ring(_color, join_radius))
	_markers[id] = root


func _process(delta: float) -> void:
	if _car == null or current != "" or RaceManager.is_racing():
		if _card.is_open() and not _card.race_id.begins_with(FAIL_PREFIX) and current == "":
			_card.close()
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_seconds
	var p := _car.global_position
	var near_id := ""
	var near_dist := INF
	for id: String in _markers:
		var d := MissionRun._flat(p, (_markers[id] as Node3D).global_position)
		if d < near_dist:
			near_dist = d
			near_id = id
	# a declined (or just finished) mission offers itself again once the car has left its circle
	if _declined != "" and (not _markers.has(_declined) \
			or MissionRun._flat(p, (_markers[_declined] as Node3D).global_position) > join_radius + 3.0):
		_declined = ""
	var inside := near_dist < join_radius and _car.speed_kmh() < join_max_kmh
	if inside and _declined != near_id:
		if not _card.is_open():
			_card.open(near_id, _offer(near_id))
	elif _card.is_open() and not _card.race_id.begins_with(FAIL_PREFIX):
		_card.close()


func _offer(id: String) -> Dictionary:
	var m: Dictionary = MapData.missions[id]
	var e := MapData.event_by_id(id)
	var done := SaveManager.mission_done(id)
	var credits := int(m.get("credits", 0))
	var reward := "%s CR  ·  %s FAMA" % [MenuTheme.format_credits(credits), MenuTheme.format_credits(int(m.get("fame", 0)))]
	if m.has("car"):
		reward += "  ·  " + CarCatalog.display_name(CarCatalog.get_car(String(m["car"])))
	if done:
		reward = "%s CR (repetición)" % MenuTheme.format_credits(_replay_credits(credits))
	var diff := int(e.get("difficulty", 1))
	var rows: Array = [["Te lo pide", String(m.get("giver", ""))],
			["Objetivos", str((m["steps"] as Array).size())],
			["Dificultad", "●".repeat(diff) + "○".repeat(maxi(3 - diff, 0))],
			["Recompensa", reward, MenuTheme.ACCENT_2]]
	var best := float(SaveManager.mission_record(id).get("best", -1.0))
	if best > 0.0:
		rows.append(["Tu mejor tiempo", RaceManager.format_time(best)])
	return {"kicker": "Misión de historia" + ("  ·  completada" if done else ""), "color": _color,
			"title": String(e.get("name", id)), "desc": String(e.get("desc", "")), "rows": rows,
			"accept": "ACEPTAR", "decline": "RECHAZAR"}


func _replay_credits(credits: int) -> int:
	return int(round(credits * replay_share / 50.0)) * 50


# ---------------------------------------------------------------- start, finish, fail
func _on_card_accepted(id: String) -> void:
	_card.close(true)
	if id.begins_with(FAIL_PREFIX):
		_start(id.substr(FAIL_PREFIX.length()), false, true)
	else:
		_start(id, true, false)


func _on_card_declined(id: String) -> void:
	_card.close()
	if id.begins_with(FAIL_PREFIX):
		_end(id.substr(FAIL_PREFIX.length()))
	else:
		_declined = id


func _start(id: String, with_intro: bool, teleport: bool) -> void:
	var m: Dictionary = MapData.missions[id]
	if current == "":
		mission_started.emit(id)
	current = id
	add_to_group(&"activity")
	for mid: String in _markers:
		(_markers[mid] as Node3D).visible = false
	if teleport:
		_car.place(MissionRun.start_transform(m["start"]))
		_car.car_reset.emit()
	_run.setup(m, _car, _hud)
	_run.begin(with_intro)


func _on_finished(success: bool, reason: String) -> void:
	var id := current
	if not success:
		_hud.set_objective("")
		_card.open(FAIL_PREFIX + id, {"kicker": "Misión fallida", "color": Color("#ff5a4a"),
				"title": reason, "desc": "Puedes intentarlo otra vez desde el principio.",
				"rows": [], "accept": "REINTENTAR", "decline": "SALIR"})
		return
	var m: Dictionary = MapData.missions[id]
	var first := not SaveManager.mission_done(id)
	var credits := int(m.get("credits", 0)) if first else _replay_credits(int(m.get("credits", 0)))
	var fame := int(m.get("fame", 0)) if first else 0
	credits += _run.tips
	var rec := SaveManager.mission_record(id).duplicate()
	var best := float(rec.get("best", -1.0))
	rec["done"] = true
	rec["runs"] = int(rec.get("runs", 0)) + 1
	if best < 0.0 or _run.total_time < best:
		rec["best"] = _run.total_time
	SaveManager.set_mission_record(id, rec)
	SaveManager.add_credits(credits)
	if fame > 0:
		SaveManager.add_fame(fame)
	var sub := "+%s CR" % MenuTheme.format_credits(credits)
	if fame > 0:
		sub += "  ·  +%s FAMA" % MenuTheme.format_credits(fame)
	if first and m.has("car"):
		var prize := String(m["car"])
		if SaveManager.add_car(prize):
			sub += "  ·  %s" % CarCatalog.display_name(CarCatalog.get_car(prize)).to_upper()
			note.emit("CARRO NUEVO EN TU GARAGE", CarCatalog.display_name(CarCatalog.get_car(prize)), MenuTheme.ACCENT)
		else:
			SaveManager.add_spins(3)
			sub += "  ·  +3 GIROS GRATIS"
	announce.emit("MISIÓN COMPLETADA", sub, _color, -1)
	_end(id, true)
	if first:
		refresh_status()
		var k := MapData.mission_order.find(id)
		if k >= 0 and k + 1 < MapData.mission_order.size():
			var next := MapData.mission_order[k + 1]
			note.emit("NUEVA MISIÓN DE HISTORIA", String(MapData.event_by_id(next).get("name", next)), _color)
		else:
			note.emit("HISTORIA", "¡Terminaste la historia del festival!", _color)


func _end(id: String, done: bool = false) -> void:
	_run.stop(done)
	current = ""
	remove_from_group(&"activity")
	for mid: String in _markers:
		(_markers[mid] as Node3D).visible = true
	_declined = id                                   # no card again until the player drives off
	_timer = 1.0
	mission_ended.emit(id)


func _quit() -> void:
	if _card.is_open():
		_card.close(true)
	if current != "":
		_end(current)


# ---------------------------------------------------------------- the pause menu ("activity" group)
func activity_name() -> String:
	return "MISIÓN"


func restart_activity() -> void:
	if current == "":
		return
	if _card.is_open():
		_card.close(true)
	_start(current, false, true)


func quit_activity() -> void:
	_quit()
