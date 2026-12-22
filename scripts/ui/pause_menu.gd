class_name PauseMenu
extends CanvasLayer
## Esc / P / Start while driving: pauses the game with Continuar, Reiniciar carro (back on the
## road), during a race Reiniciar carrera and Salir de la carrera, and Menú principal (saves and goes
## back to the garage menu).

@export var car_path: NodePath
@export var menu_scene: String = "res://scenes/ui/main_menu.tscn"

var _root: Control
var _first: Button
var _race_buttons: Array[Button] = []
var _menu: VBoxContainer
var _settings: SettingsPage
var _back: Button


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = MenuTheme.theme()
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.035, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.offset_left = 120
	col.add_theme_constant_override("separation", 14)
	_root.add_child(col)
	_menu = col
	col.add_child(MenuTheme.title("PAUSA", 84))
	_first = _add(col, "CONTINUAR", close, true)
	_add(col, "REINICIAR CARRO", func() -> void:
		var car := get_node_or_null(car_path) as CarController
		if car:
			car.reset_car()
		close())
	_race_buttons.append(_add(col, "REINICIAR CARRERA", func() -> void:
		close()
		var act := _activity()
		if RaceManager.is_racing() or act == null:
			RaceManager.restart_requested.emit()
		else:
			act.call(&"restart_activity")))
	_race_buttons.append(_add(col, "SALIR DE LA CARRERA", func() -> void:
		close()
		var act := _activity()
		if RaceManager.is_racing() or act == null:
			RaceManager.quit_requested.emit()
		else:
			act.call(&"quit_activity")))
	_add(col, "AJUSTES", show_settings.bind(true))
	_add(col, "MENÚ PRINCIPAL", func() -> void:
		SaveManager.save_game()
		if RaceManager.is_racing():
			RaceManager.end()
			MapData.clear_race_route()
		get_tree().paused = false
		get_tree().change_scene_to_file(menu_scene))
	_settings = SettingsPage.new()
	_settings.in_game = true
	_settings.visible = false
	_root.add_child(_settings)
	_back = MenuTheme.button("LISTO", 28, true)
	_back.custom_minimum_size = Vector2(240, 60)
	_back.position = Vector2(56, 44)
	_back.visible = false
	_back.pressed.connect(show_settings.bind(false))
	_root.add_child(_back)


func show_settings(on: bool) -> void:
	_menu.visible = not on
	_settings.visible = on
	_back.visible = on
	if on:
		_settings.refresh()
		_settings.focus_default()
	else:
		_first.grab_focus()


## A mission (or another activity) running now: it joins the group "activity" and has activity_name(),
## restart_activity() and quit_activity().
func _activity() -> Node:
	return get_tree().get_first_node_in_group(&"activity")


func _add(col: VBoxContainer, text: String, cb: Callable, accent: bool = false) -> Button:
	var b := MenuTheme.button(text, 32, accent)
	b.custom_minimum_size = Vector2(420, 66)
	b.pressed.connect(cb)
	col.add_child(b)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"pause"):
		return
	if _settings.visible:
		show_settings(false)
	elif _root.visible:
		close()
	elif not get_tree().paused:          # the map pauses the game too: Esc closes it, not this
		open()
	else:
		return
	get_viewport().set_input_as_handled()


func open() -> void:
	var act := _activity()
	var what := "CARRERA" if RaceManager.is_racing() or act == null else String(act.call(&"activity_name"))
	for b in _race_buttons:
		b.visible = RaceManager.is_racing() or act != null
	_race_buttons[0].text = "REINICIAR " + what
	_race_buttons[1].text = "SALIR DE LA " + what
	_menu.visible = true
	_settings.visible = false
	_back.visible = false
	_root.visible = true
	get_tree().paused = true
	_first.grab_focus()


func close() -> void:
	_root.visible = false
	get_tree().paused = false
