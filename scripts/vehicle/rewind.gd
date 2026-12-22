class_name Rewind
extends CanvasLayer
## Rebobinar (R / Y): hold it and your car goes back over its own last seconds, to try a corner again. The rest
## of the world keeps going (in a race the clock and the rivals do not wait: it costs time, but less than a wall).

signal rewound

@export var car_path: NodePath
@export var seconds: float = 12.0                 ## how far back it can go
@export var samples_per_second: float = 24.0
@export var playback: float = 2.6                 ## how many times faster than real time it goes back
@export var enabled: bool = true

var active: bool = false
var _car: CarController
var _log: Array[Dictionary] = []
var _acc: float = 0.0
var _at: float = 0.0
var _tint: ColorRect
var _label: Label


func _ready() -> void:
	layer = 18
	_car = get_node(car_path) as CarController
	_tint = ColorRect.new()
	_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/rewind.gdshader")
	_tint.material = m
	_tint.visible = false
	add_child(_tint)
	_label = MenuTheme.title("REBOBINANDO", 44)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.offset_top = 90.0
	_label.visible = false
	add_child(_label)
	_car.car_reset.connect(func() -> void:
		if not active:
			_log.clear())


func _physics_process(delta: float) -> void:
	var want: bool = enabled and _car.player_controlled and not _car.input_locked and Input.is_action_pressed(&"rewind")
	if active:
		_at -= delta * playback * samples_per_second
		if not want or _at <= 0.0:
			_stop()
			return
		_apply()
		return
	if want and _log.size() > 6:
		active = true
		_at = float(_log.size() - 1)
		_car.rewinding = true
		_tint.visible = true
		_label.visible = true
		return
	_acc += delta
	if _acc >= 1.0 / samples_per_second:
		_acc = 0.0
		_log.append({"t": _car.global_transform, "v": _car.linear_velocity, "w": _car.angular_velocity, "g": _car.gear, "r": _car.rpm})
		if _log.size() > int(seconds * samples_per_second):
			_log.pop_front()


func _apply() -> void:
	var i := clampi(int(_at), 0, _log.size() - 2)
	var a: Dictionary = _log[i]
	var b: Dictionary = _log[i + 1]
	var k := clampf(_at - float(i), 0.0, 1.0)
	_car.global_transform = (a["t"] as Transform3D).interpolate_with(b["t"], k)
	_car.linear_velocity = Vector3.ZERO
	_car.angular_velocity = Vector3.ZERO
	_car.rpm = lerpf(a["r"], b["r"], k)


func _stop() -> void:
	active = false
	_tint.visible = false
	_label.visible = false
	var i := clampi(int(_at), 0, _log.size() - 1)
	var s: Dictionary = _log[i]
	_log.resize(i + 1)
	_car.rewinding = false
	_car.resume(s["t"], s["v"], s["w"], s["g"])
	rewound.emit()
