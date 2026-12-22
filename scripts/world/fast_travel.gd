class_name FastTravel
extends CanvasLayer
## Viaje rápido: from the map to any event you have found (the festival is free; the rest costs a little, less for
## every bonus board broken, nothing with all of them). Fades to black, puts the car on the road just before the
## place and gives the world a moment to load around it.

signal arrived(event: Dictionary)
signal refused(why: String)

@export var car_path: NodePath
@export var fade_seconds: float = 0.35
@export var settle_seconds: float = 0.9
@export var metres_before: float = 45.0

var spots: RoadSpots
var _car: CarController
var _black: ColorRect
var _busy: bool = false


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	_car = get_node(car_path) as CarController
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)
	MapData.fast_travel_requested.connect(go)


func go(event_id: String) -> void:
	var e := MapData.event_by_id(event_id)
	if _busy or e.is_empty():
		return
	if RaceManager.is_racing() or get_tree().get_first_node_in_group(&"activity") != null:
		refused.emit("Termina primero la carrera o la misión")
		return
	var cost := MapData.fast_travel_cost(e)
	if cost > 0 and not SaveManager.spend_credits(cost):
		refused.emit("No te alcanza: cuesta %s CR" % MenuTheme.format_credits(cost))
		return
	_busy = true
	var tw := create_tween()
	tw.tween_property(_black, "color:a", 1.0, fade_seconds)
	await tw.finished
	_car.input_locked = true
	if e.get("type", "") == "festival" and _car.festival_spot != Transform3D():
		_car.place(_car.festival_spot)
	else:
		var p := MapData.event_position(e)
		var y := float((e["pos"] as Array)[1])
		var near := spots.nearest(Vector3(p.x, y, p.y), Vector2.UP, _car.global_transform)
		var back := near.origin + near.basis.z * metres_before              # a little before it, looking at it
		var t := spots.nearest(back, Vector2(-near.basis.z.x, -near.basis.z.z), near)
		_car.place(t if t.origin.distance_to(near.origin) < metres_before * 1.6 else near)
	_car.car_reset.emit()
	MapData.clear_waypoint()
	var hold := 0.0
	while hold < settle_seconds:
		await get_tree().process_frame
		if not get_tree().paused:
			hold += get_process_delta_time()
	_car.input_locked = false
	tw = create_tween()
	tw.tween_property(_black, "color:a", 0.0, fade_seconds)
	SaveManager.set_stat("travels", int(SaveManager.stat("travels", 0)) + 1)
	_busy = false
	arrived.emit(e)
