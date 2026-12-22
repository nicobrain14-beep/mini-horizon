class_name RaceOfferCard
extends CanvasLayer
## The card that slides in on the right when the player stops in a race's start circle: what the race is
## (type, name, sprint or circuit and its length, rivals, difficulty), the prize, the player's record and
## car, and ACEPTAR (Enter / X) or RECHAZAR (Retroceso / B).
## Missions use the same card with their own text (open with an `info` dictionary: kicker, color, title, desc,
## rows [[key, value], ...], accept, decline).

signal accepted(race_id: String)
signal declined(race_id: String)

@export var width: float = 560.0

var race_id: String = ""
var _info: Dictionary = {}
var _panel: PanelContainer
var _tw: Tween
var _shown: bool = false


func _ready() -> void:
	layer = 15



func is_open() -> bool:
	return _shown


func open(id: String, info: Dictionary = {}) -> void:
	if _shown and id == race_id:
		return
	close(true)
	race_id = id
	_info = info
	_shown = true
	_build()
	_panel.offset_left = 40.0
	_panel.offset_right = 40.0 + width
	_panel.modulate.a = 0.0
	_tw = create_tween().set_parallel()
	_tw.tween_property(_panel, "offset_left", -width - 40.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_panel, "offset_right", -40.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw.tween_property(_panel, "modulate:a", 1.0, 0.25)


func close(instant: bool = false) -> void:
	if not _shown:
		return
	_shown = false
	var p := _panel
	_panel = null
	if _tw:
		_tw.kill()
	if instant or p == null:
		if p:
			p.queue_free()
		return
	var tw := create_tween().set_parallel()
	tw.tween_property(p, "offset_left", 40.0, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "offset_right", 40.0 + width, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(p, "modulate:a", 0.0, 0.25)
	tw.chain().tween_callback(p.queue_free)


func _process(_delta: float) -> void:
	if not _shown or get_tree().paused:
		return
	if Input.is_action_just_pressed(&"race_accept"):
		accepted.emit(race_id)
	elif Input.is_action_just_pressed(&"race_decline"):
		declined.emit(race_id)


func _frame(color: Color) -> VBoxContainer:
	_panel = PanelContainer.new()
	_panel.theme = MenuTheme.theme()
	_panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.045, 0.05, 0.07, 0.93), 8, 0.0, color, 0, 6, 0, 0))
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_top = -250.0
	_panel.offset_bottom = 250.0
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_panel.add_child(col)
	return col


func _buttons(col: VBoxContainer, accept_text: String, decline_text: String) -> void:
	col.add_child(MenuTheme.spacer(false, true))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	col.add_child(buttons)
	var ok := MenuTheme.button("%s  [Enter]" % accept_text, 28, true)
	ok.focus_mode = Control.FOCUS_NONE
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ok.pressed.connect(func() -> void: accepted.emit(race_id))
	buttons.add_child(ok)
	var no := MenuTheme.button("%s  [Retroceso]" % decline_text, 28)
	no.focus_mode = Control.FOCUS_NONE
	no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	no.pressed.connect(func() -> void: declined.emit(race_id))
	buttons.add_child(no)


## A card with the caller's own text (missions).
func _build_info() -> void:
	var color: Color = _info.get("color", MenuTheme.ACCENT_2)
	var col := _frame(color)
	col.add_child(MenuTheme.label(String(_info.get("kicker", "")).to_upper(), 22, MenuTheme.FONT_BOLD, color.lightened(0.25)))
	var name := MenuTheme.title(String(_info.get("title", "")).to_upper(), 54)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.custom_minimum_size = Vector2(width - 40.0, 0)
	col.add_child(name)
	var desc := MenuTheme.label(String(_info.get("desc", "")), 22, MenuTheme.FONT_BODY, MenuTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(width - 40.0, 0)
	col.add_child(desc)
	for row: Array in _info.get("rows", []):
		col.add_child(_row(String(row[0]), String(row[1]), row[2] if row.size() > 2 else MenuTheme.TEXT))
	_buttons(col, String(_info.get("accept", "ACEPTAR")), String(_info.get("decline", "RECHAZAR")))


func _build() -> void:
	if not _info.is_empty():
		_build_info()
		return
	var r := RaceManager.race(race_id)
	var ev := RaceManager.event_of(race_id)
	var type_info: Dictionary = MapData.TYPES.get(ev.get("type", "asfalto"), MapData.TYPES["asfalto"])
	var color: Color = type_info["color"]
	var col := _frame(color)
	var tag := MenuTheme.label(String(type_info["name"]).to_upper(), 22, MenuTheme.FONT_BOLD, color.lightened(0.25))
	col.add_child(tag)
	var name := MenuTheme.title(String(ev.get("name", race_id)).to_upper(), 54)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.custom_minimum_size = Vector2(width - 40.0, 0)
	col.add_child(name)
	var desc := MenuTheme.label(String(ev.get("desc", "")), 22, MenuTheme.FONT_BODY, MenuTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(width - 40.0, 0)
	col.add_child(desc)
	if r.has("duel"):
		var say := MenuTheme.label("«%s»" % String(r["duel"]["say"]), 24, MenuTheme.FONT_SEMI, color.lightened(0.45))
		say.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		say.custom_minimum_size = Vector2(width - 40.0, 0)
		col.add_child(say)
	col.add_child(_row("Recorrido", RaceManager.describe(race_id)))
	col.add_child(_row("Superficie", RaceManager.SURFACE_NAMES.get(r.get("surface", "asphalt"), "Asfalto")))
	if r.has("duel"):
		col.add_child(_row("Su carro", CarCatalog.display_name(CarCatalog.get_car(String(r["duel"]["car"])))))
	else:
		col.add_child(_row("Rivales", str(int(r.get("rivals", 5)))))
	var how := RaceManager.conditions(race_id)
	if how != "":
		col.add_child(_row("Condiciones", how, Color(0.6, 0.85, 1.0)))
	var diff := int(ev.get("difficulty", 2))
	col.add_child(_row("Dificultad", "●".repeat(diff) + "○".repeat(maxi(3 - diff, 0))))
	var rec := SaveManager.race_record(race_id)
	var prize := "%s CR" % MenuTheme.format_credits(RaceManager.prize(race_id, 1))
	if int(rec.get("wins", 0)) == 0 and RaceManager.first_win_spins > 0:
		prize += "  + %d giro gratis" % RaceManager.first_win_spins
	col.add_child(_row("Premio al ganar", prize, MenuTheme.ACCENT_2))
	var best := float(rec.get("best", -1.0))
	col.add_child(_row("Tu récord", ("%s  ·  mejor lugar %dº" % [RaceManager.format_time(best), int(rec.get("best_pos", 0))]) if best > 0.0 else "Sin correr todavía"))
	var car := CarCatalog.get_car(SaveManager.selected_car())
	if not car.is_empty():
		var st := CarCatalog.stats(car)
		col.add_child(_row("Tu carro", "%s  ·  %s %d" % [CarCatalog.display_name(car), st["class"], int(st["rating"])]))
	_buttons(col, "ACEPTAR", "RECHAZAR")


func _row(key: String, value: String, value_color: Color = MenuTheme.TEXT) -> HBoxContainer:
	var h := HBoxContainer.new()
	var k := MenuTheme.label(key, 24, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	k.custom_minimum_size = Vector2(170, 0)
	h.add_child(k)
	var v := MenuTheme.label(value, 24, MenuTheme.FONT_BOLD, value_color)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.clip_text = true
	h.add_child(v)
	return h
