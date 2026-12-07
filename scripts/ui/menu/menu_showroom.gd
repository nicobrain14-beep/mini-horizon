class_name MenuShowroom
extends Node3D
## The 3D background of the main menu: a dark studio with a glossy floor that fades into the
## background, a turntable with a glowing rim in the car's rarity colour, a key light with
## soft shadows, a coloured rim light and the sky's reflections on the paint. Shows one car
## at a time (loaded in the background) and turns it slowly; drag to turn it by hand.

@export var sky_hdri: Texture2D = preload("res://assets/hdri/kloppenheim_06_puresky_2k.hdr")
@export var background: Color = Color("#07080c")
@export var floor_color: Color = Color("#101217")
@export var turn_speed: float = 0.18             ## rad/s when left alone
@export var camera_fov: float = 30.0
@export var camera_height: float = 1.45
@export var camera_yaw_deg: float = 38.0
@export var screen_offset: float = -1.6          ## Camera3D.h_offset at 10 m: the car sits right of centre (the menu is on the left)

var car_id: String = ""
var model: CarModel
var _table: Node3D
var _ring_mat: StandardMaterial3D
var _rim: SpotLight3D
var _cam: Camera3D
var _cam_dist: float = 8.0
var _cam_dist_target: float = 8.0
var _yaw_velocity: float = 0.0
var _user_turn_time: float = 0.0
var _pending_path: String = ""
var _pending: Dictionary = {}
var _accent: Color = Color.WHITE


func _ready() -> void:
	_build_environment()
	_build_stage()
	_cam = Camera3D.new()
	_cam.fov = camera_fov
	_cam.h_offset = screen_offset
	_cam.current = true
	add_child(_cam)
	_place_camera(1.0)


func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = background
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = sky_hdri
	sky.sky_material = pano
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.4
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52.0, -145.0, 0.0)
	key.light_energy = 1.6
	key.light_color = Color(1.0, 0.97, 0.92)
	key.light_specular = 0.35          # no hard glare streak on the glossy floor
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.directional_shadow_max_distance = 25.0
	add_child(key)
	_rim = SpotLight3D.new()
	_rim.position = Vector3(2.5, 4.0, 6.5)          # behind the car, facing the camera
	_rim.light_energy = 18.0
	_rim.spot_range = 16.0
	_rim.spot_angle = 38.0
	_rim.look_at_from_position(_rim.position, Vector3(0.0, 0.5, 0.0))
	add_child(_rim)
	var fill := OmniLight3D.new()
	fill.position = Vector3(5.0, 2.2, -4.0)
	fill.light_energy = 1.2
	fill.omni_range = 14.0
	fill.light_color = Color(0.75, 0.85, 1.0)
	add_child(fill)


