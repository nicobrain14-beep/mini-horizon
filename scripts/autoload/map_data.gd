extends Node
## MapData (autoload): what the map knows about the world. The events (races, missions, challenges,
## collectibles) and their state, the named zones, the player's position, the waypoint and the GPS
## route to it. The map screen, the minimap and the HUD read from here and listen to its signals.
## Data comes from WORLD_DIR (*.json and map/), written by the tools in tools/world/ and tools/city/.

signal waypoint_changed
signal waypoint_reached
signal selection_changed(event_id: String)

## The world the game plays: its data folder (Valle Alto). The city-only test world is "res://assets/world_city/".
const WORLD_DIR: String = "res://assets/world/"
const EVENTS_PATH: String = WORLD_DIR + "events.json"
const ZONES_PATH: String = WORLD_DIR + "zones.json"
const ROADS_PATH: String = WORLD_DIR + "roads.json"
const ZONE_RASTER_PATH: String = WORLD_DIR + "map/zones_1024.png"

## Event categories: name, colour and blip shape (each has its own shape, so colour is never the only cue).
const TYPES: Dictionary = {
	"historia": {"name": "Misiones de historia", "color": Color(0.2, 0.74, 0.38), "shape": "letter"},
	"asfalto": {"name": "Carreras de asfalto", "color": Color(0.2, 0.5, 1.0), "shape": "circle"},
	"tierra": {"name": "Tierra y rally", "color": Color(0.9, 0.52, 0.16), "shape": "triangle"},
	"desafio": {"name": "Desafíos", "color": Color(0.62, 0.34, 0.94), "shape": "diamond"},
	"especial": {"name": "Exhibiciones", "color": Color(0.98, 0.76, 0.12), "shape": "star"},
	"exploracion": {"name": "Exploración", "color": Color(0.95, 0.36, 0.66), "shape": "square"},
	"festival": {"name": "Festival", "color": Color(1.0, 1.0, 1.0), "shape": "ring"},
}
## GPS: how far off the route counts as a detour (the route is worked out again), how close counts as there.
const REROUTE_DISTANCE: float = 45.0
const ARRIVE_DISTANCE: float = 30.0
const REROUTE_CHECK_SECONDS: float = 1.0
const TYPE_ORDER: Array[String] = ["historia", "asfalto", "tierra", "desafio", "especial", "exploracion", "festival"]

## Side of the square the map covers, metres (read from zones.json).
var WORLD_SIZE: float = 8000.0
var events: Array[Dictionary] = []
var zones: Array[Dictionary] = []
var player_position: Vector2 = Vector2(-350.0, 250.0)     ## world x, z; the game updates it
var player_heading: float = 0.0                            ## radians, 0 = north (-z), clockwise
var player_speed: float = 0.0                              ## m/s (the minimap zooms out with it)
var selected_event: String = ""
var has_waypoint: bool = false
var waypoint: Vector2 = Vector2.ZERO
var waypoint_event: String = ""
var route: PackedVector2Array = PackedVector2Array()
var route_length: float = 0.0
## During a race: the route is the race's (no detours worked out) and the next checkpoints show.
var route_locked: bool = false
var race_checkpoints: PackedVector2Array = PackedVector2Array()

var _zone_image: Image
var _zone_names: Dictionary = {}                           # raster index -> "Zone, City"
var _graph: RoadGraph
var _check_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_action(&"map", KEY_M, JOY_BUTTON_BACK)
	_load_events()
	_load_zones()


## The GPS follows the player: it works the route out again after a detour, and clears it on arrival.
func _process(delta: float) -> void:
	if not has_waypoint or route_locked:
		return
	_check_timer -= delta
	if _check_timer > 0.0:
		return
	_check_timer = REROUTE_CHECK_SECONDS
	if player_position.distance_to(waypoint) < ARRIVE_DISTANCE:
		clear_waypoint()
		waypoint_reached.emit()
	elif route.size() >= 2 and _distance_to_route(player_position) > REROUTE_DISTANCE:
		set_waypoint(waypoint, waypoint_event)


func _distance_to_route(p: Vector2) -> float:
	var best := INF
	for k in route.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, route[k], route[k + 1])))
	return best


func _add_action(action: StringName, key: Key, joy_button: JoyButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var k := InputEventKey.new()
	k.physical_keycode = key
	InputMap.action_add_event(action, k)
	var j := InputEventJoypadButton.new()
	j.button_index = joy_button
	InputMap.action_add_event(action, j)


func _read_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("MapData: cannot open %s" % path)
		return null
	return JSON.parse_string(file.get_as_text())


func _load_events() -> void:
	var data: Variant = _read_json(EVENTS_PATH)
	if data is Dictionary:
		for e: Dictionary in data["events"]:
			events.append(e)


func _load_zones() -> void:
	var data: Variant = _read_json(ZONES_PATH)
	if data is Dictionary:
		WORLD_SIZE = float(data.get("size", WORLD_SIZE))
		for z: Dictionary in data["zones"]:
			zones.append(z)
			var index := int(z.get("index", 0))
			if index > 0:
				_zone_names[index] = str(z["name"]) + (", " + str(z["parent"]) if z.has("parent") else "")
	var res: Resource = load(ZONE_RASTER_PATH)
	if res is Image:
		_zone_image = res
	elif res is Texture2D:
		_zone_image = (res as Texture2D).get_image()


## The name of the zone at a world point (x, z), e.g. "Centro, Ciudad Alta". Empty over water.
func zone_at(p: Vector2) -> String:
	if _zone_image == null:
		return ""
	var s := _zone_image.get_width()
	var x := clampi(int((p.x / WORLD_SIZE + 0.5) * s), 0, s - 1)
	var y := clampi(int((p.y / WORLD_SIZE + 0.5) * s), 0, s - 1)
	return _zone_names.get(int(round(_zone_image.get_pixel(x, y).r * 255.0)), "")


func event_by_id(id: String) -> Dictionary:
	for e in events:
		if e["id"] == id:
			return e
	return {}


static func event_position(e: Dictionary) -> Vector2:
	var p: Array = e["pos"]
	return Vector2(p[0], p[2])


func distance_to_event(e: Dictionary) -> float:
	return player_position.distance_to(event_position(e))


func select_event(id: String) -> void:
	if id == selected_event:
		return
	selected_event = id
	selection_changed.emit(id)


func set_waypoint(target: Vector2, event_id: String = "") -> void:
	if _graph == null:
		_graph = RoadGraph.new()
		if not _graph.load_json(ROADS_PATH):
			_graph = null
	has_waypoint = true
	waypoint = target
	waypoint_event = event_id
	route = _graph.find_route(player_position, target) if _graph != null else PackedVector2Array()
	route_length = RoadGraph.polyline_length(route)
	waypoint_changed.emit()


## A race's line on the minimap and the map (it is not worked out again on a detour).
func set_race_route(points: PackedVector2Array, finish: Vector2, event_id: String) -> void:
	route_locked = true
	has_waypoint = true
	waypoint = finish
	waypoint_event = event_id
	route = points
	route_length = RoadGraph.polyline_length(points)
	waypoint_changed.emit()


func clear_race_route() -> void:
	route_locked = false
	race_checkpoints = PackedVector2Array()
	clear_waypoint()


func clear_waypoint() -> void:
	has_waypoint = false
	waypoint_event = ""
	route = PackedVector2Array()
	route_length = 0.0
	waypoint_changed.emit()
