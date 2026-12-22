class_name WorldMap
extends CanvasLayer
## The map screen (M), laid out like a console open-world pause map.
## Right: the legend. One row per kind of event (events with the same name are one row, e.g. three
## "Radar de Velocidad"), each a dark tag as wide as its text, aligned right, with its blip at the end.
## The picked row turns white and, when there are several, shows "< 2/3 >" to step through them.
## A counter under the list shows which row is picked. Bottom left: the card of the picked event.
## Bottom right: the controls. Arrows: up/down pick a row, left/right step through its events;
## Enter (or double-click) sets the GPS route; right-click marks any point; R shows fewer details;
## M or Esc closes. The game pauses while it is open.

signal opened
signal closed

const TYPE_SINGULAR: Dictionary = {
	"historia": "Misión de historia", "asfalto": "Carrera de asfalto", "tierra": "Carrera de tierra",
	"desafio": "Desafío", "especial": "Exhibición", "exploracion": "Exploración", "festival": "Festival",
}
const DIFFICULTY: Array[String] = ["", "Fácil", "Media", "Difícil"]
const INK: Color = Color(0.07, 0.08, 0.1)                        # text on the white (picked) row
## "Menos detalles": what each level hides, and the name of the next level for the hint.
const DETAIL_HIDE: Array = [[], ["exploracion"], ["exploracion", "desafio", "especial"]]
const DETAIL_NEXT: Array[String] = ["Menos detalles", "Solo misiones y carreras", "Todos los detalles"]

@export var open_on_start: bool = false
@export var pause_game: bool = true
var can_travel: bool = false                ## the world turns it on when it has a FastTravel
@export_group("Look")
@export var legend_width: float = 420.0
@export var accent: Color = Color(1.0, 0.36, 0.62)                ## festival pink, as in the HUD
@export var tag_color: Color = Color(0.0, 0.0, 0.0, 0.68)         ## each row's dark tag
@export var tag_hover: Color = Color(0.0, 0.0, 0.0, 0.86)
@export var picked_color: Color = Color(1.0, 1.0, 1.0, 0.96)
@export var text_dim: Color = Color(1.0, 1.0, 1.0, 0.62)
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.8)     ## text straight on the map gets an outline

var _root: Control
var _canvas: MapCanvas
var _scroll: ScrollContainer
var _legend: VBoxContainer
var _counter: Label
var _groups: Array[Dictionary] = []          # {type, name, events: Array (nearest first)}
var _rows: Array[PanelContainer] = []
var _sel_group: int = -1
var _sel_index: int = 0
var _detail: int = 0
var _syncing: bool = false
var _bold: FontVariation
var _area: Label
var _here: Label
var _route_chip: PanelContainer
var _route_text: Label
var _detail_hint: Label
var _card: PanelContainer
var _card_title: Label
var _card_meta: Label
var _card_status: Label
var _card_desc: Label
var _card_stats: GridContainer
var _card_buttons: HBoxContainer
var _route_button: Button
var _travel_button: Button
var _roads_label: Label


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bold = FontVariation.new()
	_bold.base_font = ThemeDB.fallback_font
	_bold.variation_embolden = 0.9
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = _make_theme()
	add_child(_root)
	_canvas = MapCanvas.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.right_inset = legend_width + 40.0
	_root.add_child(_canvas)
	_canvas.event_clicked.connect(func(id: String) -> void: MapData.select_event(id))
	_canvas.event_activated.connect(_route_to_event)
	_canvas.point_marked.connect(_on_point_marked)
	_canvas.cursor_moved.connect(func(w: Vector2) -> void: _area.text = MapData.zone_at(w))
	_build_top_left()
	_build_legend()
	_build_card()
	_build_hints()
	MapData.selection_changed.connect(_on_selection_changed)
	MapData.waypoint_changed.connect(_on_waypoint_changed)
	visible = false
	if open_on_start:
		open.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"map"):
		toggle()
	elif not visible:
		return
	elif event.is_action_pressed(&"ui_cancel"):
		close()
	elif event.is_action_pressed(&"ui_up", true):
		_select_group(_sel_group - 1)
	elif event.is_action_pressed(&"ui_down", true):
		_select_group(_sel_group + 1)
	elif event.is_action_pressed(&"ui_left", true):
		_select_group(_sel_group, _sel_index - 1)
	elif event.is_action_pressed(&"ui_right", true):
		_select_group(_sel_group, _sel_index + 1)
	elif event.is_action_pressed(&"ui_accept"):
		_route_to_event(MapData.selected_event)
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_R:
		_cycle_detail()
	elif event.is_action_pressed(&"photo_mode"):            # F, or up on the cross
		_travel()
	else:
		return
	get_viewport().set_input_as_handled()


