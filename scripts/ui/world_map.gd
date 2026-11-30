class_name WorldMap
extends CanvasLayer
## The map screen (M): the whole state with its events and, on the right, the list of missions and
## events grouped by type, with filters and a card for the one you pick. Pick an event in the list or on
## the map; pick it again (or press Enter, or double-click it on the map) to set the GPS route.
## Right-click marks any point on the map. M or Esc closes it. The game pauses while it is open.
## The right side has no panel: each row is its own see-through bar over the map, with its blip at the
## right end, and the picked row turns white (the look of a console open-world pause map).

signal opened
signal closed

const TYPE_SINGULAR: Dictionary = {
	"historia": "Misión de historia", "asfalto": "Carrera de asfalto", "tierra": "Carrera de tierra",
	"desafio": "Desafío", "especial": "Exhibición", "exploracion": "Exploración", "festival": "Festival",
}
const DIFFICULTY: Array[String] = ["", "Fácil", "Media", "Difícil"]
const INK: Color = Color(0.07, 0.08, 0.1)                       # text on the white (picked) row

@export var open_on_start: bool = false
@export var pause_game: bool = true
@export_group("Look")
@export var panel_width: float = 400.0
@export var accent: Color = Color(1.0, 0.36, 0.62)               ## festival pink, as in the HUD
@export var bar_color: Color = Color(0.0, 0.0, 0.0, 0.58)        ## each row's see-through bar
@export var bar_hover: Color = Color(0.0, 0.0, 0.0, 0.76)
@export var picked_color: Color = Color(1.0, 1.0, 1.0, 0.94)
@export var text_dim: Color = Color(1.0, 1.0, 1.0, 0.62)
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.75)    ## text straight on the map gets an outline

var _root: Control
var _canvas: MapCanvas
var _scroll: ScrollContainer
var _list: VBoxContainer
var _rows: Dictionary = {}               # event id -> Button
var _filters: Dictionary = {}            # type -> Button
var _group := ButtonGroup.new()
var _bold: FontVariation
var _summary: Label
var _area: Label
var _here: Label
var _route_chip: PanelContainer
var _route_text: Label
var _card: PanelContainer
var _card_title: Label
var _card_meta: Label
var _card_status: Label
var _card_desc: Label
var _card_stats: GridContainer
var _card_buttons: HBoxContainer
var _route_button: Button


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
	_canvas.right_inset = panel_width + 48.0
	_root.add_child(_canvas)
	_canvas.event_clicked.connect(func(id: String) -> void: _select(id, false))
	_canvas.event_activated.connect(_route_to_event)
	_canvas.point_marked.connect(_on_point_marked)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_build_top_left()
	_build_panel()
	_build_hints()
	MapData.selection_changed.connect(_on_selection_changed)
	MapData.waypoint_changed.connect(_on_waypoint_changed)
	visible = false
	if open_on_start:
		open.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"map"):
		toggle()
		get_viewport().set_input_as_handled()
	elif visible and event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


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
	_rebuild_list()
	_update_card()
	_on_waypoint_changed()
	_here.text = "Estás en: " + _or_dash(MapData.zone_at(MapData.player_position))
	_canvas.show_whole_map(true)
	var row: Button = _rows.get(MapData.selected_event, null)
	if row == null and not _rows.is_empty():
		row = _rows.values()[0]
	if row != null:
		row.grab_focus()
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
	_route_chip = PanelContainer.new()
	_route_chip.add_theme_stylebox_override("panel", _box(Color(0.42, 0.14, 0.62, 0.85), 4, 10))
	_route_text = _label("", 15, Color.WHITE, true)
	_route_chip.add_child(_route_text)
	box.add_child(_route_chip)


## Key hints at the bottom left: a light key cap and its action, straight on the map.
func _build_hints() -> void:
	var row := HBoxContainer.new()
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_left = 36.0
	row.offset_top = -58.0
	row.offset_bottom = -30.0
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(row)
	for pair: Array in [["Rueda", "Zoom"], ["Arrastrar", "Mover"], ["Clic", "Elegir"], ["Enter", "Ruta"], ["Clic der.", "Destino"], ["M", "Cerrar"]]:
		var cap := PanelContainer.new()
		var cap_box := _box(Color(1, 1, 1, 0.92), 4, 0)
		cap_box.content_margin_left = 7.0
		cap_box.content_margin_right = 7.0
		cap_box.content_margin_top = 2.0
		cap_box.content_margin_bottom = 2.0
		cap.add_theme_stylebox_override("panel", cap_box)
		cap.add_child(_label(pair[0], 13, INK, true))
		row.add_child(cap)
		var name := _outlined(pair[1], 15, Color.WHITE)
		name.custom_minimum_size = Vector2(name.get_minimum_size().x + 10.0, 0)
		row.add_child(name)


