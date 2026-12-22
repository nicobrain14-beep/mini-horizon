extends Node
## The player's progress, saved to user://save.json: credits, free spins, cars owned, the car in
## use, skins bought and the skin of each car, Fama (experience and level), events discovered,
## challenge records, missions done, secret-car progress and settings. Other systems change it through
## these functions and listen to the signals.

signal credits_changed(credits: int)
signal spins_changed(spins: int)
signal cars_changed
signal selected_car_changed(car_id: String)
signal skins_changed
signal fame_changed(level: int, xp: int, need: int)
signal setting_changed(key: String)
signal level_up(level: int, spins: int)       ## a new Fama level (and the free spins it gave)

const SAVE_PATH: String = "user://save.json"
const VERSION: int = 1

@export var starting_credits: int = 6000
@export var starting_spins: int = 3
@export var starter_car: String = "hayate_sedan"
@export_group("Fama")
## Fama needed to go from level 1 to 2; each level after needs level_step more, up to level_max_need.
@export var level_base: int = 3000
@export var level_step: int = 750
@export var level_max_need: int = 15000
@export var spins_per_level: int = 1

var data: Dictionary = {}
var seen_roads: Dictionary = {}                 ## stretches of road driven (RoadDiscovery), saved as a list


func _ready() -> void:
	load_game()


func load_game() -> void:
	data = _fresh()
	if FileAccess.file_exists(SAVE_PATH):
		var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if d is Dictionary:
			for k: String in (d as Dictionary):
				data[k] = d[k]
	seen_roads.clear()
	for id: Variant in data.get("roads", []):
		seen_roads[int(id)] = true
	# keep the save valid if cars were renamed or removed
	var owned: Array = data["cars"]
	for id: Variant in owned.duplicate():
		if not CarCatalog.has_car(String(id)):
			owned.erase(id)
	if owned.is_empty() and CarCatalog.has_car(starter_car):
		owned.append(starter_car)
	if not String(data["selected_car"]) in owned and not owned.is_empty():
		data["selected_car"] = owned[0]


## Written to a second file first and then swapped in, so a crash or a full disk never leaves half a save.
func save_game() -> void:
	data["roads"] = seen_roads.keys()
	var temp := SAVE_PATH + ".new"
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return
	var written := f.store_string(JSON.stringify(data, "\t"))
	f.close()
	if written:
		DirAccess.rename_absolute(temp, SAVE_PATH)


func reset_game() -> void:
	var settings: Dictionary = data.get("settings", {})
	data = _fresh()
	(data["settings"] as Dictionary).merge(settings, true)       # the progress goes, the settings stay
	seen_roads.clear()
	if CarCatalog.has_car(starter_car):
		(data["cars"] as Array).append(starter_car)
	save_game()
	credits_changed.emit(credits())
	spins_changed.emit(spins())
	cars_changed.emit()
	skins_changed.emit()
	selected_car_changed.emit(selected_car())


func _fresh() -> Dictionary:
	return {
		"version": VERSION,
		"credits": starting_credits,
		"spins": starting_spins,
		"cars": [],
		"selected_car": starter_car,
		"skins": [CarSkins.DEFAULT_SKIN],
		"equipped": {},
		"secrets": {},
		"feats": [],
		"roads": [],
		"races": {},
		"fame": {"level": 1, "xp": 0, "total": 0},
		"discovered": [],
		"challenges": {},
		"missions": {},
		"stats": {"spins_done": 0, "km": 0.0},
		"settings": {"quality": 1, "fullscreen": false, "show_fps": false},
	}


# ---------------------------------------------------------------- money and spins
func credits() -> int:
	return int(data["credits"])


func add_credits(amount: int) -> void:
	data["credits"] = credits() + amount
	save_game()
	credits_changed.emit(credits())


func spend_credits(amount: int) -> bool:
	if credits() < amount:
		return false
	data["credits"] = credits() - amount
	save_game()
	credits_changed.emit(credits())
	return true


func spins() -> int:
	return int(data["spins"])


func add_spins(n: int) -> void:
	data["spins"] = spins() + n
	save_game()
	spins_changed.emit(spins())


func use_spin() -> bool:
	if spins() <= 0:
		return false
	data["spins"] = spins() - 1
	save_game()
	spins_changed.emit(spins())
	return true


# ---------------------------------------------------------------- cars
func owned_cars() -> Array:
	return data["cars"]


func owns_car(id: String) -> bool:
	return id in (data["cars"] as Array)


## Adds a car; returns false if it was already owned.
func add_car(id: String) -> bool:
	if owns_car(id):
		return false
	(data["cars"] as Array).append(id)
	save_game()
	cars_changed.emit()
	return true


