class_name RaceSession
extends Node3D
## One race at its start line, from the rivals waiting to the results:
## STAGED     the player is near: rivals wait on the grid (their cars load in the background), the
##            crowd chats and waves, the SALIDA / META arches stand over the road;
## INTRO      accepted: a cut to black, everyone on the grid, a camera sweeps over the cars with the
##            race's name;
## COUNTDOWN  behind the player's car: 3, 2, 1, ¡YA! (cars held on the brakes, the crowd cheers);
## RACING     checkpoints in order (the next ones stand as gates over the road and show on the
##            minimap), laps, places, time; R puts the car back on the route;
## FINISHED   past the line: the car slows down by itself, the others' times are worked out;
## RESULTS    places, times, prize and record; CONTINUAR (back to free roam) or REPETIR.
## RaceEvents creates it, starts it (begin) and frees it when `ended` comes.

signal ended(race_id: String)

enum Phase { STAGED, INTRO, COUNTDOWN, RACING, FINISHED, RESULTS }


class Runner:
	var car: CarController
	var name: String = ""
	var car_name: String = ""
	var color: Color = Color.WHITE
	var player: bool = false
	var driver: RivalDriver
	var slot: int = 0
	var d: float = 0.0                 # where it is along the route (wrapped)
	var progress: float = 0.0          # metres past the start line, laps included (negative on the grid)
	var next_cp: int = 0
	var finish_time: float = -1.0
	var out: int = 0                   # elimination: the place it was left in when it was sent off (0 = still in)

	func finished() -> bool:
		return finish_time >= 0.0


@export_group("Rivals")
## Share of the tyres' grip the rivals dare to use in corners: the back of the grid .. the front.
@export var rival_grip_share: Vector2 = Vector2(0.72, 0.84)
## Rivals far ahead of the player ease off by up to this share; far behind they push a little more.
@export var catch_up_ahead: float = 0.12
@export var catch_up_behind: float = 0.06
@export var catch_up_metres: float = 450.0
## Rival cars are picked within this rating of the player's car (wider if there are too few).
@export var rating_window: int = 90
@export var reaction_seconds: Vector2 = Vector2(0.05, 0.35)
@export var name_tag_distance: float = 70.0
## La Leyenda (a race with "legend"): its car's rating above the player's, and its grip share.
@export var legend_rating_step: int = 80
@export var legend_grip_share: float = 0.9
@export_group("Timing")
@export var intro_seconds: float = 3.4
@export var countdown_seconds: float = 1.0
@export var results_delay: float = 2.4
@export_group("Checkpoints")
@export var gates_ahead: int = 2
@export var gate_color: Color = Color(0.25, 0.85, 1.0)

var race_id: String = ""
var data: Dictionary = {}
var route: RaceRoute
var player: CarController
var player_camera: Camera3D
var hud: RaceHud
var phase: Phase = Phase.STAGED
var runners: Array[Runner] = []
var marks: PackedFloat32Array = PackedFloat32Array()   # progress at every checkpoint, laps included; last = finish
var clock: float = 0.0
var grid: Vector3 = Vector3(8.0, 8.5, 2.4)             # first row behind the line, row gap, half the side gap

var _me: Runner
var _rng := RandomNumberGenerator.new()
var _start_d: float = 0.0
var _finish_d: float = 0.0                       # a sprint's finish line (the route runs on past it)
var _cars_to_load: Array[Dictionary] = []
var _arriving: Array[Runner] = []
var _spawned: bool = false
var _crowd: RaceCrowd
var _gates: Array[Node3D] = []
var _intro_cam: Camera3D
var _phase_timer: float = 0.0
var _count: int = 3
var _order_timer: float = 0.0
var _result: Dictionary = {}
var _event_id: String = ""
var _ghost: RaceGhost
var _elimination: bool = false                   # the last one is out at the end of every lap
var _duel: Dictionary = {}                       # one named rival with their own car and words
var _day: DayNight
var _weather: Weather
var _changed: bool = false                       # "weather_change" already happened
var _legend: bool = false                        # La Leyenda: one rival, the best of the lot, no easing off
var _body: Node3D


