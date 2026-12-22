class_name DayNight
extends Node3D
## The hour of the day: sun and moon, sky, clouds, fog, ambient light and exposure, all from tables by the hour
## (easy to tune in the inspector), plus the shader global `night_glow` that turns on windows and lamps.
## One light is enough: the sun by day, the moon by night (only one casts shadows). The sky is refreshed a couple
## of times a second, not every frame. The hour is saved with the game. Weather adds clouds, fog and lightning.

signal hour_changed(hour: float)                 ## about twice a second
signal night_changed(is_night: bool)             ## lamps and headlights on or off

## 0 by day .. 1 at night, for anything that only needs to look (lamps, headlights, people, sounds).
static var daylight: float = 1.0           ## how bright smoke and dust look (they take no light by themselves)
static var night: float = 0.0
static var hour_now: float = 17.0

@export_group("Clock")
@export var start_hour: float = 16.6             ## first time ever (afterwards the saved hour)
@export var day_minutes: float = 48.0            ## real minutes for a whole day
@export var night_speed: float = 1.7             ## nights go by this much faster
@export var golden_speed: float = 0.6            ## and sunrise and sunset slower
@export var running: bool = true
@export var refresh_seconds: float = 0.5
@export_group("Sun and moon")
@export var sunrise: float = 6.0
@export var sunset: float = 18.6
@export var sun_energy: float = 3.0
@export var moon_energy: float = 0.2
@export var moon_color: Color = Color(0.56, 0.68, 1.0)
@export_range(0.0, 1.0) var sun_height: float = 0.86      ## how high the sun gets at noon (sine)
@export var shadow_distance: float = 220.0
@export var shadow_blur: float = 1.4
@export var sun_specular: float = 0.6             ## strength of the sun's own highlight (lacquer burns out at 1)
@export_group("Sky by the hour")
@export var hours: PackedFloat32Array = PackedFloat32Array([0.0, 5.0, 5.7, 6.3, 7.3, 9.5, 13.0, 16.0, 17.4, 18.2, 18.8, 19.7, 24.0])
@export var zenith: PackedColorArray = PackedColorArray([Color(0.008, 0.014, 0.036), Color(0.018, 0.03, 0.08), Color(0.07, 0.11, 0.26),
		Color(0.13, 0.23, 0.5), Color(0.13, 0.29, 0.64), Color(0.09, 0.27, 0.7), Color(0.08, 0.25, 0.7), Color(0.1, 0.27, 0.66),
		Color(0.12, 0.27, 0.62), Color(0.12, 0.2, 0.48), Color(0.05, 0.08, 0.24), Color(0.012, 0.02, 0.055), Color(0.008, 0.014, 0.036)])
@export var horizon: PackedColorArray = PackedColorArray([Color(0.022, 0.034, 0.07), Color(0.07, 0.075, 0.14), Color(0.4, 0.26, 0.28),
		Color(0.9, 0.56, 0.38), Color(0.74, 0.74, 0.72), Color(0.55, 0.72, 0.9), Color(0.53, 0.71, 0.92), Color(0.6, 0.72, 0.84),
		Color(0.8, 0.7, 0.62), Color(0.86, 0.5, 0.38), Color(0.36, 0.22, 0.32), Color(0.045, 0.05, 0.1), Color(0.022, 0.034, 0.07)])
@export var sunlight: PackedColorArray = PackedColorArray([Color(1, 0.4, 0.2), Color(1, 0.4, 0.2), Color(1, 0.42, 0.22),
		Color(1, 0.54, 0.3), Color(1, 0.78, 0.56), Color(1, 0.93, 0.83), Color(1, 0.96, 0.9), Color(1, 0.88, 0.7),
		Color(1, 0.76, 0.5), Color(1, 0.55, 0.3), Color(1, 0.36, 0.18), Color(1, 0.4, 0.2), Color(1, 0.4, 0.2)])
