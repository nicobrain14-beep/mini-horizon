class_name FeatsPage
extends Control
## "Hazañas": the goals of the whole game (Feats.LIST) with how far each one is, and what it pays.

var _count: Label
var _grid: GridContainer
var _scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 56
	col.offset_top = 124
	col.offset_right = -56
	col.offset_bottom = -40
	col.add_theme_constant_override("separation", 14)
	add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	head.add_child(MenuTheme.title("HAZAÑAS", 52))
	_count = MenuTheme.label("", 28, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2)
	_count.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(_count)
	col.add_child(head)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	col.add_child(_scroll)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	_scroll.add_child(_grid)


func refresh() -> void:
	for c in _grid.get_children():
		c.queue_free()
	_count.text = "%d de %d" % [Feats.done_count(), Feats.LIST.size()]
	for f: Dictionary in Feats.LIST:
		_grid.add_child(_card(f))


func focus_default() -> void:
	if _grid.get_child_count() > 0:
		(_grid.get_child(0) as Control).grab_focus()


func _card(f: Dictionary) -> PanelContainer:
	var done := Feats.is_done(f["id"])
	var goal := Feats.goal(f)
	var now := minf(Feats.value(f["of"]), goal)
	var card := PanelContainer.new()
	card.focus_mode = Control.FOCUS_ALL
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 132)
	var line := MenuTheme.ACCENT_2 if done else MenuTheme.LINE
	var normal := MenuTheme.box(MenuTheme.PANEL, 6, 0.0, line, 5 if done else 1, 1, 1, 1)
	for side: String in ["left", "right"]:
		normal.set("content_margin_" + side, 20.0)
	for side: String in ["top", "bottom"]:
		normal.set("content_margin_" + side, 12.0)
	card.add_theme_stylebox_override("panel", normal)
	var bright := normal.duplicate() as StyleBoxFlat
	bright.bg_color = MenuTheme.PANEL_LIGHT
	card.focus_entered.connect(func() -> void: card.add_theme_stylebox_override("panel", bright))
	card.focus_exited.connect(func() -> void: card.add_theme_stylebox_override("panel", normal))
	card.mouse_entered.connect(card.grab_focus)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)
	var top := HBoxContainer.new()
	top.add_child(MenuTheme.label(String(f["name"]).to_upper(), 27, MenuTheme.FONT_BOLD, MenuTheme.TEXT if done else Color(1, 1, 1, 0.86)))
	top.add_child(MenuTheme.spacer())
	top.add_child(MenuTheme.label("✓" if done else "+%s CR" % MenuTheme.format_credits(int(f["cr"])), 22, MenuTheme.FONT_BOLD, MenuTheme.GOOD if done else MenuTheme.ACCENT_2))
	col.add_child(top)
	col.add_child(MenuTheme.label(String(f["text"]), 21, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = 1.0 if done else now / maxf(goal, 1.0)
	bar.custom_minimum_size = Vector2(0, 8)
	bar.add_theme_stylebox_override("background", MenuTheme.box(Color(1, 1, 1, 0.1), 3))
	bar.add_theme_stylebox_override("fill", MenuTheme.box(MenuTheme.GOOD if done else MenuTheme.ACCENT, 3))
	col.add_child(bar)
	if not done:
		var unit := String(f["unit"])
		col.add_child(MenuTheme.label("%s / %s %s" % [MenuTheme.format_credits(int(now)), MenuTheme.format_credits(int(goal)), unit], 18, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))
	return card
