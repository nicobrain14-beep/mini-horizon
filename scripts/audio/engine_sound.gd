class_name EngineSound
extends Node
## The player's engine: loops recorded at several rpm, two at a time blended by the engine's rpm, on and
## off the throttle. The gear changes cut the power for an instant, and high revs without throttle pop in the
## exhaust of strong cars.

@export var idle_db: float = -13.0
@export var full_db: float = -3.0
@export var off_db: float = -8.0                    ## off the throttle, next to on it
@export var load_rate: float = 14.0
@export var pop_power_hp: float = 220.0             ## engines this strong pop when the throttle closes

var _car: CarController
var _on: Array = []
var _off: Array = []
var _load: float = 0.0
var _rpm: float = 900.0
var _hp: float = 150.0
var _pops: float = 0.0
var _was_open: bool = false


func setup(car: CarController, spec: Dictionary) -> void:
	_car = car
	_hp = float(spec.get("hp", 150))
	var family := EngineBank.family_for(spec)
	_on = _players(EngineBank.layers(family, "on"))
	_off = _players(EngineBank.layers(family, "off"))
	_car.gear_changed.connect(_on_gear)


func _players(layers: Array) -> Array:
	var out: Array = []
	for l: Dictionary in layers:
		var p := AudioStreamPlayer.new()
		p.stream = l["stream"]
		p.bus = &"Motor"
		p.volume_db = -80.0
		add_child(p)
		out.append({"player": p, "rpm": l["rpm"]})
	return out


func _on_gear(gear: int) -> void:
	if gear <= 1:
		return
	AudioManager.play("shift", -9.0, randf_range(0.9, 1.1), &"Motor")
	if _hp >= pop_power_hp and _car.throttle > 0.8:
		_pop(-7.0)


func _pop(db: float) -> void:
	AudioManager.play("exhaust_pop", db, randf_range(0.8, 1.25), &"Motor")
	_car.exhaust_popped.emit()


func _process(delta: float) -> void:
	if _car == null:
		return
	var throttle: float = 0.0 if _car.is_shifting() else _car.throttle
	if _car.rpm >= _car.redline_rpm - 30.0:              # the limiter: the engine stutters
		throttle *= 0.35 if int(Time.get_ticks_msec() / 45) % 2 == 0 else 1.0
	_load = lerpf(_load, throttle, 1.0 - exp(-load_rate * delta))
	_rpm = lerpf(_rpm, _car.rpm, 1.0 - exp(-22.0 * delta))
	var level: float = clampf((_rpm - _car.idle_rpm) / (_car.redline_rpm - _car.idle_rpm), 0.0, 1.0)
	var db: float = lerpf(idle_db, full_db, pow(level, 0.6))
	_blend(_on, _rpm, sqrt(_load), db)
	_blend(_off, _rpm, sqrt(1.0 - _load), db + off_db * level)
	_crackle(delta, throttle, level)


func _blend(bank: Array, rpm: float, gain: float, db: float) -> void:
	for i in bank.size():
		var at: float = bank[i]["rpm"]
		var w: float = 0.0
		if rpm <= at:
			var lo: float = bank[i - 1]["rpm"] if i > 0 else 0.0
			w = 1.0 if i == 0 else clampf((rpm - lo) / (at - lo), 0.0, 1.0)
		else:
			w = 1.0 if i == bank.size() - 1 else clampf((bank[i + 1]["rpm"] - rpm) / (float(bank[i + 1]["rpm"]) - at), 0.0, 1.0)
		var g: float = sin(w * PI * 0.5) * gain
		var p: AudioStreamPlayer = bank[i]["player"]
		if g < 0.004:
			if p.playing:
				p.stop()
			continue
		if not p.playing:
			p.play(randf() * p.stream.get_length() * 0.9)
		p.volume_db = db + linear_to_db(g)
		p.pitch_scale = clampf(rpm / at, 0.4, 2.2)


func _crackle(delta: float, throttle: float, level: float) -> void:
	if _hp < pop_power_hp:
		return
	if throttle > 0.7:
		_was_open = true
	elif throttle < 0.1 and _was_open:
		_was_open = false
		if level > 0.55:
			_pops = randf_range(0.25, 0.7)
	if _pops > 0.0:
		_pops -= delta
		if randf() < delta * 11.0:
			_pop(randf_range(-14.0, -8.0))
