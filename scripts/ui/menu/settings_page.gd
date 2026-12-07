class_name SettingsPage
extends Control
## "Ajustes": graphics quality (3D render scale with FSR), full screen, FPS counter and erasing
## the progress (asks twice). Settings are saved with the game and applied by GameManager.

const QUALITY_NAMES: Array[String] = ["Baja (más rápido)", "Media", "Alta"]

var _quality: OptionButton
var _full: CheckButton
var _fps: CheckButton
var _reset: Button
var _reset_armed: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(56, 128)
	panel.custom_minimum_size = Vector2(640, 0)
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	panel.add_child(col)
	col.add_child(MenuTheme.title("AJUSTES", 52))
	var row := HBoxContainer.new()
	row.add_child(MenuTheme.label("Calidad de gráficos", 26, MenuTheme.FONT_SEMI))
	row.add_child(MenuTheme.spacer())
	_quality = OptionButton.new()
	for q: String in QUALITY_NAMES:
		_quality.add_item(q)
	_quality.add_theme_font_size_override("font_size", 24)
	_quality.item_selected.connect(func(i: int) -> void:
		SaveManager.set_setting("quality", i)
		GameManager.apply_settings())
	row.add_child(_quality)
	col.add_child(row)
	_full = CheckButton.new()
	_full.text = "Pantalla completa"
	_full.toggled.connect(func(on: bool) -> void:
		SaveManager.set_setting("fullscreen", on)
		GameManager.apply_settings())
	col.add_child(_full)
	_fps = CheckButton.new()
	_fps.text = "Mostrar FPS"
	_fps.toggled.connect(func(on: bool) -> void:
		SaveManager.set_setting("show_fps", on)
		GameManager.apply_settings())
	col.add_child(_fps)
	var keys := MenuTheme.label("Manejo: W/S o flechas · A/D girar · Espacio freno de mano · R reiniciar · C cámara · M mapa · Esc pausa",
		20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys.custom_minimum_size = Vector2(600, 0)
	col.add_child(keys)
	_reset = MenuTheme.button("BORRAR PROGRESO", 24)
	_reset.pressed.connect(_on_reset)
	col.add_child(_reset)
	var credits := MenuTheme.label("Créditos de modelos, texturas, plantas y fuentes: CREDITS.md", 18, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	col.add_child(credits)


func refresh() -> void:
	_reset_armed = false
	_reset.text = "BORRAR PROGRESO"
	_quality.select(int(SaveManager.setting("quality", 1)))
	_full.set_pressed_no_signal(bool(SaveManager.setting("fullscreen", false)))
	_fps.set_pressed_no_signal(bool(SaveManager.setting("show_fps", false)))


func focus_default() -> void:
	_quality.grab_focus()


func _on_reset() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset.text = "¿SEGURO? SE BORRAN CARROS Y CRÉDITOS (PICA OTRA VEZ)"
		return
	SaveManager.reset_game()
	refresh()
