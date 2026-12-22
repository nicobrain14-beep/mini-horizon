class_name GameFeed
extends CanvasLayer
## Notifications while playing:
## - post(): a card on the left side that slides in and fades after a while ("NUEVO EVENTO DESCUBIERTO ·
##   Radar de Velocidad"), with a stripe in the colour of what it is about; a few stack up;
## - banner(): a big title in the middle (a new Fama level, a secret car) with a short chime.
## It shows new Fama levels by itself (SaveManager.level_up); other systems call post()/banner().

@export var card_seconds: float = 4.5
@export var max_cards: int = 4
@export var top: float = 300.0
@export var chime_volume_db: float = -10.0

var _cards: VBoxContainer
var _big: Label
var _sub: Label
var _stars: StarRow
var _banner_box: VBoxContainer
var _banner_tw: Tween
var _chime: AudioStreamPlayer


func _ready() -> void:
	layer = 16
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_cards = VBoxContainer.new()
	_cards.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_cards.offset_left = 40
	_cards.offset_top = top
	_cards.add_theme_constant_override("separation", 8)
	_cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_cards)
	_banner_box = VBoxContainer.new()
	_banner_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_banner_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner_box.offset_left = -700
	_banner_box.offset_right = 700
	_banner_box.offset_top = -170
	_banner_box.offset_bottom = -20
	_banner_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box.modulate.a = 0.0
	root.add_child(_banner_box)
	_big = RaceHud._outline(MenuTheme.title("", 96, MenuTheme.ACCENT_2), 10)
	_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_box.add_child(_big)
	_sub = RaceHud._outline(MenuTheme.label("", 34, MenuTheme.FONT_BOLD), 6)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_box.add_child(_sub)
	_stars = StarRow.new(3, 0, 44.0)
	_stars.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_box.add_child(_stars)
	_chime = AudioStreamPlayer.new()
	_chime.stream = MenuSounds._tone([659.25, 783.99, 987.77, 1318.5], 0.9, 0.4)
	_chime.volume_db = chime_volume_db
	_chime.bus = &"Interfaz"
	add_child(_chime)
	SaveManager.level_up.connect(func(level: int, spins: int) -> void:
		banner("¡NIVEL %d!" % level, "+%d giro%s gratis" % [spins, "" if spins == 1 else "s"], MenuTheme.ACCENT_2))


## A card on the left: a small line on top (what kind of news) and the main text.
func post(kicker: String, text: String, color: Color = MenuTheme.ACCENT_2) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MenuTheme.box(Color(0.04, 0.045, 0.06, 0.8), 6, 0.0, color, 6, 0, 0, 0))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -4)
	panel.add_child(box)
	box.add_child(MenuTheme.label(kicker, 18, MenuTheme.FONT_SEMI, color))
	box.add_child(MenuTheme.label(text, 28, MenuTheme.FONT_BOLD))
	_cards.add_child(panel)
	while _cards.get_child_count() > max_cards:
		var old := _cards.get_child(0)
		_cards.remove_child(old)
		old.queue_free()
	panel.modulate.a = 0.0
	var tw := panel.create_tween()
	tw.tween_property(panel, "modulate:a", 1.0, 0.25)
	tw.tween_interval(card_seconds)
	tw.tween_property(panel, "modulate:a", 0.0, 0.5)
	tw.tween_callback(panel.queue_free)


## A big title in the middle of the screen with a chime (and the stars earned, 0-3, when stars >= 0).
func banner(text: String, sub: String = "", color: Color = MenuTheme.ACCENT_2, seconds: float = 2.6, stars: int = -1) -> void:
	_big.text = text
	_big.add_theme_color_override("font_color", color)
	_sub.text = sub
	_stars.visible = stars >= 0
	_stars.filled = maxi(stars, 0)
	if _banner_tw:
		_banner_tw.kill()
	_banner_box.modulate.a = 1.0
	_banner_box.pivot_offset = _banner_box.size * 0.5
	_banner_box.scale = Vector2(1.25, 1.25)
	_banner_tw = create_tween()
	_banner_tw.tween_property(_banner_box, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tw.tween_interval(seconds)
	_banner_tw.tween_property(_banner_box, "modulate:a", 0.0, 0.5)
	_chime.play()