## Stages the race `id` near the player (called by RaceEvents).
func setup(id: String, p_player: CarController, p_camera: Camera3D, p_hud: RaceHud, p_grid: Vector3) -> void:
	race_id = id
	name = "Race_" + id
	data = RaceManager.race(id)
	route = RaceManager.route(id)
	player = p_player
	player_camera = p_camera
	hud = p_hud
	grid = p_grid
	_event_id = String(data["event"])
	_legend = bool(data.get("legend", false))
	_duel = data.get("duel", {})
	_elimination = String(data.get("mode", "")) == "elimination"
	_day = get_tree().get_first_node_in_group(&"day_night") as DayNight
	_weather = get_tree().get_first_node_in_group(&"weather") as Weather
	_start_d = float(data.get("start_d", 0.0))
	_finish_d = float(data.get("finish_d", route.length))
	_rng.seed = hash(id) + Time.get_ticks_msec()
	var laps := int(data["laps"])
	var length := route.length if route.closed else _finish_d - _start_d
	for lap in laps:
		for cp: Variant in data["checkpoints"]:
			marks.append(lap * length + (float(cp) - _start_d))
	_build_props()
	_pick_rivals(int(data.get("rivals", 5)))
	_me = Runner.new()
	_me.car = player
	_me.player = true
	_me.name = "Tú"
	_me.slot = int(data.get("rivals", 5))
	var spec := CarCatalog.get_car(SaveManager.selected_car())
	_me.car_name = CarCatalog.display_name(spec) if not spec.is_empty() else "Tu carro"
	_me.color = MenuTheme.ACCENT
	_ghost = RaceGhost.new()
	_ghost.name = "Ghost"
	add_child(_ghost)
	_body = player.get_node_or_null("Body") as Node3D


## Grid slot k (0 = pole): distance along the route and metres to the right.
static func slot_position(k: int, start_d: float, p_grid: Vector3, hw: float) -> Vector2:
	var row := floori(k / 2.0)
	var side := (-1.0 if k % 2 == 0 else 1.0) * minf(p_grid.z, maxf(hw - 1.6, 0.8))
	return Vector2(start_d - p_grid.x - row * p_grid.y, side)


# ---------------------------------------------------------------- staging
func _build_props() -> void:
	var hw := route.half_width_at(_start_d)
	var arch := RaceProps.arch(hw * 2.0 + 2.4, "SALIDA" if not route.closed else "META")
	arch.transform = route.transform_at(_start_d)
	add_child(arch)
	if not route.closed:
		var fin := RaceProps.arch(route.half_width_at(_finish_d) * 2.0 + 2.4, "META")
		fin.transform = route.transform_at(_finish_d)
		add_child(fin)
	_crowd = RaceCrowd.new()
	_crowd.name = "Crowd"
	add_child(_crowd)
	_crowd.setup(route, _start_d, hash(race_id) & 0xffff)


func _pick_rivals(n: int) -> void:
	var mine := CarCatalog.get_car(SaveManager.selected_car())
	var my_rating := int(CarCatalog.stats(mine)["rating"]) if not mine.is_empty() else 400
	var window := rating_window
	var pool: Array[Dictionary] = []
	while pool.size() < n and window < 2000:
		pool.clear()
		for c: Dictionary in CarCatalog.cars():
			if c["id"] == mine.get("id", "") or c["rarity"] == "secret":
				continue
			if absi(int(CarCatalog.stats(c)["rating"]) - my_rating) <= window:
				pool.append(c)
		window *= 2
	# dirt races: cars made for dirt first
	var dirt := String(data.get("surface", "asphalt")) == "dirt"
	pool.shuffle()
	if dirt:
		var tuning := CarTuning.get_default()
		pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(String(a["body"]) in tuning.dirt_bodies) > int(String(b["body"]) in tuning.dirt_bodies))
	var picked := pool.slice(0, n)
	if _legend:                                      # a car a good step above the player's
		var all := CarCatalog.cars().filter(func(c: Dictionary) -> bool:
			return c["rarity"] != "secret" and c["id"] != mine.get("id", ""))
		all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return absi(int(CarCatalog.stats(a)["rating"]) - my_rating - legend_rating_step) \
					< absi(int(CarCatalog.stats(b)["rating"]) - my_rating - legend_rating_step))
		picked.assign(all.slice(0, 1))
	if not _duel.is_empty() and CarCatalog.has_car(String(_duel["car"])):
		picked.assign([CarCatalog.get_car(String(_duel["car"]))])
	picked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:    # the best cars at the front of the grid
		return int(CarCatalog.stats(a)["rating"]) > int(CarCatalog.stats(b)["rating"]))
	var names := Array(RaceManager.rival_names)
	names.shuffle()
	var skins: Array = CarSkins.SKINS.map(func(s: Dictionary) -> String: return String(s["id"]))
	for i in picked.size():
		var c: Dictionary = picked[i]
		if not _duel.is_empty():
			_cars_to_load.append({"spec": c, "name": String(_duel["name"]), "slot": i, "skin": String(_duel.get("skin", CarSkins.DEFAULT_SKIN))})
			continue
		_cars_to_load.append({"spec": c, "name": "La Leyenda" if _legend else String(names[i % names.size()]), "slot": i,
				"skin": "flamas" if _legend else (CarSkins.DEFAULT_SKIN if _rng.randf() < 0.45 else String(skins[_rng.randi() % skins.size()]))})