func _build_panel() -> void:
	var col := VBoxContainer.new()
	col.anchor_left = 1.0
	col.anchor_right = 1.0
	col.anchor_bottom = 1.0
	col.offset_left = -panel_width - 36.0
	col.offset_right = -36.0
	col.offset_top = 28.0
	col.offset_bottom = -30.0
	col.add_theme_constant_override("separation", 8)
	_root.add_child(col)

	# title bar
	var title := PanelContainer.new()
	title.add_theme_stylebox_override("panel", _bar(Color(0, 0, 0, 0.7), 14, 10))
	var th := VBoxContainer.new()
	th.add_theme_constant_override("separation", 0)
	th.add_child(_label("VALLE ALTO  ·  MAPA", 12, accent, true))
	th.add_child(_label("Misiones y eventos", 24, Color.WHITE, true))
	_summary = _label("", 13, text_dim)
	th.add_child(_summary)
	title.add_child(th)
	col.add_child(title)

	# filters: one see-through chip per type (its blip and how many); they double as the legend
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	col.add_child(flow)
	for t in MapData.TYPE_ORDER:
		var count := MapData.events.filter(func(e: Dictionary) -> bool: return e["type"] == t).size()
		if count == 0:
			continue
		var chip := Button.new()
		chip.toggle_mode = true
		chip.button_pressed = true
		chip.theme_type_variation = &"MapChip"
		chip.tooltip_text = "%s (mostrar u ocultar)" % MapData.TYPES[t]["name"]
		chip.text = "       %d" % count
		chip.custom_minimum_size = Vector2(60, 34)
		chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var icon := BlipIcon.new(t, "available", "M" if t == "historia" else "", 7.0)
		icon.font = _bold
		icon.position = Vector2(4, 6)
		chip.add_child(icon)
		chip.toggled.connect(_on_filter_toggled.bind(t))
		flow.add_child(chip)
		_filters[t] = chip

	# the list: see-through bars over the map
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	_scroll.add_child(_list)

	# the card of the picked event
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _bar(Color(0, 0, 0, 0.7), 16, 14))
	col.add_child(_card)
	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 5)
	_card.add_child(card)
	_card_title = _label("", 21, Color.WHITE, true)
	_card_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(_card_title)
	_card_meta = _label("", 14, accent, true)
	card.add_child(_card_meta)
	_card_status = _label("", 14, text_dim)
	card.add_child(_card_status)
	_card_desc = _label("", 15, Color(1, 1, 1, 0.88))
	_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_desc.custom_minimum_size = Vector2(panel_width - 32.0, 0)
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
	_route_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_button.custom_minimum_size = Vector2(0, 38)
	_route_button.pressed.connect(_on_route_button)
	_card_buttons.add_child(_route_button)
	var center := Button.new()
	center.text = "Centrar"
	center.theme_type_variation = &"MapChip"
	center.custom_minimum_size = Vector2(104, 38)
	center.pressed.connect(func() -> void:
		var e := MapData.event_by_id(MapData.selected_event)
		if not e.is_empty():
			_canvas.focus_on(MapData.event_position(e), maxf(_canvas.min_zoom() * 4.0, 0.4)))
	_card_buttons.add_child(center)


