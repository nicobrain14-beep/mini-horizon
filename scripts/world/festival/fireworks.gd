class_name Fireworks
extends Node3D
## Fireworks at night over a place (the festival, a big win): a rocket goes up, bursts in colour, lights the
## ground for an instant, and the bang arrives as late as sound does. A small pool of particle systems.

@export var every: Vector2 = Vector2(9.0, 24.0)       ## seconds between shows of a few rockets
@export var hours: Vector2 = Vector2(19.6, 23.7)
@export var reach: float = 1600.0                     ## only when someone is close enough to see them
@export var spread: float = 26.0
@export var height: Vector2 = Vector2(55.0, 85.0)

var _bursts: Array[GPUParticles3D] = []
var _light: OmniLight3D
var _next: int = 0
var _wait: float = 6.0
var _queue: Array[float] = []                         # rockets still to go up, seconds from now
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(&"fireworks")
	_rng.randomize()
	for i in 4:
		_bursts.append(_make_burst())
	_light = OmniLight3D.new()
	_light.omni_range = 140.0
	_light.light_energy = 0.0
	_light.visible = false
	add_child(_light)


func _make_burst() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 170
	p.lifetime = 2.4
	p.one_shot = true
	p.explosiveness = 1.0
	p.emitting = false
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3.ONE * -70.0, Vector3.ONE * 140.0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 180.0
	pm.initial_velocity_min = 20.0
	pm.initial_velocity_max = 27.0
	pm.damping_min = 11.0
	pm.damping_max = 14.0
	pm.gravity = Vector3(0, -5.0, 0)
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.12, 0.6, 1.0])
	ramp.colors = PackedColorArray([Color(3, 3, 3, 1), Color(1.6, 1.6, 1.6, 1), Color(0.9, 0.9, 0.9, 0.8), Color(0.4, 0.4, 0.4, 0)])
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	gt.use_hdr = true
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	g.width = 32
	g.height = 32
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	gr.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	g.gradient = gr
	m.albedo_texture = g
	m.disable_fog = true
	q.material = m
	p.draw_pass_1 = q
	add_child(p)
	return p


func _process(delta: float) -> void:
	_light.light_energy = move_toward(_light.light_energy, 0.0, delta * 9.0)
	_light.visible = _light.light_energy > 0.01
	for i in range(_queue.size() - 1, -1, -1):
		_queue[i] -= delta
		if _queue[i] <= 0.0:
			_queue.remove_at(i)
			launch()
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = _rng.randf_range(every.x, every.y)
	var h := DayNight.hour_now
	var cam := get_viewport().get_camera_3d()
	if h < hours.x or h > hours.y or cam == null or cam.global_position.distance_to(global_position) > reach:
		return
	show_of(_rng.randi_range(2, 5))


## A handful of rockets one after another.
func show_of(rockets: int) -> void:
	for i in rockets:
		_queue.append(float(i) * _rng.randf_range(0.35, 0.8))


func launch() -> void:
	var p := _bursts[_next]
	_next = (_next + 1) % _bursts.size()
	var at := global_position + Vector3(_rng.randf_range(-spread, spread), _rng.randf_range(height.x, height.y), _rng.randf_range(-spread, spread))
	var c := Garland.COLORS[_rng.randi() % Garland.COLORS.size()].lightened(0.15)
	p.global_position = at
	(p.process_material as ParticleProcessMaterial).color = c
	p.restart()
	_light.global_position = at
	_light.light_color = c
	_light.light_energy = 6.0
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(at)
		get_tree().create_timer(minf(d / 343.0, 5.0)).timeout.connect(func() -> void:
			AudioManager.play("firework", clampf(-4.0 - d * 0.014, -30.0, -4.0), _rng.randf_range(0.85, 1.1), &"Ambiente"))
