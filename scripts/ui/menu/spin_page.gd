class_name SpinPage
extends Control
## "Girar": spin for a car. A strip of cards rolls past a marker and slows down on the car won
## (already saved when the spin starts), then the car drops onto the turntable with a flash of
## its rarity colour. Shows the odds and what a spin costs.

signal use_car(car_id: String)

@export var reel_cards: int = 46
@export var result_index: int = 40
@export var spin_seconds: float = 5.2
@export var card_gap: int = 12

var showroom: MenuShowroom
var gacha: CarGacha
var sounds: MenuSounds

var _reel: Control
var _strip: HBoxContainer
var _marker: ColorRect
var _spin_btn: Button
var _info: Label
var _banner: PanelContainer
var _b_rarity: Label
var _b_name: Label
var _b_note: Label
var _flash: ColorRect
var _spinning: bool = false
var _last: Dictionary = {}
var _last_tick: int = -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_left = 72
	col.offset_right = -72
	col.offset_bottom = -48
	col.add_theme_constant_override("separation", 14)
	add_child(col)
	col.add_child(MenuTheme.title("GIRA POR UN CARRO", 56))
	_info = MenuTheme.label("", 24, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(760, 0)
	_info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(_info)
	# odds
	var odds := HBoxContainer.new()
	odds.add_theme_constant_override("separation", 10)
	col.add_child(odds)
	for o: Array in gacha.odds_list():
		var chip := MenuTheme.label("%s  %s%%" % [String(CarCatalog.RARITY_NAMES[o[0]]).to_upper(), _pct(o[1])], 20, MenuTheme.FONT_BOLD, Color.BLACK)
		var cs := MenuTheme.box(MenuTheme.rarity_color(o[0]), 3, 0.18)
		cs.content_margin_top = 2
		cs.content_margin_bottom = 2
		cs.content_margin_left = 12
		cs.content_margin_right = 12
		chip.add_theme_stylebox_override("normal", cs)
		odds.add_child(chip)
	# the reel
	_reel = Control.new()
	_reel.custom_minimum_size = Vector2(0, 196)
	_reel.clip_contents = true
	_reel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var reel_bg := Panel.new()
	reel_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	reel_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reel.add_child(reel_bg)
	_strip = HBoxContainer.new()
	_strip.add_theme_constant_override("separation", card_gap)
	_strip.position = Vector2(0, 10)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reel.add_child(_strip)
	_marker = ColorRect.new()
	_marker.color = MenuTheme.ACCENT_2
	_marker.custom_minimum_size = Vector2(4, 196)
	_marker.size = Vector2(4, 196)
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reel.add_child(_marker)
	col.add_child(_reel)
	_reel.resized.connect(_layout_marker)
	# buttons
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	_spin_btn = MenuTheme.button("GIRAR", 36, true)
	_spin_btn.custom_minimum_size = Vector2(460, 72)
	_spin_btn.pressed.connect(_on_spin)
	row.add_child(_spin_btn)
	# the result banner (top centre)
	_banner = PanelContainer.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 130
	_banner.visible = false
	var bcol := VBoxContainer.new()
	bcol.alignment = BoxContainer.ALIGNMENT_CENTER
	bcol.add_theme_constant_override("separation", 4)
	_banner.add_child(bcol)
	_b_rarity = MenuTheme.title("", 64)
	_b_rarity.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(_b_rarity)
	_b_name = MenuTheme.label("", 36, MenuTheme.FONT_BOLD)
	_b_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(_b_name)
	_b_note = MenuTheme.label("", 26, MenuTheme.FONT_SEMI)
	_b_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(_b_note)
	var brow := HBoxContainer.new()
	brow.alignment = BoxContainer.ALIGNMENT_CENTER
	brow.add_theme_constant_override("separation", 12)
	bcol.add_child(brow)
	var again := MenuTheme.button("GIRAR OTRA VEZ", 26, true)
	again.pressed.connect(_on_spin)
	brow.add_child(again)
	var use := MenuTheme.button("USAR ESTE CARRO", 26)
	use.pressed.connect(func() -> void:
		if not _last.is_empty():
			use_car.emit(_last["car_id"]))
	brow.add_child(use)
	var close := MenuTheme.button("CERRAR", 26)
	close.pressed.connect(_close_banner)
	brow.add_child(close)
	add_child(_banner)
	_fill_strip(-1)
	SaveManager.credits_changed.connect(func(_c: int) -> void: refresh())
	SaveManager.spins_changed.connect(func(_s: int) -> void: refresh())


func refresh() -> void:
	if _spinning:
		_spin_btn.disabled = true
		return
	_spin_btn.disabled = not gacha.can_spin()
	if SaveManager.spins() > 0:
		_spin_btn.text = "GIRAR  ·  GIRO GRATIS (%d)" % SaveManager.spins()
	elif gacha.can_spin():
		_spin_btn.text = "GIRAR  ·  %s CR" % MenuTheme.format_credits(gacha.spin_cost)
	else:
		_spin_btn.text = "NECESITAS %s CR" % MenuTheme.format_credits(gacha.spin_cost)
	_info.text = "Un giro gratis o %s CR por giro. Si te sale un carro repetido te regresamos %s CR. Gana créditos manejando, en carreras y misiones." % [
		MenuTheme.format_credits(gacha.spin_cost), MenuTheme.format_credits(gacha.refund())]


func focus_default() -> void:
	_spin_btn.grab_focus()


func _on_spin() -> void:
	if _spinning or not gacha.can_spin():
		return
	_close_banner()
	var r: Dictionary = gacha.spin()
	if r.is_empty():
		return
	_last = r
	_spinning = true
	refresh()
	_fill_strip(r["car_id"])
	await get_tree().process_frame
	var step: float = _strip.get_child(0).size.x + card_gap
	var center: float = _reel.size.x * 0.5
	var jitter: float = randf_range(-0.38, 0.38) * (step - card_gap)
	var start_x: float = center - step * 2.5
	var end_x: float = center - (result_index * step + (step - card_gap) * 0.5) + jitter
	_strip.position.x = start_x
	_last_tick = -1
	var tw := create_tween()
	tw.tween_method(_set_strip_x.bind(step, center), start_x, end_x, spin_seconds).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	await tw.finished
	_spinning = false
	_reveal(r)


func _set_strip_x(x: float, step: float, center: float) -> void:
	_strip.position.x = x
	var idx: int = int(floor((center - x) / step))
	if idx != _last_tick:
		_last_tick = idx
		if sounds:
			sounds.tick()
		_marker.color = Color.WHITE
		create_tween().tween_property(_marker, "color", MenuTheme.ACCENT_2, 0.12)


func _reveal(r: Dictionary) -> void:
	var c: Dictionary = CarCatalog.get_car(r["car_id"])
	var rc: Color = MenuTheme.rarity_color(r["rarity"])
	showroom.show_car(r["car_id"], CarSkins.shader_params(SaveManager.equipped_skin(r["car_id"]), Color(c["color"])))
	showroom.set_accent(rc)
	showroom.flash(rc)
	var level: int = CarCatalog.RARITIES.find(r["rarity"])
	if sounds:
		sounds.reveal(level)
	# rare cars get a full-screen flash
	if level >= 3:
		_flash.color = Color(rc, 0.55)
		create_tween().tween_property(_flash, "color", Color(rc, 0.0), 1.4).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_b_rarity.text = "¡%s!" % String(CarCatalog.RARITY_NAMES[r["rarity"]]).to_upper()
	_b_rarity.add_theme_color_override("font_color", rc)
	_b_name.text = CarCatalog.display_name(c)
	if r["is_new"]:
		_b_note.text = "¡CARRO NUEVO!  Ya está en tu garage."
		_b_note.add_theme_color_override("font_color", MenuTheme.GOOD)
	else:
		_b_note.text = "Repetido: te regresamos %s CR" % MenuTheme.format_credits(r["refund"])
		_b_note.add_theme_color_override("font_color", MenuTheme.ACCENT_2)
	var bs := MenuTheme.box(MenuTheme.PANEL, 8, 0.0, rc, 0, 4, 0, 0)
	bs.content_margin_left = 40
	bs.content_margin_right = 40
	bs.content_margin_top = 18
	bs.content_margin_bottom = 22
	_banner.add_theme_stylebox_override("panel", bs)
	_banner.visible = true
	_banner.scale = Vector2(0.85, 0.85)
	_banner.pivot_offset = _banner.size * 0.5
	_banner.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_banner, "modulate:a", 1.0, 0.2)
	refresh()


func _close_banner() -> void:
	_banner.visible = false


func _fill_strip(result_id: Variant) -> void:
	for ch: Node in _strip.get_children():
		ch.queue_free()
	for i: int in reel_cards:
		var c: Dictionary = gacha.random_car()
		if i == result_index and result_id is String:
			c = CarCatalog.get_car(result_id)
		var card := CarCard.new()
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.focus_mode = Control.FOCUS_NONE
		card.setup(c, CarCard.State.OWNED)
		_strip.add_child(card)
	_strip.position.x = 0.0


func _layout_marker() -> void:
	_marker.position = Vector2(_reel.size.x * 0.5 - 2.0, 0.0)
	_marker.size = Vector2(4, _reel.size.y)


static func _pct(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else "%.1f" % v
