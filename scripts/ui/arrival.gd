class_name Arrival
extends CanvasLayer
## The opening when you enter the valley: the first time a flight over it (the volcano, cars racing down the
## coast, the roofs of San Lucero, the festival), afterwards only a swoop over the festival; the camera comes down
## behind the car and hands over to the chase camera without a cut. Any key skips it. The HUD is not touched:
## while it plays the screen only draws this layer's controls (the viewport's cull mask).

signal finished

const BIT: int = 1 << 18                             ## canvas layer bit only this layer's controls have

@export_group("Timing")
@export var volcano_seconds: float = 5.5
@export var coast_seconds: float = 6.0
@export var town_seconds: float = 5.5
@export var home_seconds: float = 7.0
@export var swoop_seconds: float = 4.6               ## the short version, every time after the first
@export var blend_seconds: float = 1.8               ## the end of the way down, into the chase camera
@export var fade_seconds: float = 0.3
@export var settle_frames: int = 12                  ## frames behind black before the first picture (the world warms up)
@export_group("Picture")
@export var hour: float = 17.35                      ## the first flight's light
@export var bar_height: float = 0.1                  ## cinema bars, share of the screen's height
@export var volcano_top: Vector3 = Vector3(652.0, 960.0, 1752.0)
@export var volcano_from: Vector3 = Vector3(-330.0, 560.0, 720.0)
@export var volcano_to: Vector3 = Vector3(-120.0, 640.0, 900.0)
@export_group("Cars")
@export var show_cars: PackedStringArray = PackedStringArray(["quetzal_tormenta", "hayate_raijin", "quetzal_serpiente", "volcan_estrella"])
@export var coast_road: String = "costera_sur"      ## a road of roads.json, where it runs along the cliffs
@export var coast_from: Vector2 = Vector2(400.0, 2650.0)
@export var coast_speed: float = 44.0                ## m/s
@export var town_route: String = "circuito_lucero"
@export var town_start: float = 30.0
@export var town_speed: float = 27.0

var _car: CarController
var _chase: CarCamera
var _day: DayNight
var _weather: Weather
var _asleep: Array[Node] = []
var _cam: Camera3D
var _shots: Array[StringName] = []
var _shot: int = -1
var _t: float = 0.0
var _length: float = 1.0
var _wait: int = 0
var _held: bool = false
var _leaving: float = -1.0                           # a skip: seconds left of the black before the car's own camera
var _done: bool = false
var _full: bool = false
var _was_locked: bool = false
var _mask: int = 0xFFFFFFFF
var _models: Array[CarModel] = []
var _coast: RaceRoute
var _coast_d: float = 0.0
var _bars: Array[ColorRect] = []
var _black: ColorRect
var _big: Label
var _small: Label
var _place: Label
var _place_sub: Label
var _skip: Label


## `asleep`: systems that must not answer keys meanwhile (race and mission cards).
func setup(car: CarController, chase: CarCamera, day: DayNight, weather: Weather, full: bool, asleep: Array[Node]) -> void:
	_car = car
	_chase = chase
	_day = day
	_weather = weather
	_full = full
	_asleep = asleep
	layer = 90


func _ready() -> void:
	_build_ui()
	_mask = get_viewport().canvas_cull_mask
	get_viewport().canvas_cull_mask = BIT
	_was_locked = _car.input_locked
	_car.input_locked = true
	for n in _asleep:
		n.process_mode = Node.PROCESS_MODE_DISABLED
	_cam = Camera3D.new()
	_cam.name = "ArrivalCamera"
	_cam.near = 0.1
	_cam.far = _chase.far
	_cam.attributes = _chase.attributes
	add_child(_cam)
	_shots = [&"home"]
	if _full:
		_shots = [&"volcano", &"coast", &"town", &"home"]
		_day.hold(hour)
		_weather.hold("clear")
		_held = true
		_load_cars()
		_coast = _road_line(coast_road)
		_coast_d = _coast.project(Vector3(coast_from.x, 0.0, coast_from.y)) if _coast else 0.0
		if _coast == null:
			_shots.erase(&"coast")
	_wait = settle_frames
	_next_shot()


