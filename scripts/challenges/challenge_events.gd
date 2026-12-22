class_name ChallengeEvents
extends Node3D
## The challenges of Valle Alto on their real roads (MapData.challenges, from tools/world/build_challenges.py).
## Nothing to accept: drive through and it counts (Horizon's PR stunts), except during races.
## - Radar de Velocidad: the speed when the car crosses the line (either way);
## - Zona de Velocidad / Zona de Derrape / Escalera al Cielo: crossing the start gate starts a run, the end
##   gate scores it (average km/h, drift points, time); leaving the road for a while, turning back or
##   taking far too long loses it;
## - Salto Largo: the distance from the ramp's lip to where the car lands;
## - Letreros de Bonus: drive through one to smash it (it joins the skill chain);
## - Graneros Olvidados: drive up to the barn's doors to find the classic car inside (it goes to the garage);
## - Miradores: reach the ring at the top.
## Each challenge has three stars; every new star pays Fama and credits once. Records in SaveManager; a
## challenge with a star (or a board smashed, a barn or viewpoint found) shows as completed on the map.
## The pieces are built when the car comes near and freed when it goes away.

signal announce(text: String, sub: String, color: Color, stars: int)   ## a result: GameFeed.banner
signal note(kicker: String, text: String, color: Color)                ## a small card: GameFeed.post

const TITLES: Dictionary = {"radar": "RADAR DE VELOCIDAD", "zona_vel": "ZONA DE VELOCIDAD", "derrape": "ZONA DE DERRAPE",
		"cumbre": "ESCALERA AL CIELO", "salto": "SALTO LARGO", "letrero": "LETRERO DE BONUS", "granero": "GRANERO OLVIDADO",
		"mirador": "MIRADOR"}
const ZONES: Array[String] = ["zona_vel", "derrape", "cumbre"]

@export var car_path: NodePath
@export var skills_path: NodePath
@export_group("Distances")
@export var build_distance: float = 650.0
@export var free_distance: float = 850.0
@export var active_distance: float = 300.0      ## challenges this close are checked every physics step
@export var check_seconds: float = 0.5
@export_group("Zones")
@export var off_road: float = 22.0              ## metres past the road edge that count as off the zone
@export var off_seconds: float = 3.0            ## ...for this long, and the run is lost
@export var back_metres: float = 60.0           ## turning back this far loses the run
@export var min_zone_kmh: float = 15.0          ## slower than this on average, the run times out
@export var drift_points_per_second: float = 120.0
@export_group("Jumps")
@export var ramp_length: float = 7.5
@export var ramp_height: float = 1.6
@export var ramp_width: float = 5.0
@export var takeoff_reach: float = 9.0          ## the car must leave the ground this close to the lip
@export_group("Rewards")
@export var fame_per_star: int = 400
@export var credits_share: float = 0.3          ## share of the event's reward, split over the three stars
@export var board_points: int = 400             ## skill points for a smashed board (it joins the chain)
@export var barn_fame: int = 2500
@export var viewpoint_fame: int = 1000
@export var smash_radius: float = 2.8
@export var smash_min_kmh: float = 12.0
@export var barn_reach: float = 13.0            ## metres from the barn's doors
@export var viewpoint_radius: float = 22.0

## Set by others (missions) to keep challenges quiet for a while.
var paused: bool = false

var _car: CarController
var _skills: SkillChain
var _hud: ChallengeHud
var _nodes: Dictionary = {}                     # challenge id -> Node3D in the world
var _ground: Dictionary = {}                    # challenge id -> ground height where it was built
var _near: Array = []                           # challenges within active_distance
var _timer: float = 0.0
var _prev: Vector3 = Vector3.ZERO
var _run: Dictionary = {}                       # the zone being driven: id, t, i, top_i, off, score
var _jump: Dictionary = {}                      # a jump off a ramp: id, lip, f, t


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	_skills = get_node_or_null(skills_path) as SkillChain
	_hud = ChallengeHud.new()
	_hud.name = "ChallengeHud"
	add_child(_hud)
	MapData.lock_unreachable()
	for id: String in MapData.challenges:
		if _done(MapData.challenges[id]):
			_set_completed(id)
	if _car:
		_prev = _car.global_position
		_car.car_reset.connect(func() -> void:
			_cancel_run("")
			_jump.clear())
	RaceManager.race_started.connect(func(_id: String) -> void: _cancel_run(""))


