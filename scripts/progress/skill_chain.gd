class_name SkillChain
extends Node
## Skill chains while driving (Horizon style). Drifts, near misses with other cars, jumps and top speed
## each score points; every skill in a row raises the multiplier (x2, x3...). When no new skill comes for
## bank_seconds the chain is banked: points x multiplier as Fama (SaveManager, levels give free spins) and
## a few credits. A hard crash loses the chain. Other systems add their own skills with add_skill()
## (bonus boards, challenges). SkillHud shows it.

signal skill_scored(skill_name: String, points: int, multiplier: int)
signal chain_banked(fame: int, credits: int, skills: int)
signal chain_lost(points: int)

@export var car_path: NodePath
@export_group("Chain")
@export var bank_seconds: float = 3.0           ## the chain is banked this long after its last skill
@export var max_multiplier: int = 10
@export var credits_share: float = 0.1          ## credits paid per point of Fama banked
@export var lose_on_impact: float = 3.0         ## m/s of speed lost in one step (CarController.crashed) that breaks the chain
@export_group("Drift")
@export var drift_start_deg: float = 14.0       ## slip angle where a drift starts
@export var drift_end_deg: float = 8.0          ## ...and below this (for drift_grace seconds) it ends
@export var drift_grace: float = 0.3
@export var drift_min_kmh: float = 35.0
@export var drift_min_seconds: float = 0.7
@export var drift_points_per_second: float = 120.0
@export_group("Near miss")
@export var near_lateral: float = 3.6           ## metres between the two cars' centres, side by side
@export var near_min_lateral: float = 1.2       ## closer than this it was a hit, not a near miss
@export var near_min_kmh: float = 50.0
@export var near_rel_speed: float = 6.0         ## m/s between the two cars
@export var near_points: int = 250
@export var near_confirm: float = 0.4           ## seconds without a crash after it, or it does not count
@export_group("Air")
@export var air_min_seconds: float = 0.5
@export var air_points: float = 150.0
@export var air_points_per_second: float = 300.0
@export var big_air_seconds: float = 1.4
@export_group("Speed")
@export var fast_kmh: float = 170.0             ## "A fondo" above this
@export var fast_min_seconds: float = 2.0
@export var fast_points_per_second: float = 50.0

## What the HUD shows: the skill being done now, the chain so far, and how close it is to banking.
var live_name: String = ""
var live_points: int = 0
var chain_points: int = 0                       # sum of the skills in the chain (before the multiplier)
var chain_skills: int = 0
var idle: float = 0.0

var _car: CarController
var _drift_t: float = 0.0
var _drift_low: float = 0.0
var _drift_pts: float = 0.0
var _air_from: Vector3 = Vector3.ZERO
var _air_was: float = 0.0
var _fast_t: float = 0.0
var _fast_pts: float = 0.0
var _others: Array[CarController] = []
var _others_timer: float = 0.0
var _prev: Dictionary = {}                      # other car id -> [position, ahead (metres along my forward)]
var _pending: Array = []                        # near misses waiting to be confirmed: [seconds left, points]


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController
	if _car == null:
		return
	_car.crashed.connect(_on_crash)
	_car.car_reset.connect(func() -> void: _cancel_live())


## Drift points for one step: more for a wider angle and more speed (drift zones count them the same way).
static func drift_points(angle_deg: float, kmh: float, delta: float, per_second: float) -> float:
	return per_second * delta * clampf(angle_deg / 30.0, 0.5, 1.6) * clampf(kmh / 80.0, 0.5, 1.5)


func multiplier() -> int:
	return clampi(chain_skills, 1, max_multiplier)


## Adds a finished skill to the chain (other systems: bonus boards, challenges...).
func add_skill(skill_name: String, points: int) -> void:
	if points <= 0:
		return
	chain_points += points
	chain_skills += 1
	idle = 0.0
	skill_scored.emit(skill_name, points, multiplier())


func _physics_process(delta: float) -> void:
	if _car == null or _car.input_locked:
		return
	var kmh := _car.speed_kmh()
	_drift(delta, kmh)
	_air(delta)
	_fast(delta, kmh)
	_near_misses(delta, kmh)
	for p: Array in _pending.duplicate():
		p[0] -= delta
		if p[0] <= 0.0:
			_pending.erase(p)
			add_skill("CASI CHOQUE", int(p[1]))
	_update_live()
	if chain_skills > 0 and live_name == "" and _pending.is_empty():
		idle += delta
		if idle >= bank_seconds:
			_bank()


