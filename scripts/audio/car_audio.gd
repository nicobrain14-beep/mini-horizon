class_name CarAudio
extends Node
## Everything else you hear from your own car: tyres that squeal on asphalt or throw gravel, the road and
## the wind (they grow with speed), hits, landings, the handbrake and the horn.

@export var car_path: NodePath
@export_group("Tyres")
@export var squeal_db: float = -5.0
@export var gravel_db: float = -4.0
@export var slide_start: float = 2.0                 ## m/s sideways before a tyre squeals
@export var slide_full: float = 8.0
@export_group("Speed")
@export var road_db: float = -11.0
@export var wind_db: float = -7.0
@export var wind_full_kmh: float = 260.0

var _car: CarController
var _squeal: AudioStreamPlayer
var _gravel: AudioStreamPlayer
var _road: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _since_crash: float = 1.0
var _was_handbrake: bool = false


func _ready() -> void:
	_car = get_node(car_path) as CarController
	var spec := CarCatalog.get_car(SaveManager.selected_car())
	var engine := EngineSound.new()
	engine.name = "Engine"
	add_child(engine)
	engine.setup(_car, spec)
	_squeal = _loop("tyre_squeal")
	_gravel = _loop("tyre_gravel")
	_road = _loop("road_noise")
	_wind = _loop("wind")
	_horn = _loop("horn")
	_car.crashed.connect(_on_crash)
	_car.landed.connect(func(impact: float) -> void:
		AudioManager.play_at("thud", _car.global_position, lerpf(-12.0, 0.0, impact), 0.9))
	AudioManager.play("engine_start", -10.0, 1.0, &"Motor")


func _loop(name: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = AudioManager.loop(name)
	p.bus = &"Efectos"
	p.volume_db = -80.0
	add_child(p)
	return p


## Fades a loop to gain (0..1 linear); it stops when it cannot be heard.
func _fade_to(p: AudioStreamPlayer, gain: float, db: float, delta: float, rate: float = 10.0) -> void:
	var now: float = db_to_linear(p.volume_db - db) if p.playing else 0.0
	now = lerpf(now, gain, 1.0 - exp(-rate * delta))
	if now < 0.004 and gain <= 0.0:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play(randf() * maxf(p.stream.get_length() - 0.1, 0.0))
	p.volume_db = db + linear_to_db(maxf(now, 0.0001))


func _process(delta: float) -> void:
	if _car == null:
		return
	_since_crash += delta
	var kmh := _car.speed_kmh()
	var slide: float = 0.0
	var loose: float = 0.0
	var rolling: float = 0.0
	for w: CarWheel in _car.wheels:
		if not w.grounded:
			continue
		var soft: bool = w.surface == &"dirt" or w.surface == &"grass"
		var s: float = clampf((absf(w.slip_lateral) - slide_start) / (slide_full - slide_start), 0.0, 1.0)
		s = maxf(s, w.slip_longitudinal * 0.9)
		if _car.handbrake and not w.is_front and kmh > 12.0:
			s = maxf(s, 0.45)
		if soft:
			loose += 0.25 * (0.35 + 0.65 * s)
		else:
			slide = maxf(slide, s)
			rolling += 0.25
	var v: float = clampf(kmh / wind_full_kmh, 0.0, 1.0)
	_fade_to(_squeal, slide * smoothstep(6.0, 40.0, kmh + slide * 14.0), squeal_db, delta, 14.0)
	_squeal.pitch_scale = lerpf(0.86, 1.12, clampf(kmh / 170.0, 0.0, 1.0)) - 0.06 * slide
	_fade_to(_gravel, loose * smoothstep(3.0, 70.0, kmh), gravel_db, delta)
	_gravel.pitch_scale = lerpf(0.75, 1.25, clampf(kmh / 130.0, 0.0, 1.0))
	_fade_to(_road, rolling * pow(clampf(kmh / 170.0, 0.0, 1.0), 0.9), road_db, delta)
	_road.pitch_scale = lerpf(0.7, 1.35, v)
	_fade_to(_wind, pow(v, 1.7), wind_db, delta)
	_wind.pitch_scale = lerpf(0.8, 1.3, v)
	if _car.handbrake and not _was_handbrake and kmh < 25.0:
		AudioManager.play("handbrake", -12.0)
	_was_handbrake = _car.handbrake
	_fade_to(_horn, 1.0 if _car.player_controlled and Input.is_action_pressed(&"horn") else 0.0, -7.0, delta, 40.0)


func _on_crash(lost: float) -> void:
	if _since_crash < 0.18:
		return
	_since_crash = 0.0
	var hard: float = clampf((lost - 1.5) / 12.0, 0.0, 1.0)
	AudioManager.play_at("crash" if hard > 0.12 else "scrape_hit", _car.global_position, lerpf(-9.0, 3.0, hard), lerpf(1.1, 0.88, hard))
	if hard > 0.45:
		AudioManager.play_at("glass", _car.global_position, lerpf(-10.0, -3.0, hard))