## Closes the map and goes there (FastTravel moves the car).
func _travel() -> void:
	var e := MapData.event_by_id(MapData.selected_event)
	if not can_travel or not MapData.can_fast_travel(e):
		return
	close()
	MapData.fast_travel_requested.emit(String(e["id"]))


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if visible:
		return
	visible = true
	if pause_game:
		get_tree().paused = true
	_here.text = "Estás en: " + _or_dash(MapData.zone_at(MapData.player_position))
	_roads_label.text = "Caminos recorridos: %d %%" % int(RoadDiscovery.share() * 100.0)
	_canvas.show_whole_map(true)
	_rebuild_groups()
	if MapData.selected_event == "" and not _groups.is_empty():
		_select_group(0, 0, false)
	else:
		_on_selection_changed(MapData.selected_event)
	_on_waypoint_changed()
	opened.emit()


func close() -> void:
	if not visible:
		return
	visible = false
	if pause_game:
		get_tree().paused = false
	closed.emit()


# ---------------------------------------------------------------- building the screen

func _build_top_left() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(36, 28)
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	_area = _outlined("", 26, Color.WHITE, true)
	box.add_child(_area)
	_here = _outlined("", 15, Color.WHITE)
	box.add_child(_here)
	_roads_label = _outlined("", 15, Color(1, 1, 1, 0.8))
	box.add_child(_roads_label)
	_route_chip = PanelContainer.new()
	_route_chip.add_theme_stylebox_override("panel", _tag(Color(0, 0, 0, 0.7), 10, 5))
	_route_text = _label("", 15, Color.WHITE, true)
	_route_chip.add_child(_route_text)
	box.add_child(_route_chip)


## The legend on the right: tags aligned right, a counter under them.
func _build_legend() -> void:
	var col := VBoxContainer.new()
	col.anchor_left = 1.0
	col.anchor_right = 1.0
	col.anchor_bottom = 1.0
	col.offset_left = -legend_width - 36.0
	col.offset_right = -36.0
	col.offset_top = 30.0
	col.offset_bottom = -70.0
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(col)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(_scroll)
	_legend = VBoxContainer.new()
	_legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legend.add_theme_constant_override("separation", 4)
	_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_legend)
	# counter: "12/26" and an up/down sign
	var counter := PanelContainer.new()
	counter.size_flags_horizontal = Control.SIZE_SHRINK_END
	counter.add_theme_stylebox_override("panel", _tag(tag_color, 10, 3))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	counter.add_child(h)
	_counter = _label("", 15, Color.WHITE, true)
	h.add_child(_counter)
	var arrows := Control.new()
	arrows.custom_minimum_size = Vector2(12, 20)
	arrows.draw.connect(func() -> void:
		arrows.draw_colored_polygon(PackedVector2Array([Vector2(6, 2), Vector2(11, 8), Vector2(1, 8)]), Color.WHITE)
		arrows.draw_colored_polygon(PackedVector2Array([Vector2(1, 12), Vector2(11, 12), Vector2(6, 18)]), Color.WHITE))
	h.add_child(arrows)
	col.add_child(counter)


