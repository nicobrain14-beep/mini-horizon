class_name SettingsPage
extends Control
## "Ajustes", in two columns: picture and sound on the left (graphics quality, full screen, FPS counter, volumes,
## radio); driving on the right (rivals' level, racing line, GPS arrows, aids, gearbox), the keys, and erasing the
## progress (asks twice). Settings are saved with the game; GameManager and the systems that use them apply them.
## Used by the main menu and by the pause menu (in_game: no erasing there).

const VOLUMES: Dictionary = {"Motor": "Motor", "Efectos": "Efectos", "Ambiente": "Ambiente", "Musica": "Música", "Interfaz": "Interfaz"}
const LINE_NAMES: Array[String] = ["No", "Solo al frenar", "Siempre"]
## setting -> [text, default]
const AIDS: Dictionary = {
	"gps_line": ["Flechas del GPS en el camino", true],
	"traction": ["Control de tracción", true],
	"stability": ["Control de estabilidad", true],
	"manual": ["Cambios manuales (X sube, Z baja)", false],
}
const QUALITY_NAMES: Array[String] = ["Baja (más rápido)", "Media", "Alta"]

var in_game: bool = false
var _quality: OptionButton
var _level: OptionButton
var _line: OptionButton
var _aids: Dictionary = {}                      # setting -> CheckButton
var _full: CheckButton
var _smooth: CheckButton
var _fps: CheckButton
var _reset: Button
var _sliders: Dictionary = {}                   # bus -> HSlider
var _radio: CheckButton
var _reset_armed: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var both := HBoxContainer.new()
	both.set_anchors_preset(Control.PRESET_TOP_LEFT)
	both.position = Vector2(56, 128)
	both.add_theme_constant_override("separation", 20)
	add_child(both)
	var col := _column(both)
	col.add_child(MenuTheme.title("AJUSTES", 52))
	_quality = _choice(col, "Calidad de gráficos", QUALITY_NAMES, func(i: int) -> void:
		SaveManager.set_setting("quality", i)
		GameManager.apply_settings())
	_full = CheckButton.new()
	_full.text = "Pantalla completa"
	_full.toggled.connect(func(on: bool) -> void:
		SaveManager.set_setting("fullscreen", on)
		GameManager.apply_settings())
	col.add_child(_full)
	_smooth = CheckButton.new()
	_smooth.text = "Imagen suave (MetalFX)"
	_smooth.visible = GameManager.can_smooth()
	_smooth.toggled.connect(func(on: bool) -> void:
		SaveManager.set_setting("metalfx", on)
		GameManager.apply_settings())
	col.add_child(_smooth)
	_fps = CheckButton.new()
	_fps.text = "Mostrar FPS"
	_fps.toggled.connect(func(on: bool) -> void:
		SaveManager.set_setting("show_fps", on)
		GameManager.apply_settings())
	col.add_child(_fps)
	col.add_child(MenuTheme.label("Sonido", 26, MenuTheme.FONT_SEMI))
	for bus: String in VOLUMES:
		var line := HBoxContainer.new()
		var name_label := MenuTheme.label(VOLUMES[bus], 22, MenuTheme.FONT_SEMI)
		name_label.custom_minimum_size = Vector2(170, 0)
		line.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.custom_minimum_size = Vector2(400, 30)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(func(v: float) -> void: AudioManager.set_volume(bus, v))
		line.add_child(slider)
		_sliders[bus] = slider
		col.add_child(line)
	_radio = CheckButton.new()
	_radio.text = "Radio al manejar"
	_radio.toggled.connect(func(on: bool) -> void: SaveManager.set_setting("radio", on))
	col.add_child(_radio)
	var drive := _column(both)
	drive.add_child(MenuTheme.title("MANEJO", 52))
	var names: Array[String] = []
	for l: Dictionary in RaceManager.LEVELS:
		names.append("%s  (premio ×%s)" % [l["name"], str(l["bonus"])])
	_level = _choice(drive, "Rivales", names, func(i: int) -> void: SaveManager.set_setting("difficulty", i))
	_line = _choice(drive, "Línea de carrera", LINE_NAMES, func(i: int) -> void: SaveManager.set_setting("race_line", i))
	for key: String in AIDS:
		var c := CheckButton.new()
		c.text = AIDS[key][0]
		c.toggled.connect(func(on: bool) -> void: SaveManager.set_setting(key, on))
		_aids[key] = c
		drive.add_child(c)
	var keys := MenuTheme.label("Teclado: W/S o flechas · A/D girar · Espacio freno de mano · R rebobinar · T volver a la calle · C cámara · M mapa · H claxon · N radio · F foto · Esc pausa\nControl: gatillos acelerar y frenar · A freno de mano · Y rebobinar · RB cámara · X aceptar · B rechazar · cruz arriba foto",
		20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys.custom_minimum_size = Vector2(600, 0)
	drive.add_child(keys)
	_reset = MenuTheme.button("BORRAR PROGRESO", 24)
	_reset.pressed.connect(_on_reset)
	_reset.visible = not in_game
	drive.add_child(_reset)
	drive.add_child(MenuTheme.label("Créditos de modelos, texturas, plantas y fuentes: CREDITS.md", 18, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM))


func _column(both: HBoxContainer) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	both.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	return col


func _choice(col: VBoxContainer, text: String, names: Array[String], cb: Callable) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_child(MenuTheme.label(text, 26, MenuTheme.FONT_SEMI))
	row.add_child(MenuTheme.spacer())
	var o := OptionButton.new()
	for n: String in names:
		o.add_item(n)
	o.add_theme_font_size_override("font_size", 24)
	o.item_selected.connect(cb)
	row.add_child(o)
	col.add_child(row)
	return o


func refresh() -> void:
	_reset_armed = false
	_reset.text = "BORRAR PROGRESO"
	_quality.select(int(SaveManager.setting("quality", 1)))
	_level.select(clampi(int(SaveManager.setting("difficulty", 1)), 0, RaceManager.LEVELS.size() - 1))
	_line.select(clampi(int(SaveManager.setting("race_line", 2)), 0, 2))
	for key: String in _aids:
		(_aids[key] as CheckButton).set_pressed_no_signal(bool(SaveManager.setting(key, AIDS[key][1])))
	_full.set_pressed_no_signal(bool(SaveManager.setting("fullscreen", false)))
	for bus: String in _sliders:
		(_sliders[bus] as HSlider).set_value_no_signal(AudioManager.volume(bus))
	_radio.set_pressed_no_signal(bool(SaveManager.setting("radio", true)))
	_smooth.set_pressed_no_signal(bool(SaveManager.setting("metalfx", false)))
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
