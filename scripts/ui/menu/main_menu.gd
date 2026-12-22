class_name MainMenu
extends Node3D
## The game's first screen: the car in use on a turntable in a dark studio, a top bar (logo,
## sections, cars collected, free spins, credits) and five sections: Jugar, Girar (spins for
## cars), Garage (your cars and the collection), Pintura (skin shop) and Ajustes.
## Drag on the empty part of the screen to turn the car. Q/E or the shoulder buttons change section.

@export var level_scene: String = "res://scenes/levels/valle_alto.tscn"

const SECTIONS: Array = [["home", "JUGAR"], ["spin", "GIRAR"], ["garage", "GARAGE"], ["skins", "PINTURA"], ["feats", "HAZAÑAS"], ["settings", "AJUSTES"]]

var showroom: MenuShowroom
var gacha: CarGacha
var sounds: MenuSounds
var _ui: Control
var _pages: Dictionary = {}
var _tab_buttons: Dictionary = {}
var _current: String = ""
var _cars_lbl: Label
var _spins_lbl: Label
var _credits_lbl: Label
var _loading: ColorRect
var _dragging: bool = false


func _ready() -> void:
	showroom = MenuShowroom.new()
	showroom.name = "Showroom"
	add_child(showroom)
	gacha = CarGacha.new()
	gacha.name = "Gacha"
	add_child(gacha)
	sounds = MenuSounds.new()
	sounds.name = "Sounds"
	add_child(sounds)
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = MenuTheme.theme()
	_ui.mouse_filter = Control.MOUSE_FILTER_PASS
	_ui.gui_input.connect(_on_background_input)
	layer.add_child(_ui)
	_build_shade()
	_build_pages()
	_build_top_bar()
	_build_loading()
	SaveManager.credits_changed.connect(func(_c: int) -> void: _refresh_bar())
	SaveManager.spins_changed.connect(func(_s: int) -> void: _refresh_bar())
	SaveManager.cars_changed.connect(_refresh_bar)
	SaveManager.selected_car_changed.connect(func(_id: String) -> void: _show_selected())
	_refresh_bar()
	_show_selected()
	switch_to("home")


# ---------------------------------------------------------------- layout
func _build_shade() -> void:
	# darkens the left side so the text reads over the studio
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.025, 0.035, 0.88))
	g.set_color(1, Color(0.02, 0.025, 0.035, 0.0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0.0, 0.5)
	t.fill_to = Vector2(0.62, 0.5)
	var r := TextureRect.new()
	r.texture = t
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(r)


func _build_top_bar() -> void:
	var bar := PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = 96
	var bs := MenuTheme.box(Color(0.03, 0.035, 0.05, 0.9), 0, 0.0, Color(1, 1, 1, 0.06), 0, 0, 0, 1)
	bs.content_margin_left = 40
	bs.content_margin_right = 40
	bar.add_theme_stylebox_override("panel", bs)
	_ui.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	bar.add_child(row)
	var logo := VBoxContainer.new()
	logo.add_theme_constant_override("separation", -10)
	logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_child(MenuTheme.title("VALLE ALTO", 46, MenuTheme.TEXT))
	logo.add_child(MenuTheme.label("FESTIVAL DE CARRERAS", 18, MenuTheme.FONT_BOLD, MenuTheme.ACCENT))
	row.add_child(logo)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(26, 0)
	row.add_child(gap)
	for s: Array in SECTIONS:
		var b := Button.new()
		b.text = s[1]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", MenuTheme.FONT_TITLE)
		b.add_theme_font_size_override("font_size", 32)
		b.add_theme_color_override("font_color", MenuTheme.TEXT_DIM)
		b.add_theme_color_override("font_pressed_color", MenuTheme.TEXT)
		b.add_theme_color_override("font_hover_pressed_color", MenuTheme.TEXT)
		var empty := MenuTheme.box(Color(0, 0, 0, 0), 0)
		var under := MenuTheme.box(Color(0, 0, 0, 0), 0, 0.0, MenuTheme.ACCENT, 0, 0, 0, 4)
		b.add_theme_stylebox_override("normal", empty)
		b.add_theme_stylebox_override("hover", MenuTheme.box(Color(1, 1, 1, 0.04), 0))
		b.add_theme_stylebox_override("pressed", under)
		b.add_theme_stylebox_override("hover_pressed", under)
		b.add_theme_stylebox_override("focus", MenuTheme.box(Color(0, 0, 0, 0), 0, 0.0, MenuTheme.ACCENT_2, 0, 0, 0, 2))
		var id: String = s[0]
		b.pressed.connect(func() -> void: switch_to(id))
		row.add_child(b)
		_tab_buttons[id] = b
	row.add_child(MenuTheme.spacer())
	_cars_lbl = _chip(row, "CARROS")
	_spins_lbl = _chip(row, "GIROS")
	_credits_lbl = _chip(row, "CRÉDITOS")


func _chip(row: HBoxContainer, title: String) -> Label:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -6)
	box.add_child(MenuTheme.label(title, 16, MenuTheme.FONT_BOLD, MenuTheme.TEXT_DIM))
	var v := MenuTheme.label("", 32, MenuTheme.FONT_TITLE)
	box.add_child(v)
	row.add_child(box)
	return v