## The card of the picked event, bottom left.
func _build_card() -> void:
	_card = PanelContainer.new()
	_card.anchor_top = 1.0
	_card.anchor_bottom = 1.0
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_left = 36.0
	_card.offset_top = -76.0
	_card.offset_bottom = -76.0
	_card.custom_minimum_size = Vector2(440, 0)
	_card.add_theme_stylebox_override("panel", _tag(Color(0, 0, 0, 0.86), 16, 14))
	_root.add_child(_card)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 5)
	_card.add_child(card)
	_card_title = _label("", 21, Color.WHITE, true)
	card.add_child(_card_title)
	_card_meta = _label("", 14, accent, true)
	card.add_child(_card_meta)
	_card_status = _label("", 14, text_dim)
	card.add_child(_card_status)
	_card_desc = _label("", 15, Color(1, 1, 1, 0.88))
	_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc.custom_minimum_size = Vector2(408, 0)
	card.add_child(_card_desc)
	_card_stats = GridContainer.new()
	_card_stats.columns = 4
	_card_stats.add_theme_constant_override("h_separation", 14)
	_card_stats.add_theme_constant_override("v_separation", 3)
	card.add_child(_card_stats)
	_card_buttons = HBoxContainer.new()
	_card_buttons.add_theme_constant_override("separation", 6)
	card.add_child(_card_buttons)
	_route_button = Button.new()
	_route_button.theme_type_variation = &"MapAction"
	_route_button.focus_mode = Control.FOCUS_NONE
	_route_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_button.custom_minimum_size = Vector2(0, 36)
	_route_button.pressed.connect(_on_route_button)
	_card_buttons.add_child(_route_button)
	var center := Button.new()
	center.text = "Centrar"
	center.theme_type_variation = &"MapChip"
	center.focus_mode = Control.FOCUS_NONE
	center.custom_minimum_size = Vector2(104, 36)
	center.pressed.connect(func() -> void:
		var e := MapData.event_by_id(MapData.selected_event)
		if not e.is_empty():
			_canvas.focus_on(MapData.event_position(e), maxf(_canvas.min_zoom() * 4.0, 0.5)))
	_card_buttons.add_child(center)
	_travel_button = Button.new()
	_travel_button.theme_type_variation = &"MapChip"
	_travel_button.focus_mode = Control.FOCUS_NONE
	_travel_button.custom_minimum_size = Vector2(0, 36)
	_travel_button.pressed.connect(_travel)
	card.add_child(_travel_button)


## Controls, bottom right: the action, then its key.
func _build_hints() -> void:
	var row := HBoxContainer.new()
	row.anchor_left = 1.0
	row.anchor_right = 1.0
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.offset_right = -36.0
	row.offset_bottom = -26.0
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(row)
	for pair: Array in [["Zoom", "Rueda"], [DETAIL_NEXT[0], "R"], ["Elegir", "Flechas"], ["Destino", "Enter"], ["Marcar punto", "Clic der."], ["Volver", "M"]]:
		var name := _outlined(pair[0], 15, Color.WHITE)
		row.add_child(name)
		if pair[1] == "R":
			_detail_hint = name
		var cap := PanelContainer.new()
		cap.add_theme_stylebox_override("panel", _tag(Color(1, 1, 1, 0.92), 6, 1))
		cap.add_child(_label(pair[1], 13, INK, true))
		row.add_child(cap)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(10, 0)
		row.add_child(gap)


# ---------------------------------------------------------------- the legend

func _rebuild_groups() -> void:
	var by_key: Dictionary = {}
	_groups.clear()
	for e in MapData.events:
		if _canvas.hidden_types.has(e["type"]):
			continue
		var key: String = "%s|%s" % [e["type"], e["name"]]
		if not by_key.has(key):
			by_key[key] = {"type": e["type"], "name": e["name"], "events": []}
			_groups.append(by_key[key])
		(by_key[key]["events"] as Array).append(e)
	for g in _groups:
		(g["events"] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return MapData.distance_to_event(a) < MapData.distance_to_event(b))
	_groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := MapData.TYPE_ORDER.find(a["type"])
		var tb := MapData.TYPE_ORDER.find(b["type"])
		if ta != tb:
			return ta < tb
		return MapData.distance_to_event(a["events"][0]) < MapData.distance_to_event(b["events"][0]))


