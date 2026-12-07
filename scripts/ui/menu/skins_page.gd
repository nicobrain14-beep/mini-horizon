class_name SkinsPage
extends Control
## "Pintura": the skin shop. Pick a skin to see it on the car in use (on the turntable), buy it
## once with credits, and use it on any of your cars.

const PATTERN_NAMES: Array[String] = ["Liso", "Franjas", "Dos tonos", "Línea lateral", "Degradado", "Cofre de carbono", "Flamas", "Camuflaje", "Cuadros"]

var showroom: MenuShowroom
var sounds: MenuSounds

var _grid: GridContainer
var _buttons: Dictionary = {}
var _sel: String = ""
var _i_name: Label
var _i_sub: Label
var _i_car: Label
var _action: Button
var _msg: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := VBoxContainer.new()
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 56
	left.offset_top = 128
	left.offset_bottom = -36
	left.offset_right = 56 + 4 * 170 + 3 * 10 + 30
	left.add_theme_constant_override("separation", 10)
	add_child(left)
	left.add_child(MenuTheme.title("PINTURA", 52))
	var note := MenuTheme.label("Compra una pintura una vez y úsala en todos tus carros.", 22, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	left.add_child(note)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	for tier: int in CarSkins.TIER_NAMES.size():
		list.add_child(MenuTheme.title(CarSkins.TIER_NAMES[tier].to_upper(), 30, [MenuTheme.TEXT_DIM, MenuTheme.ACCENT_2, MenuTheme.ACCENT][tier]))
		var g := GridContainer.new()
		g.columns = 4
		g.add_theme_constant_override("h_separation", 10)
		g.add_theme_constant_override("v_separation", 10)
		list.add_child(g)
		for s: Dictionary in CarSkins.SKINS:
			if int(s["tier"]) != tier:
				continue
			var b := _skin_button(s)
			g.add_child(b)
			_buttons[s["id"]] = b
	# info panel
	var info := PanelContainer.new()
	info.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.offset_right = -56
	info.offset_bottom = -36
	info.custom_minimum_size = Vector2(480, 0)
	add_child(info)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	info.add_child(col)
	_i_car = MenuTheme.label("", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	col.add_child(_i_car)
	_i_name = MenuTheme.title("", 44)
	col.add_child(_i_name)
	_i_sub = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	col.add_child(_i_sub)
	_msg = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, MenuTheme.ACCENT_2)
	col.add_child(_msg)
	_action = MenuTheme.button("", 28, true)
	_action.custom_minimum_size = Vector2(0, 62)
	_action.pressed.connect(_on_action)
	col.add_child(_action)
	SaveManager.credits_changed.connect(func(_c: int) -> void: _refresh_info())


func refresh() -> void:
	var car_id: String = SaveManager.selected_car()
	_select(SaveManager.equipped_skin(car_id))
	for id: String in _buttons:
		_style_button(_buttons[id], CarSkins.get_skin(id))


func focus_default() -> void:
	if _buttons.has(_sel):
		(_buttons[_sel] as Button).grab_focus()


func on_leave() -> void:
	var id: String = SaveManager.selected_car()
	showroom.show_car(id, CarSkins.shader_params(SaveManager.equipped_skin(id), Color(CarCatalog.get_car(id)["color"])))


func _skin_button(s: Dictionary) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(170, 132)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.clip_contents = true
	var sw := SkinSwatch.new()
	sw.skin = s
	sw.set_anchors_preset(Control.PRESET_FULL_RECT)
	sw.offset_left = 8
	sw.offset_right = -8
	sw.offset_top = 8
	sw.offset_bottom = -52
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(sw)
	var n := MenuTheme.label(s["name"], 19, MenuTheme.FONT_BOLD)
	n.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	n.offset_top = -48
	n.offset_bottom = -26
	n.offset_left = 10
	n.clip_text = true
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(n)
	var p := MenuTheme.label("", 17, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	p.name = "Price"
	p.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	p.offset_top = -26
	p.offset_bottom = -4
	p.offset_left = 10
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(p)
	b.pressed.connect(func() -> void: _select(s["id"]))
	return b


func _style_button(b: Button, s: Dictionary) -> void:
	var owned: bool = SaveManager.owns_skin(s["id"])
	var equipped: bool = SaveManager.equipped_skin(SaveManager.selected_car()) == s["id"]
	var p := b.get_node("Price") as Label
	if equipped:
		p.text = "EN USO"
		p.add_theme_color_override("font_color", MenuTheme.GOOD)
	elif owned:
		p.text = "Tuya"
		p.add_theme_color_override("font_color", MenuTheme.TEXT)
	else:
		p.text = "%s CR" % MenuTheme.format_credits(int(s["price"]))
		p.add_theme_color_override("font_color", MenuTheme.ACCENT_2)
	var sel: bool = s["id"] == _sel
	var base := Color(0.1, 0.11, 0.15, 0.95)
	var normal := MenuTheme.box(base, 6, 0.0, MenuTheme.ACCENT_2 if sel else Color(1, 1, 1, 0.08), 2 if sel else 1, 2 if sel else 1, 2 if sel else 1, 2 if sel else 1)
	normal.set_content_margin_all(0)
	var hover := MenuTheme.box(base.lightened(0.06), 6, 0.0, MenuTheme.ACCENT_2 if sel else MenuTheme.ACCENT, 2, 2, 2, 2)
	hover.set_content_margin_all(0)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", MenuTheme.box(Color(0, 0, 0, 0), 6, 0.0, MenuTheme.ACCENT_2, 2, 2, 2, 2))


func _select(id: String) -> void:
	_sel = id
	_msg.text = ""
	var car: Dictionary = CarCatalog.get_car(SaveManager.selected_car())
	if not car.is_empty():
		showroom.show_car(car["id"], CarSkins.shader_params(id, Color(car["color"])))
	for k: String in _buttons:
		_style_button(_buttons[k], CarSkins.get_skin(k))
	_refresh_info()


func _refresh_info() -> void:
	var s: Dictionary = CarSkins.get_skin(_sel)
	var car: Dictionary = CarCatalog.get_car(SaveManager.selected_car())
	_i_car.text = "En tu %s" % CarCatalog.display_name(car) if not car.is_empty() else ""
	_i_name.text = String(s["name"]).to_upper()
	_i_sub.text = "%s · %s" % [PATTERN_NAMES[int(s["pattern"])], CarSkins.FINISH_NAMES[s["finish"]]]
	var owned: bool = SaveManager.owns_skin(_sel)
	var equipped: bool = SaveManager.equipped_skin(SaveManager.selected_car()) == _sel
	if equipped:
		_action.text = "EN USO"
		_action.disabled = true
	elif owned:
		_action.text = "USAR ESTA PINTURA"
		_action.disabled = false
	else:
		_action.text = "COMPRAR  ·  %s CR" % MenuTheme.format_credits(int(s["price"]))
		_action.disabled = SaveManager.credits() < int(s["price"])
		if _action.disabled:
			_msg.text = "Te faltan %s CR" % MenuTheme.format_credits(int(s["price"]) - SaveManager.credits())


func _on_action() -> void:
	var car_id: String = SaveManager.selected_car()
	if not SaveManager.owns_skin(_sel):
		if not SaveManager.buy_skin(_sel):
			_msg.text = "No te alcanzan los créditos"
			return
		if sounds:
			sounds.reveal(1)
	SaveManager.equip_skin(car_id, _sel)
	_select(_sel)
