class_name StreetGarlands
extends Node3D
## Papel picado from facade to facade over the streets of San Lucero and Tlacotal (tools/world/build_garlands.py):
## one mesh per group of strings, seen from up to `view` metres.

@export var view: float = 240.0
@export var sag: float = 0.55


func build(path: String) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is not Dictionary:
		return
	for group: Array in (data as Dictionary)["groups"]:
		var strings: Array = []
		var middle := Vector3.ZERO
		for s: Array in group:
			var a := Vector3(s[0], s[1], s[2])
			var b := Vector3(s[3], s[4], s[5])
			middle += (a + b) * 0.5 / group.size()
			strings.append([a, b])
		for i in strings.size():
			strings[i] = [strings[i][0] - middle, strings[i][1] - middle]
		var mi := Garland.papel_picado(strings, sag, 0.52, 0.4, 0.07)
		mi.position = middle
		mi.visibility_range_end = view
		add_child(mi)