func _refresh_legend() -> void:
	for c in _legend.get_children():
		_legend.remove_child(c)
		c.queue_free()
	_rows.clear()
	for gi in _groups.size():
		var row := _make_row(gi)
		_legend.add_child(row)
		_rows.append(row)
	_counter.text = "%d/%d" % [_sel_group + 1, _groups.size()] if _sel_group >= 0 else "0/%d" % _groups.size()
	_scroll_to_picked.call_deferred()


## After the layout settles: keep the picked row in view (the list may have been rebuilt since).
func _scroll_to_picked() -> void:
	if _sel_group >= 0 and _sel_group < _rows.size() and is_instance_valid(_rows[_sel_group]) and _rows[_sel_group].is_inside_tree():
		_scroll.ensure_control_visible(_rows[_sel_group])


## One row: a dark tag as wide as its text, the blip at its right end; white when picked.
func _make_row(gi: int) -> PanelContainer:
	var g: Dictionary = _groups[gi]
	var evs: Array = g["events"]
	var picked := gi == _sel_group
	var row := PanelContainer.new()
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.add_theme_stylebox_override("panel", _tag(picked_color if picked else tag_color, 12, 4))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(h)
	var all_locked := evs.all(func(e: Dictionary) -> bool: return e.get("status", "") == "locked")
	var text_col := INK if picked else (Color(1, 1, 1, 0.55) if all_locked else Color.WHITE)
	h.add_child(_label(g["name"], 16, text_col, picked))
	if picked and evs.size() > 1:
		h.add_child(_pager_button("<", -1))
		h.add_child(_label("%d/%d" % [_sel_index + 1, evs.size()], 15, INK, true))
		h.add_child(_pager_button(">", 1))
	var shown: Dictionary = evs[_sel_index if picked else 0]
	var icon := BlipIcon.new(g["type"], shown.get("status", "available"), str(shown.get("letter", "")), 7.5)
	icon.font = _bold
	h.add_child(icon)
	row.gui_input.connect(_on_row_input.bind(gi))
	if not picked:
		row.mouse_entered.connect(func() -> void: row.add_theme_stylebox_override("panel", _tag(tag_hover, 12, 4)))
		row.mouse_exited.connect(func() -> void: row.add_theme_stylebox_override("panel", _tag(tag_color, 12, 4)))
	return row


func _pager_button(text: String, step: int) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"MapPager"
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void: _select_group(_sel_group, _sel_index + step))
	return b


func _on_row_input(event: InputEvent, gi: int) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.double_click:
		_route_to_event(MapData.selected_event)
	elif gi != _sel_group:
		_select_group(gi)


## Picks a row (wrapping at the ends) and one of its events; the map moves to it.
func _select_group(gi: int, index: int = 0, focus_map: bool = true) -> void:
	if _groups.is_empty():
		return
	gi = wrapi(gi, 0, _groups.size())
	var evs: Array = _groups[gi]["events"]
	_sel_group = gi
	_sel_index = wrapi(index, 0, evs.size())
	var e: Dictionary = evs[_sel_index]
	_syncing = true
	MapData.select_event(e["id"])
	_syncing = false
	if focus_map:
		_canvas.focus_on(MapData.event_position(e), maxf(_canvas.target_zoom(), _canvas.min_zoom() * 2.5))
	_refresh_legend()
	_update_card()


func _on_selection_changed(id: String) -> void:
	if _syncing:
		return
	_sel_group = -1
	for gi in _groups.size():
		var evs: Array = _groups[gi]["events"]
		for k in evs.size():
			if evs[k]["id"] == id:
				_sel_group = gi
				_sel_index = k
		if _sel_group >= 0:
			break
	_refresh_legend()
	_update_card()