func _process(delta: float) -> void:
	if not _spawned:
		_spawn_next()
	match phase:
		Phase.INTRO:
			_phase_timer -= delta
			_move_intro_camera(delta)
			if _phase_timer <= 0.0:
				_start_countdown()
		Phase.COUNTDOWN:
			_phase_timer -= delta
			if _phase_timer <= 0.0:
				_count -= 1
				_phase_timer = countdown_seconds
				hud.countdown(_count)
				if _count <= 0:
					_go()
		Phase.FINISHED:
			_phase_timer -= delta
			if _phase_timer <= 0.0:
				_show_results()
		Phase.RESULTS:
			if Input.is_action_just_pressed(&"race_decline") and not get_tree().paused:
				retry()


## The rivals arrive one per frame, so there is no hitch. They load on the main thread on purpose: loading a scene
## with materials on another thread can deadlock with a shader being compiled (Godot 4.7), and the game freezes.
func _spawn_next() -> void:
	if _arriving.size() < _cars_to_load.size():
		_spawn_rival(_cars_to_load[_arriving.size()])
		return
	_spawned = true
	runners.assign(_arriving)
	runners.append(_me)
	var cars: Array[CarController] = []
	for r in runners:
		cars.append(r.car)
	for r in runners:
		if r.driver:
			r.driver.others = cars.filter(func(c: CarController) -> bool: return c != r.car)


func _spawn_rival(e: Dictionary) -> void:
	var tuning := CarTuning.get_default()
	var surface := String(data.get("surface", "asphalt"))
	var count := _cars_to_load.size()
	var spec: Dictionary = e["spec"]
	var car: CarController = load("res://scenes/vehicles/car.tscn").instantiate()
	car.name = "Rival_%s" % String(e["name"]).replace(" ", "_")
	car.add_to_group(&"race_cars")                       # the traffic keeps clear of them
	tuning.apply(car, spec, String(e["skin"]))
	car.player_controlled = false
	car.input_locked = true
	var r := Runner.new()
	r.car = car
	r.name = String(e["name"])
	r.car_name = CarCatalog.display_name(spec)
	r.color = Color(String(spec.get("color", "#cccccc")))
	r.slot = int(e["slot"])
	var share := lerpf(rival_grip_share.y, rival_grip_share.x, float(r.slot) / maxf(count - 1, 1))
	if _legend:
		share = legend_grip_share
	elif not _duel.is_empty():
		share = float(_duel.get("grip", 0.8))
	share = clampf(share + float(RaceManager.level()["grip"]), 0.5, 0.98)
	r.driver = RivalDriver.new(car, route, surface, float(spec.get("top_kmh", 200)) / 3.6, share)
	r.driver.lane = slot_position(r.slot, _start_d, grid, 4.0).y * 0.5
	var slot := slot_position(r.slot, _start_d, grid, route.half_width_at(_start_d))
	car.transform = _ground_transform(slot.x, slot.y)
	add_child(car)
	_add_name_tag(car, r.name)
	_arriving.append(r)


