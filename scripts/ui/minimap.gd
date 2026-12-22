class_name Minimap
extends CanvasLayer
## The minimap, bottom left of the driving HUD: a round window on the same map as the map screen,
## centred on the player and turned so the way ahead points up (north moves; a small N on the rim shows
## where it is). It zooms out as the car goes faster. On top: the GPS route, nearby event blips, the
## waypoint (stuck to the rim, pointing the way, when it is off the map) and the player arrow in the
## middle. The name of the zone appears above it whenever the player enters a new one.

const MAP_PATH: String = MapData.WORLD_DIR + "map/atlas_4096.jpg"
const SHADER_PATH: String = "res://assets/shaders/minimap.gdshader"

@export_group("Layout")
@export var radius_px: float = 118.0
@export var margin: Vector2 = Vector2(40.0, 40.0)            ## from the bottom-left corner
@export_group("Zoom")
@export var radius_m_slow: float = 260.0                      ## metres from the centre to the rim when slow
@export var radius_m_fast: float = 480.0                      ## ...and at top speed
@export var fast_speed: float = 55.0                          ## m/s at which the minimap is fully zoomed out
@export var zoom_smoothing: float = 2.5
@export_group("Look")
@export var blip_radius: float = 5.0
@export var route_color: Color = Color(0.72, 0.32, 1.0)       ## to a marked point
@export var event_route_color: Color = Color(1.0, 0.8, 0.18)  ## to an event
@export var checkpoint_color: Color = Color(0.25, 0.85, 1.0)  ## race checkpoints
@export var rival_color: Color = Color("#ff5a4a")
@export var rim_color: Color = Color(0.02, 0.03, 0.04, 0.85)
@export var zone_seconds: float = 3.5

var _root: Control
var _map_rect: ColorRect
var _overlay: Control
var _zone: Label
var _distance: Label
var _material: ShaderMaterial
var _radius_m: float = 260.0
var _bold: FontVariation
var _last_zone: String = ""
var _zone_timer: float = 0.0


func _ready() -> void:
	layer = 5
	_bold = FontVariation.new()
	_bold.base_font = ThemeDB.fallback_font
	_bold.variation_embolden = 0.9
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var box := Control.new()                                   # the minimap's square, bottom left
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = margin.x
	box.offset_right = margin.x + radius_px * 2.0
	box.offset_top = -margin.y - radius_px * 2.0
	box.offset_bottom = -margin.y
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(box)
	_map_rect = ColorRect.new()
	_map_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = load(SHADER_PATH)
	_material.set_shader_parameter("map_tex", load(MAP_PATH))
	_map_rect.material = _material
	box.add_child(_map_rect)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	box.add_child(_overlay)
	_zone = _label(20)
	_zone.anchor_top = 1.0
	_zone.anchor_bottom = 1.0
	_zone.offset_left = margin.x
	_zone.offset_top = -margin.y - radius_px * 2.0 - 40.0
	_zone.offset_bottom = -margin.y - radius_px * 2.0 - 10.0
	_zone.modulate.a = 0.0
	_root.add_child(_zone)
	_distance = _label(15)
	_distance.anchor_top = 1.0
	_distance.anchor_bottom = 1.0
	_distance.offset_left = margin.x
	_distance.offset_right = margin.x + radius_px * 2.0
	_distance.offset_top = -margin.y + 4.0
	_distance.offset_bottom = -margin.y + 26.0
	_distance.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_root.add_child(_distance)
	_radius_m = radius_m_slow


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", _bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 7)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _process(delta: float) -> void:
	var speed_t := clampf(MapData.player_speed / fast_speed, 0.0, 1.0)
	var target := lerpf(radius_m_slow, radius_m_fast, speed_t)
	_radius_m = lerpf(_radius_m, target, 1.0 - exp(-zoom_smoothing * delta))
	var p := MapData.player_position
	_material.set_shader_parameter("center_uv", p / MapData.WORLD_SIZE + Vector2(0.5, 0.5))
	_material.set_shader_parameter("radius_uv", _radius_m / MapData.WORLD_SIZE)
	_material.set_shader_parameter("heading", MapData.player_heading)
	# the zone name: shown for a few seconds after entering a new zone
	var zone := MapData.zone_at(p)
	if zone != "" and zone != _last_zone:
		_last_zone = zone
		_zone.text = zone
		_zone_timer = zone_seconds
	_zone_timer -= delta
	_zone.modulate.a = clampf(minf(_zone_timer, zone_seconds - _zone_timer) * 2.0, 0.0, 1.0)
	_distance.text = ("%.1f km" % (MapData.route_length / 1000.0) if MapData.route_length >= 1000.0 else "%d m" % int(MapData.route_length)) if MapData.has_waypoint and MapData.route.size() >= 2 else ""
	_overlay.queue_redraw()


