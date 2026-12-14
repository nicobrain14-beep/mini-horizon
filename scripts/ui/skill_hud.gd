class_name SkillHud
extends CanvasLayer
## The skill chain on screen, top middle (SkillChain drives it):
## - the skill being done now ("DERRAPE 340") and, under it, the chain: multiplier, points and a bar
##   that empties until the chain is banked;
## - each finished skill pops up for a moment ("+250 CASI CHOQUE");
## - banked: "+3,450 FAMA" in green with the credits; lost in a crash: "CADENA PERDIDA" in red;
## - the Fama level with its bar shows for a few seconds whenever Fama changes.

@export var chain_path: NodePath
@export var top: float = 34.0
@export var level_seconds: float = 4.0

var _chain: SkillChain
var _box: VBoxContainer
var _live: Label
var _row: HBoxContainer
var _mult: Label
var _points: Label
var _bar: ProgressBar
var _pop: Label
var _result: Label
var _result_sub: Label
var _level_box: HBoxContainer
var _level: Label
var _level_bar: ProgressBar
var _pop_tw: Tween
var _result_tw: Tween
var _level_tw: Tween
var _shown_points: float = 0.0


func _ready() -> void:
	layer = 15
	_chain = get_node_or_null(chain_path) as SkillChain
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_box = VBoxContainer.new()
	_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.offset_left = -420
	_box.offset_right = 420
	_box.offset_top = top
	_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_box.add_theme_constant_override("separation", -6)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_box)
	_live = _centered(RaceHud._outline(MenuTheme.title("", 46, MenuTheme.ACCENT_2), 8))
	_box.add_child(_live)
	_row = HBoxContainer.new()
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override("separation", 14)
	_box.add_child(_row)
	_mult = RaceHud._outline(MenuTheme.title("x1", 40, MenuTheme.ACCENT), 7)
	_row.add_child(_mult)
	_points = RaceHud._outline(MenuTheme.title("0", 40), 7)
	_row.add_child(_points)
	_bar = _make_bar(220, MenuTheme.ACCENT_2)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(_bar)
	_pop = _centered(RaceHud._outline(MenuTheme.label("", 30, MenuTheme.FONT_BOLD), 6))
	_pop.modulate.a = 0.0
	_box.add_child(_pop)
	_result = _centered(RaceHud._outline(MenuTheme.title("", 54, MenuTheme.GOOD), 8))
	_result.modulate.a = 0.0
	_box.add_child(_result)
	_result_sub = _centered(RaceHud._outline(MenuTheme.label("", 26, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2), 5))
	_result_sub.modulate.a = 0.0
	_box.add_child(_result_sub)
	_level_box = HBoxContainer.new()
	_level_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_level_box.add_theme_constant_override("separation", 10)
	_level_box.modulate.a = 0.0
	_box.add_child(_level_box)
	_level = RaceHud._outline(MenuTheme.label("", 24, MenuTheme.FONT_BOLD), 5)
	_level_box.add_child(_level)
	_level_bar = _make_bar(260, MenuTheme.GOOD)
	_level_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_level_box.add_child(_level_bar)
	_set_chain_visible(false)
	if _chain:
		_chain.skill_scored.connect(_on_scored)
		_chain.chain_banked.connect(_on_banked)
		_chain.chain_lost.connect(_on_lost)
	SaveManager.fame_changed.connect(_on_fame)


func _centered(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _make_bar(width: float, color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = Vector2(width, 7)
	b.show_percentage = false
	b.max_value = 1.0
	b.step = 0.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fill)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _set_chain_visible(on: bool) -> void:
	_live.visible = on
	_row.visible = on
	_bar.visible = on


func _process(delta: float) -> void:
	if _chain == null:
		return
	var active := _chain.chain_skills > 0 or _chain.live_name != ""
	_set_chain_visible(active)
	if not active:
		_shown_points = 0.0
		return
	_live.text = ("%s  %s" % [_chain.live_name, MenuTheme.format_credits(_chain.live_points)]) if _chain.live_name != "" else ""
	_mult.text = "x%d" % _chain.multiplier()
	_shown_points = move_toward(_shown_points, float(_chain.chain_points), maxf(400.0, absf(_chain.chain_points - _shown_points) * 6.0) * delta)
	_points.text = MenuTheme.format_credits(int(_shown_points))
	_row.modulate.a = 1.0 if _chain.chain_skills > 0 else 0.0
	_bar.value = 1.0 - clampf(_chain.idle / _chain.bank_seconds, 0.0, 1.0)
	_bar.modulate.a = 1.0 if _chain.chain_skills > 0 else 0.0


func _on_scored(skill_name: String, points: int, _multiplier: int) -> void:
	_pop.text = "+%s  %s" % [MenuTheme.format_credits(points), skill_name]
	if _pop_tw:
		_pop_tw.kill()
	_pop.modulate.a = 1.0
	_pop.scale = Vector2.ONE
	_pop_tw = create_tween()
	_pop_tw.tween_interval(1.1)
	_pop_tw.tween_property(_pop, "modulate:a", 0.0, 0.4)


func _on_banked(fame: int, credits: int, skills: int) -> void:
	_show_result("+%s FAMA" % MenuTheme.format_credits(fame), MenuTheme.GOOD,
			"%d habilidades  ·  +%s CR" % [skills, MenuTheme.format_credits(credits)])


func _on_lost(points: int) -> void:
	_show_result("CADENA PERDIDA", Color(1.0, 0.3, 0.3), "-%s" % MenuTheme.format_credits(points))


func _show_result(text: String, color: Color, sub: String) -> void:
	_result.text = text
	_result.add_theme_color_override("font_color", color)
	_result_sub.text = sub
	if _result_tw:
		_result_tw.kill()
	_result.modulate.a = 1.0
	_result_sub.modulate.a = 1.0
	_result_tw = create_tween()
	_result_tw.tween_interval(1.8)
	_result_tw.tween_property(_result, "modulate:a", 0.0, 0.5)
	_result_tw.parallel().tween_property(_result_sub, "modulate:a", 0.0, 0.5)


func _on_fame(level: int, xp: int, need: int) -> void:
	_level.text = "NIVEL %d" % level
	_level_bar.value = float(xp) / maxf(float(need), 1.0)
	if _level_tw:
		_level_tw.kill()
	_level_box.modulate.a = 1.0
	_level_tw = create_tween()
	_level_tw.tween_interval(level_seconds)
	_level_tw.tween_property(_level_box, "modulate:a", 0.0, 0.6)