func _add_name_tag(car: CarController, text: String) -> void:
	var tag := Label3D.new()
	tag.name = "NameTag"
	tag.text = text
	tag.font = MenuTheme.FONT_BOLD
	tag.font_size = 44
	tag.pixel_size = 0.006
	tag.outline_size = 10
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.fixed_size = false
	tag.position = Vector3(0.0, 2.3, 0.0)
	tag.visibility_range_end = name_tag_distance
	tag.modulate = Color(1, 1, 1, 0.92)
	car.add_child(tag)


## Standing on the road at d, `side` metres to the right (the ground found with a ray, not the cars).
func _ground_transform(d: float, side: float, lift: float = 0.75) -> Transform3D:
	var t := route.transform_at(d, side)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(t.origin + Vector3.UP * 8.0, t.origin + Vector3.DOWN * 12.0, 1)
	var skip: Array[RID] = []
	for r in runners + _arriving:
		skip.append(r.car.get_rid())
	if player:
		skip.append(player.get_rid())
	q.exclude = skip
	var hit := space.intersect_ray(q)
	if hit:
		t.origin.y = float(hit["position"].y)
	t.origin.y += lift
	return t


func is_ready_to_start() -> bool:
	return _spawned


# ---------------------------------------------------------------- start
## The player accepted: to the grid, the intro, the countdown.
func begin() -> void:
	if phase != Phase.STAGED and phase != Phase.RESULTS:
		return
	phase = Phase.INTRO
	_phase_timer = INF                                         # the intro starts once the screen is dark
	RaceManager.begin(race_id)
	await hud.fade(true, 0.35)
	_hold_conditions()
	_reset_runners()
	_ghost.hide_ghost()
	MapData.set_race_route(route.map_points(4, _finish_d), _finish_point(), _event_id)
	_update_gates()
	hud.hide_results()
	hud.show_race(false)
	var ev := RaceManager.event_of(race_id)
	hud.show_title(String(ev.get("name", race_id)).to_upper(), RaceManager.describe(race_id) if _duel.is_empty() else "«%s»" % String(_duel["say"]))
	_crowd.cheer(false)
	_start_intro_camera()
	_phase_timer = intro_seconds
	hud.fade(false, 0.5)


## The race's own hour and weather (races.json "hour", "weather"); they go back when the player leaves.
func _hold_conditions() -> void:
	_changed = false
	if _day and data.has("hour"):
		_day.hold(float(data["hour"]))
	if _weather and data.has("weather"):
		_weather.hold(String(data["weather"]))


func _release_conditions() -> void:
	if _day and data.has("hour"):
		_day.release()
	if _weather and data.has("weather"):
		_weather.release()


## While racing: the clock moves from "hour" to "hour_to", and the weather turns at a share of the way.
func _move_conditions() -> void:
	var share := clampf(_me.progress / maxf(marks[marks.size() - 1], 1.0), 0.0, 1.0)
	if _day and data.has("hour_to"):
		_day.hold(lerpf(float(data["hour"]), float(data["hour_to"]), share))
	if _weather and not _changed and data.has("weather_change") and share > float(data["weather_change"][0]):
		_changed = true
		_weather.turn(String(data["weather_change"][1]))
		hud.message(String(Weather.KINDS[data["weather_change"][1]]["text"]).to_upper() + "  ·  EL PISO SE PONE RESBALOSO", Color(0.6, 0.85, 1.0), 2.6)


## Elimination: once everybody but one has closed a lap, that one is out.
func _eliminate() -> void:
	var still := runners.filter(func(r: Runner) -> bool: return r.out == 0)
	if still.size() <= 2:                                      # the last lap is a race to the line
		return
	var lap := runners.size() - still.size() + 1
	var behind := still.filter(func(r: Runner) -> bool: return r.progress < lap * route.length)
	if behind.size() != 1:
		return
	var last: Runner = behind[0]
	last.out = still.size()
	if last.player:
		_player_finished()
		return
	hud.message("%s QUEDA FUERA" % last.name.to_upper(), MenuTheme.ACCENT_2, 2.2)
	_send_off(last, true)


## A rival out of an elimination race leaves the road at once (a car stopped there would block the next lap).
func _send_off(r: Runner, gone: bool) -> void:
	if gone:
		r.driver.driving = false
		r.car.global_position += Vector3.UP * 400.0
	r.car.freeze = gone
	r.car.visible = not gone


