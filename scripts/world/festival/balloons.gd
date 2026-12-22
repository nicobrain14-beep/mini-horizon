class_name Balloons
extends Node3D
## Hot-air balloons over the valley: they drift slowly in wide circles, bob, and at night their burners light the
## cloth from inside. One mesh each, no shadows, seen from kilometres away.

## Where: x, z, metres over the ground, radius of the drift.
@export var spots: Array[Vector4] = [Vector4(-330, 30, 62, 60), Vector4(-560, 60, 95, 90), Vector4(-250, -230, 130, 120), Vector4(-1450, 1150, 120, 160),
		Vector4(-1750, -300, 110, 150), Vector4(520, 420, 140, 170), Vector4(-820, 760, 105, 140)]
@export var view: float = 3200.0
@export var turn_minutes: float = 9.0

var _nodes: Array[Node3D] = []
var _base: Array[Vector4] = []
var _t: float = 0.0


func build(world: Node) -> void:
	var names := ["balloon_a", "balloon_b", "balloon_c"]
	for i in spots.size():
		var s := spots[i]
		var mi := KitMaterials.place(self, names[i % 3], Transform3D(), view, false, false)
		_base.append(Vector4(s.x, float(world.call(&"height_at", s.x, s.y)) + s.z, s.y, s.w))
		_nodes.append(mi)
	_t = randf() * 600.0


func _process(delta: float) -> void:
	_t += delta
	for i in _nodes.size():
		var b := _base[i]
		var a := _t / (turn_minutes * 60.0) * TAU + i * 2.1
		_nodes[i].position = Vector3(b.x + cos(a) * b.w, b.y + sin(_t * 0.11 + i * 1.7) * 7.0, b.z + sin(a) * b.w * 0.7)
		_nodes[i].rotation = Vector3(sin(_t * 0.31 + i) * 0.02, _t * 0.02 + i, cos(_t * 0.27 + i) * 0.02)
