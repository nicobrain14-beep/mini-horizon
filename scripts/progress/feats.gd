class_name Feats
extends Node
## Hazañas: goals over the whole game (kilometres, wins, stars, jumps, roads driven...). In the world this node keeps
## the numbers they need (SaveManager stats) and pays each one when it is reached; the menu's Hazañas page shows them.

signal reached(feat: Dictionary)

## id, name, what to do, what it counts (value()), the goal, credits, and how the number is written.
const LIST: Array = [
	{"id": "km50", "name": "Primeros kilómetros", "text": "Maneja 50 km", "of": "km", "goal": 50, "cr": 3000, "unit": "km"},
	{"id": "km300", "name": "Trotamundos", "text": "Maneja 300 km", "of": "km", "goal": 300, "cr": 15000, "unit": "km"},
	{"id": "roads25", "name": "Explorador", "text": "Recorre el 25 % de los caminos", "of": "roads", "goal": 25, "cr": 6000, "unit": "%"},
	{"id": "roads100", "name": "Me sé todos los caminos", "text": "Recorre todos los caminos del valle", "of": "roads", "goal": 99, "cr": 60000, "unit": "%"},
	{"id": "fast250", "name": "A todo lo que da", "text": "Alcanza 250 km/h", "of": "top_speed", "goal": 250, "cr": 5000, "unit": "km/h"},
	{"id": "fast320", "name": "Bala de plata", "text": "Alcanza 320 km/h", "of": "top_speed", "goal": 320, "cr": 20000, "unit": "km/h"},
	{"id": "jump40", "name": "Con alas", "text": "Salta 40 m", "of": "best_jump", "goal": 40, "cr": 6000, "unit": "m"},
	{"id": "drift3", "name": "De ladito", "text": "Un derrape de 1,500 puntos", "of": "best_drift", "goal": 1500, "cr": 5000, "unit": "pts"},
	{"id": "near100", "name": "Por un pelito", "text": "100 casi choques", "of": "near_misses", "goal": 100, "cr": 8000, "unit": ""},
	{"id": "chain20", "name": "En racha", "text": "Cobra una cadena de 20,000 de Fama", "of": "best_chain", "goal": 20000, "cr": 10000, "unit": ""},
	{"id": "win1", "name": "Primer lugar", "text": "Gana una carrera", "of": "races_won", "goal": 1, "cr": 3000, "unit": ""},
	{"id": "win6", "name": "Favorito del público", "text": "Gana 8 carreras distintas", "of": "races_won", "goal": 8, "cr": 15000, "unit": ""},
	{"id": "winall", "name": "Rey del valle", "text": "Gana todas las carreras", "of": "races_won", "goal": -1, "cr": 60000, "unit": ""},
	{"id": "legend", "name": "Leyenda viva", "text": "Véncele a La Leyenda", "of": "legend", "goal": 1, "cr": 20000, "unit": ""},
	{"id": "duel5", "name": "Cara a cara", "text": "Gánales a los 6 rivales del valle", "of": "duels_won", "goal": 6, "cr": 10000, "unit": ""},
	{"id": "stars12", "name": "Estrellado", "text": "Junta 12 estrellas en los retos", "of": "stars", "goal": 12, "cr": 8000, "unit": ""},
	{"id": "stars48", "name": "Cielo completo", "text": "Las 3 estrellas en todos los retos", "of": "stars", "goal": -1, "cr": 50000, "unit": ""},
	{"id": "boards", "name": "Rompeletreros", "text": "Rompe los 20 letreros de bonus", "of": "boards", "goal": -1, "cr": 20000, "unit": ""},
	{"id": "barns", "name": "Tesoros empolvados", "text": "Encuentra los graneros olvidados", "of": "barns", "goal": -1, "cr": 15000, "unit": ""},
	{"id": "views", "name": "Desde las alturas", "text": "Llega a todos los miradores", "of": "views", "goal": -1, "cr": 8000, "unit": ""},
	{"id": "story", "name": "Uno de los nuestros", "text": "Termina la historia del festival", "of": "missions", "goal": -1, "cr": 25000, "unit": ""},
	{"id": "cars10", "name": "Coleccionista", "text": "Ten 10 carros", "of": "cars", "goal": 10, "cr": 8000, "unit": ""},
	{"id": "cars40", "name": "Garage lleno", "text": "Ten 40 carros", "of": "cars", "goal": 40, "cr": 40000, "unit": ""},
	{"id": "photo5", "name": "Para el recuerdo", "text": "Toma 5 fotos en el Modo Foto", "of": "photos", "goal": 5, "cr": 4000, "unit": ""},
	{"id": "props200", "name": "Perdón, perdón", "text": "Tira 200 cosas de la calle", "of": "props", "goal": 200, "cr": 5000, "unit": ""},
	{"id": "night30", "name": "Ave nocturna", "text": "Maneja 40 km de noche", "of": "km_night", "goal": 40, "cr": 8000, "unit": "km"},
	{"id": "rain20", "name": "Bajo la lluvia", "text": "Maneja 20 km con el piso mojado", "of": "km_wet", "goal": 20, "cr": 8000, "unit": "km"},
	{"id": "fame15", "name": "Estrella del festival", "text": "Llega al nivel 15 de Fama", "of": "fame", "goal": 15, "cr": 20000, "unit": ""},
]

