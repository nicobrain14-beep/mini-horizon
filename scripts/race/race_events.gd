class_name RaceEvents
extends Node3D
## The races in the open world (Valle Alto):
## - every race start has a column of light in its event's colour, seen from far away, and a glowing
##   circle on the road behind the grid;
## - close to a start, its rivals appear on the grid waiting and people gather to watch (one race at a
##   time: the nearest); far away again, they go;
## - stopping in the circle shows the race card: ACEPTAR starts it (RaceSession), RECHAZAR hides the card
##   until the player leaves the circle;
## - during a race the other markers hide; the pause menu can restart or leave it.

@export var car_path: NodePath
@export var camera_path: NodePath
@export_group("Distances")
@export var stage_distance: float = 260.0        ## rivals and crowd appear this close to a start
@export var unstage_distance: float = 380.0      ## ...and go this far away
@export var join_radius: float = 7.0             ## the circle's radius
@export var join_max_kmh: float = 35.0           ## the card shows when slower than this inside the circle
@export var check_seconds: float = 0.25
@export_group("Grid")
@export var grid_first_row: float = 8.0          ## metres from the start line to the first row
@export var grid_row_gap: float = 8.5
@export var grid_side: float = 2.4               ## metres from the middle of the road to each car
@export var join_behind_grid: float = 10.0       ## the circle: this far behind the last row

## Set by others (a story mission) to keep the race cards closed for a while.
var paused: bool = false

var _car: CarController
var _camera: Camera3D
var _hud: RaceHud
var _card: RaceOfferCard
var _markers: Dictionary = {}                    # race id -> Node3D (beacon + circle)
var _joins: Dictionary = {}                      # race id -> Vector3
var _session: RaceSession
var _declined: String = ""
var _timer: float = 0.0


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	_camera = get_node_or_null(camera_path) as Camera3D
	_hud = RaceHud.new()
	_hud.name = "RaceHud"
	add_child(_hud)
	_card = RaceOfferCard.new()
	_card.name = "RaceCard"
	add_child(_card)
	_card.accepted.connect(_on_accepted)
	_card.declined.connect(func(id: String) -> void:
		_declined = id
		_card.close())
	_hud.continue_pressed.connect(func() -> void:
		if _session:
			_session.leave())
	_hud.retry_pressed.connect(func() -> void:
		if _session:
			_session.retry())
	RaceManager.restart_requested.connect(func() -> void:
		if _session and RaceManager.is_racing():
			_session.retry())
	RaceManager.quit_requested.connect(func() -> void:
		if _session and RaceManager.is_racing():
			_session.leave())
	for id: String in RaceManager.races:
		if not RaceManager.is_locked(id):
			_build_marker(id)
	RaceManager.race_unlocked.connect(func(id: String) -> void:
		if not _markers.has(id):
			_build_marker(id))


func _grid() -> Vector3:
	return Vector3(grid_first_row, grid_row_gap, grid_side)


func _build_marker(id: String) -> void:
	var r := RaceManager.race(id)
	var route := RaceManager.route(id)
	var ev := RaceManager.event_of(id)
	var color: Color = MapData.TYPES.get(ev.get("type", "asfalto"), MapData.TYPES["asfalto"])["color"]
	var start_d := float(r.get("start_d", 0.0))
	var last := RaceSession.slot_position(int(r.get("rivals", 5)), start_d, _grid(), route.half_width_at(start_d))
	var t := route.transform_at(last.x - join_behind_grid)
	var root := Node3D.new()
	root.name = "Start_" + id
	root.transform = t
	add_child(root)
	root.add_child(RaceProps.beacon(color))
	var ring := RaceProps.ring(color, join_radius)
	ring.position.y = 0.05
	root.add_child(ring)
	_markers[id] = root
	_joins[id] = t.origin


func _process(delta: float) -> void:
	if _car == null:
		return
	if RaceManager.is_racing() or paused:
		if _card.is_open():
			_card.close()
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_seconds
	var p := _car.global_position
	# the nearest start within reach gets its rivals and crowd
	var near_id := ""
	var near_dist := INF
	for id: String in _joins:
		var dist := p.distance_to(_joins[id])
		if dist < near_dist:
			near_dist = dist
			near_id = id
	if _session != null and _session.phase == RaceSession.Phase.STAGED:
		var mine := p.distance_to(_joins[_session.race_id])
		if mine > unstage_distance or (near_id != _session.race_id and near_dist < stage_distance and near_dist < mine - 50.0):
			_free_session()
	if _session == null and near_dist < stage_distance:
		_stage(near_id)
	# the card: stopped in the circle
	var inside := near_dist < join_radius and _car.speed_kmh() < join_max_kmh
	if near_dist > join_radius + 3.0 and _declined == near_id:
		_declined = ""
	if inside and _declined != near_id and _session != null and _session.race_id == near_id and _session.is_ready_to_start():
		_card.open(near_id)
	elif _card.is_open() and (near_dist > join_radius + 1.0 or _card.race_id != near_id):
		_card.close()


func _stage(id: String) -> void:
	_session = RaceSession.new()
	add_child(_session)
	_session.setup(id, _car, _camera, _hud, _grid())
	_session.ended.connect(_on_session_ended)


func _free_session() -> void:
	if _session:
		_session.queue_free()
		_session = null


func _on_accepted(id: String) -> void:
	if _session == null or _session.race_id != id or not _session.is_ready_to_start():
		return
	_card.close(true)
	_declined = ""
	_show_markers(false)
	_session.begin()


func _on_session_ended(_id: String) -> void:
	_free_session()
	_show_markers(true)
	_timer = 1.0                                    # the rivals come back a moment later


func _show_markers(on: bool) -> void:
	for id: String in _markers:
		(_markers[id] as Node3D).visible = on