func _rebuild_list() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows.clear()
	var done_total := 0
	for t in MapData.TYPE_ORDER:
		var evs: Array = MapData.events.filter(func(e: Dictionary) -> bool: return e["type"] == t)
		if evs.is_empty():
			continue
		evs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return MapData.distance_to_event(a) < MapData.distance_to_event(b))
		var done := evs.filter(func(e: Dictionary) -> bool: return e.get("status", "") == "completed").size()
		done_total += done
		# group title, straight on the map
		var header := HBoxContainer.new()
		header.set_meta("type", t)
		header.custom_minimum_size = Vector2(0, 30)
		var name := _outlined(str(MapData.TYPES[t]["name"]).to_upper(), 13, Color.WHITE, true)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		header.add_child(name)
		var count := _outlined("%d/%d" % [done, evs.size()], 13, Color.WHITE, true)
		count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		header.add_child(count)
		_list.add_child(header)
		for e: Dictionary in evs:
			var row := _make_row(e)
			row.set_meta("type", t)
			_list.add_child(row)
			_rows[e["id"]] = row
	_summary.text = "%d eventos  ·  %d completados" % [MapData.events.size(), done_total]
	_apply_filters()
	_paint_rows()


## One row: name, distance, and the blip at the right end, on its own see-through bar.
func _make_row(e: Dictionary) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = _group
	b.theme_type_variation = &"MapRow"
	b.custom_minimum_size = Vector2(0, 38)
	b.button_pressed = e["id"] == MapData.selected_event
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 14.0
	h.offset_right = -6.0
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 8)
	b.add_child(h)
	var name := _label(e["name"], 16, Color.WHITE)
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(name)
	var dist := _label(_fmt_dist(MapData.distance_to_event(e)), 14, text_dim)
	dist.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(dist)
	var icon := BlipIcon.new(e["type"], e.get("status", "available"), str(e.get("letter", "")), 8.0)
	icon.font = _bold
	h.add_child(icon)
	b.set_meta("name", name)
	b.set_meta("dist", dist)
	b.set_meta("locked", e.get("status", "") == "locked")
	b.pressed.connect(_on_row_pressed.bind(e["id"]))
	b.mouse_entered.connect(_paint_rows)
	b.mouse_exited.connect(_paint_rows)
	return b


## Text colours follow the row: dark on the white picked row, white (dimmer when locked) on the dark bars.
func _paint_rows() -> void:
	for id: String in _rows:
		var b: Button = _rows[id]
		var picked := b.button_pressed
		var locked: bool = b.get_meta("locked")
		var name: Label = b.get_meta("name")
		var dist: Label = b.get_meta("dist")
		if picked:
			name.add_theme_color_override("font_color", INK)
			dist.add_theme_color_override("font_color", Color(INK, 0.65))
		else:
			name.add_theme_color_override("font_color", Color(1, 1, 1, 0.55) if locked else Color.WHITE)
			dist.add_theme_color_override("font_color", text_dim)


# ---------------------------------------------------------------- reacting

func _on_row_pressed(id: String) -> void:
	if MapData.selected_event == id:
		_route_to_event(id)                   # picking it again sets the route
	else:
		_select(id, true)


func _select(id: String, from_list: bool) -> void:
	MapData.select_event(id)
	var e := MapData.event_by_id(id)
	if e.is_empty():
		return
	if from_list:
		_canvas.focus_on(MapData.event_position(e), maxf(_canvas.target_zoom(), _canvas.min_zoom() * 2.5))


func _on_selection_changed(id: String) -> void:
	var row: Button = _rows.get(id, null)
	if row != null:
		row.set_pressed_no_signal(true)
		_scroll.ensure_control_visible(row)
	_paint_rows()
	_update_card()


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
			_route_text.text = "RUTA GPS   %s   ·   %s" % [_fmt_dist(MapData.route_length), where]
		else:
			_route_text.text = "Sin camino por carretera hasta %s" % where
	_update_card()


func _on_cursor_moved(world: Vector2) -> void:
	_area.text = MapData.zone_at(world)


func _on_filter_toggled(on: bool, type: String) -> void:
	if on:
		_canvas.hidden_types.erase(type)
	else:
		_canvas.hidden_types[type] = true
	var chip: Button = _filters[type]
	chip.modulate = Color(1, 1, 1, 1.0 if on else 0.45)
	_apply_filters()


func _apply_filters() -> void:
	for c in _list.get_children():
		if c.has_meta("type"):
			(c as Control).visible = not _canvas.hidden_types.has(c.get_meta("type"))


