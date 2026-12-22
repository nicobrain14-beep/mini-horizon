class_name WorldHud
extends CanvasLayer
## Small things in the corner over the minimap: the clock with the weather, and the song on the radio.

@export var day_path: NodePath
@export var weather_path: NodePath
@export var song_seconds: float = 5.0

var _clock: Label
var _song: PanelContainer
var _song_title: Label
var _song_artist: Label
var _tw: Tween
var _day: DayNight
var _weather: Weather


func _ready() -> void:
	layer = 6
	_day = get_node(day_path) as DayNight
	_weather = get_node(weather_path) as Weather
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_clock = MenuTheme.label("", 24, MenuTheme.FONT_SEMI)
	_clock.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_clock.add_theme_constant_override("outline_size", 6)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_clock.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_clock.offset_right = -40.0
	_clock.offset_top = 26.0
	root.add_child(_clock)
	_song = PanelContainer.new()
	_song.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.04, 0.045, 0.06, 0.78), 6, 0.0, MenuTheme.ACCENT, 0, 0, 5, 0))
	_song.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_song.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_song.offset_right = -40.0
	_song.offset_top = 66.0
	_song.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_song.modulate.a = 0.0
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -2)
	_song_title = MenuTheme.label("", 22, MenuTheme.FONT_SEMI)
	_song_artist = MenuTheme.label("", 17, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	col.add_child(_song_title)
	col.add_child(_song_artist)
	_song.add_child(col)
	root.add_child(_song)
	_day.hour_changed.connect(func(_h: float) -> void: _update())
	_weather.changed.connect(func(_k: String, _t: String) -> void: _update())
	AudioManager.track_changed.connect(_on_track)
	_update()


func _update() -> void:
	_clock.text = "%s  ·  %s" % [_day.clock_text(), _weather.text()]


func _on_track(title: String, artist: String) -> void:
	_song_title.text = "Radio apagada" if title == "" else title
	_song_artist.text = "N: siguiente canción" if title == "" else artist
	if _tw:
		_tw.kill()
	_tw = create_tween()
	_tw.tween_property(_song, "modulate:a", 1.0, 0.25)
	_tw.tween_interval(song_seconds)
	_tw.tween_property(_song, "modulate:a", 0.0, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"radio_next"):
		AudioManager.radio_button()
	elif event.is_action_pressed(&"radio_toggle"):
		AudioManager.toggle_radio()
