class_name CarDetail
extends Node3D
## Small things that make every car sit in the world: a soft dark patch under it (so it never looks like it
## floats, also at night and under clouds) and rims that blur when the wheels turn fast.

@export_group("Shadow under the car")
@export_range(0.0, 1.0) var shadow_strength: float = 0.62
@export var shadow_view: float = 90.0
@export_group("Wheel blur")
@export var blur_speed: Vector2 = Vector2(7.0, 20.0)      ## m/s: starts to blur, fully blurred
@export var blur_view: float = 45.0

static var _blob: GradientTexture2D
static var _rim_mesh: QuadMesh
var _car: CarController
var _shadow: Decal
var _rims: Array[MeshInstance3D] = []


func _ready() -> void:
	_car = get_parent() as CarController
	_build_shadow()
	_build_rims()


func _build_shadow() -> void:
	if _blob == null:
		_blob = GradientTexture2D.new()
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		g.colors = PackedColorArray([Color(0, 0, 0, 1), Color(0, 0, 0, 0.75), Color(0, 0, 0, 0)])
		_blob.gradient = g
		_blob.fill = GradientTexture2D.FILL_SQUARE
		_blob.fill_from = Vector2(0.5, 0.5)
		_blob.fill_to = Vector2(1.0, 0.5)
		_blob.width = 64
		_blob.height = 64
	_shadow = Decal.new()
	_shadow.texture_albedo = _blob
	_shadow.modulate = Color(1, 1, 1, shadow_strength)
	_shadow.size = Vector3(_car.track_width + 0.55, 0.7, _car.half_length() * 2.0 + 0.35)
	_shadow.normal_fade = 0.6
	_shadow.upper_fade = 0.2
	_shadow.lower_fade = 0.2
	_shadow.distance_fade_enabled = true
	_shadow.distance_fade_begin = shadow_view * 0.7
	_shadow.distance_fade_length = shadow_view * 0.3
	add_child(_shadow)


func _build_rims() -> void:
	if _rim_mesh == null:
		_rim_mesh = QuadMesh.new()
		_rim_mesh.size = Vector2(2.0, 2.0)
		_rim_mesh.orientation = PlaneMesh.FACE_X
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/shaders/wheel_blur.gdshader")
		_rim_mesh.material = m
	for w: CarWheel in _car.wheels:
		var mi := MeshInstance3D.new()
		mi.mesh = _rim_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = blur_view
		var r := w.radius * 0.7
		mi.scale = Vector3(1.0, r, r)
		mi.visible = false
		w.add_child(mi)
		_rims.append(mi)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_squared_to(global_position) < shadow_view * shadow_view
	_shadow.visible = near and _car.visible
	if not near:
		for r in _rims:
			r.visible = false
		return
	# the patch lies on the ground under the middle of the wheels
	var sum := Vector3.ZERO
	var n := 0
	for w: CarWheel in _car.wheels:
		if w.grounded:
			sum += w.contact_point
			n += 1
	var t := _car.get_global_transform_interpolated()
	var drop := 0.0
	if n > 0:
		drop = t.basis.y.dot(t.origin - sum / n)
	_shadow.position = Vector3(0.0, -drop, 0.0)
	_shadow.modulate.a = shadow_strength if n > 0 else move_toward(_shadow.modulate.a, 0.0, 0.05)
	for i in _rims.size():
		var w: CarWheel = _car.wheels[i]
		var k := smoothstep(blur_speed.x, blur_speed.y, absf(w.forward_speed))
		_rims[i].visible = k > 0.02
		if k > 0.02:
			var side := -1.0 if w.is_left else 1.0
			_rims[i].position = Vector3(side * w.rim_offset, -(w.rest_length - w.compression), 0.0)
			_rims[i].rotation = Vector3(0.0, w.steer_angle, 0.0)
			_rims[i].set_instance_shader_parameter(&"blur", k)
