class_name EventDiscovery
extends Node
## Finding events by driving near them: the first time the car comes within discover_radius of an
## event on the map it counts as discovered (SaveManager), pays a little Fama and says so (signal
## discovered: GameFeed shows "NUEVO EVENTO DESCUBIERTO").

signal discovered(event: Dictionary)

@export var car_path: NodePath
@export var discover_radius: float = 170.0
@export var fame_per_event: int = 100
@export var check_seconds: float = 0.5

var _car: Node3D
var _timer: float = 0.0


func _ready() -> void:
	_car = get_node_or_null(car_path) as Node3D


func _process(delta: float) -> void:
	_timer -= delta
	if _car == null or _timer > 0.0:
		return
	_timer = check_seconds
	var p := Vector2(_car.global_position.x, _car.global_position.z)
	for e: Dictionary in MapData.events:
		if e.get("type", "") == "festival" or e.get("hidden", false):
			continue
		if p.distance_squared_to(MapData.event_position(e)) > discover_radius * discover_radius:
			continue
		if SaveManager.discover(String(e["id"])):
			SaveManager.add_fame(fame_per_event)
			discovered.emit(e)
