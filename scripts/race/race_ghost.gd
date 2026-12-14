class_name RaceGhost
extends Node3D
## The player's best run of a race, as a see-through car that drives it again (idea 27, "Contra tu
## Fantasma"). While racing, the player's car body is recorded a few times a second; when a run sets the
## best time it is saved (user://ghosts/<race>.ghost: the car, the time and the samples). In the next run
## the ghost car follows the saved samples on the race clock (no collision, no shadow).

const DIR: String = "user://ghosts/"
const STRIDE: int = 8                           # t, x, y, z, qx, qy, qz, qw

@export var interval: float = 0.1               ## seconds between recorded samples
@export var see_through: float = 0.6            ## 0 solid .. 1 invisible
@export var linger_seconds: float = 2.0         ## the ghost stays this long after its finish

var best_time: float = -1.0
var car_id: String = ""

var _rec := PackedFloat32Array()
var _play := PackedFloat32Array()
var _model: CarModel
var _cursor: int = 0


static func path_for(race_id: String) -> String:
	return DIR + race_id + ".ghost"


## The saved best run of `race_id` (false if there is none yet).
func load_run(race_id: String) -> bool:
	_play = PackedFloat32Array()
	best_time = -1.0
	var f := FileAccess.open(path_for(race_id), FileAccess.READ)
	if f == null:
		return false
	var d: Variant = f.get_var()
	if not d is Dictionary or not (d as Dictionary).has("samples"):
		return false
	_play = (d as Dictionary)["samples"]
	best_time = float((d as Dictionary).get("time", -1.0))
	car_id = String((d as Dictionary).get("car", ""))
	return _play.size() >= STRIDE * 2


func has_run() -> bool:
	return _play.size() >= STRIDE * 2


func start_recording() -> void:
	_rec = PackedFloat32Array()


## One sample of the player's car body at race time `t` (kept only every `interval` seconds).
func record(t: float, body: Transform3D) -> void:
	var n := _rec.size()
	if n >= STRIDE and t - _rec[n - STRIDE] < interval:
		return
	var q := body.basis.get_rotation_quaternion()
	_rec.append_array(PackedFloat32Array([t, body.origin.x, body.origin.y, body.origin.z, q.x, q.y, q.z, q.w]))


## Saves the run just recorded as the race's best.
func save_run(race_id: String, time: float, p_car_id: String) -> void:
	if _rec.size() < STRIDE * 2:
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(path_for(race_id), FileAccess.WRITE)
	if f == null:
		push_warning("RaceGhost: cannot write %s" % path_for(race_id))
		return
	f.store_var({"car": p_car_id, "time": time, "samples": _rec})
	_play = _rec.duplicate()
	best_time = time
	car_id = p_car_id


## Shows the ghost car (the car the best run was driven with).
func show_ghost() -> void:
	hide_ghost()
	if not has_run():
		return
	var spec := CarCatalog.get_car(car_id)
	if spec.is_empty() or not ResourceLoader.exists(String(spec["scene"])):
		spec = CarCatalog.get_car(SaveManager.selected_car())
	if spec.is_empty():
		return
	_model = CarModel.new()
	_model.name = "GhostCar"
	_model.paint_color = Color(0.55, 0.85, 1.0)
	add_child(_model)
	_model.load_model(load(String(spec["scene"])) as PackedScene)
	_ghostly(_model)
	_cursor = 0
	update(0.0)


func hide_ghost() -> void:
	if _model:
		_model.queue_free()
		_model = null


## Moves the ghost to where the best run was at race time t.
func update(t: float) -> void:
	if _model == null:
		return
	var n := _play.size() / STRIDE
	if t > _play[(n - 1) * STRIDE] + linger_seconds:
		_model.visible = false
		return
	_model.visible = true
	while _cursor < n - 2 and _play[(_cursor + 1) * STRIDE] <= t:
		_cursor += 1
	while _cursor > 0 and _play[_cursor * STRIDE] > t:
		_cursor -= 1
	var a := _cursor * STRIDE
	var b := mini(_cursor + 1, n - 1) * STRIDE
	var ta := _play[a]
	var tb := _play[b]
	var k := clampf((t - ta) / maxf(tb - ta, 0.0001), 0.0, 1.0)
	var pa := Vector3(_play[a + 1], _play[a + 2], _play[a + 3])
	var pb := Vector3(_play[b + 1], _play[b + 2], _play[b + 3])
	var qa := Quaternion(_play[a + 4], _play[a + 5], _play[a + 6], _play[a + 7])
	var qb := Quaternion(_play[b + 4], _play[b + 5], _play[b + 6], _play[b + 7])
	_model.global_transform = Transform3D(Basis(qa.slerp(qb, k)), pa.lerp(pb, k))


func _ghostly(n: Node) -> void:
	if n is GeometryInstance3D:
		var g := n as GeometryInstance3D
		g.transparency = see_through
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_ghostly(c)