func _cycle_detail() -> void:
	_detail = (_detail + 1) % DETAIL_HIDE.size()
	_canvas.hidden_types.clear()
	for t: String in DETAIL_HIDE[_detail]:
		_canvas.hidden_types[t] = true
	_detail_hint.text = DETAIL_NEXT[_detail]
	var keep := MapData.selected_event
	_rebuild_groups()
	_on_selection_changed(keep)


# ---------------------------------------------------------------- route and card

func _route_to_event(id: String) -> void:
	var e := MapData.event_by_id(id)
	if e.is_empty():
		return
	MapData.select_event(id)
	MapData.set_waypoint(MapData.event_position(e), id)


func _on_route_button() -> void:
	if MapData.has_waypoint and MapData.waypoint_event == MapData.selected_event:
		MapData.clear_waypoint()
	elif MapData.selected_event != "":
		_route_to_event(MapData.selected_event)


func _on_point_marked(world: Vector2) -> void:
	if MapData.has_waypoint and MapData.waypoint.distance_to(world) * _canvas.current_zoom() < 16.0:
		MapData.clear_waypoint()              # right-click on the pin removes it
	else:
		MapData.set_waypoint(world)


func _on_waypoint_changed() -> void:
	_route_chip.visible = MapData.has_waypoint
	if MapData.has_waypoint:
		var target := MapData.event_by_id(MapData.waypoint_event)
		var where: String = target["name"] if not target.is_empty() else _or_dash(MapData.zone_at(MapData.waypoint))
		if MapData.route.size() >= 2:
			_route_text.text = "Ruta GPS   %s   ·   %s" % [_fmt_dist(MapData.route_length), where]
		else:
			_route_text.text = "Sin camino por carretera hasta %s" % where
	_update_card()


func _update_card() -> void:
	for c in _card_stats.get_children():
		c.queue_free()
	var e := MapData.event_by_id(MapData.selected_event)
	_card.visible = not e.is_empty()
	if e.is_empty():
		return
	var t: String = e["type"]
	var title: String = e["name"]
	if _sel_group >= 0 and (_groups[_sel_group]["events"] as Array).size() > 1:
		title += "  (%d de %d)" % [_sel_index + 1, (_groups[_sel_group]["events"] as Array).size()]
	_card_title.text = title
	_card_meta.text = "%s  ·  %s" % [TYPE_SINGULAR.get(t, t), _or_dash(str(e.get("zone", "")))]
	_card_meta.add_theme_color_override("font_color", MapData.TYPES[t]["color"] if t != "festival" else accent)
	match str(e.get("status", "available")):
		"locked":
			_card_status.text = "Bloqueada  ·  " + str(e.get("requires", ""))
			_card_status.add_theme_color_override("font_color", Color(1.0, 0.72, 0.4))
		"completed":
			_card_status.text = "Completada"
			_card_status.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
		_:
			_card_status.text = "Disponible"
			_card_status.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	_card_desc.text = str(e.get("desc", ""))
	_stat("Distancia", _fmt_dist(MapData.distance_to_event(e)))
	var race_id := str(e.get("race", ""))
	if race_id != "":                                    # a race you can run: its real course, prize and record
		_stat("Recorrido", RaceManager.describe(race_id))
	elif e.has("length"):
		_stat("Recorrido", _fmt_dist(float(e["length"])))
	if e.has("difficulty"):
		_stat("Dificultad", DIFFICULTY[clampi(int(e["difficulty"]), 0, 3)])
	if race_id != "":
		_stat("Premio", "%s CR" % MenuTheme.format_credits(RaceManager.prize(race_id, 1)))
	elif e.has("reward"):
		_stat("Premio", _fmt_money(int(e["reward"])))
	if e.has("giver"):
		_stat("Te la da", str(e["giver"]))
	if race_id != "":
		var rec := SaveManager.race_record(race_id)
		_stat("Récord", RaceManager.format_time(float(rec["best"])) + "  ·  %dº" % int(rec.get("best_pos", 0)) if rec.has("best") else "Sin récord")
	elif MapData.challenges.has(str(e.get("challenge", ""))):     # a challenge: its record and stars
		var c: Dictionary = MapData.challenges[str(e["challenge"])]
		var crec := SaveManager.challenge_record(str(c["id"]))
		if c.has("stars"):
			_stat("Récord", ChallengeEvents.format_value(c, float(crec["best"])) if crec.has("best") else "Sin récord")
			_stat("Estrellas", "%d de 3" % int(crec.get("stars", 0)))
		elif String(c["kind"]) == "granero":
			_stat("Adentro", CarCatalog.display_name(CarCatalog.get_car(str(c.get("car", "")))) if crec.get("found", false) else "¿?")
	elif t in ["asfalto", "tierra", "desafio"]:
		_stat("Récord", "Sin récord")
	_travel_button.visible = can_travel
	var open := MapData.can_fast_travel(e)
	var cost := MapData.fast_travel_cost(e)
	_travel_button.disabled = not open
	_travel_button.text = ("Viaje rápido  ·  %s  (F)" % ("Gratis" if cost == 0 else MenuTheme.format_credits(cost) + " CR")) if open else "Viaje rápido  ·  descubre primero el lugar"
	var routed: bool = MapData.has_waypoint and MapData.waypoint_event == e["id"]
	_route_button.text = "Quitar ruta" if routed else "Marcar ruta  (Enter)"


