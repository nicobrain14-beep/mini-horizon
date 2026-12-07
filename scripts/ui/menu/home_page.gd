class_name HomePage
extends Control
## "Jugar": the car in use (name, rarity, class and bars) and the button to drive in Valle Alto.

signal play_pressed
signal goto(page: String)

var _rarity: Label
var _name: Label
var _sub: Label
var _stats: StatBars
var _play: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_left = 72
	col.offset_bottom = -64
	col.add_theme_constant_override("separation", 6)
	add_child(col)
	_rarity = MenuTheme.label("", 22, MenuTheme.FONT_BOLD, Color.BLACK)
	_rarity.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_rarity)
	_name = MenuTheme.title("", 84)
	col.add_child(_name)
	_sub = MenuTheme.label("", 26, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	col.add_child(_sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 12)
	col.add_child(gap)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_stats = StatBars.new()
	panel.add_child(_stats)
	col.add_child(panel)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 14)
	col.add_child(gap2)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	_play = MenuTheme.button("CONDUCIR EN VALLE ALTO", 38, true)
	_play.custom_minimum_size = Vector2(420, 74)
	_play.pressed.connect(func() -> void: play_pressed.emit())
	row.add_child(_play)
	var garage := MenuTheme.button("CAMBIAR CARRO", 26)
	garage.custom_minimum_size = Vector2(0, 74)
	garage.pressed.connect(func() -> void: goto.emit("garage"))
	row.add_child(garage)
	var skins := MenuTheme.button("PINTURA", 26)
	skins.custom_minimum_size = Vector2(0, 74)
	skins.pressed.connect(func() -> void: goto.emit("skins"))
	row.add_child(skins)


func refresh() -> void:
	var c: Dictionary = CarCatalog.get_car(SaveManager.selected_car())
	if c.is_empty():
		return
	var rc: Color = MenuTheme.rarity_color(c["rarity"])
	_rarity.text = String(CarCatalog.RARITY_NAMES[c["rarity"]]).to_upper()
	var bs := MenuTheme.box(rc, 3, 0.18)
	bs.content_margin_top = 0
	bs.content_margin_bottom = 0
	bs.content_margin_left = 12
	bs.content_margin_right = 12
	_rarity.add_theme_stylebox_override("normal", bs)
	_name.text = String(c["model"]).to_upper()
	_sub.text = "%s · %d · pintura: %s" % [c["brand"], int(c["year"]), CarSkins.get_skin(SaveManager.equipped_skin(c["id"]))["name"]]
	_stats.show_car(c)


func focus_default() -> void:
	_play.grab_focus()