# ---------------------------------------------------------------- state
func _done(c: Dictionary) -> bool:
	var rec := SaveManager.challenge_record(String(c["id"]))
	return int(rec.get("stars", 0)) > 0 or bool(rec.get("found", false))


func _set_completed(id: String) -> void:
	var e := MapData.event_by_id(id)
	if not e.is_empty():
		e["status"] = "completed"


static func stars_for(c: Dictionary, value: float) -> int:
	var s: Array = c.get("stars", [])
	var n := 0
	for i in s.size():
		var target := float(s[i])
		if (value <= target) if c["kind"] == "cumbre" else (value >= target):
			n = i + 1
	return n


static func format_value(c: Dictionary, value: float) -> String:
	match String(c["kind"]):
		"cumbre":
			return RaceManager.format_time(value)
		"derrape":
			return "%s pts" % MenuTheme.format_credits(int(value))
		"salto":
			return "%.1f m" % value
	return "%d km/h" % int(round(value))


# ---------------------------------------------------------------- building near the car
func _process(delta: float) -> void:
	if _car == null:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_seconds
	var p := _car.global_position
	_near.clear()
	for id: String in MapData.challenges:
		var c: Dictionary = MapData.challenges[id]
		var at := _pos(c)
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if c.has("pts"):                                   # a zone: the nearest of its two ends counts
			var e: Array = (c["pts"] as Array)[-1]
			d = minf(d, Vector2(p.x - float(e[0]), p.z - float(e[2])).length())
		if d < build_distance and not _nodes.has(id):
			_build(c)
		elif d > free_distance and _nodes.has(id) and _run.get("id", "") != id:
			(_nodes[id] as Node3D).queue_free()
			_nodes.erase(id)
		if d < active_distance or _run.get("id", "") == id:
			_near.append(c)


func _pos(c: Dictionary) -> Vector3:
	var a: Array = c["pos"]
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _yaw_of(c: Dictionary, at_end: bool = false) -> float:
	return _yaw_along(c["pts"], at_end) if c.has("pts") else float(c.get("yaw", 0.0))


static func _yaw_along(pts: Array, at_end: bool) -> float:
	var i := pts.size() - 2 if at_end else 0
	var a: Array = pts[i]
	var b: Array = pts[i + 1]
	return atan2(float(b[0]) - float(a[0]), float(b[2]) - float(a[2]))


## The ground (terrain, road, sidewalk) under a point, or its own height if nothing is found.
func _ground_at(p: Vector3, up: float = 6.0) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p + Vector3.DOWN * 30.0, NpcManager.GROUND_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if hit else p.y