func _exit_tree() -> void:
	if not _done:                                    # left for the menu in the middle of it
		_give_back()


# ---------------------------------------------------------------- the screen
func _build_ui() -> void:
	_black = _rect(Color(0.0, 0.0, 0.0, 1.0))
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 2:
		var b := _rect(Color.BLACK)
		b.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if i == 0 else Control.PRESET_BOTTOM_WIDE)
		_bars.append(b)
	_small = _text("", 34, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER, Vector2(0, 92))
	_big = _text("", 150, MenuTheme.FONT_TITLE, Color.WHITE, Control.PRESET_CENTER, HORIZONTAL_ALIGNMENT_CENTER, Vector2(0, 180))
	_place = _text("", 64, MenuTheme.FONT_TITLE, Color.WHITE, Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT, Vector2(64, -236))
	_place_sub = _text("", 28, MenuTheme.FONT_SEMI, Color(1, 1, 1, 0.85), Control.PRESET_BOTTOM_LEFT, HORIZONTAL_ALIGNMENT_LEFT, Vector2(66, -168))
	_skip = _text("CUALQUIER TECLA: SALTAR", 20, MenuTheme.FONT_SEMI, Color(1, 1, 1, 0.55), Control.PRESET_BOTTOM_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT, Vector2(-40, -44))
	move_child(_black, get_child_count() - 1)
	_set_bars(1.0)


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.visibility_layer = BIT
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _text(text: String, size: int, font: FontFile, color: Color, preset: Control.LayoutPreset, align: HorizontalAlignment, at: Vector2) -> Label:
	var l := MenuTheme.label(text, size, font, color)
	l.visibility_layer = BIT
	l.horizontal_alignment = align
	l.set_anchors_preset(preset)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH if align == HORIZONTAL_ALIGNMENT_CENTER else (Control.GROW_DIRECTION_END if align == HORIZONTAL_ALIGNMENT_LEFT else Control.GROW_DIRECTION_BEGIN)
	l.grow_vertical = Control.GROW_DIRECTION_BOTH if align == HORIZONTAL_ALIGNMENT_CENTER else Control.GROW_DIRECTION_END
	l.position += at
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_constant_override("shadow_outline_size", 10)
	l.modulate.a = 0.0
	add_child(l)
	return l


func _set_bars(k: float) -> void:
	var h := bar_height * get_viewport().get_visible_rect().size.y * k
	_bars[0].offset_top = 0.0
	_bars[0].offset_bottom = h
	_bars[1].offset_top = -h
	_bars[1].offset_bottom = 0.0


## In at the start of a shot, out before its end.
func _shown(from: float, to: float) -> float:
	return smoothstep(from, from + 0.7, _t) * (1.0 - smoothstep(to - 0.6, to, _t))


# ---------------------------------------------------------------- the shots
func _next_shot() -> void:
	_shot += 1
	_t = 0.0
	var id := _shots[_shot]
	match id:
		&"volcano": _length = volcano_seconds
		&"coast": _length = coast_seconds
		&"town": _length = town_seconds
		_: _length = home_seconds if _full else swoop_seconds
	var words: Array = {&"volcano": ["", ""], &"coast": ["COSTERA DEL SUR", "Curvas sobre el mar"], &"town": ["SAN LUCERO", "Ciudad de colores"],
			&"home": ["FESTIVAL HORIZONTE" if _full else "VALLE ALTO", "Tu historia empieza aquí" if _full else "%s  ·  %s" % [_day.clock_text(), String(Weather.KINDS[_weather.kind]["text"])]]}[id]
	_place.text = words[0]
	_place_sub.text = words[1]
	_small.text = "BIENVENIDO A" if id == &"volcano" else ""
	_big.text = "VALLE ALTO" if id == &"volcano" else ""
	for m in _models:
		m.visible = id == &"coast" or id == &"town"
		for c in m.get_children():
			if c is AudioStreamPlayer3D:
				(c as AudioStreamPlayer3D).playing = m.visible
	if id == &"home" and _held:                      # the player's own hour and weather are back
		_held = false
		_day.release()
		_weather.release()
	_move(0.0)
	_cam.make_current()


