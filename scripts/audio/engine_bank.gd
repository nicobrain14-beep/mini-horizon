class_name EngineBank
extends RefCounted
## The engine loops (assets/audio/engine, made by tools/audio/build_engines.py): one family per kind of
## motor, each with loops at several rpm on the throttle ("on") and off it ("off"). Picks the family of a
## catalogue car from its body and power.

const DIR: String = "res://assets/audio/engine/"

static var _banks: Dictionary = {}
static var _info: Dictionary = {}


## i4, boxer, i6, v8, v12 or small (carts and tiny motors).
static func family_for(car: Dictionary) -> String:
	var body: String = car.get("body", "sedan")
	var hp: float = float(car.get("hp", 150))
	match body:
		"cart":
			return "small"
		"super", "race":
			return "v12"
		"muscle", "hotrod", "truck":
			return "v8"
		"van":
			return "v8" if hp >= 180.0 else "boxer"
		"pickup", "offroad":
			return "v8" if hp >= 180.0 else "i4"
		"sport":
			return "i6" if hp >= 200.0 else "i4"
		"rally":
			return "i6" if hp >= 300.0 else "i4"
		"classic":
			return "i6" if hp >= 120.0 else "boxer"
		"compact":
			return "boxer" if hp <= 75.0 else "i4"
	return "v8" if hp >= 215.0 else ("i6" if hp >= 165.0 else "i4")


## [{"stream": AudioStreamWAV, "rpm": float}, ...] from low to high rpm.
static func layers(family: String, kind: String) -> Array:
	var key := family + ":" + kind
	if _banks.has(key):
		return _banks[key]
	if _info.is_empty():
		_info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "engines.json"))
	var out: Array = []
	for e: Dictionary in (_info.get(family, _info["i4"]) as Dictionary)[kind]:
		var s := load(DIR + String(e["file"])) as AudioStreamWAV
		if s == null:
			continue
		s = s.duplicate()
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = int(round(s.get_length() * s.mix_rate))
		out.append({"stream": s, "rpm": float(e["rpm"])})
	_banks[key] = out
	return out
