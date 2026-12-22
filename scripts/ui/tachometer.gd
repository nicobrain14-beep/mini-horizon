class_name Tachometer
extends Control
## The dial of the driving HUD: a rev ring with its numbers and red zone around a big slanted speed, the gear in a
## badge that pops on every change. Drawn by hand (no pictures), so it stays sharp at any size.

@export var radius: float = 132.0
@export var ring_width: float = 9.0
@export_range(90.0, 260.0) var start_angle: float = 128.0       ## degrees, clockwise from the right
@export_range(150.0, 320.0) var sweep: float = 236.0
@export var accent: Color = MenuTheme.ACCENT
@export var red: Color = Color(1.0, 0.16, 0.14)
@export var shift_warning: float = 250.0                        ## rpm before the automatic change when the ring turns red

var car: CarController
var _speed: float = 0.0
var _rpm: float = 0.0
var _pop: float = 0.0
var _gear: String = "1"
var _back: GradientTexture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2.ONE * radius * 2.0
	size = custom_minimum_size
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	g.colors = PackedColorArray([Color(0.01, 0.012, 0.02, 0.62), Color(0.01, 0.012, 0.02, 0.42), Color(0.01, 0.012, 0.02, 0.0)])
	_back = GradientTexture2D.new()
	_back.gradient = g
	_back.fill = GradientTexture2D.FILL_RADIAL
	_back.fill_from = Vector2(0.5, 0.5)
	_back.fill_to = Vector2(1.0, 0.5)
	_back.width = 256
	_back.height = 256


func set_gear(g: int) -> void:
	_gear = "R" if g == -1 else ("N" if g == 0 else str(g))
	_pop = 1.0


func _process(delta: float) -> void:
	if car == null:
		return
	_speed = lerpf(_speed, car.speed_kmh(), 1.0 - exp(-12.0 * delta))
	_rpm = lerpf(_rpm, car.rpm, 1.0 - exp(-22.0 * delta))
	_pop = move_toward(_pop, 0.0, delta * 5.0)
	queue_redraw()


func _draw() -> void:
	if car == null:
		return
	var c := size * 0.5
	var top := ceilf(car.redline_rpm / 1000.0 + 0.2) * 1000.0
	var a0 := deg_to_rad(start_angle)
	var span := deg_to_rad(sweep)
	var at := func(r: float) -> float: return a0 + span * clampf(r / top, 0.0, 1.0)
	var hot := car.rpm > car.shift_up_rpm - shift_warning
	draw_texture_rect(_back, Rect2(c - Vector2.ONE * radius * 1.28, Vector2.ONE * radius * 2.56), false)
	# the ring: empty, its red zone, then the revs
	draw_arc(c, radius, a0, a0 + span, 72, Color(1, 1, 1, 0.2), ring_width, true)
	draw_arc(c, radius, at.call(car.shift_up_rpm), a0 + span, 20, Color(red, 0.75), ring_width, true)
	var now: float = at.call(_rpm)
	if now > a0 + 0.01:
		draw_arc(c, radius, a0, now, 72, red if hot else Color(1, 1, 1, 0.95), ring_width, true)
	# numbers and marks inside it
	var font := MenuTheme.FONT_BOLD
	var thousands := int(top / 1000.0)
	for k in thousands * 2 + 1:
		var a: float = at.call(k * 500.0)
		var d := Vector2(cos(a), sin(a))
		var whole := k % 2 == 0
		var in_red := k * 500.0 >= car.shift_up_rpm - 1.0
		var col := Color(red, 0.95) if in_red else Color(1, 1, 1, 0.85 if whole else 0.4)
		draw_line(c + d * (radius - ring_width * 0.5 - 3.0), c + d * (radius - ring_width * 0.5 - (13.0 if whole else 8.0)), col, 2.5 if whole else 1.5, true)
		if whole:
			var t := str(k / 2)
			var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 19)
			draw_string(font, c + d * (radius - 31.0) + Vector2(-w.x * 0.5, 7.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, col)
	# the needle: a bright blade at the end of the revs
	var n := Vector2(cos(now), sin(now))
	draw_line(c + n * (radius - 40.0), c + n * (radius + ring_width * 0.5 + 3.0), red if hot else accent, 4.0, true)
	# speed
	var title := MenuTheme.FONT_TITLE
	var s := str(int(roundf(_speed)))
	var sw := title.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 92)
	var base := c + Vector2(-sw.x * 0.5 - 4.0, 34.0)
	draw_string_outline(title, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 92, 8, Color(0, 0, 0, 0.35))
	draw_string(title, base, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 92, Color.WHITE)
	var uw := font.get_string_size("KM/H", HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
	draw_string(font, c + Vector2(-uw.x * 0.5, 62.0), "KM/H", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1, 1, 1, 0.75))
	# the gear, in a slanted badge in the ring's opening
	var gs := 1.0 + 0.28 * _pop * _pop
	var gc := c + Vector2(0.0, 104.0)
	var half := Vector2(27.0, 23.0) * gs
	var lean := 7.0 * gs
	var badge := PackedVector2Array([gc + Vector2(-half.x + lean, -half.y), gc + Vector2(half.x + lean, -half.y), gc + Vector2(half.x - lean, half.y), gc + Vector2(-half.x - lean, half.y)])
	draw_colored_polygon(badge, red if hot else accent)
	var fs := int(38.0 * gs)
	var gw := title.get_string_size(_gear, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(title, gc + Vector2(-gw.x * 0.5 - 1.0, fs * 0.36), _gear, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
