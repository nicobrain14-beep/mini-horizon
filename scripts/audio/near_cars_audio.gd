class_name NearCarsAudio
extends Node3D
## Engines of the cars around you (rivals and traffic): a few voices that follow the nearest ones, with the
## Doppler effect as they go by. The revs come from the speed, because distant traffic has no real engine.

@export var car_path: NodePath
@export var voices: int = 5
@export var reach: float = 90.0
@export var check_seconds: float = 0.3
@export var volume_db: float = -4.0

var _car: Node3D
var _slots: Array[Dictionary] = []                    # player, car, last position, speed
var _check: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as Node3D
	for i in voices:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"Motor"
		p.unit_size = 7.0
		p.max_distance = reach * 1.3
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		p.volume_db = -80.0
		add_child(p)
		_slots.append({"player": p, "car": null, "last": Vector3.ZERO, "speed": 0.0, "base": 1000.0, "gain": 0.0})


func _process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = check_seconds
		_assign()
	for s: Dictionary in _slots:
		var p: AudioStreamPlayer3D = s["player"]
		var c: Node3D = s["car"] if is_instance_valid(s["car"]) else null
		var want: float = 1.0 if c != null and c.is_visible_in_tree() else 0.0
		s["gain"] = move_toward(float(s["gain"]), want, delta * 4.0)
		if float(s["gain"]) <= 0.01:
			if p.playing:
				p.stop()
			if want == 0.0:
				s["car"] = null
			continue
		if c == null:
			p.volume_db = volume_db + linear_to_db(float(s["gain"]))
			continue
		var pos := c.get_global_transform_interpolated().origin if c is RigidBody3D else c.global_position
		var step := pos.distance_to(s["last"])
		if step < 12.0 and delta > 0.0:                   # further: it was moved, not driven
			s["speed"] = lerpf(float(s["speed"]), step / delta, 1.0 - exp(-6.0 * delta))
		s["last"] = pos
		p.global_position = pos
		if not p.playing:
			p.play(randf())
		var kmh: float = float(s["speed"]) * 3.6
		var gear: float = floorf(kmh / 38.0)
		var rpm: float = 950.0 + (kmh - gear * 38.0) / 38.0 * 2300.0 + gear * 380.0
		if gear >= 1.0:
			rpm += 900.0
		p.pitch_scale = clampf(lerpf(p.pitch_scale, rpm / float(s["base"]), 1.0 - exp(-9.0 * delta)), 0.4, 2.2)
		p.volume_db = volume_db + linear_to_db(float(s["gain"])) + lerpf(-9.0, 0.0, clampf(kmh / 90.0, 0.0, 1.0))


func _assign() -> void:
	var near: Array = []
	for n: Node in get_tree().get_nodes_in_group(&"cars"):
		var c := n as Node3D
		if c == null or c == _car or not c.is_visible_in_tree():
			continue
		var d := c.global_position.distance_to(_car.global_position)
		if d < reach:
			near.append([d, c])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	near = near.slice(0, voices)
	var wanted: Array = near.map(func(e: Array) -> Node3D: return e[1])
	for s: Dictionary in _slots:
		if s["car"] != null and (not is_instance_valid(s["car"]) or not s["car"] in wanted):
			s["car"] = null
		elif s["car"] != null:
			wanted.erase(s["car"])
	for c: Node3D in wanted:
		for s: Dictionary in _slots:
			if s["car"] == null and float(s["gain"]) <= 0.02:
				var family: String = (c as CarController).engine_family if c is CarController else "i4"
				var layers := EngineBank.layers(family, "on")
				var l: Dictionary = layers[mini(2, layers.size() - 1)]
				(s["player"] as AudioStreamPlayer3D).stream = l["stream"]
				s["base"] = l["rpm"]
				s["car"] = c
				s["last"] = c.global_position
				s["speed"] = 0.0
				break
