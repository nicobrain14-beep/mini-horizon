class_name MenuTheme
extends RefCounted
## Look of the main menu: dark panels, slanted buttons, condensed italic titles (Barlow
## Condensed, OFL) and the rarity colours. Helpers build the styled controls.

const BG: Color = Color("#0b0d12")
const PANEL: Color = Color(0.07, 0.08, 0.11, 0.86)
const PANEL_LIGHT: Color = Color(0.12, 0.13, 0.17, 0.92)
const LINE: Color = Color(1, 1, 1, 0.08)
const TEXT: Color = Color("#eef1f6")
const TEXT_DIM: Color = Color("#8d94a3")
const ACCENT: Color = Color("#ff5a1f")        # festival orange
const ACCENT_2: Color = Color("#ffc23d")
const GOOD: Color = Color("#3ddc84")

const FONT_TITLE: FontFile = preload("res://assets/fonts/BarlowCondensed-ExtraBoldItalic.ttf")
const FONT_BOLD: FontFile = preload("res://assets/fonts/BarlowCondensed-BoldItalic.ttf")
const FONT_SEMI: FontFile = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const FONT_BODY: FontFile = preload("res://assets/fonts/BarlowCondensed-Medium.ttf")

static var _theme: Theme


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = FONT_BODY
	t.default_font_size = 24
	t.set_color("font_color", "Label", TEXT)
	# buttons: slanted dark plates, orange when hovered or pressed
	t.set_stylebox("normal", "Button", box(Color(0.13, 0.14, 0.19, 0.95), 4, 0.18))
	t.set_stylebox("hover", "Button", box(Color(0.2, 0.21, 0.27, 0.98), 4, 0.18, ACCENT, 0, 0, 0, 3))
	t.set_stylebox("pressed", "Button", box(ACCENT.darkened(0.1), 4, 0.18))
	t.set_stylebox("disabled", "Button", box(Color(0.1, 0.1, 0.13, 0.7), 4, 0.18))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 4, 0.18, ACCENT_2, 2, 2, 2, 2))
	t.set_font("font", "Button", FONT_BOLD)
	t.set_font_size("font_size", "Button", 28)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_DIM.darkened(0.3))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 6))
	t.set_stylebox("panel", "Panel", box(PANEL, 6))
	# scroll bars: thin
	var grab := box(Color(1, 1, 1, 0.25), 3)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(1, 1, 1, 0.4), 3))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(ACCENT, 3))
	t.set_stylebox("scroll", "VScrollBar", box(Color(1, 1, 1, 0.05), 3))
	# option buttons and check boxes in the settings
	t.set_font("font", "OptionButton", FONT_SEMI)
	t.set_font("font", "CheckButton", FONT_SEMI)
	t.set_font_size("font_size", "CheckButton", 26)
	t.set_font("font", "PopupMenu", FONT_SEMI)
	t.set_font_size("font_size", "PopupMenu", 24)
	t.set_stylebox("panel", "PopupMenu", box(PANEL_LIGHT, 4))
	t.set_stylebox("panel", "TooltipPanel", box(PANEL_LIGHT, 4))
	_theme = t
	return t


## A flat box with rounded corners, an optional slant (skew) and an optional border.
static func box(color: Color, radius: int = 6, skew: float = 0.0, border: Color = Color(0, 0, 0, 0),
		bl: int = 0, bt: int = 0, br: int = 0, bb: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.skew = Vector2(skew, 0.0)
	s.border_color = border
	s.border_width_left = bl
	s.border_width_top = bt
	s.border_width_right = br
	s.border_width_bottom = bb
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	s.anti_aliasing = true
	return s


static func label(text: String, size: int = 24, font: FontFile = null, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_font_override("font", font if font else FONT_BODY)
	l.add_theme_color_override("font_color", color)
	return l


static func title(text: String, size: int = 48, color: Color = TEXT) -> Label:
	var l := label(text, size, FONT_TITLE, color)
	l.add_theme_constant_override("outline_size", 0)
	return l


static func button(text: String, size: int = 28, accent: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if accent:
		b.add_theme_stylebox_override("normal", box(ACCENT, 4, 0.18))
		b.add_theme_stylebox_override("hover", box(ACCENT.lightened(0.12), 4, 0.18, Color.WHITE, 0, 0, 0, 3))
		b.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.15), 4, 0.18))
		b.add_theme_stylebox_override("disabled", box(Color(0.25, 0.2, 0.18, 0.8), 4, 0.18))
	return b


static func rarity_color(rarity: String) -> Color:
	return CarCatalog.RARITY_COLORS.get(rarity, TEXT_DIM)


static func format_credits(n: int) -> String:
	var s: String = str(absi(n))
	var out: String = ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Space that grows (for HBox/VBox layouts).
static func spacer(expand_h: bool = true, expand_v: bool = false) -> Control:
	var c := Control.new()
	if expand_h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c
