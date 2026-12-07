class_name SkinSwatch
extends Control
## A small picture of a skin for the shop: its colours with a sketch of the livery pattern and
## a hint of its finish (shine for gloss, flat for matte, a second-colour sheen for pearl).

var skin: Dictionary = {}:
	set(v):
		skin = v
		queue_redraw()

const CAR_COLOR: Color = Color("#c8ccd4")     # "the car's own colour" shown as silver


func _draw() -> void:
	if skin.is_empty():
		return
	var r := Rect2(Vector2.ZERO, size)
	var c1: Color = CAR_COLOR if String(skin["color"]).is_empty() else Color(skin["color"])
	var c2 := Color(skin["color2"])
	draw_rect(r, c1)
	var w: float = size.x
	var h: float = size.y
	match int(skin["pattern"]):
		CarSkins.Pattern.STRIPES:
			draw_rect(Rect2(w * 0.32, 0, w * 0.1, h), c2)
			draw_rect(Rect2(w * 0.58, 0, w * 0.1, h), c2)
		CarSkins.Pattern.TWO_TONE:
			draw_rect(Rect2(0, 0, w, h * 0.4), c2)
		CarSkins.Pattern.SIDE_STRIPE:
			draw_rect(Rect2(0, h * 0.5, w, h * 0.1), c2)
		CarSkins.Pattern.FADE:
			for i: int in 24:
				var t: float = float(i) / 23.0
				draw_rect(Rect2(w * t, 0, w / 23.0 + 1.0, h), c1.lerp(c2, smoothstep(0.2, 0.85, t)))
		CarSkins.Pattern.CARBON_HOOD:
			draw_rect(Rect2(0, 0, w * 0.4, h), Color(0.04, 0.04, 0.05))
			for i: int in 12:
				draw_line(Vector2(0, i * h / 12.0), Vector2(w * 0.4, i * h / 12.0 + 6.0), Color(1, 1, 1, 0.06), 2.0)
		CarSkins.Pattern.FLAMES:
			var pts := PackedVector2Array([Vector2(0, 0)])
			for i: int in 7:
				var y: float = h * (float(i) + 0.5) / 7.0
				pts.append(Vector2(w * (0.35 + 0.3 * float((i * 37) % 5) / 4.0), y))
				pts.append(Vector2(w * 0.18, h * float(i + 1) / 7.0))
			pts.append(Vector2(0, h))
			draw_colored_polygon(pts, c2)
		CarSkins.Pattern.CAMO:
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			for i: int in 9:
				draw_circle(Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(8.0, 18.0), c2)
		CarSkins.Pattern.CHECKER:
			var cs: float = h / 6.0
			for y: int in 2:
				for x: int in int(w / cs) + 1:
					if (x + y) % 2 == 0:
						draw_rect(Rect2(x * cs, h * 0.4 + y * cs, cs, cs), c2)
	match skin["finish"]:
		"mate":
			pass
		"perla":
			draw_rect(Rect2(w * 0.55, 0, w * 0.45, h), Color(c2, 0.35))
			draw_line(Vector2(0, h * 0.15), Vector2(w, h * 0.05), Color(1, 1, 1, 0.35), 4.0)
		"cromo":
			draw_rect(Rect2(0, 0, w, h * 0.45), Color(1, 1, 1, 0.22))
			draw_line(Vector2(0, h * 0.5), Vector2(w, h * 0.3), Color(1, 1, 1, 0.6), 3.0)
		_:
			draw_line(Vector2(0, h * 0.18), Vector2(w, h * 0.06), Color(1, 1, 1, 0.3), 3.0)