func _build(c: Dictionary) -> void:
	var id := String(c["id"])
	var kind := String(c["kind"])
	var root := Node3D.new()
	root.name = "Challenge_" + id
	add_child(root)
	_nodes[id] = root
	var at := _pos(c)
	var hw := float(c.get("hw", 5.0))
	match kind:
		"radar":
			at.y = _ground_at(at, 3.0)
			var r := ChallengeProps.radar(hw)
			root.add_child(r)
			r.global_transform = Transform3D(Basis(Vector3.UP, _yaw_of(c)), at)
		"zona_vel", "derrape", "cumbre":
			var title: String = TITLES[kind]
			for end: bool in [false, true]:
				var a: Array = (c["pts"] as Array)[-1 if end else 0]
				var p := Vector3(float(a[0]), float(a[1]), float(a[2]))
				p.y = _ground_at(p, 3.0)
				var both := kind != "cumbre"                     # speed and drift zones are driven either way
				var g := ChallengeProps.zone_gate(hw, "META" if end else title, (title if end else "META") if both else "")
				root.add_child(g)
				g.global_transform = Transform3D(Basis(Vector3.UP, _yaw_of(c, end)), p)
		"salto":
			at.y = _ground_at(at, 3.0)
			var ramp := ChallengeProps.ramp(minf(ramp_width, hw * 2.0 - 0.6), ramp_length, ramp_height)
			root.add_child(ramp)
			ramp.global_transform = Transform3D(Basis(Vector3.UP, _yaw_of(c)), at)
			_ground[id] = at.y
		"letrero":
			if bool(SaveManager.challenge_record(id).get("found", false)):
				return                                       # smashed before: only the empty spot is left
			at.y = _ground_at(at, 8.0) - 0.1
			var b := ChallengeProps.board()
			root.add_child(b)
			b.global_transform = Transform3D(Basis(Vector3.UP, _yaw_of(c)), at)
		"granero":
			var yaw := _yaw_of(c)
			var basis := Basis(Vector3.UP, yaw)
			var top := -INF
			for corner: Vector3 in [Vector3(-5, 0, -7), Vector3(5, 0, -7), Vector3(-5, 0, 7), Vector3(5, 0, 7), Vector3.ZERO]:
				top = maxf(top, _ground_at(at + basis * corner, 20.0))
			at.y = top + 0.05
			var barn := ChallengeProps.barn()
			root.add_child(barn)
			barn.global_transform = Transform3D(basis, at)
			_ground[id] = at.y
			_add_barn_car(root, c, Transform3D(basis, at))
		"mirador":
			if bool(SaveManager.challenge_record(id).get("found", false)):
				return
			at.y = _ground_at(at, 3.0)
			var v := ChallengeProps.viewpoint()
			root.add_child(v)
			v.global_transform = Transform3D(Basis.IDENTITY, at)


## The classic car waiting in a barn (just the model, dusty paint), facing the doors.
func _add_barn_car(root: Node3D, c: Dictionary, barn_t: Transform3D) -> void:
	var spec := CarCatalog.get_car(String(c.get("car", "")))
	if spec.is_empty() or not ResourceLoader.exists(String(spec["scene"])):
		return
	var m := CarModel.new()
	m.name = "BarnCar"
	m.paint_color = Color(spec.get("color", "#8a7a6a")).darkened(0.25).lerp(Color(0.55, 0.5, 0.45), 0.35)
	var skin := CarSkins.shader_params(CarSkins.DEFAULT_SKIN, m.paint_color)
	skin.merge(CarSkins.FINISHES["mate"], true)                # years of dust: no shine
	m.skin = skin
	root.add_child(m)
	m.load_model(load(String(spec["scene"])) as PackedScene)
	m.global_transform = barn_t * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.02, -1.0))


# ---------------------------------------------------------------- checking every step
func _physics_process(delta: float) -> void:
	if _car == null:
		return
	var p := _car.global_position
	var busy := paused or RaceManager.is_racing()
	if busy:
		if not _run.is_empty():
			_cancel_run("")
		_prev = p
		return
	if p.distance_to(_prev) > 30.0:                     # a teleport (reset, fast travel): nothing was crossed
		_prev = p
		return
	for c: Dictionary in _near:
		match String(c["kind"]):
			"radar":
				if _crossed(_prev, p, _pos(c), _yaw_of(c), float(c.get("hw", 5.0)) + 2.0) != 0:
					_score(c, _car.speed_kmh())
			"zona_vel", "derrape", "cumbre":
				if _run.is_empty():
					var way: Array = c["pts"]
					if _crosses_start(way, p, c):
						_start_run(c, way)
					elif String(c["kind"]) != "cumbre":
						way = way.duplicate()
						way.reverse()
						if _crosses_start(way, p, c):
							_start_run(c, way)
			"salto":
				_check_jump(c, delta)
			"letrero":
				_check_board(c)
			"granero":
				_check_barn(c)
			"mirador":
				_check_viewpoint(c)
	if not _run.is_empty():
		_update_run(delta, p)
	_prev = p


