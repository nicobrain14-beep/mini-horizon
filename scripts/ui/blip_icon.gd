class_name BlipIcon
extends Control
## A small event blip for lists and legends: the same shape and colour as on the map.

var type: String = "asfalto"
var status: String = "available"
var letter: String = ""
var radius: float = 8.0
var font: Font


func _init(p_type: String = "asfalto", p_status: String = "available", p_letter: String = "", p_radius: float = 8.0) -> void:
	type = p_type
	status = p_status
	letter = p_letter
	radius = p_radius
	custom_minimum_size = Vector2(radius * 2.0 + 10.0, radius * 2.0 + 8.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	MapCanvas.draw_blip(self, size * 0.5, type, status, letter, radius, font if font != null else ThemeDB.fallback_font)
