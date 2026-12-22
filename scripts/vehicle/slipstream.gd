class_name Slipstream
extends Node
## Rebufo: close behind another car at speed the air pushes less (CarController.draft lowers the drag). Long enough
## behind one, it also counts as a skill.

@export var car_path: NodePath
@export var skills_path: NodePath
@export var reach: float = 24.0                     ## metres behind the other car
@export var min_kmh: float = 90.0
@export_range(0.0, 1.0) var strength: float = 0.5   ## share of the drag that goes away right behind it
@export var skill_seconds: float = 1.6
@export var points_per_second: float = 140.0

var _car: CarController
var _skills: SkillChain
var _others: Array[CarController] = []
var _scan: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_skills = get_node_or_null(skills_path) as SkillChain


func _physics_process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.4
		_others.clear()
		for n: Node in get_tree().get_nodes_in_group(&"cars"):
			var c := n as CarController
			if c and c != _car and c.is_visible_in_tree() and c.global_position.distance_squared_to(_car.global_position) < 3600.0:
				_others.append(c)
	var want := 0.0
	if _car.speed_kmh() > min_kmh:
		var fwd := -_car.global_basis.z
		for c in _others:
			if not is_instance_valid(c) or c.linear_velocity.dot(fwd) < 15.0:
				continue
			var rel := c.global_position - _car.global_position
			var ahead := rel.dot(fwd)
			var side := absf(rel.dot(_car.global_basis.x))
			if ahead > 3.0 and ahead < reach and side < 1.9 and absf(rel.y) < 2.0:
				want = maxf(want, (1.0 - smoothstep(reach * 0.5, reach, ahead)) * (1.0 - smoothstep(1.0, 1.9, side)))
	_car.draft = move_toward(_car.draft, want * strength, delta * 1.2)
	if want > 0.3:
		_time += delta
	elif _time > 0.0:
		if _time >= skill_seconds and _skills:
			_skills.add_skill("REBUFO", int(_time * points_per_second))
		_time = 0.0