## +1 if the step a -> b crossed the line through `center` (across the road, yaw = way of travel) forwards,
## -1 if backwards, 0 if not (or beside the line, more than `half` metres from its middle).
static func _crossed(a: Vector3, b: Vector3, center: Vector3, yaw: float, half: float) -> int:
	var f := Vector2(sin(yaw), cos(yaw))
	var r := Vector2(f.y, -f.x)
	var pa := Vector2(a.x - center.x, a.z - center.z)
	var pb := Vector2(b.x - center.x, b.z - center.z)
	var sa := pa.dot(f)
	var sb := pb.dot(f)
	if signf(sa) == signf(sb) or sa == sb or absf(a.y - center.y) > 8.0:
		return 0
	var t := sa / (sa - sb)
	if absf(pa.lerp(pb, t).dot(r)) > half:
		return 0
	return 1 if sb > sa else -1


# ---------------------------------------------------------------- zones
func _crosses_start(way: Array, p: Vector3, c: Dictionary) -> bool:
	var a: Array = way[0]
	return _crossed(_prev, p, Vector3(float(a[0]), float(a[1]), float(a[2])), _yaw_along(way, false), float(c.get("hw", 5.0)) + 2.0) > 0


## `way`: the zone's points in the order they are being driven.
func _start_run(c: Dictionary, way: Array) -> void:
	_run = {"id": c["id"], "c": c, "pts": way, "t": 0.0, "i": 0, "top": 0, "off": 0.0, "score": 0.0}
	_hud.show_run(TITLES[c["kind"]])
	note.emit("RETO", "%s: ¡empieza!" % (MapData.event_by_id(String(c["id"])).get("name", TITLES[c["kind"]])), ChallengeProps.PURPLE)


func _cancel_run(why: String) -> void:
	if _run.is_empty():
		return
	if why != "":
		announce.emit(TITLES[_run["c"]["kind"]], why, Color(1.0, 0.45, 0.35), -1)
	_run.clear()
	_hud.hide_run()


func _update_run(delta: float, p: Vector3) -> void:
	var c: Dictionary = _run["c"]
	var pts: Array = _run["pts"]
	var kind := String(c["kind"])
	_run["t"] = float(_run["t"]) + delta
	# where along the zone: the nearest point a little around the last one
	var i := int(_run["i"])
	var best := INF
	var best_i := i
	for k in range(maxi(i - 15, 0), mini(i + 25, pts.size())):
		var a: Array = pts[k]
		var d := Vector2(p.x - float(a[0]), p.z - float(a[2])).length_squared()
		if d < best:
			best = d
			best_i = k
	_run["i"] = best_i
	_run["top"] = maxi(int(_run["top"]), best_i)
	var step := float(c.get("length", 400.0)) / maxf(pts.size() - 1, 1)
	var off := sqrt(best) > float(c.get("hw", 5.0)) + off_road
	_run["off"] = float(_run["off"]) + delta if off else 0.0
	if float(_run["off"]) > off_seconds:
		_cancel_run("Te saliste del tramo")
		return
	if (int(_run["top"]) - best_i) * step > back_metres:
		_cancel_run("Te regresaste")
		return
	if float(_run["t"]) > float(c.get("length", 400.0)) / (min_zone_kmh / 3.6):
		_cancel_run("Se acabó el tiempo")
		return
	if kind == "derrape" and _car.air_time() == 0.0:
		var angle := _car.slip_angle_deg()
		var kmh := _car.speed_kmh()
		if angle >= 14.0 and kmh >= 35.0:
			_run["score"] = float(_run["score"]) + SkillChain.drift_points(angle, kmh, delta, drift_points_per_second)
	var value := _run_value(c)
	var stars := stars_for(c, value) if kind != "cumbre" else 3 - mini(3, _stars_lost_climb(c, float(_run["t"])))
	var next := ""
	var s: Array = c["stars"]
	if kind == "cumbre":
		next = "Tiempo para %d estrella%s: %s" % [stars, "" if stars == 1 else "s", RaceManager.format_time(float(s[stars - 1]))] if stars > 0 else "Sin estrellas: sigue hasta la meta"
	elif stars < 3:
		next = "Siguiente estrella: %s" % format_value(c, float(s[stars]))
	else:
		next = "¡Tres estrellas!"
	_hud.set_run(format_value(c, value), stars, next, float(best_i) / maxf(pts.size() - 1, 1))
	# the end gate
	var e: Array = pts[-1]
	if best_i > pts.size() * 0.8 and _crossed(_prev, p, Vector3(float(e[0]), float(e[1]), float(e[2])), _yaw_along(pts, true), float(c.get("hw", 5.0)) + 2.0) > 0:
		var final := _run_value(c)
		_run.clear()
		_hud.hide_run()
		_score(c, final)


