class_name CarHud
extends CanvasLayer
## Driving HUD in the bottom-right corner (it stays there at any aspect ratio): the Tachometer dial with the speed and
## the gear. The first few drives also show the keys at the bottom for a moment.

@export var car_path: NodePath
@export var margin: Vector2 = Vector2(58.0, 40.0)      ## from the corner to the dial
@export var hint_seconds: float = 9.0
@export var hint_drives: int = 3                       ## how many times the keys are shown, ever

const KEYS: Array = [["W S", "Acelerar y frenar"], ["A D", "Girar"], ["ESPACIO", "Freno de mano"], ["R", "Rebobinar"],
		["T", "Volver a la calle"], ["C", "Cámara"], ["M", "Mapa"], ["F", "Foto"]]
var _root: Control


func _ready() -> void:
	var car := get_node(car_path) as CarController
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var dial := Tachometer.new()
	dial.car = car
	root.add_child(dial)
	dial.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	dial.offset_left = -dial.custom_minimum_size.x - margin.x
	dial.offset_top = -dial.custom_minimum_size.y - margin.y
	dial.offset_right = -margin.x
	dial.offset_bottom = -margin.y
	car.gear_changed.connect(dial.set_gear)
	dial.set_gear(car.gear)                        # signals do not replay the initial state
	_root = root


## The keys, the first few drives (called when the player gets the car).
func show_hints() -> void:
	var shown := int(SaveManager.stat("hud_hints", 0))
	if shown < hint_drives:
		SaveManager.set_stat("hud_hints", shown + 1, false)
		_show_keys(_root)


func _show_keys(root: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.offset_bottom = -34.0
	root.add_child(row)
	for k: Array in KEYS:
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 8)
		var cap := PanelContainer.new()
		var style := MenuTheme.box(Color(1, 1, 1, 0.92), 4)
		style.content_margin_left = 9.0
		style.content_margin_right = 9.0
		style.content_margin_top = 1.0
		style.content_margin_bottom = 1.0
		cap.add_theme_stylebox_override("panel", style)
		cap.add_child(MenuTheme.label(k[0], 18, MenuTheme.FONT_BOLD, Color(0.05, 0.055, 0.07)))
		pair.add_child(cap)
		var l := MenuTheme.label(k[1], 20, MenuTheme.FONT_SEMI)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("outline_size", 6)
		pair.add_child(l)
		row.add_child(pair)
	var tw := row.create_tween()
	tw.tween_interval(hint_seconds)
	tw.tween_property(row, "modulate:a", 0.0, 0.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_callback(row.queue_free)