func _stat(key: String, value: String) -> void:
	_card_stats.add_child(_label(key, 13, text_dim))
	_card_stats.add_child(_label(value, 14, Color.WHITE, true))


# ---------------------------------------------------------------- helpers

func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if bold:
		l.add_theme_font_override("font", _bold)
	return l


## Text that sits straight on the map: an outline keeps it readable over any colour.
func _outlined(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := _label(text, size, color, bold)
	l.add_theme_constant_override("outline_size", 6 if size < 20 else 8)
	l.add_theme_color_override("font_outline_color", outline_color)
	return l


func _box(color: Color, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


## A tag: nearly square corners, more padding at the sides than above and below.
func _tag(color: Color, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := _box(color, 2, 0)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	# "<" and ">" inside the picked (white) row
	t.set_type_variation(&"MapPager", &"Button")
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]:
		t.set_stylebox(state, &"MapPager", StyleBoxEmpty.new())
	t.set_color(&"font_color", &"MapPager", INK)
	t.set_color(&"font_hover_color", &"MapPager", accent.darkened(0.2))
	t.set_color(&"font_pressed_color", &"MapPager", accent.darkened(0.4))
	t.set_font(&"font", &"MapPager", _bold)
	t.set_font_size(&"font_size", &"MapPager", 17)
	# secondary buttons
	t.set_type_variation(&"MapChip", &"Button")
	t.set_stylebox(&"normal", &"MapChip", _box(Color(1, 1, 1, 0.1), 2, 8))
	t.set_stylebox(&"hover", &"MapChip", _box(Color(1, 1, 1, 0.2), 2, 8))
	t.set_stylebox(&"pressed", &"MapChip", _box(Color(1, 1, 1, 0.28), 2, 8))
	t.set_color(&"font_color", &"MapChip", Color.WHITE)
	t.set_font(&"font", &"MapChip", _bold)
	# the main action: white, like the picked row
	t.set_type_variation(&"MapAction", &"Button")
	t.set_stylebox(&"normal", &"MapAction", _box(picked_color, 2, 8))
	t.set_stylebox(&"hover", &"MapAction", _box(Color.WHITE, 2, 8))
	t.set_stylebox(&"pressed", &"MapAction", _box(Color(0.85, 0.85, 0.85), 2, 8))
	for c: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color"]:
		t.set_color(c, &"MapAction", INK)
	t.set_font(&"font", &"MapAction", _bold)
	return t


static func _fmt_dist(m: float) -> String:
	if m >= 1000.0:
		return "%.1f km" % (m / 1000.0)
	return "%d m" % int(m)


static func _fmt_money(v: int) -> String:
	var s := str(v)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return "$" + s + out


static func _or_dash(s: String) -> String:
	return s if s != "" else "—"
