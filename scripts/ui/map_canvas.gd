class_name MapCanvas
extends Control
## The map itself: the atlas texture, zone names, event blips, the GPS route, the waypoint and the
## player arrow. Wheel / Q E / gamepad triggers zoom towards the cursor, dragging / WASD / right stick
## pan. Clicking a blip selects it, double-clicking sets the route to it, right-click marks any point.
## Names are drawn here (not baked in the texture), so they stay sharp and appear by zoom level.
## Zoomed in, the 8192 px map is drawn on top from 512 px tiles, loaded in the background as they come
## into view (only the visible ones stay in memory). Those tiles show real-looking streets (asphalt,
## sidewalks, painted lines), so the white map roads fade into real streets as you zoom in.

signal event_clicked(id: String)
signal event_activated(id: String)
signal point_marked(world: Vector2)
signal cursor_moved(world: Vector2)

const ATLAS_PATH: String = MapData.WORLD_DIR + "map/atlas_4096.jpg"
const HD_PATH: String = MapData.WORLD_DIR + "map/hd/%d_%d.jpg"
const HD_TILES: int = 16                           # 16 x 16 tiles of 512 px = the 8192 px map

@export_group("View")
@export var fit_fraction: float = 0.96            ## at the widest zoom the whole state fills this much of the height
@export var max_zoom: float = 1.4                 ## screen pixels per metre at the closest zoom
@export var zoom_step: float = 1.3
@export var smoothing: float = 12.0
@export var pan_speed: float = 900.0              ## screen pixels per second with keys or stick
@export var colonia_zoom: float = 0.32            ## colonias get their names from this zoom on
@export var hd_zoom: float = 0.4                  ## from this zoom on the 8192 px tiles (real-looking streets) fade in
@export var hd_fade: float = 0.6                  ## ...and are fully shown at hd_zoom * (1 + hd_fade)
@export var tile_cache: int = 64                  ## HD tiles kept in memory (about 0.75 MB each)
@export_group("Look")
@export var sea_color: Color = Color(0.11, 0.25, 0.376)
@export var route_color: Color = Color(0.72, 0.32, 1.0)          ## to a point you marked
@export var event_route_color: Color = Color(1.0, 0.8, 0.18)     ## to an event
@export var blip_radius: float = 7.0
@export var player_scale: float = 0.6
@export var region_color: Color = Color(0.82, 0.84, 0.82)
@export var city_color: Color = Color(1.0, 1.0, 1.0)
@export var colonia_color: Color = Color(0.7, 0.72, 0.74)
@export var unseen_color: Color = Color(0.17, 0.21, 0.2, 1.0)     ## roads you have not driven yet
@export var name_outline: Color = Color(0.03, 0.04, 0.05, 0.85)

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
var _tiles: Dictionary = {}                       # path -> Texture2D
var _tile_order: Array[String] = []               # oldest first, for dropping tiles out of view
var _pending: Dictionary = {}                     # path -> true while loading
var _dark: ArrayMesh                               # the roads not driven yet, darker
var _dark_seen: int = -1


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
	_poll_tiles()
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
	if _zoom >= hd_zoom:
		_draw_hd_tiles()
	_draw_unseen_roads()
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