@export var agx_contrast: float = 1.28            ## more crushes the shade to black
@export var shade_light: float = 1.35             ## sky light in the shade by day
@export var glow: PackedFloat32Array = PackedFloat32Array([0.0, 0.2, 0.8, 1.0, 0.7, 0.35, 0.3, 0.5, 0.95, 1.15, 0.7, 0.1, 0.0])
@export var exposure: PackedFloat32Array = PackedFloat32Array([1.15, 1.15, 1.15, 1.12, 1.1, 1.05, 1.05, 1.08, 1.12, 1.15, 1.2, 1.15, 1.15])
@export_range(0.0, 1.0) var away_blue: float = 0.8        ## how much bluer the horizon is on the side away from the sun
@export_group("Clouds and fog")
@export_range(0.0, 1.0) var coverage: float = 1.0
@export var cloud_turns_per_hour: float = 0.012          ## of the game's hours
@export var fog_density: float = 0.0002
@export_group("Night")
@export var lamps_on: float = 18.3
@export var lamps_off: float = 6.4

var hour: float = 16.6
var environment: Environment
# from Weather
var overcast: float = 0.0
var mist: float = 0.0                            ## extra fog, 0..1
var flash: float = 0.0                           ## lightning right now

var _light: DirectionalLight3D
var _sky: ShaderMaterial
var _since: float = 10.0
var _was_night: bool = false
var _spin: float = 0.0
var _saved: float = 0.0
var _hold: float = -1.0                          # an event holds the clock at this hour
var _before_hold: float = 0.0


func _ready() -> void:
	add_to_group(&"day_night")
	hour = float(SaveManager.stat("hour", start_hour))
	_build()
	refresh()


func _build() -> void:
	_sky = ShaderMaterial.new()
	_sky.shader = load("res://assets/shaders/sky.gdshader")
	_sky.set_shader_parameter("clouds", load("res://assets/textures/sky/clouds.png"))
	_sky.set_shader_parameter("clouds_a", load("res://assets/textures/sky/clouds_a.webp"))
	_sky.set_shader_parameter("clouds_b", load("res://assets/textures/sky/clouds_b.webp"))
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL      # reflections and ambient catch up over a few frames
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssr_enabled = true
	env.ssr_max_steps = 32
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.glow_hdr_luminance_cap = 5.0
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 1.0                     # distant land takes the colour of the sky behind it
	env.adjustment_enabled = true
	env.tonemap_agx_contrast = agx_contrast
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.2
	environment = env
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	_light = DirectionalLight3D.new()
	_light.name = "Sun"
	_light.shadow_enabled = true
	_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_light.directional_shadow_max_distance = shadow_distance
	_light.directional_shadow_blend_splits = true
	_light.light_angular_distance = 0.0              # a plain soft edge: the sun-sized one is grainy without temporal smoothing
	_light.shadow_blur = shadow_blur
	_light.light_specular = sun_specular
	_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(_light)
	apply_quality(int(SaveManager.setting("quality", 1)))


## Graphics quality 0..2 (GameManager.apply_settings): how much the reflections, contact shade and shadows cost.
func apply_quality(q: int) -> void:
	environment.ssr_enabled = q > 0
	environment.ssr_max_steps = 32 if q < 2 else 56
	environment.ssao_enabled = q > 0
	RenderingServer.environment_set_ssao_quality([RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, RenderingServer.ENV_SSAO_QUALITY_LOW,
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM][clampi(q, 0, 2)], true, 0.5, 2, 50.0, 300.0)
	_light.directional_shadow_max_distance = shadow_distance * [0.55, 1.0, 1.35][clampi(q, 0, 2)]
	_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS


func _process(delta: float) -> void:
	if running and _hold < 0.0:
		var speed := 24.0 / (day_minutes * 60.0)
		if is_night():
			speed *= night_speed
		elif absf(hour - sunset) < 1.6 or absf(hour - sunrise) < 1.3:
			speed *= golden_speed
		hour = fposmod(hour + speed * delta, 24.0)
		_spin += speed * delta * cloud_turns_per_hour
		_saved += delta
		if _saved > 20.0:
			_saved = 0.0
			SaveManager.set_stat("hour", hour, false)
	_since += delta
	if _since >= refresh_seconds or flash > 0.0:
		_since = 0.0
		refresh()


