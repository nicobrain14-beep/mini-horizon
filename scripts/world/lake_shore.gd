class_name LakeShore
extends Node3D
## The fishermen's shore of Tlacotal (data: assets/world/godot/shore.json, tools/world/build_shore.py; models:
## tools/festival/build_lake.py): piers, painted boats rocking on the lake, palm shelters, nets hung out to dry, and
## the people who stand around there.

@export_group("Boats")
@export var heave: float = 0.045            ## metres up and down
@export var roll: float = 0.035             ## radians from side to side
@export var pace: float = 1.15              ## rad/s
@export var move_within: float = 260.0      ## boats farther than this from the camera keep still
@export_group("How far each thing is seen")
@export var views: Dictionary = {"muelle": 1500.0, "palapa": 900.0, "redes": 260.0, "boat": 900.0}

var _boats: Array[Node3D] = []
var _rest: Array[Transform3D] = []


func build(path: String, places: NpcPlaces) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	var d: Dictionary = data
	for m: Dictionary in d.get("things", []):
		var model := String(m["model"])
		var boat := model.begins_with("lancha")
		var t := Transform3D(Basis(Vector3.UP, float(m["yaw"])), Vector3(m["x"], m["y"], m["z"]))
		if boat and not bool(m.get("afloat", true)):                     # pulled up on the sand: rests on one side
			t.basis = t.basis * Basis(Vector3.BACK, 0.14)
		var mi := KitMaterials.place(self, model, t, float(views["boat" if boat else model]), model != "redes", model != "redes")
		if boat and bool(m.get("afloat", true)):
			_boats.append(mi)
			_rest.append(t)
	places.add_meeting(d.get("people", []))


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _boats.is_empty() or cam.global_position.distance_to(_rest[0].origin) > move_within + 700.0:
		return
	var t := Time.get_ticks_msec() * 0.001 * pace
	for i in _boats.size():
		if cam.global_position.distance_to(_rest[i].origin) > move_within:
			continue
		var a := t + float(i) * 1.7
		_boats[i].transform = Transform3D(_rest[i].basis * Basis(Vector3.BACK, sin(a) * roll) * Basis(Vector3.RIGHT, sin(a * 0.73 + 0.6) * roll * 0.45),
				_rest[i].origin + Vector3(0.0, sin(a * 0.81) * heave, 0.0))