## Roads you have not driven are drawn dark, over the map's (RoadDiscovery).
func _draw_unseen_roads() -> void:
	RoadDiscovery.load_roads()
	if _dark_seen != SaveManager.seen_roads.size():
		_dark_seen = SaveManager.seen_roads.size()
		var v := PackedVector2Array()
		for id: int in RoadDiscovery.stretches:
			if SaveManager.seen_roads.has(id):
				continue
			var s: Array = RoadDiscovery.stretches[id]
			var line: PackedVector2Array = s[0]
			var w: float = maxf(float(s[1]) + 2.0, 5.5)
			var prev := line[0]
			for k in range(1, line.size()):
				var q := line[k]
				if q.distance_to(prev) < 9.0 and k < line.size() - 1:
					continue
				var n := (q - prev).normalized().orthogonal() * w
				var e := (q - prev).normalized() * 2.0
				v.append_array(PackedVector2Array([prev - n - e, q - n + e, q + n + e, prev - n - e, q + n + e, prev + n - e]))
				prev = q
		_dark = null
		if not v.is_empty():
			_dark = ArrayMesh.new()
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = v
			_dark.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	if _dark:
		var o := world_to_screen(Vector2.ZERO)
		draw_mesh(_dark, null, Transform2D(Vector2(_zoom, 0), Vector2(0, _zoom), o), unseen_color)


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
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, name_outline)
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
	var col := event_route_color if MapData.waypoint_event != "" else route_color
	draw_polyline(pts, Color(0.0, 0.0, 0.0, 0.5), 7.0, true)
	draw_polyline(pts, col, 4.0, true)


func _draw_pin(p: Vector2) -> void:
	var col := event_route_color if MapData.waypoint_event != "" else route_color
	var top := p - Vector2(0, 18)
	draw_colored_polygon(PackedVector2Array([p, top + Vector2(-6, 3), top + Vector2(6, 3)]), Color(0.04, 0.04, 0.06))
	draw_circle(top, 8.0, Color(0.04, 0.04, 0.06))
	draw_circle(top, 6.0, col)
	draw_circle(top, 2.4, Color.WHITE)


func _draw_player(p: Vector2) -> void:
	var f := Vector2(sin(MapData.player_heading), -cos(MapData.player_heading)) * player_scale
	var r := Vector2(-f.y, f.x)
	var tri := PackedVector2Array([p + f * 15.0, p - f * 9.0 + r * 10.0, p - f * 4.0, p - f * 9.0 - r * 10.0])
	var shadow := PackedVector2Array()
	for q in tri:
		shadow.append(q + (q - p).normalized() * 2.0)
	draw_colored_polygon(shadow, Color(0.05, 0.05, 0.08))
	draw_colored_polygon(tri, Color.WHITE)


func _draw_hd_tiles() -> void:
	var tile_world := MapData.WORLD_SIZE / HD_TILES
	var half := MapData.WORLD_SIZE * 0.5
	var a := screen_to_world(Vector2.ZERO)
	var b := screen_to_world(size)
	var x0 := clampi(int(floor((a.x + half) / tile_world)), 0, HD_TILES - 1)
	var x1 := clampi(int(floor((b.x + half) / tile_world)), 0, HD_TILES - 1)
	var y0 := clampi(int(floor((a.y + half) / tile_world)), 0, HD_TILES - 1)
	var y1 := clampi(int(floor((b.y + half) / tile_world)), 0, HD_TILES - 1)
	var side := tile_world * _zoom
	var fade := Color(1, 1, 1, clampf((_zoom - hd_zoom) / (hd_zoom * hd_fade), 0.0, 1.0))   # map-style roads far, real streets near
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var tex := _tile(tx, ty)
			if tex != null:
				var tl := world_to_screen(Vector2(-half + tx * tile_world, -half + ty * tile_world))
				draw_texture_rect(tex, Rect2(tl, Vector2(side + 1.0, side + 1.0)), false, fade)   # +1 px hides seams


func _tile(tx: int, ty: int) -> Texture2D:
	var path := HD_PATH % [tx, ty]
	if _tiles.has(path):
		return _tiles[path]
	if not _pending.has(path) and ResourceLoader.exists(path):
		if ResourceLoader.load_threaded_request(path) == OK:
			_pending[path] = true
	return null


func _poll_tiles() -> void:
	for path: String in _pending.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_tiles[path] = ResourceLoader.load_threaded_get(path)
			_tile_order.append(path)
			_pending.erase(path)
		elif status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_pending.erase(path)
	while _tile_order.size() > tile_cache:
		_tiles.erase(_tile_order.pop_front())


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