func is_night() -> bool:
	return hour >= lamps_on or hour < lamps_off


func set_hour(h: float) -> void:
	hour = fposmod(h, 24.0)
	refresh()


## An event at a fixed hour (a night race): the clock stops there until release().
func hold(h: float) -> void:
	if _hold < 0.0:
		_before_hold = hour
	_hold = h
	set_hour(h)


func release() -> void:
	if _hold >= 0.0:
		_hold = -1.0
		set_hour(_before_hold)


## The event is over but its hour stays: the clock goes on from there.
func let_go() -> void:
	_hold = -1.0


## "17:45"
func clock_text() -> String:
	return "%02d:%02d" % [int(hour), int(fposmod(hour, 1.0) * 60.0)]


## Towards the sun (east at sunrise, over the south, west at sunset).
func sun_direction() -> Vector3:
	return _arc((hour - sunrise) / (sunset - sunrise))


func moon_direction() -> Vector3:
	var h := hour if hour > 12.0 else hour + 24.0
	return _arc(clampf((h - sunset + 0.2) / (24.0 - sunset + sunrise + 0.4), 0.02, 0.98), 0.62)


func _arc(t: float, height: float = -1.0) -> Vector3:
	var a := t * PI
	var top := sun_height if height < 0.0 else height
	return Vector3(cos(a), sin(a) * top, sin(a) * sqrt(maxf(1.0 - top * top, 0.0)) + 0.12).normalized()


func _at(h: float) -> Vector2:
	for i in range(1, hours.size()):
		if h <= hours[i]:
			return Vector2(i - 1, (h - hours[i - 1]) / maxf(hours[i] - hours[i - 1], 0.001))
	return Vector2(hours.size() - 2, 1.0)


func _color(table: PackedColorArray, k: Vector2) -> Color:
	return table[int(k.x)].lerp(table[int(k.x) + 1], k.y)


func _value(table: PackedFloat32Array, k: Vector2) -> float:
	return lerpf(table[int(k.x)], table[int(k.x) + 1], k.y)


