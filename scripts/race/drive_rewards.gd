class_name DriveRewards
extends CanvasLayer
## Small credit rewards for driving around Valle Alto (until races and missions pay more):
## credits for every kilometre driven and for long drifts, shown as a short "+25 CR" toast
## under the minimap side of the screen. Saved through SaveManager.

@export var car_path: NodePath
@export var credits_per_km: int = 25
@export var drift_min_seconds: float = 1.5
@export var credits_per_drift_second: int = 10
@export var toast_seconds: float = 2.2

var _car: CarController
var _metres: float = 0.0
var _drift_time: float = 0.0
var _toast: Label
var _toast_tw: Tween


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	_toast = MenuTheme.label("", 34, MenuTheme.FONT_TITLE, MenuTheme.ACCENT_2)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.offset_top = 90
	_toast.modulate.a = 0.0
	add_child(_toast)


func _physics_process(delta: float) -> void:
	if _car == null:
		return
	if RaceManager.is_racing():                # races pay their own prize
		_drift_time = 0.0
		return
	var v: float = _car.linear_velocity.length()
	if v < 60.0:                       # no reward for flying after a crash or a teleport
		_metres += v * delta
	if _metres >= 1000.0:
		_metres -= 1000.0
		_give(credits_per_km, "+%d CR  ·  1 km" % credits_per_km)
		SaveManager.set_stat("km", float(SaveManager.stat("km", 0.0)) + 1.0, false)
	if _car.drifting:
		_drift_time += delta
	elif _drift_time > 0.0:
		if _drift_time >= drift_min_seconds:
			var n: int = int(_drift_time * credits_per_drift_second)
			_give(n, "+%d CR  ·  derrape %.1f s" % [n, _drift_time])
		_drift_time = 0.0


func _give(amount: int, text: String) -> void:
	SaveManager.add_credits(amount)
	_toast.text = text
	if _toast_tw:
		_toast_tw.kill()
	_toast.modulate.a = 1.0
	_toast_tw = create_tween()
	_toast_tw.tween_interval(toast_seconds)
	_toast_tw.tween_property(_toast, "modulate:a", 0.0, 0.5)