func _build_stage() -> void:
	# floor: glossy near the car, fading into the background colour
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80.0, 80.0)
	floor_mi.mesh = plane
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform vec4 floor_color : source_color;
uniform vec4 bg_color : source_color;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float d = length(wp.xz);
	float f = smoothstep(4.0, 16.0, d);
	ALBEDO = mix(floor_color.rgb, bg_color.rgb, f);
	ROUGHNESS = mix(0.42, 0.9, f);
	METALLIC = 0.0;
	SPECULAR = mix(0.25, 0.0, f);
}
"""
	var fm := ShaderMaterial.new()
	fm.shader = sh
	fm.set_shader_parameter("floor_color", floor_color)
	fm.set_shader_parameter("bg_color", background)
	floor_mi.material_override = fm
	add_child(floor_mi)
	# turntable with a glowing rim
	_table = Node3D.new()
	add_child(_table)
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 3.6
	cyl.bottom_radius = 3.65
	cyl.height = 0.08
	cyl.radial_segments = 96
	disc.mesh = cyl
	disc.position.y = 0.04
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color("#20232b")
	dm.metallic = 0.6
	dm.roughness = 0.3
	disc.material_override = dm
	_table.add_child(disc)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 3.6
	tor.outer_radius = 3.68
	tor.rings = 96
	ring.mesh = tor
	ring.position.y = 0.075
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.albedo_color = Color.WHITE
	ring.material_override = _ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_table.add_child(ring)
	set_accent(Color("#9aa5b1"), true)


## Shows a car (catalogue id) with a skin's shader values; loads it in the background.
func show_car(id: String, skin_params: Dictionary) -> void:
	var c: Dictionary = CarCatalog.get_car(id)
	if c.is_empty():
		return
	if id == car_id and model:
		model.apply_skin(skin_params)
		return
	car_id = id
	_pending = {"id": id, "skin": skin_params, "length": float(c.get("length", 4.4))}
	_pending_path = c["scene"]
	ResourceLoader.load_threaded_request(_pending_path)


## Repaints the car on the turntable (skin preview).
func preview_skin(skin_params: Dictionary) -> void:
	if model:
		model.apply_skin(skin_params)


func set_accent(color: Color, instant: bool = false) -> void:
	_accent = color
	if instant:
		_ring_mat.albedo_color = color * 2.2
		_rim.light_color = color.lerp(Color.WHITE, 0.35)
		return
	var tw := create_tween().set_parallel()
	tw.tween_property(_ring_mat, "albedo_color", color * 2.2, 0.4)
	tw.tween_property(_rim, "light_color", color.lerp(Color.WHITE, 0.35), 0.4)


## Flash of the rarity colour (spin reveal).
func flash(color: Color) -> void:
	var tw := create_tween()
	_rim.light_energy = 70.0
	_ring_mat.albedo_color = color * 6.0
	tw.tween_property(_rim, "light_energy", 18.0, 1.2).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_ring_mat, "albedo_color", color * 2.2, 1.2)


func turn_by(radians: float) -> void:
	_table.rotation.y += radians
	_yaw_velocity = radians * 30.0
	_user_turn_time = 2.5


func _process(delta: float) -> void:
	if not _pending_path.is_empty():
		var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_pending_path)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			var scene := ResourceLoader.load_threaded_get(_pending_path) as PackedScene
			var p: Dictionary = _pending
			_pending_path = ""
			if p["id"] == car_id:
				_swap_model(scene, p)
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			push_error("MenuShowroom: could not load " + _pending_path)
			_pending_path = ""
	# turntable: slow turn, or the momentum of a drag
	if _user_turn_time > 0.0:
		_user_turn_time -= delta
		_yaw_velocity = lerpf(_yaw_velocity, 0.0, 1.0 - exp(-4.0 * delta))
		_table.rotation.y += _yaw_velocity * delta
	else:
		_table.rotation.y += turn_speed * delta
	_cam_dist = lerpf(_cam_dist, _cam_dist_target, 1.0 - exp(-5.0 * delta))
	_place_camera(delta)


func _swap_model(scene: PackedScene, p: Dictionary) -> void:
	if model:
		model.queue_free()
	model = CarModel.new()
	model.name = "Car"
	model.skin = p["skin"]
	model.paint_color = (p["skin"] as Dictionary).get("paint_color", Color.WHITE)
	_table.add_child(model)
	model.load_model(scene)
	model.position.y = 0.5            # a little drop onto the turntable
	create_tween().tween_property(model, "position:y", 0.08, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var length: float = p["length"]
	_cam_dist_target = clampf(length * 1.3 + 4.2, 7.8, 13.5)


func _place_camera(_delta: float) -> void:
	var yaw: float = deg_to_rad(camera_yaw_deg)
	var pos := Vector3(-sin(yaw), 0.0, -cos(yaw)) * _cam_dist      # in front of the car (front = -Z), to its left
	pos.y = camera_height + _cam_dist * 0.06
	_cam.h_offset = screen_offset * _cam_dist / 10.0
	_cam.look_at_from_position(pos, Vector3(0.0, 0.55, 0.0))
