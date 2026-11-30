class_name MapCanvas
extends Control
## The map itself: the atlas texture, zone names, event blips, the GPS route, the waypoint and the
## player arrow. Wheel / Q E / gamepad triggers zoom towards the cursor, dragging / WASD / right stick
## pan. Clicking a blip selects it, double-clicking sets the route to it, right-click marks any point.
## Names are drawn here (not baked in the texture), so they stay sharp and appear by zoom level.

signal event_clicked(id: String)
signal event_activated(id: String)
signal point_marked(world: Vector2)
signal cursor_moved(world: Vector2)

const ATLAS_PATH: String = "res://assets/world/map/atlas_4096.jpg"

@export_group("View")
@export var fit_fraction: float = 0.96            ## at the widest zoom the whole state fills this much of the height
@export var max_zoom: float = 1.4                 ## screen pixels per metre at the closest zoom
@export var zoom_step: float = 1.3
@export var smoothing: float = 12.0
@export var pan_speed: float = 900.0              ## screen pixels per second with keys or stick
@export var colonia_zoom: float = 0.32            ## colonias get their names from this zoom on
@export_group("Look")
@export var sea_color: Color = Color(0.5, 0.77, 0.9)
@export var route_color: Color = Color(0.74, 0.3, 1.0)
@export var blip_radius: float = 10.0
@export var region_color: Color = Color(0.13, 0.33, 0.18)
@export var city_color: Color = Color(0.14, 0.15, 0.17)
@export var colonia_color: Color = Color(0.28, 0.3, 0.32)

var hidden_types: Dictionary = {}                 ## event type -> true while filtered out
var right_inset: float = 0.0                      ## pixels covered by the side panel; the view centres in the rest

var _texture: Texture2D
var _zoom: float = 0.1
var _target_zoom: float = 0.1
var _center: Vector2 = Vector2.ZERO               # world point in the middle of the visible map
var _target_center: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _drag_distance: float = 0.0
var _hover: String = ""
var _time: float = 0.0
var _font: Font
var _bold: FontVariation


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_texture = load(ATLAS_PATH) as Texture2D
	_font = ThemeDB.fallback_font
	_bold = FontVariation.new()
	_bold.base_font = _font
	_bold.variation_embolden = 0.9
	MapData.waypoint_changed.connect(queue_redraw)
	MapData.selection_changed.connect(func(_id: String) -> void: queue_redraw())
	resized.connect(_clamp_view)


func current_zoom() -> float:
	return _zoom


func target_zoom() -> float:
	return _target_zoom


func min_zoom() -> float:
	return maxf(size.y, 1.0) * fit_fraction / MapData.WORLD_SIZE


func view_center() -> Vector2:
	return Vector2((size.x - right_inset) * 0.5, size.y * 0.5)


func world_to_screen(w: Vector2) -> Vector2:
	return (w - _center) * _zoom + view_center()


func screen_to_world(s: Vector2) -> Vector2:
	return (s - view_center()) / _zoom + _center


## Moves the view to a world point; zoom < 0 keeps the current zoom. Instant snaps without easing.
func focus_on(world: Vector2, zoom: float = -1.0, instant: bool = false) -> void:
	_target_center = world
	if zoom > 0.0:
		_target_zoom = clampf(zoom, min_zoom(), max_zoom)
	if instant:
		_center = _target_center
		_zoom = _target_zoom
	_clamp_view()


func show_whole_map(instant: bool = false) -> void:
	focus_on(Vector2.ZERO, min_zoom(), instant)


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var anchor := screen_to_world(screen_pos)
	_target_zoom = clampf(_target_zoom * factor, min_zoom(), max_zoom)
	# keep the world point under the cursor where it is
	_target_center = anchor - (screen_pos - view_center()) / _target_zoom
	_clamp_view()


