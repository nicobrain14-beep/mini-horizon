class_name WorldGuard
extends Node
## Keeps the player inside the world: a car that sinks in the sea or the lake, falls through something or gets
## past the closed roads at the edge of the map goes back to the nearest road, with a splash and a word about why.

signal rescued(reason: String)

@export var car_path: NodePath
@export var sink_depth: float = 0.55             ## metres of the car's middle under water
@export var sink_seconds: float = 1.1
@export var edge_margin: float = 9.0
@export var fall_depth: float = 12.0

var world: Node                                   ## ValleAlto: height_at(), water_level(), area
var _car: CarController
var _sunk: float = 0.0
var _was_in: bool = false
var _splash: GPUParticles3D


func _ready() -> void:
	_car = get_node(car_path) as CarController
	_build_splash()


func _build_splash() -> void:
	_splash = GPUParticles3D.new()
	_splash.amount = 70
	_splash.lifetime = 1.0
	_splash.one_shot = true
	_splash.explosiveness = 0.9
	_splash.emitting = false
	_splash.local_coords = false
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.0, 0.1, 2.0)
	pm.direction = Vector3.UP
	pm.spread = 40.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 9.0
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	var c := Curve.new()
	c.add_point(Vector2(0, 0.4))
	c.add_point(Vector2(1, 1.0))
	var ct := CurveTexture.new()
	ct.curve = c
	pm.scale_curve = ct
	_splash.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.55, 0.55)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(0.92, 0.96, 1.0, 0.5)
	m.albedo_texture = load("res://assets/textures/fx/smoke_puff.png") if ResourceLoader.exists("res://assets/textures/fx/smoke_puff.png") else _dot()
	q.material = m
	_splash.draw_pass_1 = q
	add_child(_splash)


func _dot() -> GradientTexture2D:
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(0.5, 0.0)
	g.width = 64
	g.height = 64
	var gr := Gradient.new()
	gr.set_color(0, Color.WHITE)
	gr.set_color(1, Color(1, 1, 1, 0))
	g.gradient = gr
	return g


func _physics_process(delta: float) -> void:
	if world == null or _car.rewinding:
		return
	var p := _car.global_position
	var level: float = world.call(&"water_level", p.x, p.z)
	var depth := level - p.y
	var touching := depth > -0.25
	if touching and not _was_in and _car.linear_velocity.length() > 4.0:
		_splash.global_position = Vector3(p.x, level, p.z)
		_splash.restart()
		AudioManager.play_at("soft_hit", p, 0.0, 0.7)
	_was_in = touching
	if touching:                                         # water holds the car back
		var k := clampf(depth + 0.25, 0.0, 1.2)
		_car.linear_velocity *= maxf(1.0 - k * 1.6 * delta, 0.0)
	_sunk = _sunk + delta if depth > sink_depth else 0.0
	if _sunk > sink_seconds:
		_rescue("El agua está muy honda")
		return
	var area: Rect2 = world.get(&"bounds")
	if area.size.x > 0.0 and not area.grow(-edge_margin).has_point(Vector2(p.x, p.z)):
		_rescue("El camino está cerrado por aquí")
		return
	if p.y < float(world.call(&"height_at", p.x, p.z)) - fall_depth:
		_rescue("De vuelta al camino")


func _rescue(reason: String) -> void:
	_sunk = 0.0
	_was_in = false
	_car.reset_car()
	rescued.emit(reason)