func _process(delta: float) -> void:
	if _done:
		return
	if _wait > 0:                                    # the first frames compile shaders and load: behind black
		_wait -= 1
		return
	var dt := minf(delta, 0.05)
	_t += dt
	if _leaving >= 0.0:
		_leaving -= dt
		_black.color.a = 1.0 - clampf(_leaving / fade_seconds, 0.0, 1.0)
		if _leaving <= 0.0:
			_end(true)
		return
	_move(dt)
	var last := _shot == _shots.size() - 1
	var out := 0.0 if last else smoothstep(_length - fade_seconds, _length, _t)
	_black.color.a = maxf(1.0 - smoothstep(0.0, 1.0 if _shot == 0 else fade_seconds, _t), out)
	_big.modulate.a = _shown(0.7, _length)
	_small.modulate.a = _big.modulate.a
	_place.modulate.a = _shown(0.4, _length - (blend_seconds * 0.6 if last else 0.0))
	_place_sub.modulate.a = _place.modulate.a
	_skip.modulate.a = 0.6 if not last else 0.6 * (1.0 - smoothstep(_length - blend_seconds, _length, _t))
	if _t >= _length:
		if last:
			_end(false)
		else:
			_next_shot()


func _move(dt: float) -> void:
	var u := clampf(_t / _length, 0.0, 1.0)
	match _shots[_shot]:
		&"volcano":
			var e := lerpf(u, smoothstep(0.0, 1.0, u), 0.5)
			_put(volcano_from.lerp(volcano_to, e), volcano_top - Vector3.UP * lerpf(150.0, 60.0, e), lerpf(52.0, 46.0, e))
		&"coast":
			# from behind and above the road, out over the drop and past the cars, with the sea under them
			var d := _coast_d + coast_speed * _t
			_drive(_coast, d, 13.0, 1.5, dt, coast_speed)
			var e := smoothstep(0.0, 1.0, u)
			var at := d + lerpf(-40.0, 24.0, e)
			_put(_coast.position_at(at) + _coast.right_at(at) * lerpf(-3.0, 19.0, e) + Vector3.UP * lerpf(9.0, 5.0, e),
					_coast.position_at(d - lerpf(4.0, 12.0, e)) + Vector3.UP * 0.8, lerpf(62.0, 54.0, e))
		&"town":
			var r := RaceManager.route(town_route)
			var d := town_start + town_speed * _t
			_drive(r, d, 11.0, 1.1, dt, town_speed)
			var e := smoothstep(0.0, 1.0, u)
			_put(r.position_at(d - lerpf(62.0, 30.0, e)) + Vector3.UP * lerpf(34.0, 13.0, e), r.position_at(d + 6.0) + Vector3.UP * 1.0, lerpf(60.0, 66.0, e))
		_:
			_come_down(u)


## Round the car from in front of it to behind it, and the last stretch melts into the chase camera.
func _come_down(u: float) -> void:
	var t := _car.get_global_transform_interpolated()
	var back := t.basis.z
	back.y = 0.0
	back = back.normalized()
	var e := smoothstep(0.0, 1.0, u)
	var a := deg_to_rad(lerpf(150.0 if _full else 105.0, 0.0, e))
	var reach := lerpf(34.0 if _full else 26.0, 7.0, e)
	var from := t.origin + back.rotated(Vector3.UP, a) * reach + Vector3.UP * lerpf(17.0 if _full else 12.0, 2.0, e)
	_put(from, t.origin + Vector3.UP * lerpf(2.5, 0.9, e), lerpf(56.0, 64.0, e))
	var k := smoothstep(_length - blend_seconds, _length, _t)
	if k > 0.0:
		_cam.global_transform = _cam.global_transform.interpolate_with(_chase.global_transform, k)
		_cam.fov = lerpf(_cam.fov, _chase.fov, k)
	_set_bars(1.0 - k)