## World point -> overlay pixels (the map is turned so the heading points up).
func _to_px(w: Vector2) -> Vector2:
	var q := (w - MapData.player_position) / _radius_m
	var c := cos(MapData.player_heading)
	var s := sin(MapData.player_heading)
	return Vector2(q.x * c + q.y * s, -q.x * s + q.y * c) * radius_px + Vector2(radius_px, radius_px)


func _inside(px: Vector2, margin_px: float = 0.0) -> bool:
	return px.distance_to(Vector2(radius_px, radius_px)) <= radius_px - margin_px


func _draw_overlay() -> void:
	var c := Vector2(radius_px, radius_px)
	# the GPS route, cut where it leaves the circle
	if MapData.route.size() >= 2:
		var col := event_route_color if MapData.waypoint_event != "" else route_color
		var run := PackedVector2Array()
		for w in MapData.route:
			if w.distance_squared_to(MapData.player_position) > (_radius_m * 1.6) * (_radius_m * 1.6) and run.is_empty():
				continue
			var s := _to_px(w)
			if _inside(s, 2.0):
				run.append(s)
			elif run.size() > 0:
				_route_run(run, col)
				run = PackedVector2Array()
		_route_run(run, col)
	# race checkpoints: the next one big, the two after it smaller
	for k in MapData.race_checkpoints.size():
		var s := _to_px(MapData.race_checkpoints[k])
		if not _inside(s, 8.0):
			s = c + (s - c).normalized() * (radius_px - 8.0)
		var r := 7.0 if k == 0 else 4.5
		_overlay.draw_circle(s, r + 2.0, Color(0.03, 0.03, 0.05))
		_overlay.draw_circle(s, r, checkpoint_color if k == 0 else checkpoint_color.darkened(0.35))
	# events close enough to be on the minimap (not during a race)
	var shown_events: Array[Dictionary] = MapData.events
	if MapData.route_locked:
		shown_events = []
	for e in shown_events:
		var s := _to_px(MapData.event_position(e))
		if _inside(s, blip_radius + 2.0):
			MapCanvas.draw_blip(_overlay, s, e["type"], e.get("status", "available"), str(e.get("letter", "")), blip_radius, _bold)
	# rivals, or the car a mission chases
	for car: Node3D in get_tree().get_nodes_in_group(&"race_cars"):
		if not car.is_visible_in_tree():
			continue
		var s := _to_px(Vector2(car.global_position.x, car.global_position.z))
		if not _inside(s, 6.0):
			if car.name != "Runaway":
				continue
			s = c + (s - c).normalized() * (radius_px - 8.0)
		_overlay.draw_circle(s, 5.5, Color(0.03, 0.03, 0.05))
		_overlay.draw_circle(s, 4.0, rival_color)
	# the waypoint: on the map, or stuck to the rim pointing the way
	if MapData.has_waypoint:
		var s := _to_px(MapData.waypoint)
		var col := event_route_color if MapData.waypoint_event != "" else route_color
		if not _inside(s, 10.0):
			s = c + (s - c).normalized() * (radius_px - 10.0)
		_overlay.draw_circle(s, 8.0, Color(0.03, 0.03, 0.05))
		_overlay.draw_circle(s, 6.0, col)
		_overlay.draw_circle(s, 2.2, Color.WHITE)
	# rim and the N
	_overlay.draw_arc(c, radius_px - 1.5, 0.0, TAU, 96, rim_color, 4.0, true)
	_overlay.draw_arc(c, radius_px - 4.0, 0.0, TAU, 96, Color(1, 1, 1, 0.18), 1.0, true)
	var north := c + Vector2(-sin(MapData.player_heading), -cos(MapData.player_heading)) * (radius_px - 1.5)
	_overlay.draw_circle(north, 10.0, Color(0.03, 0.03, 0.05, 0.9))
	var w := _bold.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_overlay.draw_string(_bold, north + Vector2(-w * 0.5, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	# the player, always in the middle, pointing up
	var tri := PackedVector2Array([c + Vector2(0, -9), c + Vector2(6.5, 6), c + Vector2(0, 3), c + Vector2(-6.5, 6)])
	var halo := PackedVector2Array()
	for q in tri:
		halo.append(q + (q - c).normalized() * 2.0)
	_overlay.draw_colored_polygon(halo, Color(0.03, 0.03, 0.05))
	_overlay.draw_colored_polygon(tri, Color.WHITE)


func _route_run(run: PackedVector2Array, col: Color) -> void:
	if run.size() < 2:
		return
	_overlay.draw_polyline(run, Color(0, 0, 0, 0.5), 6.0, true)
	_overlay.draw_polyline(run, col, 3.5, true)