func refresh() -> void:
	var k := _at(hour)
	var sun := sun_direction()
	var moon := moon_direction()
	var up := sun.y
	var z := _color(zenith, k)
	var hz := _color(horizon, k)
	var sc := _color(sunlight, k)
	var dark := smoothstep(0.06, -0.12, up)
	# rain clouds: a grey sky that keeps the hour's brightness
	var lum := hz.get_luminance()
	var grey := Color(lum, lum * 1.02, lum * 1.06) * 0.62
	z = z.lerp(grey * 0.8, overcast * 0.9)
	hz = hz.lerp(grey, overcast * 0.85)
	# one directional light: the sun, then the moon (each fades out before the other takes over)
	var sun_power := smoothstep(-0.015, 0.16, up)
	var moon_power := smoothstep(-0.04, -0.14, up)
	var by_day := up > -0.03
	var dir := sun if by_day else moon
	_light.basis = Basis.looking_at(-dir, Vector3.UP)
	_light.light_color = sc if by_day else moon_color
	var power := sun_power * sun_energy if by_day else moon_power * moon_energy
	_light.light_energy = power * (1.0 - overcast * 0.82) + flash * 1.6
	_light.visible = _light.light_energy > 0.005
	_light.shadow_enabled = flash <= 0.0
	# clouds: white by day, gold and pink at the ends of the day, dark blue at night
	var day_light := clampf(up * 3.0, 0.0, 1.0)
	var cl := Color(sc.r, sc.g, sc.b) * lerpf(0.75, 1.15, day_light) * maxf(sun_power, smoothstep(-0.14, 0.0, up) * 0.55)
	var night_cloud := Color(0.05, 0.062, 0.1)
	cl = Color(maxf(cl.r, night_cloud.r), maxf(cl.g, night_cloud.g), maxf(cl.b, night_cloud.b))
	var cd := z.lerp(hz, 0.55) * 0.82
	if overcast > 0.0:
		cl = cl.lerp(grey * 1.5, overcast)
		cd = cd.lerp(grey * 0.55, overcast)
	_sky.set_shader_parameter("zenith_color", _v(z))
	_sky.set_shader_parameter("horizon_color", _v(hz))
	# away from the sun the haze is blue, not a grey mix of gold and blue
	var haze := Color(0.52, 0.68, 0.95) * (hz.get_luminance() / 0.66)
	var away := hz.lerp(haze, away_blue * (1.0 - overcast) * smoothstep(-0.02, 0.2, up))
	_sky.set_shader_parameter("horizon_away", _v(away))
	_sky.set_shader_parameter("light_dir", dir)
	_sky.set_shader_parameter("ground_color", _v(hz.lerp(Color(0.12, 0.12, 0.1), 0.6) * 0.6))
	_sky.set_shader_parameter("sun_dir", sun)
	_sky.set_shader_parameter("sun_color", _v(sc))
	_sky.set_shader_parameter("sun_glow", _value(glow, k))
	_sky.set_shader_parameter("moon_dir", moon)
	_sky.set_shader_parameter("cloud_light", _v(cl))
	_sky.set_shader_parameter("cloud_dark", _v(cd))
	_sky.set_shader_parameter("cloud_spin", _spin)
	_sky.set_shader_parameter("coverage", coverage)
	_sky.set_shader_parameter("overcast", overcast)
	_sky.set_shader_parameter("night", dark)
	_sky.set_shader_parameter("flash", flash)
	var env := environment
	env.tonemap_exposure = _value(exposure, k)
	env.fog_light_color = hz.lerp(away, 0.5).lerp(z, 0.1)
	env.fog_light_energy = lerpf(0.95, 0.8, dark)
	env.fog_sun_scatter = 0.2 * _value(glow, k) * (1.0 - overcast)
	env.fog_density = fog_density * (1.0 + overcast * 1.2) + mist * 0.0085
	env.ambient_light_color = Color(0.2, 0.27, 0.5)
	env.ambient_light_sky_contribution = lerpf(1.0, 0.72, dark)      # a little blue so the night is never pitch black
	env.ambient_light_energy = lerpf(shade_light, 0.6 + overcast * 0.9, dark)      # clouds give back the light of the towns
	daylight = lerpf(1.0, 0.1, dark) * (1.0 - overcast * 0.35)
	# lamps, windows and headlights
	night = clampf(maxf(dark, smoothstep(0.1, -0.02, up)) + overcast * 0.35 * float(up < 0.5), 0.0, 1.0)
	hour_now = hour
	RenderingServer.global_shader_parameter_set(&"night_glow", night)
	# what the cars' lacquer and glass mirror (car_env.gdshaderinc)
	RenderingServer.global_shader_parameter_set(&"env_zenith", Vector4(z.r, z.g, z.b, 0.0))
	RenderingServer.global_shader_parameter_set(&"env_horizon", Vector4(hz.r, hz.g, hz.b, overcast))
	RenderingServer.global_shader_parameter_set(&"env_sun", Vector4(sc.r, sc.g, sc.b, _value(glow, k)))
	RenderingServer.global_shader_parameter_set(&"env_sun_dir", Vector4(sun.x, sun.y, sun.z, smoothstep(-0.12, 0.02, up)))
	RenderingServer.global_shader_parameter_set(&"env_cloud", Vector4(cl.r, cl.g, cl.b, _spin))
	var lit := sc * (_light.light_energy * 0.11 * clampf(up * 1.6 + 0.35, 0.0, 1.0) if by_day else 0.0)
	RenderingServer.global_shader_parameter_set(&"env_ground", Vector4(lit.r + hz.r * 0.3, lit.g + hz.g * 0.3, lit.b + hz.b * 0.3, dark))
	if (night > 0.35) != _was_night:
		_was_night = night > 0.35
		night_changed.emit(_was_night)
	hour_changed.emit(hour)


func _v(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