func _update_card() -> void:
	for c in _card_stats.get_children():
		c.queue_free()
	var e := MapData.event_by_id(MapData.selected_event)
	if e.is_empty():
		_card_title.text = "Elige un evento"
		_card_meta.text = ""
		_card_status.text = ""
		_card_desc.text = "Haz clic en un evento de la lista o del mapa. Elígelo otra vez (o pulsa Enter) para marcar la ruta. Con clic derecho marcas cualquier punto."
		_card_buttons.visible = false
		return
	var t: String = e["type"]
	_card_title.text = e["name"]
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
	if e.has("length"):
		_stat("Recorrido", _fmt_dist(float(e["length"])))
	if e.has("difficulty"):
		_stat("Dificultad", DIFFICULTY[clampi(int(e["difficulty"]), 0, 3)])
	if e.has("reward"):
		_stat("Premio", _fmt_money(int(e["reward"])))
	if e.has("giver"):
		_stat("Te la da", str(e["giver"]))
	if t in ["asfalto", "tierra", "desafio"]:
		_stat("Récord", "Sin récord")
	_card_buttons.visible = true
	var routed: bool = MapData.has_waypoint and MapData.waypoint_event == e["id"]
	_route_button.text = "Quitar ruta" if routed else "Marcar ruta"


func _stat(key: String, value: String) -> void:
	_card_stats.add_child(_label(key, 13, text_dim))
	_card_stats.add_child(_label(value, 14, Color.WHITE, true))


# ---------------------------------------------------------------- helpers

func _label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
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


## A see-through bar: square-ish corners, more padding left and right than top and bottom.
func _bar(color: Color, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := _box(color, 3, 0)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_border_width_all(2)
	focus.border_color = Color(1, 1, 1, 0.85)
	focus.set_corner_radius_all(3)
	# list rows: a see-through dark bar each; the picked one turns white
	t.set_type_variation(&"MapRow", &"Button")
	t.set_stylebox(&"normal", &"MapRow", _box(bar_color, 3, 0))
	t.set_stylebox(&"hover", &"MapRow", _box(bar_hover, 3, 0))
	t.set_stylebox(&"pressed", &"MapRow", _box(picked_color, 3, 0))
	t.set_stylebox(&"hover_pressed", &"MapRow", _box(Color(picked_color, 1.0), 3, 0))
	t.set_stylebox(&"focus", &"MapRow", focus)
	# filter chips and secondary buttons: the same bars, smaller
	t.set_type_variation(&"MapChip", &"Button")
	t.set_stylebox(&"normal", &"MapChip", _box(Color(0, 0, 0, 0.4), 3, 8))
	t.set_stylebox(&"hover", &"MapChip", _box(bar_hover, 3, 8))
	t.set_stylebox(&"pressed", &"MapChip", _box(bar_color, 3, 8))
	t.set_stylebox(&"hover_pressed", &"MapChip", _box(bar_hover, 3, 8))
	t.set_stylebox(&"focus", &"MapChip", focus)
	t.set_color(&"font_color", &"MapChip", Color(1, 1, 1, 0.7))
	t.set_color(&"font_pressed_color", &"MapChip", Color.WHITE)
	t.set_color(&"font_hover_pressed_color", &"MapChip", Color.WHITE)
	t.set_font(&"font", &"MapChip", _bold)
	# the main action
	t.set_type_variation(&"MapAction", &"Button")
	t.set_stylebox(&"normal", &"MapAction", _box(accent, 3, 8))
	t.set_stylebox(&"hover", &"MapAction", _box(accent.lightened(0.15), 3, 8))
	t.set_stylebox(&"pressed", &"MapAction", _box(accent.darkened(0.15), 3, 8))
	t.set_stylebox(&"focus", &"MapAction", focus)
	t.set_color(&"font_color", &"MapAction", Color(0.08, 0.02, 0.06))
	t.set_color(&"font_hover_color", &"MapAction", Color(0.08, 0.02, 0.06))
	t.set_color(&"font_pressed_color", &"MapAction", Color(0.08, 0.02, 0.06))
	t.set_font(&"font", &"MapAction", _bold)
	# slim see-through scrollbar
	t.set_stylebox(&"scroll", &"VScrollBar", _box(Color(0, 0, 0, 0.3), 2, 0))
	t.set_stylebox(&"grabber", &"VScrollBar", _box(Color(1, 1, 1, 0.55), 2, 0))
	t.set_stylebox(&"grabber_highlight", &"VScrollBar", _box(Color(1, 1, 1, 0.8), 2, 0))
	t.set_stylebox(&"grabber_pressed", &"VScrollBar", _box(Color.WHITE, 2, 0))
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
