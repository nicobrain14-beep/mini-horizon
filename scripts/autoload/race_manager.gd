extends Node
## RaceManager (autoload): the races of Valle Alto and the player's records in them.
## - Reads assets/world/races.json (tools/world/build_races.py): each race's route, laps, checkpoints and
##   surface. Their map events move to the start line (and new races get their own event).
## - Knows whether a race is running (the HUD, the rewards for driving and the pause menu ask).
## - Works out the prize at the finish and keeps the best time, best place and wins (SaveManager).
## The race itself (grid, rivals, countdown, checkpoints) is a RaceSession in the world.

signal race_started(race_id: String)
signal race_ended(race_id: String)
signal restart_requested                     ## pause menu: start the same race again
signal quit_requested                        ## pause menu: leave the race
signal race_unlocked(race_id: String)        ## a race that waited for wins (La Leyenda) is open now

const RACES_PATH: String = MapData.WORLD_DIR + "races.json"
const SURFACE_NAMES: Dictionary = {"asphalt": "Asfalto", "dirt": "Tierra"}

@export_group("Prizes")
## Share of the event's reward paid in credits (events list big round numbers; this keeps a win
## worth one or two car spins).
@export var reward_scale: float = 0.3
## Share of the prize for each place (1st, 2nd, ...); places past the list get the last one.
@export var place_shares: PackedFloat32Array = PackedFloat32Array([1.0, 0.6, 0.4, 0.25, 0.15, 0.1])
@export var first_win_spins: int = 1         ## free car spins for winning a race the first time
@export_group("Rivals")
@export var rival_names: PackedStringArray = PackedStringArray(["Ximena", "Toño", "Lupita", "El Chato", "Rigo", "Itzel",
		"Memo", "La Güera", "Paco", "Nayeli", "Beto", "Citlali", "Chuy", "Fer", "Quique", "Marisol", "Don Fito", "Yaz"])

var races: Dictionary = {}                   # race id -> data from races.json
var step: float = 3.0
var current: String = ""                     # the race running now ("" in free roam)
var _routes: Dictionary = {}


func _ready() -> void:
	var f := FileAccess.open(RACES_PATH, FileAccess.READ)
	if f == null:
		push_warning("RaceManager: no %s" % RACES_PATH)
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if not data is Dictionary:
		push_error("RaceManager: bad JSON in %s" % RACES_PATH)
		return
	step = float(data.get("step", 3.0))
	for r: Dictionary in data["races"]:
		races[r["id"]] = r
	_update_map_events()


## Each race's map event sits on its start line; races without an event get one; won races show a tick.
func _update_map_events() -> void:
	for id: String in races:
		var r: Dictionary = races[id]
		var ev: Dictionary = r.get("event_data", {})
		var existing := MapData.event_by_id(String(r["event"]))
		if existing.is_empty():
			existing = ev.duplicate()
			MapData.events.append(existing)
		else:
			for k: String in ev:
				existing[k] = ev[k]
			existing.erase("route")
		existing["race"] = id
		if int(SaveManager.race_record(id).get("wins", 0)) > 0:
			existing["status"] = "completed"
	refresh_unlocks()


## Races that open after some wins (data "unlock": {surface, wins}): locked until then.
func is_locked(id: String) -> bool:
	var u: Dictionary = races.get(id, {}).get("unlock", {})
	if u.is_empty():
		return false
	return wins_on(String(u.get("surface", "asphalt")), id) < int(u.get("wins", 1))


## How many races on this surface the player has won (each race counts once).
func wins_on(surface: String, except: String = "") -> int:
	var n := 0
	for id: String in races:
		if id != except and String(races[id].get("surface", "asphalt")) == surface \
				and int(SaveManager.race_record(id).get("wins", 0)) > 0:
			n += 1
	return n


func refresh_unlocks() -> void:
	for id: String in races:
		if not races[id].has("unlock"):
			continue
		var ev := event_of(id)
		var u: Dictionary = races[id]["unlock"]
		if is_locked(id):
			ev["status"] = "locked"
			ev["requires"] = "Gana %d carreras de %s (llevas %d)" % [int(u.get("wins", 1)),
					String(SURFACE_NAMES.get(u.get("surface", "asphalt"), "asfalto")).to_lower(), wins_on(String(u.get("surface", "asphalt")), id)]
		elif ev.get("status", "") == "locked":
			ev["status"] = "available"
			ev.erase("requires")
			race_unlocked.emit(id)


func is_racing() -> bool:
	return current != ""


func race(id: String) -> Dictionary:
	return races.get(id, {})


## The race that starts at a map event ("" if none).
func race_for_event(event_id: String) -> String:
	for id: String in races:
		if races[id]["event"] == event_id:
			return id
	return ""


func event_of(id: String) -> Dictionary:
	return MapData.event_by_id(String(races[id]["event"])) if races.has(id) else {}


func route(id: String) -> RaceRoute:
	if not _routes.has(id):
		_routes[id] = RaceRoute.from_dict(races[id], step)
	return _routes[id]


## "Sprint · 3.4 km" or "Circuito · 3 vueltas de 1.2 km".
func describe(id: String) -> String:
	var r: Dictionary = races[id]
	var laps := int(r["laps"])
	if laps > 1:
		return "Circuito · %d vueltas de %s" % [laps, format_km(float(r["length"]))]
	return "Sprint · %s" % format_km(float(r.get("finish_d", r["length"])) - float(r.get("start_d", 0.0)))


static func format_km(m: float) -> String:
	return ("%.1f km" % (m / 1000.0)) if m >= 1000.0 else ("%d m" % int(m))


static func format_time(t: float) -> String:
	if t < 0.0:
		return "--:--.--"
	var m := int(t / 60.0)
	var s := t - m * 60.0
	return "%d:%05.2f" % [m, s]


## Credits for finishing in `place` (1 = first).
func prize(id: String, place: int) -> int:
	var base := float(event_of(id).get("reward", 8000)) * reward_scale
	var share := place_shares[clampi(place - 1, 0, place_shares.size() - 1)]
	return int(round(base * share / 50.0)) * 50


func begin(id: String) -> void:
	current = id
	race_started.emit(id)


func end() -> void:
	var id := current
	current = ""
	race_ended.emit(id)


## Saves the player's result and pays the prize. Returns what happened:
## {credits, spins, new_record, first_win, best, place}.
func submit_result(id: String, time: float, place: int) -> Dictionary:
	var rec := SaveManager.race_record(id).duplicate()
	var best := float(rec.get("best", -1.0))
	var out := {"credits": prize(id, place), "spins": 0, "new_record": false, "first_win": false, "place": place}
	if best < 0.0 or time < best:
		rec["best"] = time
		out["new_record"] = best >= 0.0
		best = time
	out["best"] = best
	rec["best_pos"] = mini(int(rec.get("best_pos", 99)), place)
	rec["runs"] = int(rec.get("runs", 0)) + 1
	if place == 1:
		if int(rec.get("wins", 0)) == 0:
			out["first_win"] = true
			out["spins"] = first_win_spins
		rec["wins"] = int(rec.get("wins", 0)) + 1
		var ev := event_of(id)
		if not ev.is_empty():
			ev["status"] = "completed"
	SaveManager.set_race_record(id, rec)
	refresh_unlocks()
	SaveManager.add_credits(int(out["credits"]))
	if int(out["spins"]) > 0:
		SaveManager.add_spins(int(out["spins"]))
	return out
