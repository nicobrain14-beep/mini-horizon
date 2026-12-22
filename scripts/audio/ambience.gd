class_name Ambience
extends Node
## The sound of the place: birds by day and crickets at night in the country, wind up in the mountains, waves by
## the water, a murmur where there are people, rain. Everything fades slowly and drops a little when you go
## fast, because the engine and the wind cover it.

@export var car_path: NodePath
@export var people_path: NodePath
@export var check_seconds: float = 0.5
@export var fade_rate: float = 0.9
@export var water_reach: float = 170.0
@export var level_db: Dictionary = {"birds": -6.0, "crickets": -9.0, "wind_trees": -7.0, "waves": -4.0, "river": -6.0, "crowd": -13.0, "rain": -1.0}

var _car: CarController
var _people: NpcManager
var _world: Node
var _players: Dictionary = {}
var _want: Dictionary = {}
var _now: Dictionary = {}
var _check: float = 0.0
## Extra crowd murmur from elsewhere (the festival), 0..1.
var extra_crowd: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_people = get_node_or_null(people_path) as NpcManager
	_world = get_parent()
	for n: String in level_db:
		var p := AudioStreamPlayer.new()
		p.stream = AudioManager.loop(n, AudioManager.AMBIENCE)
		p.bus = &"Ambiente"
		add_child(p)
		_players[n] = p
		_want[n] = 0.0
		_now[n] = 0.0


func _process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = check_seconds
		_listen()
	var cover := lerpf(1.0, 0.45, clampf(_car.speed_kmh() / 160.0, 0.0, 1.0))
	for n: String in _players:
		var goal := float(_want[n]) * (1.0 if n == "rain" else cover)
		_now[n] = lerpf(float(_now[n]), goal, 1.0 - exp(-fade_rate * 2.0 * delta))
		var p: AudioStreamPlayer = _players[n]
		if float(_now[n]) < 0.004:
			if p.playing:
				p.stop()
			continue
		if not p.playing:
			p.play(randf() * maxf(p.stream.get_length() - 1.0, 0.0))
		p.volume_db = float(level_db[n]) + linear_to_db(float(_now[n]))


func _listen() -> void:
	var at := _car.global_position
	var night := DayNight.night
	var rain := 0.0
	var w := _world.get_node_or_null("Weather") as Weather
	if w:
		rain = w.rain
	var crowd := 0
	if _people:
		crowd = _people.people_near(at, 45.0).size()
	var town := clampf(crowd / 8.0, 0.0, 1.0)
	var high := smoothstep(260.0, 620.0, at.y)
	_want["birds"] = (1.0 - night) * (1.0 - high * 0.8) * (1.0 - rain) * (1.0 - town * 0.6)
	_want["crickets"] = night * (1.0 - high) * (1.0 - rain) * (1.0 - town * 0.5)
	_want["wind_trees"] = clampf(0.18 + high + rain * 0.3, 0.0, 1.0)
	_want["crowd"] = clampf(maxf(town * (1.0 - night * 0.5), extra_crowd), 0.0, 1.0)
	_want["rain"] = rain
	var water := INF
	var sea := false
	if _world.has_method(&"water_near"):
		var r: Vector2 = _world.call(&"water_near", at, water_reach)
		water = r.x
		sea = r.y > 0.5
	var close := 1.0 - smoothstep(25.0, water_reach, water)
	_want["waves"] = close if sea else 0.0
	_want["river"] = 0.0 if sea else close * 0.8