func _reset_runners() -> void:
	clock = 0.0
	_result = {}
	for r in runners:
		var slot := slot_position(r.slot, _start_d, grid, route.half_width_at(_start_d))
		r.d = route.wrap_d(slot.x)
		r.progress = slot.x - _start_d
		r.next_cp = 0
		r.finish_time = -1.0
		r.out = 0
		r.car.input_locked = true
		r.car.place(_ground_transform(slot.x, slot.y))
		if r.driver:
			_send_off(r, false)
			r.driver.driving = false
			r.driver.cooling_down = false
	player.player_controlled = true
	player.respawn_override = _player_respawn
	_me.driver = null
	player.car_reset.emit()                                    # the chase camera cuts behind the car


func _start_intro_camera() -> void:
	if _intro_cam == null:
		_intro_cam = Camera3D.new()
		_intro_cam.name = "IntroCamera"
		_intro_cam.fov = 58.0
		add_child(_intro_cam)
	_intro_cam.set_meta(&"t", 0.0)
	_move_intro_camera(0.0)
	_intro_cam.make_current()


## A slow sweep across the front of the grid, looking back at the cars.
func _move_intro_camera(delta: float) -> void:
	if _intro_cam == null:
		return
	var t: float = float(_intro_cam.get_meta(&"t", 0.0)) + delta / maxf(intro_seconds, 0.1)
	_intro_cam.set_meta(&"t", t)
	var e := smoothstep(0.0, 1.0, clampf(t, 0.0, 1.0))
	var look_d := _start_d - grid.x - grid.y
	var hw := route.half_width_at(_start_d)
	var from := route.position_at(_start_d + 16.0 - e * 6.0) + route.right_at(_start_d) * lerpf(hw + 4.0, -hw - 3.0, e) + Vector3.UP * lerpf(2.2, 4.5, e)
	_intro_cam.global_position = from
	_intro_cam.look_at(route.position_at(look_d) + Vector3.UP * 0.8)


func _start_countdown() -> void:
	phase = Phase.COUNTDOWN
	hud.hide_title()
	player_camera.make_current()
	player.car_reset.emit()
	_count = 3
	_phase_timer = countdown_seconds
	hud.countdown(3)
	_crowd.cheer(true)


func _go() -> void:
	phase = Phase.RACING
	clock = 0.0
	hud.show_race(true)
	_ghost.start_recording()
	var line := get_tree().get_first_node_in_group(&"road_line") as RoadLine
	if line:
		line.start_race(route, String(data.get("surface", "asphalt")), _start_d, _finish_d)
	if _ghost.load_run(race_id):
		_ghost.show_ghost()
		hud.message("CONTRA TU FANTASMA  ·  %s" % RaceManager.format_time(_ghost.best_time), Color(0.55, 0.85, 1.0), 2.5)
	for r in runners:
		r.car.input_locked = false
		if r.driver:
			r.driver.start(_rng.randf_range(reaction_seconds.x, reaction_seconds.y))
	_update_hud()


# ---------------------------------------------------------------- racing
func _physics_process(delta: float) -> void:
	if phase == Phase.RACING or phase == Phase.FINISHED:
		clock += delta
		_ghost.update(clock)
		if phase == Phase.RACING and _body:
			_ghost.record(clock, _body.global_transform)
	if phase < Phase.RACING:
		for r in runners:
			if r.driver:
				r.driver.drive(delta, r.d)
		return
	for r in runners:
		if r.out > 0 and not r.player:
			continue
		_track(r)
		if r.driver:
			if phase == Phase.RACING:
				var gap := r.progress - _me.progress
				r.driver.pace = 1.0 - clampf(gap / catch_up_metres, 0.0, 1.0) * (0.0 if _legend else catch_up_ahead) \
						+ clampf(-gap / catch_up_metres, 0.0, 1.0) * catch_up_behind
				r.driver.pace *= float(RaceManager.level()["pace"])
			r.driver.drive(delta, r.d)
	if phase == Phase.RACING:
		if _elimination:
			_eliminate()
			if phase != Phase.RACING:
				return
		_order_timer -= delta
		if _order_timer <= 0.0:
			_order_timer = 0.2
			_move_conditions()
			_update_hud()
		MapData.route_length = maxf(marks[marks.size() - 1] - _me.progress, 0.0)