func _drift(delta: float, kmh: float) -> void:
	var angle := _car.slip_angle_deg()
	var on_ground := _car.air_time() == 0.0
	if _drift_t == 0.0:
		if angle >= drift_start_deg and kmh >= drift_min_kmh and on_ground:
			_drift_t = delta
			_drift_pts = 0.0
			_drift_low = 0.0
		return
	_drift_low = _drift_low + delta if (angle < drift_end_deg or kmh < drift_min_kmh * 0.7) else 0.0
	if _drift_low >= drift_grace:
		if _drift_t >= drift_min_seconds:
			add_skill("GRAN DERRAPE" if _drift_t > 4.0 else "DERRAPE", int(_drift_pts))
		_drift_t = 0.0
		return
	_drift_t += delta
	if on_ground:
		_drift_pts += drift_points(angle, kmh, delta, drift_points_per_second)


func _air(_delta: float) -> void:
	var t := _car.air_time()
	if t > 0.0 and _air_was == 0.0:
		_air_from = _car.global_position
	if t == 0.0 and _air_was >= air_min_seconds:
		var dist := Vector2(_car.global_position.x - _air_from.x, _car.global_position.z - _air_from.z).length()
		var pts := int(air_points + air_points_per_second * _air_was)
		add_skill(("SALTO ENORME" if _air_was >= big_air_seconds else "SALTO") + "  %d m" % int(dist), pts)
	_air_was = t


func _fast(delta: float, kmh: float) -> void:
	if kmh >= fast_kmh:
		_fast_t += delta
		if _fast_t >= fast_min_seconds:
			_fast_pts += fast_points_per_second * delta * kmh / fast_kmh
	elif kmh < fast_kmh - 10.0 and _fast_t > 0.0:
		if _fast_t >= fast_min_seconds:
			add_skill("A FONDO", int(_fast_pts))
		_fast_t = 0.0
		_fast_pts = 0.0


## A near miss: another car goes past beside us (from ahead to behind or the other way), close but not touching.
func _near_misses(delta: float, kmh: float) -> void:
	_others_timer -= delta
	if _others_timer <= 0.0:
		_others_timer = 0.5
		_others.clear()
		for n: Node in get_tree().get_nodes_in_group(&"cars"):
			var c := n as CarController
			if c and c != _car and c.is_visible_in_tree() and c.global_position.distance_squared_to(_car.global_position) < 3600.0:
				_others.append(c)
	var me := _car.global_position
	var fwd := -_car.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var seen := {}
	for c: CarController in _others:
		if not is_instance_valid(c):
			continue
		var id := c.get_instance_id()
		var rel := c.global_position - me
		if rel.length_squared() > 400.0:
			continue
		seen[id] = true
		var ahead := rel.dot(fwd)
		var side := absf(rel.dot(right))
		if _prev.has(id):
			var was: Array = _prev[id]
			var other_v := (c.global_position - (was[0] as Vector3)) / maxf(delta, 0.001)
			var rel_speed := Vector2(_car.linear_velocity.x - other_v.x, _car.linear_velocity.z - other_v.z).length()
			if signf(ahead) != signf(float(was[1])) and side < near_lateral and side > near_min_lateral \
					and kmh >= near_min_kmh and rel_speed >= near_rel_speed and absf(rel.y) < 2.5:
				_pending.append([near_confirm, near_points])
		_prev[id] = [c.global_position, ahead]
	for id: Variant in _prev.keys():
		if not seen.has(id):
			_prev.erase(id)


func _update_live() -> void:
	live_name = ""
	live_points = 0
	if _drift_t >= drift_min_seconds * 0.5:
		live_name = "DERRAPE"
		live_points = int(_drift_pts)
	elif _car.air_time() >= air_min_seconds:
		live_name = "SALTO"
		live_points = int(air_points + air_points_per_second * _car.air_time())
	elif _fast_t >= fast_min_seconds:
		live_name = "A FONDO"
		live_points = int(_fast_pts)


func _bank() -> void:
	var fame := chain_points * multiplier()
	var credits := int(fame * credits_share)
	var skills := chain_skills
	chain_points = 0
	chain_skills = 0
	idle = 0.0
	SaveManager.add_credits(credits)
	SaveManager.add_fame(fame)
	chain_banked.emit(fame, credits, skills)


func _on_crash(impact: float) -> void:
	_pending.clear()
	if impact < lose_on_impact:
		return
	var lost := chain_points + live_points
	_cancel_live()
	if lost > 0:
		chain_points = 0
		chain_skills = 0
		idle = 0.0
		chain_lost.emit(lost)


func _cancel_live() -> void:
	_drift_t = 0.0
	_drift_pts = 0.0
	_fast_t = 0.0
	_fast_pts = 0.0
	_air_was = 0.0
	_pending.clear()
	live_name = ""
	live_points = 0
