class_name CarGacha
extends Node
## Spins for cars. A spin uses a free spin if the player has one, else spin_cost credits.
## The rarity is rolled with the odds below, then one car of that rarity at random. A car
## the player already has gives back duplicate_refund_share of the spin cost in credits.
## Secret cars are never in the spins (they are won by doing secret things in the world).

signal spun(result: Dictionary)

@export var odds: Dictionary = {"common": 50.0, "rare": 28.0, "epic": 14.0, "legendary": 6.5, "mythic": 1.5}
@export var spin_cost: int = 1500
@export_range(0.0, 1.0) var duplicate_refund_share: float = 0.5

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func can_spin() -> bool:
	return SaveManager.spins() > 0 or SaveManager.credits() >= spin_cost


func refund() -> int:
	return int(spin_cost * duplicate_refund_share)


## Pays, rolls and saves. Returns {car_id, rarity, is_new, refund, used_free_spin}, or {} if the
## player cannot pay.
func spin() -> Dictionary:
	var free: bool = SaveManager.use_spin()
	if not free and not SaveManager.spend_credits(spin_cost):
		return {}
	var rarity: String = roll_rarity()
	var pool: Array[Dictionary] = CarCatalog.of_rarity(rarity)
	if pool.is_empty():
		pool = CarCatalog.of_rarity("common")
	var car: Dictionary = pool[_rng.randi_range(0, pool.size() - 1)]
	var is_new: bool = SaveManager.add_car(car["id"])
	var back: int = 0
	if not is_new:
		back = refund()
		SaveManager.add_credits(back)
	SaveManager.set_stat("spins_done", int(SaveManager.stat("spins_done", 0)) + 1)
	var result: Dictionary = {"car_id": car["id"], "rarity": rarity, "is_new": is_new, "refund": back, "used_free_spin": free}
	spun.emit(result)
	return result


func roll_rarity() -> String:
	var total: float = 0.0
	for r: String in odds:
		total += float(odds[r])
	var x: float = _rng.randf() * total
	for r: String in odds:
		x -= float(odds[r])
		if x <= 0.0:
			return r
	return "common"


## A random car with the same odds (for the cards rolling past in the spin animation).
func random_car() -> Dictionary:
	var pool: Array[Dictionary] = CarCatalog.of_rarity(roll_rarity())
	return pool[_rng.randi_range(0, pool.size() - 1)] if not pool.is_empty() else CarCatalog.cars()[0]


## Odds in percent, in display order.
func odds_list() -> Array:
	var out: Array = []
	var total: float = 0.0
	for r: String in odds:
		total += float(odds[r])
	for r: String in odds:
		out.append([r, float(odds[r]) * 100.0 / total])
	return out