func _put(from: Vector3, to: Vector3, fov: float) -> void:
	_cam.global_position = from
	_cam.look_at(to, Vector3.UP)
	_cam.fov = fov


# ---------------------------------------------------------------- the cars that race through the shots
func _load_cars() -> void:
	for id in show_cars:
		var spec := CarCatalog.get_car(id)
		if spec.is_empty():
			continue
		var m := CarModel.new()
		m.name = "Show_" + id
		m.paint_color = Color(String(spec.get("color", "#d02020")))
		add_child(m)
		m.load_model(load(String(spec["scene"])) as PackedScene)
		m.visible = false
		var layers := EngineBank.layers(EngineBank.family_for(spec), "on")
		var p := AudioStreamPlayer3D.new()
		p.stream = layers[layers.size() - 1]["stream"]
		p.bus = &"Motor"
		p.unit_size = 9.0
		p.max_distance = 160.0
		p.volume_db = -5.0
		p.pitch_scale = randf_range(0.82, 0.95)
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		m.add_child(p)
		_models.append(m)


## A road of the map as a line to drive along.
func _road_line(id: String) -> RaceRoute:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MapData.WORLD_DIR + "roads.json"))
	for road: Dictionary in all["roads"]:
		if road["id"] == id:
			return RaceRoute.from_dict({"pts": road["pts"], "hw": road["pts"].map(func(_p: Array) -> float: return float(road["hw"])), "step": road.get("step", 4.0)}, 4.0)
	return null


## One behind the other, `gap` metres apart and weaving a little, standing on what is really under their wheels.
func _drive(route: RaceRoute, d: float, gap: float, sway: float, dt: float, speed: float) -> void:
	var space := _cam.get_world_3d().direct_space_state
	for i in _models.size():
		var at := d - i * gap
		var side := sin(at * 0.021 + i * 2.1) * sway + (0.9 if i % 2 == 0 else -0.9)
		var t := route.transform_at(at, side, 0.0)
		var f := -t.basis.z
		var ends: Array[Vector3] = []
		for s: float in [1.3, -1.3]:
			var p := t.origin + f * s
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p - Vector3.UP * 4.0, NpcManager.GROUND_LAYER)
			var hit := space.intersect_ray(q)
			ends.append(hit["position"] as Vector3 if not hit.is_empty() else p)
		_models[i].global_position = (ends[0] + ends[1]) * 0.5
		_models[i].look_at(_models[i].global_position + ends[0] - ends[1], Vector3.UP)
		_models[i].roll_wheels(speed * dt)


# ---------------------------------------------------------------- the end
func _input(event: InputEvent) -> void:
	if _done or not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton):
		return
	get_viewport().set_input_as_handled()
	if event.is_pressed() and not event.is_echo() and _wait <= 0 and _leaving < 0.0 and _t + _shot > 0.4:
		_leaving = fade_seconds


func _end(cut: bool) -> void:
	_give_back()
	_done = true
	_chase.make_current()
	for m in _models:
		m.queue_free()
	_models.clear()
	finished.emit()
	if cut:                                          # from black, on the car's own camera
		for c: CanvasItem in [_big, _small, _place, _place_sub, _skip, _bars[0], _bars[1]]:
			c.visible = false
		_black.visibility_layer = 1
		var tw := create_tween()
		tw.tween_property(_black, "color:a", 0.0, 0.45)
		tw.tween_callback(queue_free)
	else:
		queue_free()


func _give_back() -> void:
	if _held:
		_held = false
		_day.release()
		_weather.release()
	if is_inside_tree():
		get_viewport().canvas_cull_mask = _mask
	if is_instance_valid(_car):
		_car.input_locked = _was_locked
	for n in _asleep:
		if is_instance_valid(n):
			n.process_mode = Node.PROCESS_MODE_INHERIT
