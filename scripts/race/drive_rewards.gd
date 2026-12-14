class_name DriveRewards
extends Node
## Small credit rewards for driving around Valle Alto: credits for every kilometre driven (signal
## rewarded: GameFeed shows it). Drifts, jumps and near misses pay through the skill chains (SkillChain).
## Saved through SaveManager.

signal rewarded(text: String)

@export var car_path: NodePath
@export var credits_per_km: int = 25

var _car: CarController
var _metres: float = 0.0


func _ready() -> void:
	_car = get_node_or_null(car_path) as CarController


func _physics_process(delta: float) -> void:
	if _car == null:
		return
	if RaceManager.is_racing():                # races pay their own prize
		return
	var v: float = _car.linear_velocity.length()
	if v < 60.0:                       # no reward for flying after a crash or a teleport
		_metres += v * delta
	if _metres >= 1000.0:
		_metres -= 1000.0
		_give(credits_per_km, "+%d CR  ·  1 km" % credits_per_km)
		SaveManager.set_stat("km", float(SaveManager.stat("km", 0.0)) + 1.0, false)


func _give(amount: int, text: String) -> void:
	SaveManager.add_credits(amount)
	rewarded.emit(text)
