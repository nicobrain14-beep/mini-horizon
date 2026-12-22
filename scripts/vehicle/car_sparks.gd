class_name CarSparks
extends Node3D
## Fire and sparks of the player's car: a burst of sparks where the body scrapes or hits something hard, and a
## flame out of the exhaust with every backfire. Reads the physics contacts; never changes them.

@export var car_path: NodePath
@export_group("Sparks")
@export var scrape_speed: float = 5.0                ## m/s along the wall before it sparks
@export var full_speed: float = 28.0
@export_group("Flame")
@export var flame_seconds: float = 0.11
@export var flame_light: float = 2.6

var _car: CarController
var _sparks: Array[GPUParticles3D] = []
var _next: int = 0
var _hold: float = 0.0
var _flames: Array[MeshInstance3D] = []
var _light: OmniLight3D
var _flame: float = 0.0


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_car.max_contacts_reported = 6
	_car.contact_monitor = true
	for i in 5:
		_sparks.append(_make_sparks())
	_build_flames()
	_car.exhaust_popped.connect(func() -> void: _flame = flame_seconds)


func _make_sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 34
	p.lifetime = 0.75
	p.one_shot = true
	p.explosiveness = 0.85
	p.emitting = false
	p.local_coords = false
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	p.visibility_aabb = AABB(Vector3.ONE * -12.0, Vector3.ONE * 24.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, -1)
	pm.spread = 32.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 13.0
	pm.gravity = Vector3(0, -14.0, 0)
	pm.collision_mode = ParticleProcessMaterial.COLLISION_DISABLED
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(5.0, 3.6, 1.8, 1), Color(4.0, 1.6, 0.35, 1), Color(1.2, 0.2, 0.02, 0)])
	var gt := GradientTexture1D.new()
	gt.use_hdr = true
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.02, 0.26)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	p.draw_pass_1 = q
	add_child(p)
	return p


func _build_flames() -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/exhaust_flame.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2(0.24, 0.75)
	q.center_offset = Vector3(0, 0.36, 0)
	q.material = m
	var w := _car.track_width * 0.32
	for x: float in [-w, w]:
		for turn: float in [0.0, PI * 0.5]:
			var mi := MeshInstance3D.new()
			mi.mesh = q
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visible = false
			_car.add_child(mi)
			mi.position = Vector3(x, -_car.mount_height * 0.15 - 0.02, _car.half_length() - 0.06)
			mi.basis = Basis(Vector3.RIGHT, deg_to_rad(86.0)) * Basis(Vector3.UP, turn)
			_flames.append(mi)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.omni_range = 3.2
	_light.visible = false
	_car.add_child(_light)
	_light.position = Vector3(0, 0.1, _car.half_length() + 0.3)


func _process(delta: float) -> void:
	var on := _flame > 0.0
	_flame = maxf(_flame - delta, 0.0)
	_light.visible = on
	_light.light_energy = flame_light * _flame / flame_seconds
	for mi in _flames:
		mi.visible = on
		if on:
			mi.set_instance_shader_parameter(&"power", _flame / flame_seconds)
			mi.scale = Vector3.ONE * randf_range(0.7, 1.15)


func _physics_process(delta: float) -> void:
	_hold -= delta
	if _hold > 0.0 or _car.get_contact_count() == 0:
		return
	var state := PhysicsServer3D.body_get_direct_state(_car.get_rid())
	if state == null:
		return
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as Node
		if other == null or other is Npc or other.has_meta(&"soft") or (other.has_meta(&"surface") and String(other.get_meta(&"surface")) in ["grass", "dirt"]):
			continue
		var at := state.get_contact_local_position(i)
		var v := state.get_contact_local_velocity_at_position(i) - state.get_contact_collider_velocity_at_position(i)
		var n := state.get_contact_local_normal(i)
		var slide := v - n * v.dot(n)
		var hit := absf(v.dot(n))
		var speed := maxf(slide.length(), hit * 1.5)
		if speed < scrape_speed:
			continue
		_burst(at, (slide * 0.5 + n * 2.0 + Vector3.UP * 1.5), speed)
		_hold = 0.05
		return


func _burst(at: Vector3, along: Vector3, speed: float) -> void:
	var p := _sparks[_next]
	_next = (_next + 1) % _sparks.size()
	var dir := along.normalized() if along.length() > 0.1 else Vector3.UP
	var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	p.global_transform = Transform3D(Basis.looking_at(dir, up), at)
	p.amount_ratio = clampf(speed / full_speed, 0.25, 1.0)
	p.restart()
