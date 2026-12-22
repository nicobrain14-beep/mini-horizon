class_name MissionFlyer
extends Node3D
## Something that crosses the sky along a path in a story mission: Toña's plane (banks into the turns, its propeller
## spins, its engine passes overhead) or the comet (a burning head with a long tail of light, a flash and a bang when it
## falls, and then the stone glowing in its crater). `share` goes from 0 to 1 at the end of the race's line.

signal landed

@export_group("Plane")
@export var bank_gain: float = 1.5                ## 1 = the bank a real turn needs
@export var max_bank_deg: float = 48.0
@export var prop_turns: float = 11.0              ## a second, as the eye sees it
@export_group("Comet")
@export var tail_length: float = 210.0
@export var comet_color: Color = Color(0.55, 0.9, 1.0)
@export var glow_range: float = 38.0

var kind: String = "plane"
var share: float = 0.0
var speed: float = 0.0                            ## share per second
var flying: bool = false

var _curve: Curve3D
var _finish: float = 0.0                          # metres of the curve at share 1
var _along: float = 0.0
var _bank: float = 0.0
var _prop: Node3D
var _model: Node3D
var _tail: MeshInstance3D
var _light: OmniLight3D
var _engine: AudioStreamPlayer3D
var _t: float = 0.0


## path: points of the world; finish_share: how much of the path is run at share 1 (the rest flies away).
func setup(p_kind: String, path: Array, seconds: float, finish_share: float = 1.0) -> void:
	kind = p_kind
	_curve = Curve3D.new()
	_curve.bake_interval = 4.0
	var n := path.size()
	for i in n:
		var p := _v(path[i])
		var tangent := (_v(path[mini(i + 1, n - 1)]) - _v(path[maxi(i - 1, 0)])) / 6.0
		_curve.add_point(p, -tangent, tangent)
	_finish = _curve.get_baked_length() * finish_share
	speed = 1.0 / maxf(seconds, 1.0)
	if kind == "comet":
		_build_comet()
	else:
		_build_plane()
	_place(0.0, 0.0)


func start() -> void:
	flying = true
	if _engine:
		_engine.play()


static func _v(p: Array) -> Vector3:
	return Vector3(p[0], p[1], p[2])


func _build_plane() -> void:
	_model = Node3D.new()
	add_child(_model)
	KitMaterials.place(_model, "avioneta", Transform3D(Basis(), Vector3(0.0, -1.3, 0.0)), 2600.0, false)
	_prop = KitMaterials.place(_model, "avioneta_helice", Transform3D(Basis(), Vector3(0.0, 0.0, -3.04)), 900.0, false, false)
	_model.add_child(_disc())
	_engine = AudioStreamPlayer3D.new()
	var s: AudioStream = load("res://assets/audio/engine/boxer_on_2.wav")
	_engine.stream = s
	_engine.unit_size = 26.0
	_engine.max_distance = 900.0
	_engine.pitch_scale = 0.82
	_engine.volume_db = 2.0
	_engine.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	_engine.bus = &"Efectos"
	add_child(_engine)


## The propeller's blur.
func _disc() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.97
	cyl.bottom_radius = 0.97
	cyl.height = 0.01
	cyl.radial_segments = 28
	cyl.rings = 1
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.1, 0.1, 0.11, 0.2)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	cyl.material = m
	mi.mesh = cyl
	mi.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.0, -3.14))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 900.0
	return mi