func _build_pages() -> void:
	var home := HomePage.new()
	home.play_pressed.connect(play)
	home.goto.connect(switch_to)
	var spin := SpinPage.new()
	spin.showroom = showroom
	spin.gacha = gacha
	spin.sounds = sounds
	spin.use_car.connect(_use_car)
	var garage := GaragePage.new()
	garage.showroom = showroom
	garage.use_car.connect(_use_car)
	garage.goto.connect(switch_to)
	var skins := SkinsPage.new()
	skins.showroom = showroom
	skins.sounds = sounds
	var feats := FeatsPage.new()
	var settings := SettingsPage.new()
	_pages = {"home": home, "spin": spin, "garage": garage, "skins": skins, "feats": feats, "settings": settings}
	for k: String in _pages:
		var p: Control = _pages[k]
		p.visible = false
		_ui.add_child(p)


func _build_loading() -> void:
	_loading = ColorRect.new()
	_loading.color = Color(0.02, 0.025, 0.035, 1.0)
	_loading.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.visible = false
	var l := MenuTheme.title("CARGANDO VALLE ALTO...", 56)
	l.set_anchors_preset(Control.PRESET_CENTER)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.grow_vertical = Control.GROW_DIRECTION_BOTH
	_loading.add_child(l)
	_ui.add_child(_loading)


# ---------------------------------------------------------------- navigation
func switch_to(id: String) -> void:
	if id == _current or not _pages.has(id):
		return
	if not _current.is_empty():
		var old: Control = _pages[_current]
		if old.has_method("on_leave"):
			old.call("on_leave")
		old.visible = false
	_current = id
	for k: String in _tab_buttons:
		(_tab_buttons[k] as Button).set_pressed_no_signal(k == id)
	var p: Control = _pages[id]
	if p.has_method("refresh"):
		p.call("refresh")
	p.visible = true
	p.modulate.a = 0.0
	p.offset_left = -24.0          # (offsets, not position: the page is anchored to the whole screen)
	p.offset_right = -24.0
	var tw := create_tween().set_parallel()
	tw.tween_property(p, "modulate:a", 1.0, 0.18)
	tw.tween_property(p, "offset_left", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "offset_right", 0.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if p.has_method("focus_default"):
		p.call_deferred("focus_default")
	sounds.click()


func play() -> void:
	SaveManager.save_game()
	_loading.visible = true
	await get_tree().process_frame
	await get_tree().process_frame
	GameManager.arriving = true
	get_tree().change_scene_to_file(level_scene)


func _use_car(id: String) -> void:
	SaveManager.select_car(id)
	switch_to("home")


func _show_selected() -> void:
	var id: String = SaveManager.selected_car()
	var c: Dictionary = CarCatalog.get_car(id)
	if c.is_empty():
		return
	showroom.show_car(id, CarSkins.shader_params(SaveManager.equipped_skin(id), Color(c["color"])))
	showroom.set_accent(MenuTheme.rarity_color(c["rarity"]))
	if _pages.has("home"):
		(_pages["home"] as HomePage).refresh()


func _refresh_bar() -> void:
	_cars_lbl.text = "%d/%d" % [SaveManager.owned_cars().size(), CarCatalog.cars().size()]
	_spins_lbl.text = str(SaveManager.spins())
	_credits_lbl.text = MenuTheme.format_credits(SaveManager.credits())


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"menu_prev") or event.is_action_pressed(&"menu_next"):
		var ids: Array = SECTIONS.map(func(s: Array) -> String: return s[0])
		var i: int = ids.find(_current)
		i = (i + (1 if event.is_action_pressed(&"menu_next") else -1) + ids.size()) % ids.size()
		switch_to(ids[i])
		get_viewport().set_input_as_handled()


## Drag on the empty screen to turn the car.
func _on_background_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_dragging = (event as InputEventMouseButton).pressed
	elif event is InputEventMouseMotion and _dragging:
		showroom.turn_by((event as InputEventMouseMotion).relative.x * 0.008)
