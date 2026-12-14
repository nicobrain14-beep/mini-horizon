class_name ChallengeHud
extends CanvasLayer
## The panel at the top left while a zone is driven (speed zone, drift zone, the climb): its name, the
## value so far (average km/h, drift points or time), the stars it would get now, what the next star
## needs, and how much of the zone is left. ChallengeEvents drives it.

@export var accent: Color = Color(0.62, 0.34, 0.94)

var _panel: PanelContainer
var _title: Label
var _value: Label
var _stars: StarRow
var _next: Label
var _bar: ProgressBar


func _ready() -> void:
	layer = 15
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.04, 0.045, 0.06, 0.72), 6, 0.0, accent, 6, 0, 0, 0))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_panel.offset_left = 40
	_panel.offset_top = 40
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_panel.add_child(box)
	_title = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, accent)
	box.add_child(_title)
	_value = MenuTheme.title("", 64)
	box.add_child(_value)
	_stars = StarRow.new(3, 0, 26.0)
	_stars.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_stars)
	_next = MenuTheme.label("", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	box.add_child(_next)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(260, 6)
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(_bar)
	_panel.visible = false


func show_run(title: String) -> void:
	_title.text = title
	_panel.visible = true


func hide_run() -> void:
	_panel.visible = false


func is_showing() -> bool:
	return _panel.visible


func set_run(value_text: String, stars: int, next_text: String, progress: float) -> void:
	_value.text = value_text
	_stars.filled = stars
	_next.text = next_text
	_bar.value = clampf(progress, 0.0, 1.0)
