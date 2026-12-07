class_name GaragePage
extends Control
## "Garage": the cars the player has (pick one to see it on the turntable and use it), and the
## whole collection by rarity, where missing cars are silhouettes and secret cars give a hint.

signal use_car(car_id: String)
signal goto(page: String)

const ORDER: Array[String] = ["mythic", "legendary", "epic", "rare", "common", "secret"]

var showroom: MenuShowroom

var _tabs: Array[Button] = []
var _mode: int = 0                       # 0 my cars, 1 collection
var _list: VBoxContainer
var _scroll: ScrollContainer
var _info: PanelContainer
var _i_rarity: Label
var _i_name: Label
var _i_sub: Label
var _i_stats: StatBars
var _i_note: Label
var _use: Button
var _paint: Button
var _cards: Array[CarCard] = []
var _shown: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := VBoxContainer.new()
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 56
	left.offset_top = 128
	left.offset_bottom = -36
	left.offset_right = 56 + 3 * 232 + 2 * 12 + 30
	left.add_theme_constant_override("separation", 12)
	add_child(left)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	left.add_child(tabs)
	for t: String in ["MIS CARROS", "COLECCIÓN"]:
		var b := MenuTheme.button(t, 26)
		b.toggle_mode = true
		var idx: int = _tabs.size()
		b.pressed.connect(func() -> void: _set_mode(idx))
		tabs.add_child(b)
		_tabs.append(b)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	_scroll.add_child(_list)
	# info panel on the right
	_info = PanelContainer.new()
	_info.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_info.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_info.offset_right = -56
	_info.offset_bottom = -36
	_info.custom_minimum_size = Vector2(500, 0)
	add_child(_info)
	var icol := VBoxContainer.new()
	icol.add_theme_constant_override("separation", 6)
	_info.add_child(icol)
	_i_rarity = MenuTheme.label("", 20, MenuTheme.FONT_BOLD)
	icol.add_child(_i_rarity)
	_i_name = MenuTheme.title("", 46)
	_i_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	icol.add_child(_i_name)
	_i_sub = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	icol.add_child(_i_sub)
	_i_stats = StatBars.new()
	icol.add_child(_i_stats)
	_i_note = MenuTheme.label("", 22, MenuTheme.FONT_SEMI, MenuTheme.ACCENT_2)
	_i_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_i_note.custom_minimum_size = Vector2(460, 0)
	icol.add_child(_i_note)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	icol.add_child(row)
	_use = MenuTheme.button("USAR ESTE CARRO", 28, true)
	_use.custom_minimum_size = Vector2(0, 60)
	_use.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_use.pressed.connect(func() -> void:
		use_car.emit(_shown)
		_refresh_info())
	row.add_child(_use)
	_paint = MenuTheme.button("PINTURA", 26)
	_paint.custom_minimum_size = Vector2(0, 60)
	_paint.pressed.connect(func() -> void:
		SaveManager.select_car(_shown)
		goto.emit("skins"))
	row.add_child(_paint)
	SaveManager.cars_changed.connect(refresh)


func refresh() -> void:
	_set_mode(_mode)


func focus_default() -> void:
	if not _cards.is_empty():
		_cards[0].grab_focus()


func on_leave() -> void:
	# back to the car in use
	var id: String = SaveManager.selected_car()
	showroom.show_car(id, CarSkins.shader_params(SaveManager.equipped_skin(id), Color(CarCatalog.get_car(id)["color"])))


func _set_mode(m: int) -> void:
	_mode = m
	for i: int in _tabs.size():
		_tabs[i].button_pressed = i == m
	for ch: Node in _list.get_children():
		ch.queue_free()
	_cards.clear()
	if m == 0:
		var mine: Array[Dictionary] = []
		for c: Dictionary in CarCatalog.cars():
			if SaveManager.owns_car(c["id"]):
				mine.append(c)
		mine.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ra: int = CarCatalog.RARITIES.find(a["rarity"])
			var rb: int = CarCatalog.RARITIES.find(b["rarity"])
			return ra > rb if ra != rb else CarCatalog.stats(a)["rating"] > CarCatalog.stats(b)["rating"])
		_list.add_child(MenuTheme.label("%d carros" % mine.size(), 22, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))
		_list.add_child(_grid(mine))
	else:
		for r: String in ORDER:
			var cars: Array[Dictionary] = CarCatalog.of_rarity(r)
			var have: int = 0
			for c: Dictionary in cars:
				if SaveManager.owns_car(c["id"]):
					have += 1
			var h := MenuTheme.title("%s  %d/%d" % [String(CarCatalog.RARITY_NAMES[r]).to_upper(), have, cars.size()], 32, MenuTheme.rarity_color(r))
			_list.add_child(h)
			_list.add_child(_grid(cars))
	var first: String = SaveManager.selected_car()
	_show(first)


func _grid(cars: Array[Dictionary]) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 12)
	for c: Dictionary in cars:
		var card := CarCard.new()
		var st: CarCard.State = CarCard.State.OWNED
		if not SaveManager.owns_car(c["id"]):
			st = CarCard.State.SECRET if c["rarity"] == "secret" else CarCard.State.LOCKED
		card.setup(c, st, "EN USO" if c["id"] == SaveManager.selected_car() else "")
		card.picked.connect(_show)
		g.add_child(card)
		_cards.append(card)
	return g


func _show(id: String) -> void:
	_shown = id
	for card: CarCard in _cards:
		card.set_selected(card.car_id == id)
	var c: Dictionary = CarCatalog.get_car(id)
	if c.is_empty():
		return
	if SaveManager.owns_car(id):
		showroom.show_car(id, CarSkins.shader_params(SaveManager.equipped_skin(id), Color(c["color"])))
		showroom.set_accent(MenuTheme.rarity_color(c["rarity"]))
	_refresh_info()


func _refresh_info() -> void:
	var c: Dictionary = CarCatalog.get_car(_shown)
	if c.is_empty():
		return
	var owned: bool = SaveManager.owns_car(_shown)
	var rc: Color = MenuTheme.rarity_color(c["rarity"])
	_i_rarity.text = String(CarCatalog.RARITY_NAMES[c["rarity"]]).to_upper()
	_i_rarity.add_theme_color_override("font_color", rc)
	_i_stats.visible = owned
	_paint.visible = owned
	_use.visible = owned
	if owned:
		_i_name.text = CarCatalog.display_name(c).to_upper()
		_i_sub.text = "%d · %s" % [int(c["year"]), CarCatalog.BODY_NAMES.get(c["body"], "")]
		_i_stats.show_car(c)
		var in_use: bool = _shown == SaveManager.selected_car()
		_use.disabled = in_use
		_use.text = "EN USO" if in_use else "USAR ESTE CARRO"
		_i_note.text = ""
	else:
		_i_name.text = "???"
		_i_sub.text = ""
		_i_note.text = String(c.get("secret_hint", "")) if c["rarity"] == "secret" else "Todavía no lo tienes. Gíralo en la sección GIRAR."
	for card: CarCard in _cards:
		card.set_badge("EN USO" if card.car_id == SaveManager.selected_car() and card.state == CarCard.State.OWNED else "")