func _run_value(c: Dictionary) -> float:
	match String(c["kind"]):
		"derrape":
			return float(_run["score"])
		"cumbre":
			return float(_run["t"])
	# average speed over the part driven
	var step := float(c.get("length", 400.0)) / maxf((c["pts"] as Array).size() - 1, 1)
	return int(_run["top"]) * step / maxf(float(_run["t"]), 0.1) * 3.6


func _stars_lost_climb(c: Dictionary, t: float) -> int:
	var lost := 0
	for target: Variant in c["stars"]:
		if t > float(target):
			lost += 1
	return lost


# ---------------------------------------------------------------- jumps, boards, barns, viewpoints
func _check_jump(c: Dictionary, delta: float) -> void:
	var yaw := _yaw_of(c)
	var f := Vector3(sin(yaw), 0.0, cos(yaw))
	var lip := _pos(c) + f * ramp_length
	lip.y = float(_ground.get(c["id"], lip.y)) + ramp_height
	var p := _car.global_position
	if _jump.is_empty():
		var flat := Vector2(p.x - lip.x, p.z - lip.z)
		if _car.air_time() > 0.05 and flat.length() < takeoff_reach and _car.linear_velocity.dot(f) > 4.0:
			_jump = {"id": c["id"], "lip": lip, "t": 0.0}
		return
	if _jump["id"] != c["id"]:
		return
	_jump["t"] = float(_jump["t"]) + delta
	if _car.air_time() == 0.0:
		var from: Vector3 = _jump["lip"]
		var dist := Vector2(p.x - from.x, p.z - from.z).length()
		var air := float(_jump["t"])
		_jump.clear()
		if air > 0.3:
			_score(c, dist)


func _check_board(c: Dictionary) -> void:
	var id := String(c["id"])
	if not _nodes.has(id) or (_nodes[id] as Node3D).get_child_count() == 0:
		return
	var at := _pos(c)
	var p := _car.global_position
	if Vector2(p.x - at.x, p.z - at.z).length() > smash_radius or _car.speed_kmh() < smash_min_kmh:
		return
	var board := (_nodes[id] as Node3D).get_child(0) as Node3D
	ChallengeProps.board_pieces(board.global_transform, _car.linear_velocity * 0.9, self)
	board.queue_free()
	SaveManager.set_challenge_record(id, {"found": true})
	_set_completed(id)
	if _skills:
		_skills.add_skill("LETRERO DE BONUS", board_points)
	note.emit("LETRERO DE BONUS", "%d de %d rotos" % [_count_found("letrero"), _count_kind("letrero")], ChallengeProps.PINK)


func _check_barn(c: Dictionary) -> void:
	var id := String(c["id"])
	if bool(SaveManager.challenge_record(id).get("found", false)):
		return
	var yaw := _yaw_of(c)
	var door := _pos(c) + Vector3(sin(yaw), 0.0, cos(yaw)) * 7.0
	var p := _car.global_position
	if Vector2(p.x - door.x, p.z - door.z).length() > barn_reach:
		return
	SaveManager.set_challenge_record(id, {"found": true})
	_set_completed(id)
	var spec := CarCatalog.get_car(String(c.get("car", "")))
	var got := false
	if not spec.is_empty():
		got = SaveManager.add_car(String(spec["id"]))
	SaveManager.add_fame(barn_fame)
	var credits := int(float(MapData.event_by_id(id).get("reward", 5000)) * credits_share)
	SaveManager.add_credits(credits)
	var name := CarCatalog.display_name(spec) if not spec.is_empty() else "un carro clásico"
	announce.emit("¡GRANERO OLVIDADO!", ("Encontraste un %s: ya está en tu garage" % name) if got else ("Otro %s: +%s CR" % [name, MenuTheme.format_credits(credits)]), ChallengeProps.PINK, -1)
	note.emit("+%s FAMA  ·  +%s CR" % [MenuTheme.format_credits(barn_fame), MenuTheme.format_credits(credits)], "Granero %d de %d" % [_count_found("granero"), _count_kind("granero")], ChallengeProps.PINK)


