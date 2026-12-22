class_name CarLights
extends Node3D
## Every car's lights: the player's headlights are one wide real light with two beams (with shadows on "Alta"),
## the nearest cars get a plain one, and all of them a glare at each lamp (red behind, brighter when braking).
## They turn on at dusk and in the rain.

@export var car_path: NodePath
@export var beam_energy: float = 22.0
@export var beam_range: float = 75.0
@export var beam_angle: float = 38.0
@export var plain_energy: float = 34.0            ## without the picture of the two beams (Baja and Media)
@export var plain_angle: float = 32.0
@export var beam_color: Color = Color(1.0, 0.95, 0.86)
@export var other_lights: int = 4
@export var other_reach: float = 75.0
@export var glare_reach: float = 420.0
@export var max_glares: int = 160

var _car: CarController
var _beam: SpotLight3D
var _others: Array[SpotLight3D] = []
var _glares: MultiMesh
var _node: MultiMeshInstance3D
var _on: float = 0.0
var _energy: float = 9.0
var _projector: ImageTexture


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_beam = _spot(beam_range, beam_energy)
	_beam.shadow_bias = 0.06
	add_to_group(&"quality")
	apply_quality(int(SaveManager.setting("quality", 1)))
	for i in other_lights:
		_others.append(_spot(34.0, 4.0))
	_glares = MultiMesh.new()
	_glares.transform_format = MultiMesh.TRANSFORM_3D
	_glares.use_colors = true
	_glares.use_custom_data = true
	_glares.mesh = StreetLamps.quad_mesh("res://assets/shaders/glow.gdshader")
	((_glares.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter("always", 1.0)
	_glares.instance_count = max_glares
	_glares.visible_instance_count = 0
	_glares.custom_aabb = AABB(Vector3(-9000, -200, -9000), Vector3(18000, 3000, 18000))
	_node = MultiMeshInstance3D.new()
	_node.multimesh = _glares
	_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_node)


## The two-beam picture needs the light's shadow (without it Godot projects nothing: the road stayed black), so only
## "Alta" has it; below, a plain cone, stronger because it spreads its light.
func apply_quality(q: int) -> void:
	var full := q >= 2
	if full and _projector == null:
		_projector = _beam_texture()
	_beam.shadow_enabled = full
	_beam.light_projector = _projector if full else null
	_beam.spot_angle = beam_angle if full else plain_angle
	_beam.spot_angle_attenuation = 0.8 if full else 1.4
	_energy = beam_energy if full else plain_energy


func _spot(reach: float, energy: float) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.top_level = true
	l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	l.spot_range = reach
	l.spot_angle = beam_angle
	l.spot_attenuation = 0.9
	l.spot_angle_attenuation = 0.8
	l.light_color = beam_color
	l.light_energy = energy
	l.light_specular = 0.4
	l.visible = false
	add_child(l)
	return l


## Two soft beams side by side with a flat top edge, like real low beams.
func _beam_texture() -> ImageTexture:
	var w := 128
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	for y in w:
		for x in w:
			var u := (float(x) + 0.5) / w * 2.0 - 1.0
			var v := (float(y) + 0.5) / w * 2.0 - 1.0             # down is +
			var a := exp(-pow((u - 0.2) / 0.3, 2.0)) + exp(-pow((u + 0.2) / 0.3, 2.0))
			var edge := smoothstep(-0.16, 0.05, v + absf(u) * 0.06)
			var down := exp(-maxf(v - 0.04, 0.0) * 2.6)
			var spill := 0.10 * maxf(1.0 - Vector2(u, v).length(), 0.0)
			var c := clampf(a * 0.62 * edge * down + spill, 0.0, 1.0)
			img.set_pixel(x, y, Color(c, c, c))
	return ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	var want := 1.0 if DayNight.night > 0.3 or CarController.wetness > 0.5 else 0.0
	_on = move_toward(_on, want, delta * 4.0)
	var braking_any := _car.brake > 0.05
	if _on <= 0.0 and not braking_any:
		if _glares.visible_instance_count > 0:
			_glares.visible_instance_count = 0
			_beam.visible = false
			for l in _others:
				l.visible = false
		return
	_beam.visible = _on > 0.0
	_beam.light_energy = _energy * _on * lerpf(0.25, 1.0, DayNight.night)
	var t := _car.get_global_transform_interpolated()
	_beam.global_transform = t * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-3.5)), Vector3(0.0, 0.62, -_car.half_length() - 0.05))
	_beam.reset_physics_interpolation()
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else t.origin
	var n := 0
	var near: Array = []
	for node: Node in get_tree().get_nodes_in_group(&"cars"):
		var c := node as CarController
		if c == null or not c.is_visible_in_tree():
			continue
		var xf := t if c == _car else c.get_global_transform_interpolated()
		var d := xf.origin.distance_to(eye)
		if d > glare_reach:
			continue
		if c != _car:
			near.append([d, xf, c])
		n = _add_glares(c, xf, n)
		if n >= max_glares - 4:
			break
	_glares.visible_instance_count = n
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for i in _others.size():
		var l := _others[i]
		var lit: bool = _on > 0.0 and i < near.size() and float(near[i][0]) < other_reach
		l.visible = lit
		if lit:
			var xf: Transform3D = near[i][1]
			l.light_energy = 4.0 * _on * DayNight.night * (1.0 - smoothstep(other_reach * 0.6, other_reach, float(near[i][0])))
			l.global_transform = xf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-7.0)), Vector3(0.0, 0.62, -(near[i][2] as CarController).half_length() - 0.05))


func _add_glares(c: CarController, xf: Transform3D, n: int) -> int:
	var lamps := c.lamp_points()
	var f := -xf.basis.z
	var stop: float = clampf(c.brake, 0.0, 1.0) if c.gear != -1 else 0.0
	for k in 2:                                            # 0 heads, 1 tails
		var strength: float = 1.3 * _on if k == 0 else 0.3 * _on + 0.75 * stop
		if strength < 0.02:
			continue
		for p: Vector3 in lamps[k]:
			_glares.set_instance_transform(n, Transform3D(Basis(), xf * p))
			_glares.set_instance_color(n, beam_color if k == 0 else Color(1.0, 0.09, 0.05))
			_glares.set_instance_custom_data(n, Color(f.x, f.z, 0.5 if k == 0 else 0.34, strength) if k == 0 else Color(-f.x, -f.z, 0.34, strength))
			n += 1
	return n
