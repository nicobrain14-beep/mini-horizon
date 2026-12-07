class_name CarCatalog
extends RefCounted
## Every car of the game (assets/data/cars.json, made by tools/cars/build_cars.py): name,
## rarity, body type, power, weight, drive, top speed, colour, model and size. Also the
## rarity names and colours, and the stats shown in the menus (0..10 bars and a class).

const DATA_PATH: String = "res://assets/data/cars.json"
const THUMBS_DIR: String = "res://assets/ui/cars/"
const RARITIES: Array[String] = ["common", "rare", "epic", "legendary", "mythic", "secret"]
const RARITY_NAMES: Dictionary = {
	"common": "Común", "rare": "Raro", "epic": "Épico", "legendary": "Legendario", "mythic": "Mítico", "secret": "Secreto",
}
const RARITY_COLORS: Dictionary = {
	"common": Color("#9aa5b1"), "rare": Color("#3d8bfd"), "epic": Color("#a24bff"),
	"legendary": Color("#ffb020"), "mythic": Color("#ff3b6b"), "secret": Color("#17e0b5"),
}
const BODY_NAMES: Dictionary = {
	"sedan": "Sedán", "sport": "Deportivo", "compact": "Compacto", "muscle": "Muscle", "van": "Camioneta",
	"classic": "Clásico", "offroad": "Todo terreno", "race": "Carreras", "rally": "Rally", "hotrod": "Hot rod",
	"super": "Superdeportivo", "pickup": "Pickup", "cart": "Carrito", "truck": "Camión",
}
const CLASSES: Array[String] = ["D", "C", "B", "A", "S1", "S2", "X"]

static var _cars: Array[Dictionary] = []
static var _by_id: Dictionary = {}


static func cars() -> Array[Dictionary]:
	if _cars.is_empty():
		_load()
	return _cars


static func has_car(id: String) -> bool:
	cars()
	return _by_id.has(id)


static func get_car(id: String) -> Dictionary:
	cars()
	return _by_id.get(id, {})


static func of_rarity(rarity: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in cars():
		if c["rarity"] == rarity:
			out.append(c)
	return out


static func display_name(c: Dictionary) -> String:
	return "%s %s" % [c.get("brand", ""), c.get("model", "")]


static func thumbnail(id: String) -> Texture2D:
	var p: String = THUMBS_DIR + id + ".png"
	return load(p) as Texture2D if ResourceLoader.exists(p) else null


## Bars from 0 to 10 and an overall rating (100..999) with its class letter.
static func stats(c: Dictionary) -> Dictionary:
	var hp: float = float(c.get("hp", 150))
	var mass: float = float(c.get("mass", 1300))
	var top: float = float(c.get("top_kmh", 200))
	var grip: float = CarTuning.base_grip(c)
	var hp_t: float = hp / (mass / 1000.0)                       # hp per tonne
	var speed_s: float = clampf(remap(top, 60.0, 330.0, 1.0, 10.0), 1.0, 10.0)
	var accel_s: float = clampf(remap(log(maxf(hp_t, 10.0)), log(25.0), log(450.0), 1.0, 10.0), 1.0, 10.0)
	var handling_s: float = clampf(remap(grip - (mass - 1200.0) / 4000.0, 0.95, 1.6, 1.0, 10.0), 1.0, 10.0)
	var brake_s: float = clampf(remap(grip * 1.4 - mass / 2500.0, 0.8, 1.95, 1.0, 10.0), 1.0, 10.0)
	var rating: int = clampi(int(100.0 + (speed_s * 0.3 + accel_s * 0.3 + handling_s * 0.25 + brake_s * 0.15) * 90.0), 100, 999)
	var cls: String = CLASSES[clampi((rating - 300) / 100, 0, CLASSES.size() - 1)]
	return {"velocidad": speed_s, "aceleracion": accel_s, "manejo": handling_s, "frenos": brake_s, "rating": rating, "class": cls}


static func _load() -> void:
	_cars.clear()
	_by_id.clear()
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("CarCatalog: no " + DATA_PATH)
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if not data is Dictionary:
		push_error("CarCatalog: bad " + DATA_PATH)
		return
	for c: Variant in (data as Dictionary).get("cars", []):
		_cars.append(c as Dictionary)
		_by_id[(c as Dictionary)["id"]] = c