## Where a car is on the route, its checkpoints and its finish.
func _track(r: Runner) -> void:
	var nd := route.project(r.car.global_position, r.d, 45.0)
	var step := nd - r.d
	if route.closed:
		if step < -route.length * 0.5:
			step += route.length
		elif step > route.length * 0.5:
			step -= route.length
	r.d = nd
	r.progress += step
	if r.finished() or r.out > 0:
		return
	while r.next_cp < marks.size() and r.progress >= marks[r.next_cp]:
		r.next_cp += 1
		if r.player:
			_player_checkpoint()
	if r.next_cp >= marks.size():
		r.finish_time = clock
		if r.player:
			_player_finished()
		elif r.driver:
			r.driver.cool_down()


func _player_checkpoint() -> void:
	_update_gates()
	if _me.next_cp >= marks.size():
		return
	var laps := int(data["laps"])
	var per_lap := floori(marks.size() / float(laps))
	if laps > 1 and _me.next_cp % per_lap == 0:
		var lap := floori(_me.next_cp / float(per_lap)) + 1
		hud.message("VUELTA %d / %d%s" % [lap, laps, "  ·  ¡ÚLTIMA!" if lap == laps else ""], MenuTheme.ACCENT_2, 2.2)
	else:
		hud.message("CHECKPOINT  %s" % RaceManager.format_time(clock), gate_color.lightened(0.3), 1.4)


func _order() -> Array[Runner]:
	var out := runners.duplicate()
	out.sort_custom(func(a: Runner, b: Runner) -> bool:
		if a.out != b.out:                                   # sent off: behind everybody still in, the later the better
			return a.out == 0 or (b.out != 0 and a.out < b.out)
		if a.finished() and b.finished():
			return a.finish_time < b.finish_time
		if a.finished() != b.finished():
			return a.finished()
		return a.progress > b.progress)
	return out


func _place_of(r: Runner) -> int:
	return _order().find(r) + 1


func _update_hud() -> void:
	var order := _order()
	var rows: Array = []
	for r in order:
		if r.out == 0 or r.player:
			rows.append({"name": r.name, "color": r.color, "player": r.player})
	hud.set_order(rows)
	var laps := int(data["laps"])
	var lap_text := ""
	if laps > 1:
		var per_lap := floori(marks.size() / float(laps))
		lap_text = "VUELTA %d/%d" % [mini(floori(_me.next_cp / float(per_lap)) + 1, laps), laps]
	else:
		lap_text = "CHECKPOINT %d/%d" % [mini(_me.next_cp + 1, marks.size()), marks.size()]
	var best := float(SaveManager.race_record(race_id).get("best", -1.0))
	hud.set_info(order.find(_me) + 1, runners.size() if not _elimination else rows.size(), lap_text, clock if not _me.finished() else _me.finish_time, best)


## Gates over the road for the next checkpoints (the finish is the arch); the next ones on the minimap.
func _update_gates() -> void:
	var shown := 0
	var minimap := PackedVector2Array()
	for k in range(_me.next_cp, marks.size()):
		var d := route.wrap_d(_start_d + marks[k])
		var p := route.position_at(d)
		if minimap.size() < 3:
			minimap.append(Vector2(p.x, p.z))
		var on_arch := k == marks.size() - 1 or (route.closed and absf(fposmod(marks[k], route.length)) < 5.0)
		if on_arch or shown >= gates_ahead:
			continue
		while _gates.size() <= shown:
			var g := RaceProps.gate(1.0, gate_color)
			add_child(g)
			_gates.append(g)
		var gate := _gates[shown]
		var w := route.half_width_at(d) * 2.0 + 1.6
		gate.transform = route.transform_at(d)
		gate.scale = Vector3.ONE
		for c in gate.get_children():                           # posts and bar to the road's width
			var mi := c as MeshInstance3D
			if mi.mesh is CylinderMesh:
				mi.position.x = signf(mi.position.x) * w * 0.5
			elif mi.mesh is QuadMesh:
				var qm := mi.mesh as QuadMesh
				qm.size = Vector2(w, qm.size.y)
			elif mi.mesh is BoxMesh:
				var bm := mi.mesh as BoxMesh
				bm.size = Vector3(w, bm.size.y, bm.size.z)
		gate.visible = true
		shown += 1
	for i in range(shown, _gates.size()):
		_gates[i].visible = false
	MapData.race_checkpoints = minimap