func _check_viewpoint(c: Dictionary) -> void:
	var id := String(c["id"])
	if bool(SaveManager.challenge_record(id).get("found", false)):
		return
	var at := _pos(c)
	var p := _car.global_position
	if Vector2(p.x - at.x, p.z - at.z).length() > viewpoint_radius or absf(p.y - at.y) > 10.0:
		return
	SaveManager.set_challenge_record(id, {"found": true})
	_set_completed(id)
	if _nodes.has(id):
		for n: Node in (_nodes[id] as Node3D).get_children():
			n.queue_free()
	SaveManager.add_fame(viewpoint_fame)
	var credits := int(float(MapData.event_by_id(id).get("reward", 2000)) * credits_share)
	SaveManager.add_credits(credits)
	var zone := MapData.zone_at(Vector2(at.x, at.z))
	announce.emit("MIRADOR", "%s%d m de altura" % [(zone + "  ·  ") if zone != "" else "", int(at.y)], ChallengeProps.PINK, -1)
	note.emit("+%s FAMA  ·  +%s CR" % [MenuTheme.format_credits(viewpoint_fame), MenuTheme.format_credits(credits)], "Mirador %d de %d" % [_count_found("mirador"), _count_kind("mirador")], ChallengeProps.PINK)


func _count_kind(kind: String) -> int:
	return MapData.challenges.values().filter(func(c: Dictionary) -> bool: return c["kind"] == kind).size()


func _count_found(kind: String) -> int:
	return MapData.challenges.values().filter(func(c: Dictionary) -> bool:
		return c["kind"] == kind and bool(SaveManager.challenge_record(String(c["id"])).get("found", false))).size()


# ---------------------------------------------------------------- results
## Saves a result; every star reached for the first time pays Fama and credits.
func _score(c: Dictionary, value: float) -> void:
	var id := String(c["id"])
	var rec := SaveManager.challenge_record(id).duplicate()
	var lower := String(c["kind"]) == "cumbre"
	var stars := stars_for(c, value)
	var had_best := rec.has("best")
	var better := not had_best or ((value < float(rec["best"])) if lower else (value > float(rec["best"])))
	if better:
		rec["best"] = value
	var old_stars := int(rec.get("stars", 0))
	rec["stars"] = maxi(old_stars, stars)
	rec["runs"] = int(rec.get("runs", 0)) + 1
	SaveManager.set_challenge_record(id, rec)
	var new_stars := maxi(stars - old_stars, 0)
	var fame := new_stars * fame_per_star
	var credits := int(float(MapData.event_by_id(id).get("reward", 3000)) * credits_share * new_stars / 3.0)
	if new_stars > 0:
		SaveManager.add_fame(fame)
		SaveManager.add_credits(credits)
	if int(rec["stars"]) > 0:
		_set_completed(id)
	var sub := format_value(c, value)
	if better and had_best:
		sub += "  ·  ¡Nuevo récord!"
	elif not better:
		sub += "  ·  Récord: " + format_value(c, float(rec["best"]))
	announce.emit(TITLES[c["kind"]], sub, ChallengeProps.PURPLE, stars)
	if new_stars > 0:
		note.emit("+%d ESTRELLA%s" % [new_stars, "" if new_stars == 1 else "S"], "+%s FAMA  ·  +%s CR" % [MenuTheme.format_credits(fame), MenuTheme.format_credits(credits)], ChallengeProps.PURPLE)