func _clamp_view() -> void:
	var half := MapData.WORLD_SIZE * 0.5
	_target_center = _target_center.clamp(Vector2(-half, -half), Vector2(half, half))
	_target_zoom = clampf(_target_zoom, min_zoom(), max_zoom)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_time += delta
	var pan := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A): pan.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D): pan.x += 1.0
	if Input.is_physical_key_pressed(KEY_W): pan.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S): pan.y += 1.0
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.2:
		pan += stick
	if pan != Vector2.ZERO:
		_target_center += pan.limit_length(1.0) * pan_speed * delta / _zoom
		_clamp_view()
	var zoom_in := Input.is_physical_key_pressed(KEY_E) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) > 0.3
	var zoom_out := Input.is_physical_key_pressed(KEY_Q) or Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT) > 0.3
	if zoom_in != zoom_out:
		_target_zoom = clampf(_target_zoom * pow(2.2, delta if zoom_in else -delta), min_zoom(), max_zoom)
	var k := 1.0 - exp(-smoothing * delta)
	_zoom = lerpf(_zoom, _target_zoom, k)
	_center = _center.lerp(_target_center, k)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null:
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(mb.position, zoom_step)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(mb.position, 1.0 / zoom_step)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_distance = 0.0
				if mb.double_click and _hover != "":
					event_activated.emit(_hover)
			else:
				_dragging = false
				if _drag_distance < 6.0 and _hover != "":
					event_clicked.emit(_hover)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			point_marked.emit(screen_to_world(mb.position))
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null:
		if _dragging:
			_drag_distance += mm.relative.length()
			_target_center -= mm.relative / _zoom
			_clamp_view()
			_center = _target_center
		_hover = _event_under(mm.position)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover != "" else Control.CURSOR_ARROW
		cursor_moved.emit(screen_to_world(mm.position))


func _event_under(pos: Vector2) -> String:
	var best := ""
	var best_d := blip_radius + 6.0
	for e in MapData.events:
		if hidden_types.has(e["type"]):
			continue
		var d := world_to_screen(MapData.event_position(e)).distance_to(pos)
		if d < best_d:
			best_d = d
			best = e["id"]
	return best


func hovered_event() -> String:
	return _hover


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), sea_color)
	var half := MapData.WORLD_SIZE * 0.5
	if _texture != null:
		var tl := world_to_screen(Vector2(-half, -half))
		draw_texture_rect(_texture, Rect2(tl, world_to_screen(Vector2(half, half)) - tl), false)
	_draw_names()
	_draw_route()
	for e in MapData.events:
		if hidden_types.has(e["type"]):
			continue
		var p := world_to_screen(MapData.event_position(e))
		if p.x < -30.0 or p.y < -30.0 or p.x > size.x - right_inset + 20.0 or p.y > size.y + 30.0:
			continue
		var r := blip_radius
		var focus: bool = e["id"] == MapData.selected_event or e["id"] == _hover
		if focus:
			r *= 1.35
			var pulse := fmod(_time * 1.2, 1.0)
			draw_arc(p, r + 4.0 + pulse * 14.0, 0.0, TAU, 40, Color(1, 1, 1, 0.8 * (1.0 - pulse)), 2.0, true)
		draw_blip(self, p, e["type"], e.get("status", "available"), str(e.get("letter", "")), r, _bold)
	if MapData.has_waypoint:
		_draw_pin(world_to_screen(MapData.waypoint))
	_draw_player(world_to_screen(MapData.player_position))


func _draw_names() -> void:
	for z in MapData.zones:
		var kind: String = z["kind"]
		var text: String = z["name"]
		var font: Font = _bold
		var fs := 15
		var col := region_color
		var outline := 5
		match kind:
			"ciudad":
				text = text.to_upper()
				fs = 26 if _zoom < 0.3 else 30
				col = city_color
				outline = 7
			"region", "pueblo":
				fs = 14 if _zoom < 0.2 else 16
			"colonia":
				if _zoom < colonia_zoom:
					continue
				font = _font
				fs = 13
				col = colonia_color
				outline = 4
		var p := world_to_screen(Vector2(z["x"], z["z"]))
		if kind == "ciudad":
			p.y -= 34.0
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if p.x + w * 0.5 > size.x - right_inset + 16.0:
			continue                                  # names never sit under the side panel
		var at := p - Vector2(w * 0.5, -fs * 0.35)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, Color(0.98, 0.98, 0.95, 0.9))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _draw_route() -> void:
	if MapData.route.size() < 2:
		return
	var pts := PackedVector2Array()
	var last := Vector2(-1e9, -1e9)
	for w in MapData.route:
		var s := world_to_screen(w)
		if s.distance_squared_to(last) > 4.0:
			pts.append(s)
			last = s
	pts.append(world_to_screen(MapData.route[MapData.route.size() - 1]))
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(0.1, 0.02, 0.18, 0.55), 8.0, true)
	draw_polyline(pts, route_color, 5.0, true)