func _finish_point() -> Vector2:
	var p := route.position_at(_finish_d if not route.closed else 0.0)
	return Vector2(p.x, p.z)


## R during the race: back on the route where the car was, facing the right way.
func _player_respawn() -> Transform3D:
	var hw := route.half_width_at(_me.d)
	var side := clampf(route.offset_from(player.global_position, _me.d), -(hw - 1.5), hw - 1.5)
	return _ground_transform(_me.d - 3.0, side, 1.0)


# ---------------------------------------------------------------- finish
func _player_finished() -> void:
	_hide_line()
	phase = Phase.FINISHED
	_phase_timer = results_delay
	var place := _place_of(_me)
	if _me.out > 0:
		hud.show_title("ELIMINADO", "%dº lugar" % place, MenuTheme.TEXT)
	elif not _duel.is_empty():
		hud.show_title("¡GANASTE!" if place == 1 else "PERDISTE", "%s:  «%s»" % [_duel["name"], _duel["win" if place == 1 else "lose"]], MenuTheme.GOOD if place == 1 else MenuTheme.TEXT)
		_phase_timer = results_delay * 1.8
	else:
		hud.show_title("¡META!", "%dº lugar  ·  %s" % [place, RaceManager.format_time(_me.finish_time)], MenuTheme.GOOD if place == 1 else MenuTheme.TEXT)
	hud.cheer_sound()
	_result = RaceManager.submit_result(race_id, _me.finish_time, place)
	if _me.finished() and absf(float(_result.get("best", -1.0)) - _me.finish_time) < 0.0005:   # the best run so far: the new ghost
		if _body:
			_ghost.record(clock, _body.global_transform)
		_ghost.save_run(race_id, _me.finish_time, SaveManager.selected_car())
	_update_hud()
	for g in _gates:
		g.visible = false
	MapData.race_checkpoints = PackedVector2Array()
	# the car rolls on and stops by itself
	player.player_controlled = false
	_me.driver = RivalDriver.new(player, route, String(data.get("surface", "asphalt")), 60.0, 0.6)
	_me.driver.start(0.0)
	_me.driver.cool_down()


func _show_results() -> void:
	phase = Phase.RESULTS
	var rows: Array = []
	for r in _order():
		var t := r.finish_time
		if r.out > 0:
			t = 1.0e6 + r.out                                  # shown as "fuera"
		elif not r.finished():                                    # still racing: its time at its average speed
			var left := marks[marks.size() - 1] - r.progress
			var avg := maxf(r.progress, 1.0) / maxf(clock, 1.0)
			t = clock + left / maxf(avg, 5.0)
		rows.append({"name": r.name, "car": r.car_name, "time": t, "player": r.player, "color": r.color})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time"]) < float(b["time"]))
	# the player's place stays the one they crossed the line in
	var ev := RaceManager.event_of(race_id)
	hud.show_results(String(ev.get("name", race_id)), rows, _result)


## REPETIR: the same race again, from the grid.
func retry() -> void:
	if phase != Phase.RESULTS and phase != Phase.RACING and phase != Phase.COUNTDOWN and phase != Phase.FINISHED:
		return
	phase = Phase.RESULTS
	await begin()


func _hide_line() -> void:
	var line := get_tree().get_first_node_in_group(&"road_line") as RoadLine
	if line:
		line.stop_race()


## CONTINUAR or "salir de la carrera": back to free roam where the player is; the rivals go.
func leave() -> void:
	if phase == Phase.STAGED:
		ended.emit(race_id)
		return
	phase = Phase.STAGED
	_hide_line()
	_ghost.hide_ghost()
	await hud.fade(true, 0.3)
	_release_conditions()
	hud.hide_results()
	hud.show_race(false)
	hud.hide_title()
	player.player_controlled = true
	player.input_locked = false
	player.respawn_override = Callable()
	player_camera.make_current()
	MapData.clear_race_route()
	RaceManager.end()
	ended.emit(race_id)
	hud.fade(false, 0.4)