func _build_comet() -> void:
	_model = Node3D.new()
	add_child(_model)
	for k in 2:                                            # a white heart in a halo
		var ball := SphereMesh.new()
		ball.radius = 5.0 + 6.0 * k
		ball.height = ball.radius * 2.0
		ball.radial_segments = 24
		ball.rings = 12
		var mi := MeshInstance3D.new()
		mi.mesh = ball
		mi.material_override = RaceProps.solid_material(Color.WHITE, 8.0) if k == 0 else RaceProps.glow_material(comet_color, 2.6, 0.0, 0.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 400.0
		_model.add_child(mi)
	for k in 2:                                            # the tail, wide and faint, thin and bright
		var cone := CylinderMesh.new()
		cone.bottom_radius = 9.0 - 5.0 * k
		cone.top_radius = 0.6
		cone.height = tail_length * (1.0 + 0.5 * k)
		cone.cap_top = false
		cone.cap_bottom = false
		cone.radial_segments = 20
		cone.rings = 1
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.material_override = RaceProps.glow_material(comet_color if k == 0 else Color(1.0, 0.95, 0.8), 1.8 + 2.0 * k, 0.0, 0.0, 1.2)
		mi.rotation.x = PI * 0.5
		mi.position.z = cone.height * 0.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 400.0
		_model.add_child(mi)
	_light = OmniLight3D.new()
	_light.light_color = comet_color
	_light.omni_range = 260.0
	_light.light_energy = 5.0
	add_child(_light)


## `hurry`: the race makes it faster or slower (1 = as planned).
func advance(delta: float, hurry: float = 1.0) -> void:
	_t += delta
	if _prop:
		_prop.rotation.z = fposmod(_prop.rotation.z + delta * prop_turns * TAU, TAU)
	if not flying:
		return
	share += speed * hurry * delta
	_place(share, delta)
	if kind == "comet" and share >= 1.0:
		_fall()


func metres_left() -> float:
	return maxf(_finish - _along, 0.0)


func is_gone() -> bool:
	return _along >= _curve.get_baked_length() - 1.0


func _place(at: float, delta: float) -> void:
	_along = minf(at * _finish, _curve.get_baked_length())
	var p := _curve.sample_baked(_along, true)
	var a := _curve.sample_baked(maxf(_along - 9.0, 0.0), true)
	var b := _curve.sample_baked(minf(_along + 9.0, _curve.get_baked_length()), true)
	var dir := (b - a).normalized()
	if dir.length() < 0.5:
		return
	global_position = p
	_model.global_basis = Basis.looking_at(dir, Vector3.UP)
	if kind != "plane":
		return
	# bank: what the turn needs at this speed
	var c := _curve.sample_baked(minf(_along + 34.0, _curve.get_baked_length()), true) - p
	var turn := Vector2(dir.x, dir.z).angle_to(Vector2(c.x, c.z)) / 20.0 if Vector2(c.x, c.z).length() > 1.0 else 0.0   # rad per metre
	var v := _finish * speed
	var want := clampf(atan(v * v * turn / 9.81) * bank_gain, -deg_to_rad(max_bank_deg), deg_to_rad(max_bank_deg))
	_bank = lerpf(_bank, want, 1.0 - exp(-2.2 * delta))
	_model.global_basis = _model.global_basis * Basis(Vector3.BACK, -_bank) * Basis(Vector3.RIGHT, sin(_t * 0.9) * 0.02)


## The comet reaches the ground.
func _fall() -> void:
	flying = false
	for c in _model.get_children():
		c.queue_free()
	KitMaterials.place(self, "cometa", Transform3D(Basis(), Vector3(0.0, -0.8, 0.0)), 900.0, true)
	_light.omni_range = glow_range
	_light.position.y = 3.0
	_light.light_energy = 40.0
	create_tween().tween_property(_light, "light_energy", 5.0, 1.6)
	add_child(_embers())
	var cam := get_viewport().get_camera_3d()
	var d := cam.global_position.distance_to(global_position) if cam else 1000.0
	get_tree().create_timer(minf(d / 343.0, 6.0)).timeout.connect(func() -> void:
		AudioManager.play("thunder", clampf(2.0 - d * 0.006, -14.0, 2.0), 0.8, &"Ambiente"))
	landed.emit()


## Sparks that rise from the stone.
func _embers() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 60
	p.lifetime = 3.2
	p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 18, 16))
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 1.5
	m.direction = Vector3.UP
	m.spread = 28.0
	m.initial_velocity_min = 1.0
	m.initial_velocity_max = 3.4
	m.gravity = Vector3(0.0, 0.5, 0.0)
	m.scale_min = 0.5
	m.scale_max = 1.4
	m.color = comet_color
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color(3.0, 3.0, 3.0)
	q.material = qm
	p.draw_pass_1 = q
	p.position.y = 1.2
	return p


## How strong its light still is, 1..0 (the time left to reach it).
func set_life(k: float) -> void:
	if _light and not flying:
		_light.omni_range = glow_range * lerpf(0.35, 1.0, clampf(k, 0.0, 1.0))