func _draw_pin(p: Vector2) -> void:
	var top := p - Vector2(0, 26)
	draw_colored_polygon(PackedVector2Array([p, top + Vector2(-9, 4), top + Vector2(9, 4)]), Color(0.1, 0.02, 0.18))
	draw_circle(top, 11.0, Color(0.1, 0.02, 0.18))
	draw_circle(top, 8.5, route_color)
	draw_circle(top, 3.5, Color.WHITE)


func _draw_player(p: Vector2) -> void:
	var f := Vector2(sin(MapData.player_heading), -cos(MapData.player_heading))
	var r := Vector2(-f.y, f.x)
	var tri := PackedVector2Array([p + f * 15.0, p - f * 9.0 + r * 10.0, p - f * 4.0, p - f * 9.0 - r * 10.0])
	var shadow := PackedVector2Array()
	for q in tri:
		shadow.append(q + (q - p).normalized() * 2.5)
	draw_colored_polygon(shadow, Color(0.05, 0.05, 0.08))
	draw_colored_polygon(tri, Color.WHITE)


## Draws one event blip on any CanvasItem (the map and the list icons use the same shapes).
static func draw_blip(ci: CanvasItem, c: Vector2, type: String, status: String, letter: String, r: float, font: Font) -> void:
	var info: Dictionary = MapData.TYPES.get(type, MapData.TYPES["asfalto"])
	var col: Color = info["color"]
	if status == "locked":
		col = Color(0.56, 0.58, 0.6)
	var dark := Color(0.06, 0.07, 0.09)
	match str(info["shape"]):
		"circle":
			ci.draw_circle(c, r + 2.0, dark)
			ci.draw_circle(c, r, col)
			ci.draw_circle(c, r * 0.36, Color(1, 1, 1, 0.9))
		"ring":
			ci.draw_circle(c, r + 3.0, dark)
			ci.draw_circle(c, r + 1.0, Color.WHITE)
			ci.draw_circle(c, r * 0.55, Color(1.0, 0.36, 0.62))
		"letter":
			ci.draw_circle(c, r + 2.0, dark)
			ci.draw_circle(c, r, col)
			if letter != "" and font != null:
				var fs := int(r * 1.3)
				var w := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				ci.draw_string(font, c + Vector2(-w * 0.5, fs * 0.36), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		_:
			var pts := _shape_points(str(info["shape"]), c, r * 1.12)
			var outer := _shape_points(str(info["shape"]), c, r * 1.12 + 2.6)
			ci.draw_colored_polygon(outer, dark)
			ci.draw_colored_polygon(pts, col)
	if status == "completed":
		var o := c + Vector2(r * 0.7, -r * 0.7)
		ci.draw_circle(o, r * 0.55, dark)
		ci.draw_polyline(PackedVector2Array([o + Vector2(-3.5, 0), o + Vector2(-1, 2.5), o + Vector2(3.5, -3)]), Color(0.4, 1.0, 0.5), 2.0, true)


static func _shape_points(shape: String, c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape:
		"triangle":
			for k in 3:
				var a := -PI * 0.5 + TAU * k / 3.0
				pts.append(c + Vector2(cos(a), sin(a)) * r * 1.15 + Vector2(0, r * 0.15))
		"diamond":
			pts = PackedVector2Array([c + Vector2(0, -r * 1.15), c + Vector2(r * 1.15, 0), c + Vector2(0, r * 1.15), c + Vector2(-r * 1.15, 0)])
		"square":
			pts = PackedVector2Array([c + Vector2(-r, -r) * 0.85, c + Vector2(r, -r) * 0.85, c + Vector2(r, r) * 0.85, c + Vector2(-r, r) * 0.85])
		"star":
			for k in 10:
				var a := -PI * 0.5 + TAU * k / 10.0
				pts.append(c + Vector2(cos(a), sin(a)) * (r * 1.25 if k % 2 == 0 else r * 0.55))
		_:
			for k in 16:
				var a := TAU * k / 16.0
				pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts
