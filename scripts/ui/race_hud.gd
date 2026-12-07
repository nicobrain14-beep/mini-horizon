class_name RaceHud
extends CanvasLayer
## Everything on screen during a race (RaceSession drives it):
## - top left: place ("3 / 6"), lap or checkpoint, race time and the player's record;
## - top right: the running order, the player's row highlighted;
## - middle: the race title before the start, the 3-2-1-¡YA! countdown (with beeps), checkpoint and
##   wrong-way messages, ¡META!;
## - the results table at the end (place, driver, car, time; prize and record), with CONTINUAR / REPETIR;
## - a black fade for the cuts (to the grid, back to free roam).

signal continue_pressed
signal retry_pressed

@export var accent: Color = MenuTheme.ACCENT
@export var beep_volume_db: float = -8.0

var _root: Control
var _info: VBoxContainer
var _place: Label
var _place_total: Label
var _lap: Label
var _time: Label
var _best: Label
var _order: VBoxContainer
var _big: Label
var _sub: Label
var _msg: Label
var _warn: Label
var _fade: ColorRect
var _results: Control
var _big_tw: Tween
var _msg_tw: Tween
var _beep: AudioStreamPlayer
var _go: AudioStreamPlayer
var _cheer: AudioStreamPlayer


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = MenuTheme.theme()
	add_child(_root)
	_build_info()
	_build_order()
	_build_center()
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	_beep = _player(MenuSounds._tone([880.0, 1320.0], 0.22, 0.6))
	_go = _player(MenuSounds._tone([1760.0, 2217.0, 2637.0], 0.7, 0.5))
	_cheer = _player(MenuSounds._tone([523.25, 659.25, 783.99, 1046.5], 1.2, 0.35))
	show_race(false)


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = beep_volume_db
	add_child(p)
	return p


static func _outline(l: Label, size: int = 6) -> Label:
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", size)
	return l


func _build_info() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.04, 0.045, 0.06, 0.72), 6, 0.0, accent, 6, 0, 0, 0))
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left = 40
	panel.offset_top = 40
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(panel)
	_info = VBoxContainer.new()
	_info.add_theme_constant_override("separation", -4)
	panel.add_child(_info)
	_info.add_child(MenuTheme.label("POSICIÓN", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_info.add_child(row)
	_place = MenuTheme.title("1", 92)
	row.add_child(_place)
	_place_total = MenuTheme.title("/6", 40, MenuTheme.TEXT_DIM)
	_place_total.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_place_total)
	_lap = MenuTheme.label("VUELTA 1/3", 28, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2)
	_info.add_child(_lap)
	_time = MenuTheme.label("0:00.00", 40, MenuTheme.FONT_BOLD)
	_info.add_child(_time)
	_best = MenuTheme.label("", 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	_info.add_child(_best)


func _build_order() -> void:
	_order = VBoxContainer.new()
	_order.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_order.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_order.offset_right = -40
	_order.offset_top = 40
	_order.offset_left = -300
	_order.add_theme_constant_override("separation", 3)
	_order.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_order)


func _build_center() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.offset_top = 150
	box.offset_left = -700
	box.offset_right = 700
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	_big = _outline(MenuTheme.title("", 150), 10)
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_big)
	_sub = _outline(MenuTheme.label("", 34, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2), 6)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_sub)
	_msg = _outline(MenuTheme.label("", 40, MenuTheme.FONT_BOLD), 6)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_msg)
	_warn = _outline(MenuTheme.title("¡SENTIDO CONTRARIO!", 64, Color(1.0, 0.25, 0.2)), 8)
	_warn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warn.visible = false
	box.add_child(_warn)


## The race panels on or off (they are off in free roam and during the intro).
func show_race(on: bool) -> void:
	_info.get_parent().visible = on
	_order.visible = on


func set_info(place: int, total: int, lap_text: String, time: float, best: float) -> void:
	_place.text = str(place)
	_place_total.text = "/%d" % total
	_lap.text = lap_text
	_time.text = RaceManager.format_time(time)
	_best.text = ("TU RÉCORD  " + RaceManager.format_time(best)) if best > 0.0 else ""


## rows: [{name, car, color, player, gap}] in running order.
func set_order(rows: Array) -> void:
	while _order.get_child_count() < rows.size():
		var r := PanelContainer.new()
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		r.add_child(h)
		var n := MenuTheme.label("", 22, MenuTheme.FONT_BOLD)
		n.custom_minimum_size = Vector2(26, 0)
		h.add_child(n)
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(5, 0)
		h.add_child(bar)
		h.add_child(MenuTheme.label("", 22, MenuTheme.FONT_SEMI))
		_order.add_child(r)
	for i in _order.get_child_count():
		var r := _order.get_child(i) as PanelContainer
		r.visible = i < rows.size()
		if i >= rows.size():
			continue
		var row: Dictionary = rows[i]
		var me := bool(row.get("player", false))
		r.add_theme_stylebox_override("panel", MenuTheme.box(accent if me else Color(0.04, 0.045, 0.06, 0.66), 4, 0.15))
		var h := r.get_child(0)
		(h.get_child(0) as Label).text = str(i + 1)
		(h.get_child(1) as ColorRect).color = row.get("color", Color.WHITE)
		(h.get_child(2) as Label).text = String(row["name"])


## A big centred title (race name before the start, ¡META!), with a line under it.
func show_title(text: String, sub: String = "", color: Color = MenuTheme.TEXT) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", color)
	_big.add_theme_font_size_override("font_size", 120 if text.length() > 3 else 170)
	_sub.text = sub
	_pop(_big)


