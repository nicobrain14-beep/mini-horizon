class_name MapLink
extends Node
## Tells MapData where the player is, which way they face and how fast they go (the map screen, the
## minimap and the GPS read it from there). Test tracks are not part of Valle Alto, so their origin is
## placed at `world_origin` (the festival by default): the minimap and GPS can be tried while driving.

@export var car_path: NodePath
@export var world_origin: Vector2 = Vector2(-350.0, 250.0)

var _car: Node3D


func _ready() -> void:
	_car = get_node_or_null(car_path) as Node3D


func _process(_delta: float) -> void:
	if _car == null:
		return
	var p := _car.global_position
	MapData.player_position = world_origin + Vector2(p.x, p.z)
	var f := -_car.global_basis.z
	MapData.player_heading = atan2(f.x, -f.z)
	var body := _car as RigidBody3D
	MapData.player_speed = body.linear_velocity.length() if body != null else 0.0
