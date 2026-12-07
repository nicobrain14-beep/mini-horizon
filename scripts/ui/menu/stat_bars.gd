class_name StatBars
extends VBoxContainer
## The car's numbers in the menus: class badge and rating, then bars for speed, acceleration,
## handling and brakes (0..10), plus power, weight, drive and top speed in small text.

const ROWS: Array = [["velocidad", "Velocidad"], ["aceleracion", "Aceleración"], ["manejo", "Manejo"], ["frenos", "Frenos"]]

var _class_lbl: Label
var _rating_lbl: Label
var _bars: Dictionary = {}
var _vals: Dictionary = {}
var _specs: Label


func _init() -> void:
	add_theme_constant_override("separation", 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_class_lbl = MenuTheme.label("B", 26, MenuTheme.FONT_TITLE, Color.BLACK)
	_class_lbl.custom_minimum_size = Vector2(52, 0)
	_class_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(_class_lbl)
	_rating_lbl = MenuTheme.label("500", 26, MenuTheme.FONT_TITLE)
	head.add_child(_rating_lbl)
	add_child(head)
	for r: Array in ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var name_l := MenuTheme.label(r[1], 20, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
		name_l.custom_minimum_size = Vector2(118, 0)
		row.add_child(name_l)
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 10.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(220, 12)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg := MenuTheme.box(Color(1, 1, 1, 0.08), 2)
		bg.content_margin_top = 0
		bg.content_margin_bottom = 0
		bar.add_theme_stylebox_override("background", bg)
		var fg := MenuTheme.box(MenuTheme.ACCENT, 2)
		fg.content_margin_top = 0
		fg.content_margin_bottom = 0
		bar.add_theme_stylebox_override("fill", fg)
		row.add_child(bar)
		var val := MenuTheme.label("0.0", 20, MenuTheme.FONT_BOLD)
		val.custom_minimum_size = Vector2(40, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val)
		_bars[r[0]] = bar
		_vals[r[0]] = val
		add_child(row)
	_specs = MenuTheme.label("", 19, MenuTheme.FONT_SEMI, MenuTheme.TEXT_DIM)
	add_child(_specs)


func show_car(c: Dictionary) -> void:
	var s: Dictionary = CarCatalog.stats(c)
	_class_lbl.text = s["class"]
	var cs := MenuTheme.box(_class_color(s["class"]), 3, 0.18)
	cs.content_margin_top = 0
	cs.content_margin_bottom = 0
	_class_lbl.add_theme_stylebox_override("normal", cs)
	_rating_lbl.text = str(s["rating"])
	for k: String in _bars:
		var bar: ProgressBar = _bars[k]
		create_tween().tween_property(bar, "value", float(s[k]), 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		(_vals[k] as Label).text = "%.1f" % float(s[k])
	_specs.text = "%d hp · %d kg · %s · %d km/h · %s" % [int(c["hp"]), int(c["mass"]), c["drive"], int(c["top_kmh"]),
		CarCatalog.BODY_NAMES.get(c["body"], c["body"])]


static func _class_color(cls: String) -> Color:
	match cls:
		"D": return Color("#5fd3f3")
		"C": return Color("#f5d142")
		"B": return Color("#ff9a3c")
		"A": return Color("#ff4f4f")
		"S1": return Color("#b56cff")
		"S2": return Color("#3d8bfd")
	return Color("#3ddc84")
