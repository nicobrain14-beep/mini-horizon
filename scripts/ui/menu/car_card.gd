class_name CarCard
extends Button
## A car's card in the menus: its picture on a glow of its rarity colour, its name and rarity.
## A car the player does not have shows as a dark silhouette with "???".

signal picked(car_id: String)

enum State { OWNED, LOCKED, SECRET }

@export var card_size: Vector2 = Vector2(232, 176)

var car_id: String = ""
var state: State = State.OWNED
var _sel: bool = false
var _color: Color = Color.WHITE
var _glow: TextureRect
var _pic: TextureRect
var _name: Label
var _sub: Label
var _badge: Label


func _init() -> void:
	custom_minimum_size = card_size
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	_glow = TextureRect.new()
	_glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_glow)
	_pic = TextureRect.new()
	_pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pic.offset_bottom = -42
	_pic.offset_top = 6
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pic)
	_name = MenuTheme.label("", 22, MenuTheme.FONT_BOLD)
	_name.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_name.offset_top = -46
	_name.offset_bottom = -20
	_name.offset_left = 12
	_name.offset_right = -8
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name)
	_sub = MenuTheme.label("", 16, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	_sub.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_sub.offset_top = -24
	_sub.offset_bottom = -4
	_sub.offset_left = 12
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sub)
	_badge = MenuTheme.label("", 16, MenuTheme.FONT_BOLD, Color.BLACK)
	_badge.position = Vector2(10, 8)
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_badge)
	pressed.connect(func() -> void: picked.emit(car_id))


func setup(c: Dictionary, s: State, badge: String = "") -> void:
	car_id = c.get("id", "")
	state = s
	_color = MenuTheme.rarity_color(c.get("rarity", "common"))
	var tex: Texture2D = CarCatalog.thumbnail(car_id)
	_pic.texture = tex
	_glow.texture = _glow_texture(_color)
	match s:
		State.OWNED:
			_name.text = CarCatalog.display_name(c)
			_sub.text = "%s · %s" % [CarCatalog.RARITY_NAMES.get(c["rarity"], ""), CarCatalog.stats(c)["class"]]
			_pic.modulate = Color.WHITE
		State.LOCKED:
			_name.text = "???"
			_sub.text = CarCatalog.RARITY_NAMES.get(c["rarity"], "")
			_pic.modulate = Color(0.0, 0.0, 0.0, 0.85)
		State.SECRET:
			_name.text = "???"
			_sub.text = "Secreto: descúbrelo en el mundo"
			_pic.modulate = Color(0.0, 0.0, 0.0, 0.9)
	_sub.add_theme_color_override("font_color", _color.lerp(MenuTheme.TEXT_DIM, 0.25))
	set_badge(badge)
	_restyle()


func set_badge(text: String) -> void:
	_badge.text = text
	_badge.visible = not text.is_empty()
	var bs := MenuTheme.box(MenuTheme.ACCENT_2, 3)
	bs.content_margin_left = 6
	bs.content_margin_right = 6
	bs.content_margin_top = 0
	bs.content_margin_bottom = 0
	_badge.add_theme_stylebox_override("normal", bs)


func set_selected(on: bool) -> void:
	_sel = on
	_restyle()


func _restyle() -> void:
	var base := Color(0.1, 0.11, 0.15, 0.95)
	var normal := MenuTheme.box(base, 6, 0.0, _color, 0, 0, 0, 5)
	var hover := MenuTheme.box(base.lightened(0.06), 6, 0.0, _color, 2, 2, 2, 5)
	if _sel:
		normal = MenuTheme.box(base.lightened(0.05), 6, 0.0, MenuTheme.ACCENT_2, 3, 3, 3, 5)
		hover = normal
	for k: String in ["normal", "focus", "disabled"]:
		add_theme_stylebox_override(k, normal if k != "focus" else MenuTheme.box(Color(0, 0, 0, 0), 6, 0.0, MenuTheme.ACCENT_2, 2, 2, 2, 2))
	add_theme_stylebox_override("hover", hover)
	add_theme_stylebox_override("pressed", hover)


static var _glows: Dictionary = {}


static func _glow_texture(c: Color) -> Texture2D:
	var key: String = c.to_html()
	if _glows.has(key):
		return _glows[key]
	var g := Gradient.new()
	g.set_color(0, Color(c, 0.42))
	g.set_color(1, Color(c, 0.0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.75)
	t.fill_to = Vector2(1.05, 0.0)
	t.width = 128
	t.height = 96
	_glows[key] = t
	return t
