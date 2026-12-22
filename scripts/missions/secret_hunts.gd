class_name SecretHunts
extends Node
## The three secret cars (never in the spins), won by doing something in the world (MapData.secrets, from
## tools/world/build_missions.py; the garage shows a hint for each):
## - Ocelote de Obsidiana ("still"): stopped for a while at the top of the road up the volcano;
## - Fantasma del Kiosco ("laps"): laps around the kiosk of San Lucero, drifting in each, without crashing
##   (a crash, a lap with too little drift, turning back, stopping or going too far starts over);
## - Relámpago en Reversa ("reverse"): a kilometre in reverse without crashing or stopping.
## A car already owned is not hunted again. Progress shows as small cards once a hunt is well on its way.

signal announce(text: String, sub: String, color: Color, stars: int)
signal note(kicker: String, text: String, color: Color)

@export var car_path: NodePath
@export var color: Color = Color("#17e0b5")       ## the secret rarity's colour
@export_group("Rules")
@export var still_kmh: float = 1.5
@export var crash_impact: float = 3.0           ## m/s lost in a hit that spoils a hunt
@export var drift_angle: float = 14.0
@export var drift_min_kmh: float = 25.0
@export var drift_points_per_second: float = 120.0
@export var stop_kmh: float = 4.0               ## slower than this for stop_seconds counts as stopped
@export var stop_seconds: float = 1.5
@export var traffic_radius: float = 14.0        ## while you go round the kiosk no traffic passes this close to it
@export var reverse_min_speed: float = 1.0      ## m/s backwards that counts as reversing
@export var reverse_notes: PackedFloat32Array = PackedFloat32Array([250.0, 500.0, 750.0])

## Set by others (races, missions) to pause the hunts.
var paused: bool = false

var _car: CarController
var _state: Dictionary = {}                      # secret id -> its progress


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	for id: String in MapData.secrets:
		_reset(id)
	if _car:
		_car.crashed.connect(_on_crashed)
		_car.car_reset.connect(func() -> void:
			for id: String in _state:
				_reset(id))


func _physics_process(delta: float) -> void:
	if _car == null or paused or RaceManager.is_racing():
		return
	var fwd := -_car.global_basis.z
	var back := -_car.linear_velocity.dot(fwd) if _car.gear < 0 else 0.0
	update(_car.global_position, _car.speed_kmh(), absf(_car.slip_angle_deg()), back, delta)


## One step of every hunt (the car's position, speed, slip angle in degrees and backwards speed in m/s).
## Public so a test can drive it with made-up numbers.
func update(p: Vector3, kmh: float, slip: float, back: float, delta: float) -> void:
	for id: String in MapData.secrets:
		if SaveManager.owns_car(id):
			continue
		var s: Dictionary = MapData.secrets[id]
		match String(s["kind"]):
			"still":
				_still(id, s, p, kmh, delta)
			"laps":
				_laps(id, s, p, kmh, slip, delta)
			"reverse":
				_reverse(id, s, back, kmh, delta)


func progress(id: String) -> Dictionary:
	return _state.get(id, {})


func _reset(id: String) -> void:
	_state[id] = {"t": 0.0, "angle": 0.0, "prev": INF, "laps": 0, "drift": 0.0, "slow": 0.0, "metres": 0.0, "noted": 0, "clear": false}
	get_tree().call_group(&"traffic", &"keep_out", StringName(id), Vector3.ZERO, 0.0)


func _on_crashed(impact: float) -> void:
	if impact < crash_impact:
		return
	for id: String in _state:
		if String(MapData.secrets[id]["kind"]) != "still":
			_reset(id)


# ---------------------------------------------------------------- the hunts
func _still(id: String, s: Dictionary, p: Vector3, kmh: float, delta: float) -> void:
	var st: Dictionary = _state[id]
	var at: Array = s["pos"]
	var near := Vector2(p.x - float(at[0]), p.z - float(at[2])).length() < float(s.get("radius", 30.0))
	if near and kmh < still_kmh:
		st["t"] = float(st["t"]) + delta
		if float(st["t"]) >= float(s.get("seconds", 10.0)):
			_win(id)
	else:
		st["t"] = 0.0


func _laps(id: String, s: Dictionary, p: Vector3, kmh: float, slip: float, delta: float) -> void:
	var st: Dictionary = _state[id]
	var at: Array = s["pos"]
	var rel := Vector2(p.x - float(at[0]), p.z - float(at[2]))
	if rel.length() > float(s.get("radius", 130.0)):
		if float(st["prev"]) != INF:
			_reset(id)
		return
	# stopped for a while: start over
	st["slow"] = float(st["slow"]) + delta if kmh < stop_kmh else 0.0
	if float(st["slow"]) > stop_seconds:
		if int(st["laps"]) > 0 or absf(float(st["angle"])) > 1.0:
			_reset(id)
		return
	var ang := atan2(rel.x, rel.y)
	if float(st["prev"]) != INF:
		st["angle"] = float(st["angle"]) + wrapf(ang - float(st["prev"]), -PI, PI)
	st["prev"] = ang
	if not st["clear"] and absf(float(st["angle"])) > 1.2:      # going round it: the traffic takes other streets meanwhile
		st["clear"] = true
		get_tree().call_group(&"traffic", &"keep_out", StringName(id), Vector3(float(at[0]), p.y, float(at[2])), traffic_radius)
	if slip >= drift_angle and kmh >= drift_min_kmh:
		st["drift"] = float(st["drift"]) + SkillChain.drift_points(slip, kmh, delta, drift_points_per_second)
	var laps := int(st["laps"])
	var turned := absf(float(st["angle"]))
	if turned < TAU * laps - PI:                     # went back the other way
		_reset(id)
		return
	if turned >= TAU * (laps + 1):
		if float(st["drift"]) < float(s.get("drift_per_lap", 350.0)):
			_reset(id)                               # a lap without enough drifting: start counting again
			_state[id]["prev"] = ang
			return
		st["laps"] = laps + 1
		st["drift"] = 0.0
		if int(st["laps"]) >= int(s.get("laps", 3)):
			_win(id)
		else:
			note.emit("EL KIOSCO", "Vuelta %d de %d derrapando" % [int(st["laps"]), int(s.get("laps", 3))], color)


func _reverse(id: String, s: Dictionary, back: float, kmh: float, delta: float) -> void:
	var st: Dictionary = _state[id]
	if back >= reverse_min_speed:
		st["slow"] = 0.0
		st["metres"] = float(st["metres"]) + back * delta
		var k := int(st["noted"])
		if k < reverse_notes.size() and float(st["metres"]) >= reverse_notes[k]:
			st["noted"] = k + 1
			note.emit("DE REVERSA", "%d m sin parar" % int(reverse_notes[k]), color)
		if float(st["metres"]) >= float(s.get("metres", 1000.0)):
			_win(id)
	else:
		st["slow"] = float(st["slow"]) + delta
		if float(st["slow"]) > stop_seconds and float(st["metres"]) > 0.0:
			_reset(id)


func _win(id: String) -> void:
	_reset(id)
	if not SaveManager.add_car(id):
		return
	SaveManager.set_secret_progress(id, true)
	var car := CarCatalog.get_car(id)
	var name := CarCatalog.display_name(car) if not car.is_empty() else id
	announce.emit("¡CARRO SECRETO!", name, color, -1)
	note.emit("CARRO SECRETO", "%s ya está en tu garage" % name, color)
