class_name SpeedBlur
extends CanvasLayer
## The screen's edges blur outwards at high speed (under the HUD, over the 3D picture).

@export var car_path: NodePath
@export var from_kmh: float = 95.0
@export var to_kmh: float = 240.0
@export_range(0.0, 1.0) var strength: float = 1.0

var _car: CarController
var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	layer = -10
	_car = get_node(car_path) as CarController
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://assets/shaders/speed_blur.gdshader")
	_rect.material = _mat
	add_child(_rect)


func _process(delta: float) -> void:
	var want := clampf(inverse_lerp(from_kmh, to_kmh, _car.speed_kmh()), 0.0, 1.0) * strength
	if not bool(SaveManager.setting("speed_blur", true)) or not (get_viewport().get_camera_3d() is CarCamera):
		want = 0.0
	var now: float = _mat.get_shader_parameter("amount") if _mat.get_shader_parameter("amount") != null else 0.0
	now = lerpf(now, want, 1.0 - exp(-4.0 * delta))
	_mat.set_shader_parameter("amount", now)
	_rect.visible = now > 0.02