func hide_title() -> void:
	_big.text = ""
	_sub.text = ""


## The countdown: 3, 2, 1 (beep) and ¡YA! (higher beep).
func countdown(n: int) -> void:
	_sub.text = ""
	if n > 0:
		_big.text = str(n)
		_big.add_theme_color_override("font_color", Color.WHITE)
		_beep.play()
	else:
		_big.text = "¡YA!"
		_big.add_theme_color_override("font_color", MenuTheme.GOOD)
		_go.play()
	_big.add_theme_font_size_override("font_size", 190)
	_pop(_big)
	if n <= 0:
		if _big_tw:
			_big_tw.kill()
		_big_tw = create_tween()
		_big_tw.tween_interval(0.8)
		_big_tw.tween_callback(hide_title)


func _pop(l: Label) -> void:
	l.pivot_offset = l.size * 0.5
	l.scale = Vector2(1.35, 1.35)
	l.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## A short message under the title (checkpoint time, lap, a rival passed...).
func message(text: String, color: Color = MenuTheme.TEXT, seconds: float = 1.8) -> void:
	_msg.text = text
	_msg.add_theme_color_override("font_color", color)
	_msg.modulate.a = 1.0
	if _msg_tw:
		_msg_tw.kill()
	_msg_tw = create_tween()
	_msg_tw.tween_interval(seconds)
	_msg_tw.tween_property(_msg, "modulate:a", 0.0, 0.4)


func wrong_way(on: bool) -> void:
	_warn.visible = on


func cheer_sound() -> void:
	_cheer.play()


## Fades the screen to black (on) or back (off). Await the returned signal to wait for it.
func fade(on: bool, seconds: float = 0.4) -> Signal:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0 if on else 0.0, seconds)
	return tw.finished


## The results table. rows: [{name, car, time, player, color}] in finishing order.
## result: RaceManager.submit_result() (credits, spins, new_record, best, place).
func show_results(title: String, rows: Array, result: Dictionary) -> void:
	hide_results()
	show_race(false)
	wrong_way(false)
	hide_title()
	_results = Control.new()
	_results.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_results)
	_root.move_child(_results, _fade.get_index())
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.02, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_results.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.05, 0.055, 0.075, 0.95), 8, 0.0, accent, 0, 6, 0, 0))
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.custom_minimum_size = Vector2(900, 0)
	_results.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	var place := int(result.get("place", 0))
	col.add_child(MenuTheme.title(title.to_upper(), 46))
	var verdict := "¡GANASTE!" if place == 1 else ("%dº LUGAR" % place)
	col.add_child(MenuTheme.title(verdict, 76, MenuTheme.GOOD if place == 1 else (MenuTheme.ACCENT_2 if place <= 3 else MenuTheme.TEXT)))
	for i in rows.size():
		var row: Dictionary = rows[i]
		var me := bool(row.get("player", false))
		var line := PanelContainer.new()
		line.add_theme_stylebox_override("panel", MenuTheme.box(accent.darkened(0.25) if me else Color(1, 1, 1, 0.04), 4, 0.12))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		line.add_child(h)
		var n := MenuTheme.label(str(i + 1), 28, MenuTheme.FONT_BOLD)
		n.custom_minimum_size = Vector2(34, 0)
		h.add_child(n)
		var bar := ColorRect.new()
		bar.color = row.get("color", Color.WHITE)
		bar.custom_minimum_size = Vector2(6, 0)
		h.add_child(bar)
		var nm := MenuTheme.label(String(row["name"]), 28, MenuTheme.FONT_BOLD)
		nm.custom_minimum_size = Vector2(190, 0)
		h.add_child(nm)
		var car := MenuTheme.label(String(row["car"]), 24, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
		car.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		car.clip_text = true
		h.add_child(car)
		h.add_child(MenuTheme.label(RaceManager.format_time(float(row["time"])), 28, MenuTheme.FONT_BOLD))
		col.add_child(line)
	var prize := HBoxContainer.new()
	prize.add_theme_constant_override("separation", 30)
	col.add_child(prize)
	prize.add_child(MenuTheme.label("+%s CR" % MenuTheme.format_credits(int(result.get("credits", 0))), 40, MenuTheme.FONT_TITLE, MenuTheme.ACCENT_2))
	if int(result.get("spins", 0)) > 0:
		prize.add_child(MenuTheme.label("+%d GIRO GRATIS" % int(result["spins"]), 40, MenuTheme.FONT_TITLE, MenuTheme.GOOD))
	if bool(result.get("new_record", false)):
		prize.add_child(MenuTheme.label("¡NUEVO RÉCORD!", 40, MenuTheme.FONT_TITLE, Color(0.4, 0.8, 1.0)))
	col.add_child(MenuTheme.label("Tu mejor tiempo: %s" % RaceManager.format_time(float(result.get("best", -1.0))), 24, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	col.add_child(buttons)
	var cont := MenuTheme.button("CONTINUAR  [Enter]", 30, true)
	cont.pressed.connect(func() -> void: continue_pressed.emit())
	buttons.add_child(cont)
	var retry := MenuTheme.button("REPETIR  [Retroceso]", 30)
	retry.pressed.connect(func() -> void: retry_pressed.emit())
	buttons.add_child(retry)
	cont.grab_focus.call_deferred()


func hide_results() -> void:
	if _results:
		_results.queue_free()
		_results = null


func results_open() -> bool:
	return _results != null
