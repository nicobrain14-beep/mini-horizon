class_name MissionHud
extends CanvasLayer
## What the player sees during a story mission:
## - top left: the mission's name, the objective now ("Lleva el paquete a Santa Clara"), a line for the time
##   left or the count ("1 de 3 · Carburador"), the cargo's state (Paquete 80 %) and the distance;
## - bottom centre: subtitles, the giver's lines one after the other ("MARIANA  ¡Eso! Ahora frena...").
## MissionRun drives it.

@export var accent: Color = Color("#3ddc84")
@export var warn_color: Color = Color("#ff5a4a")
@export var subtitle_bottom: float = 250.0
@export var seconds_per_char: float = 0.055
@export var min_line_seconds: float = 2.4

var _panel: PanelContainer
var _title: Label
var _objective: Label
var _info: Label
var _cargo_row: HBoxContainer
var _cargo_name: Label
var _cargo_bar: ProgressBar
var _cargo_fill: StyleBoxFlat
var _distance: Label
var _sub_box: PanelContainer
var _sub_who: Label
var _sub_text: Label
var _lines: Array = []                  # [who, text] waiting to be said
var _line_left: float = 0.0


func _ready() -> void:
	layer = 15
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.04, 0.045, 0.06, 0.74), 6, 0.0, accent, 6, 0, 0, 0))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_panel.offset_left = 40
	_panel.offset_top = 40
	_panel.custom_minimum_size = Vector2(380, 0)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_panel.add_child(box)
	_title = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, accent)
	box.add_child(_title)
	_objective = MenuTheme.label("", 34, MenuTheme.FONT_BOLD)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective.custom_minimum_size = Vector2(420, 0)
	box.add_child(_objective)
	_info = MenuTheme.title("", 44)
	box.add_child(_info)
	_cargo_row = HBoxContainer.new()
	_cargo_row.add_theme_constant_override("separation", 10)
	box.add_child(_cargo_row)
	_cargo_name = MenuTheme.label("", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	_cargo_row.add_child(_cargo_name)
	_cargo_bar = ProgressBar.new()
	_cargo_bar.custom_minimum_size = Vector2(200, 8)
	_cargo_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cargo_bar.show_percentage = false
	_cargo_bar.max_value = 1.0
	_cargo_bar.step = 0.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	_cargo_fill = StyleBoxFlat.new()
	_cargo_fill.bg_color = accent
	_cargo_bar.add_theme_stylebox_override("background", bg)
	_cargo_bar.add_theme_stylebox_override("fill", _cargo_fill)
	_cargo_row.add_child(_cargo_bar)
	_distance = MenuTheme.label("", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	box.add_child(_distance)
	_panel.visible = false
	# subtitles
	_sub_box = PanelContainer.new()
	_sub_box.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.0, 0.0, 0.0, 0.55), 6))
	_sub_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_sub_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sub_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_sub_box.offset_bottom = -subtitle_bottom
	_sub_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_sub_box)
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 12)
	_sub_box.add_child(sub)
	_sub_who = MenuTheme.label("", 28, MenuTheme.FONT_BOLD, accent)
	sub.add_child(_sub_who)
	_sub_text = MenuTheme.label("", 28, MenuTheme.FONT_SEMI)
	sub.add_child(_sub_text)
	_sub_box.visible = false


func _process(delta: float) -> void:
	if _line_left > 0.0:
		_line_left -= delta
		if _line_left <= 0.0:
			_next_line()


func show_mission(title: String) -> void:
	_title.text = "MISIÓN  ·  " + title.to_upper()
	_info.text = ""
	_distance.text = ""
	_cargo_row.visible = false
	_panel.visible = true


func hide_mission() -> void:
	_panel.visible = false


func is_showing() -> bool:
	return _panel.visible


func set_objective(text: String) -> void:
	_objective.text = text


## The big line under the objective: time left, a count or drift points. Red when `warn`.
func set_info(text: String, warn: bool = false) -> void:
	_info.text = text
	_info.add_theme_color_override("font_color", warn_color if warn else MenuTheme.TEXT)


## The cargo's state, 0..1 (hidden when `cargo` is empty).
func set_cargo(cargo: String, value: float) -> void:
	_cargo_row.visible = cargo != ""
	_cargo_name.text = "%s  %d %%" % [cargo, int(round(value * 100.0))]
	_cargo_bar.value = clampf(value, 0.0, 1.0)
	_cargo_fill.bg_color = accent.lerp(warn_color, clampf(1.0 - value * 1.6, 0.0, 1.0))


## Metres to the target (hidden when negative).
func set_distance(metres: float) -> void:
	if metres < 0.0:
		_distance.text = ""
	elif metres >= 1000.0:
		_distance.text = "%.1f km" % (metres / 1000.0)
	else:
		_distance.text = "%d m" % int(metres)


## A subtitle: `who` says `text` (lines queue up and are shown one after the other).
func say(who: String, text: String) -> void:
	if text == "":
		return
	_lines.append([who, text])
	if _line_left <= 0.0:
		_next_line()


func clear_lines() -> void:
	_lines.clear()
	_line_left = 0.0
	_sub_box.visible = false


func _next_line() -> void:
	if _lines.is_empty():
		_sub_box.visible = false
		return
	var l: Array = _lines.pop_front()
	_sub_who.text = String(l[0]).to_upper()
	_sub_who.visible = l[0] != ""
	_sub_text.text = String(l[1])
	_sub_box.visible = true
	_sub_box.reset_size()
	_line_left = maxf(min_line_seconds, String(l[1]).length() * seconds_per_char)