@export var car_path: NodePath
@export var check_seconds: float = 1.5

var _car: CarController
var _timer: float = 3.0
var _top: float = 0.0
var _last: Vector3
var _night: float = 0.0
var _wet: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_last = _car.global_position


## Counts with the skill chain (names and points of each skill).
func watch(chain: SkillChain) -> void:
	chain.skill_scored.connect(func(skill: String, points: int, _m: int) -> void:
		if skill.begins_with("CASI"):
			_add("near_misses", 1)
		elif skill.contains("DERRAPE"):
			_best("best_drift", points)
		elif skill.begins_with("SALTO"):
			_best("best_jump", int(skill.get_slice("  ", 1))))
	chain.chain_banked.connect(func(fame: int, _credits: int, _skills: int) -> void: _best("best_chain", fame))


static func _add(key: String, n: float) -> void:
	SaveManager.set_stat(key, float(SaveManager.stat(key, 0)) + n, false)


static func _best(key: String, v: float) -> void:
	if v > float(SaveManager.stat(key, 0)):
		SaveManager.set_stat(key, v, false)


func _physics_process(delta: float) -> void:
	var p := _car.global_position
	var step := Vector2(p.x - _last.x, p.z - _last.z).length()
	_last = p
	if step < 2.0:                                         # not a teleport
		if DayNight.night > 0.6:
			_night += step
		if CarController.wetness > 0.4:
			_wet += step
	if _car.air_time() == 0.0 and _car.global_basis.y.y > 0.7:
		_top = maxf(_top, _car.speed_kmh())
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = check_seconds
	_best("top_speed", _top)
	if _night > 200.0:
		_add("km_night", _night / 1000.0)
		_night = 0.0
	if _wet > 200.0:
		_add("km_wet", _wet / 1000.0)
		_wet = 0.0
	if RaceManager.is_racing():                            # said after the race
		return
	for f: Dictionary in LIST:
		if not is_done(f["id"]) and value(f["of"]) >= goal(f):
			SaveManager.finish_feat(f["id"])
			SaveManager.add_credits(int(f["cr"]))
			reached.emit(f)
			return                                         # one at a time


static func is_done(id: String) -> bool:
	return SaveManager.feat_done(id)


static func done_count() -> int:
	return LIST.filter(func(f: Dictionary) -> bool: return is_done(f["id"])).size()


## A goal of -1 means all there are.
static func goal(f: Dictionary) -> float:
	if int(f["goal"]) >= 0:
		return float(f["goal"])
	match String(f["of"]):
		"races_won": return RaceManager.races.values().filter(func(r: Dictionary) -> bool: return not r.has("duel")).size()
		"stars": return MapData.challenges.values().filter(func(c: Dictionary) -> bool: return c.has("stars")).size() * 3
		"boards": return _kind("letrero").size()
		"barns": return _kind("granero").size()
		"views": return _kind("mirador").size()
		"missions": return MapData.mission_order.size()
	return 1.0


static func _kind(kind: String) -> Array:
	return MapData.challenges.values().filter(func(c: Dictionary) -> bool: return String(c["kind"]) == kind)


static func _found(kind: String) -> int:
	return _kind(kind).filter(func(c: Dictionary) -> bool: return bool(SaveManager.challenge_record(c["id"]).get("found", false))).size()


static func value(of: String) -> float:
	match of:
		"roads": return float(SaveManager.stat("roads", 0.0)) * 100.0
		"races_won": return RaceManager.wins_on("")
		"duels_won":
			return RaceManager.races.keys().filter(func(id: String) -> bool:
				return RaceManager.races[id].has("duel") and int(SaveManager.race_record(id).get("wins", 0)) > 0).size()
		"legend": return minf(float(SaveManager.race_record("leyenda").get("wins", 0)), 1.0)
		"stars":
			var n := 0
			for id: String in MapData.challenges:
				n += int(SaveManager.challenge_record(id).get("stars", 0))
			return n
		"boards": return _found("letrero")
		"barns": return _found("granero")
		"views": return _found("mirador")
		"missions": return MapData.mission_order.filter(func(id: String) -> bool: return SaveManager.mission_done(id)).size()
		"cars": return SaveManager.owned_cars().size()
		"fame": return SaveManager.fame_level()
	return float(SaveManager.stat(of, 0))
