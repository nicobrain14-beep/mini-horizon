class_name Weather
extends Node3D
## The weather: clear, cloudy, rain, storm and mist, each for a few minutes and with slow changes between them.
## Rain is one particle system around the camera (cheap) and a shader global (`wetness`) that darkens the
## asphalt, makes it shine and fills puddles; the ground stays wet for a while after it stops. Wet roads
## have less grip (CarController.wetness). Storms bring lightning and thunder.

signal changed(kind: String, text: String)       ## a new weather begins

## What each weather sets: clouds 0..1, rain 0..1, mist 0..1, chance, and minutes it lasts.
const KINDS: Dictionary = {
	"clear": {"text": "Despejado", "overcast": 0.0, "rain": 0.0, "mist": 0.0, "weight": 5.0, "minutes": Vector2(6, 11)},
	"cloudy": {"text": "Nublado", "overcast": 0.55, "rain": 0.0, "mist": 0.0, "weight": 1.6, "minutes": Vector2(3, 6)},
	"rain": {"text": "Lluvia", "overcast": 0.95, "rain": 0.6, "mist": 0.12, "weight": 1.2, "minutes": Vector2(3, 5)},
	"storm": {"text": "Tormenta", "overcast": 1.0, "rain": 1.0, "mist": 0.2, "weight": 0.5, "minutes": Vector2(2, 4)},
	"mist": {"text": "Neblina", "overcast": 0.35, "rain": 0.0, "mist": 0.8, "weight": 0.5, "minutes": Vector2(2, 4)},
}

@export var day_path: NodePath
@export var change_seconds: float = 28.0         ## from one weather to the next
@export var wet_seconds: float = 25.0            ## of rain until the road is soaked
@export var dry_seconds: float = 110.0           ## to dry again
@export var first_clear_minutes: float = 5.0     ## the game always starts with good weather
@export_group("Rain")
@export var drops: int = 1500
@export var area: Vector3 = Vector3(26.0, 12.0, 26.0)
@export var fall_speed: float = 17.0

var kind: String = "clear"
var rain: float = 0.0
var wetness: float = 0.0
var _day: DayNight
var _left: float = 300.0
var _from: Vector3 = Vector3.ZERO                # overcast, rain, mist
var _to: Vector3 = Vector3.ZERO
var _t: float = 1.0
var _rng := RandomNumberGenerator.new()
var _drops: GPUParticles3D
var _thunder: float = 8.0
var _held: String = ""
var _before: String = "clear"


func _ready() -> void:
	add_to_group(&"weather")
	_day = get_node(day_path) as DayNight
	_rng.randomize()
	_left = first_clear_minutes * 60.0
	_build_rain()
	_apply()


func _build_rain() -> void:
	_drops = GPUParticles3D.new()
	_drops.name = "Rain"
	_drops.amount = drops
	_drops.lifetime = area.y * 1.5 / fall_speed
	_drops.preprocess = _drops.lifetime
	_drops.local_coords = false
	_drops.emitting = false
	_drops.visibility_aabb = AABB(-area - Vector3(8, 14, 8), area * 2.0 + Vector3(16, 28, 16))
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(area.x, 1.0, area.z)
	pm.direction = Vector3(0.12, -1.0, 0.05)
	pm.spread = 2.0
	pm.initial_velocity_min = fall_speed * 0.9
	pm.initial_velocity_max = fall_speed * 1.1
	pm.gravity = Vector3.ZERO
	_drops.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.62)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/rain.gdshader")
	quad.material = mat
	_drops.draw_pass_1 = quad
	add_child(_drops)


func _process(delta: float) -> void:
	if _held == "":
		_left -= delta
		if _left <= 0.0:
			start(_pick())
	if _t < 1.0:
		_t = minf(_t + delta / change_seconds, 1.0)
	var now := _from.lerp(_to, smoothstep(0.0, 1.0, _t))
	rain = now.y
	var target := 1.0 if rain > 0.12 else 0.0
	wetness = move_toward(wetness, target, delta / (wet_seconds if target > wetness else dry_seconds))
	_day.overcast = now.x
	_day.mist = now.z
	_apply()
	_storm(delta)
	var cam := get_viewport().get_camera_3d()
	if cam and rain > 0.02:
		var v := Vector3.ZERO
		var car := get_tree().get_first_node_in_group(&"player_car") as RigidBody3D
		if car:                                      # it rains where you are going to be
			v = car.linear_velocity * 0.45
		_drops.global_position = cam.global_position + Vector3(v.x, area.y * 0.7, v.z)


func _apply() -> void:
	_drops.emitting = rain > 0.02
	_drops.amount_ratio = clampf(rain, 0.05, 1.0)
	CarController.wetness = wetness
	RenderingServer.global_shader_parameter_set(&"wetness", wetness)
	RenderingServer.global_shader_parameter_set(&"rain_amount", rain)


func _storm(delta: float) -> void:
	_day.flash = maxf(_day.flash - delta * 5.0, 0.0)
	if rain < 0.85:
		return
	_thunder -= delta
	if _thunder <= 0.0:
		_thunder = _rng.randf_range(7.0, 22.0)
		_day.flash = _rng.randf_range(0.5, 1.0)
		var far := _rng.randf_range(0.5, 3.0)
		get_tree().create_timer(far).timeout.connect(func() -> void:
			AudioManager.play("thunder", lerpf(0.0, -10.0, far / 3.0), _rng.randf_range(0.85, 1.1), &"Ambiente"))


func _pick() -> String:
	var sum := 0.0
	for k: String in KINDS:
		sum += float(KINDS[k]["weight"]) if k != kind else 0.0
	var r := _rng.randf() * sum
	for k: String in KINDS:
		if k == kind:
			continue
		r -= float(KINDS[k]["weight"])
		if r <= 0.0:
			return k
	return "clear"


## Begins a weather (with the slow change, or at once).
func start(new_kind: String, at_once: bool = false) -> void:
	var w: Dictionary = KINDS[new_kind]
	_from = Vector3(_day.overcast, rain, _day.mist)
	_to = Vector3(w["overcast"], w["rain"], w["mist"])
	_t = 1.0 if at_once else 0.0
	if at_once:
		rain = _to.y
		wetness = 1.0 if rain > 0.12 else 0.0
	var minutes: Vector2 = w["minutes"]
	_left = _rng.randf_range(minutes.x, minutes.y) * 60.0
	if new_kind != kind:
		kind = new_kind
		changed.emit(kind, String(w["text"]))


## An event with its own weather: it stays until release().
func hold(event_kind: String) -> void:
	if _held == "":
		_before = kind
	_held = event_kind
	start(event_kind, true)


## The held weather turns into another one, slowly (a storm in the middle of a race).
func turn(new_kind: String) -> void:
	if _held != "":
		_held = new_kind
	start(new_kind)


func release() -> void:
	if _held != "":
		_held = ""
		start(_before, true)


## The event is over but its weather stays, until it changes by itself.
func let_go() -> void:
	_held = ""


func text() -> String:
	return String(KINDS[kind]["text"])
