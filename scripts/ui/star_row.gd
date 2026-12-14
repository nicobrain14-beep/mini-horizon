class_name StarRow
extends Control
## A row of stars (the challenge ratings), drawn as shapes: the game's font has no star sign.
## `filled` of `count` stars are gold, the rest dark with a gold outline.

@export var count: int = 3:
	set(v):
		count = v
		_resize()
@export var filled: int = 0:
	set(v):
		filled = v
		queue_redraw()
@export var star_size: float = 30.0:
	set(v):
		star_size = v
		_resize()
@export var gap: float = 8.0
@export var gold: Color = Color("#ffc23d")
@export var empty: Color = Color(0.08, 0.08, 0.1, 0.75)


func _init(p_count: int = 3, p_filled: int = 0, p_size: float = 30.0) -> void:
	count = p_count
	filled = p_filled
	star_size = p_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _resize() -> void:
	custom_minimum_size = Vector2(count * star_size + (count - 1) * gap, star_size)
	queue_redraw()


func _draw() -> void:
	var r := star_size * 0.5
	var x0 := (size.x - custom_minimum_size.x) * 0.5
	for i in count:
		var c := Vector2(x0 + r + i * (star_size + gap), size.y * 0.5)
		var pts := PackedVector2Array()
		for k in 10:
			var a := -PI * 0.5 + k * PI / 5.0
			pts.append(c + Vector2(cos(a), sin(a)) * (r if k % 2 == 0 else r * 0.45))
		draw_colored_polygon(pts, gold if i < filled else empty)
		pts.append(pts[0])
		draw_polyline(pts, Color(0, 0, 0, 0.6) if i < filled else gold, 2.0, true)