func selected_car() -> String:
	return String(data["selected_car"])


func select_car(id: String) -> void:
	if not owns_car(id):
		return
	data["selected_car"] = id
	save_game()
	selected_car_changed.emit(id)


# ---------------------------------------------------------------- skins
func owns_skin(id: String) -> bool:
	return id in (data["skins"] as Array)


func buy_skin(id: String) -> bool:
	if owns_skin(id):
		return true
	if not spend_credits(int(CarSkins.get_skin(id)["price"])):
		return false
	(data["skins"] as Array).append(id)
	save_game()
	skins_changed.emit()
	return true


func equipped_skin(car_id: String) -> String:
	return String((data["equipped"] as Dictionary).get(car_id, CarSkins.DEFAULT_SKIN))


func equip_skin(car_id: String, skin_id: String) -> void:
	if not owns_skin(skin_id):
		return
	(data["equipped"] as Dictionary)[car_id] = skin_id
	save_game()
	skins_changed.emit()


# ---------------------------------------------------------------- races
## A race's record: {"best": seconds, "best_pos": place, "wins": count, "runs": count}; empty if never run.
func race_record(race_id: String) -> Dictionary:
	return (data["races"] as Dictionary).get(race_id, {})


func set_race_record(race_id: String, record: Dictionary) -> void:
	(data["races"] as Dictionary)[race_id] = record
	save_game()


# ---------------------------------------------------------------- Fama, discoveries, challenges, missions
func fame_level() -> int:
	return int((data["fame"] as Dictionary).get("level", 1))


## Fama earned inside the current level.
func fame_xp() -> int:
	return int((data["fame"] as Dictionary).get("xp", 0))


## Fama needed to go from `level` to the next one.
func level_need(level: int) -> int:
	return mini(level_base + level_step * (level - 1), level_max_need)


## Adds Fama; every level reached gives free spins. Returns how many levels were gained.
func add_fame(points: int) -> int:
	if points <= 0:
		return 0
	var f: Dictionary = data["fame"]
	var level := fame_level()
	var xp := fame_xp() + points
	var gained := 0
	while xp >= level_need(level):
		xp -= level_need(level)
		level += 1
		gained += 1
	f["level"] = level
	f["xp"] = xp
	f["total"] = int(f.get("total", 0)) + points
	if gained > 0:
		data["spins"] = spins() + gained * spins_per_level
	save_game()
	fame_changed.emit(level, xp, level_need(level))
	if gained > 0:
		spins_changed.emit(spins())
		level_up.emit(level, gained * spins_per_level)
	return gained


func is_discovered(event_id: String) -> bool:
	return event_id in (data["discovered"] as Array)


## Marks an event as found; false if it already was.
func discover(event_id: String) -> bool:
	if is_discovered(event_id):
		return false
	(data["discovered"] as Array).append(event_id)
	save_game()
	return true


## A challenge's record: {"best": value, "stars": 0..3, "runs": count}; empty if never done.
func challenge_record(challenge_id: String) -> Dictionary:
	return (data["challenges"] as Dictionary).get(challenge_id, {})


func set_challenge_record(challenge_id: String, record: Dictionary) -> void:
	(data["challenges"] as Dictionary)[challenge_id] = record
	save_game()


func mission_done(mission_id: String) -> bool:
	return bool((data["missions"] as Dictionary).get(mission_id, {}).get("done", false))


func mission_record(mission_id: String) -> Dictionary:
	return (data["missions"] as Dictionary).get(mission_id, {})


func set_mission_record(mission_id: String, record: Dictionary) -> void:
	(data["missions"] as Dictionary)[mission_id] = record
	save_game()


# ---------------------------------------------------------------- secrets, stats, settings
func secret_progress(key: String, default: Variant = null) -> Variant:
	return (data["secrets"] as Dictionary).get(key, default)


func set_secret_progress(key: String, value: Variant) -> void:
	(data["secrets"] as Dictionary)[key] = value
	save_game()


func stat(key: String, default: Variant = 0) -> Variant:
	return (data["stats"] as Dictionary).get(key, default)


func set_stat(key: String, value: Variant, write: bool = true) -> void:
	(data["stats"] as Dictionary)[key] = value
	if write:
		save_game()


func feat_done(id: String) -> bool:
	return id in (data.get("feats", []) as Array)


func finish_feat(id: String) -> void:
	if not data.has("feats"):
		data["feats"] = []
	(data["feats"] as Array).append(id)
	save_game()


func setting(key: String, default: Variant = null) -> Variant:
	return (data["settings"] as Dictionary).get(key, default)


func set_setting(key: String, value: Variant) -> void:
	(data["settings"] as Dictionary)[key] = value
	save_game()
	setting_changed.emit(key)
