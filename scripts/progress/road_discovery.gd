class_name RoadDiscovery
extends Node
## The roads you have driven: every road is cut in stretches of about 160 m; driving over one uncovers it on the map
## (MapCanvas draws the others darker), and every tenth of the valley's roads pays a free spin.

signal milestone(percent: int)
signal uncovered

const STRETCH: float = 160.0
const CELL: float = 32.0

@export var car_path: NodePath
@export var check_seconds: float = 0.15
@export var spins_per_tenth: int = 1

## Shared with the map screen: stretch id -> [points (x, z), half width, metres].
static var stretches: Dictionary = {}
static var total_metres: float = 0.0
static var _cells: Dictionary = {}                 # Vector2i -> [stretch id, x, z, y, half width]...

var _car: CarController
var _timer: float = 0.0
var _unsaved: int = 0


static func load_roads() -> void:
	if not stretches.is_empty():
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MapData.ROADS_PATH))
	if not data is Dictionary:
		return
	var area := MapData.play_area.grow(-40.0)
	var roads: Array = data["roads"]
	for ri in roads.size():
		var road: Dictionary = roads[ri]
		var pts: Array = road["pts"]
		var hw := float(road["hw"])
		var part := 0
		var line := PackedVector2Array()
		var metres := 0.0
		for k in pts.size():
			var p := Vector2(pts[k][0], pts[k][2])
			var ok := area.has_point(p)
			if ok:
				if not line.is_empty():
					metres += line[line.size() - 1].distance_to(p)
				line.append(p)
				var c := Vector2i(floori(p.x / CELL), floori(p.y / CELL))
				if not _cells.has(c):
					_cells[c] = []
				(_cells[c] as Array).append([ri * 1000 + part, p.x, p.y, float(pts[k][1]), hw])
			if metres >= STRETCH or not ok or k == pts.size() - 1:
				if line.size() > 1:
					stretches[ri * 1000 + part] = [line.duplicate(), hw, metres]
					total_metres += metres
				line = PackedVector2Array([p]) if ok else PackedVector2Array()
				metres = 0.0
				part += 1


static func share() -> float:
	if total_metres <= 0.0:
		return 0.0
	var got := 0.0
	for id: Variant in SaveManager.seen_roads:
		if stretches.has(int(id)):
			got += float(stretches[int(id)][2])
	return got / total_metres


func _ready() -> void:
	_car = get_node(car_path) as CarController
	load_roads()


func _physics_process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_seconds
	var p := _car.global_position
	var at := Vector2(p.x, p.z)
	var c := Vector2i(floori(at.x / CELL), floori(at.y / CELL))
	var found := -1
	var best := INF
	for x in range(-1, 2):
		for z in range(-1, 2):
			for e: Array in _cells.get(c + Vector2i(x, z), []):
				var d := Vector2(float(e[1]) - at.x, float(e[2]) - at.y).length()
				if d < float(e[4]) + 5.0 and d < best and absf(float(e[3]) - p.y) < 4.0:
					best = d
					found = int(e[0])
	if found < 0 or SaveManager.seen_roads.has(found) or not stretches.has(found):
		return
	var before := int(share() * 10.0)
	SaveManager.seen_roads[found] = true
	_unsaved += 1
	var now := int(share() * 10.0)
	SaveManager.set_stat("roads", share(), false)
	uncovered.emit()
	if now > before:
		SaveManager.add_spins(spins_per_tenth)
		milestone.emit(now * 10)
	elif _unsaved >= 12:
		_unsaved = 0
		SaveManager.save_game()
