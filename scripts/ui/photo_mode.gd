class_name PhotoMode
extends CanvasLayer
## Modo Foto (F / cross up): the world stops, the camera flies free near the car and a panel sets the zoom, the tilt,
## the focus, the light, the hour and a filter. The picture is taken with everything turned up (full resolution,
## smooth edges) and saved in the Pictures folder, "Valle Alto". Nothing it changes stays after leaving.

signal photo_taken(path: String)

@export var car_path: NodePath
@export var day_path: NodePath
@export_group("Camera")
@export var fly_speed: float = 7.0                 ## m/s
@export var fast_factor: float = 3.0
@export var look_speed: float = 0.22               ## degrees per pixel
@export var stick_speed: float = 95.0              ## degrees per second
@export var max_distance: float = 45.0             ## how far from the car it may go
@export var min_height: float = 0.25               ## over the ground
@export_group("Picture")
@export var folder: String = "Valle Alto"

const FILTERS: Array = [
	["Ninguno", 0], ["Dorado", 1], ["Frío", 2], ["Blanco y negro", 3], ["Película", 4], ["Intenso", 5], ["Postal vieja", 6],
]

var active: bool = false
var _car: CarController
var _day: DayNight
var _cam: Camera3D
var _was: Camera3D
var _attr: CameraAttributesPractical
var _root: Control
var _panel: PanelContainer
var _hint: Label
var _flash: ColorRect
var _grade: ColorRect
var _toast: Label
var _sliders: Dictionary = {}
var _filter: OptionButton
var _hidden: Array[CanvasLayer] = []
var _before: Dictionary = {}
var _yaw: float = 0.0
var _pitch: float = 0.0
var _dragging: bool = false
var _busy: bool = false


func _ready() -> void:
	add_to_group(&"photo_mode")
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_car = get_node(car_path) as CarController
	_day = get_node(day_path) as DayNight
	_grade = ColorRect.new()
	_grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/photo_grade.gdshader")
	_grade.material = m
	add_child(_grade)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = MenuTheme.theme()
	_root.gui_input.connect(_on_drag)
	add_child(_root)
	_build_panel()
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.offset_right = -36
	_panel.custom_minimum_size = Vector2(430, 0)
	_root.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)
	col.add_child(MenuTheme.title("MODO FOTO", 44))
	_slider(col, "fov", "Zoom", 12.0, 100.0, 0.5, true)
	_slider(col, "roll", "Inclinación", -45.0, 45.0, 0.5)
	_slider(col, "focus", "Distancia de enfoque", 0.5, 60.0, 0.1)
	_slider(col, "blur", "Fondo borroso", 0.0, 1.0, 0.01)
	_slider(col, "exposure", "Luz", 0.4, 2.2, 0.01)
	_slider(col, "contrast", "Contraste", 0.7, 1.4, 0.01)
	_slider(col, "saturation", "Color", 0.0, 1.8, 0.01)
	_slider(col, "vignette", "Bordes oscuros", 0.0, 1.0, 0.01)
	_slider(col, "hour", "Hora del día", 0.0, 24.0, 0.05)
	var row := HBoxContainer.new()
	row.add_child(MenuTheme.label("Filtro", 22, MenuTheme.FONT_SEMI))
	row.add_child(MenuTheme.spacer())
	_filter = OptionButton.new()
	for f: Array in FILTERS:
		_filter.add_item(f[0])
	_filter.add_theme_font_size_override("font_size", 22)
	_filter.item_selected.connect(func(_i: int) -> void: _apply())
	row.add_child(_filter)
	col.add_child(row)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	col.add_child(buttons)
	var shoot := MenuTheme.button("TOMAR FOTO", 28, true)
	shoot.focus_mode = Control.FOCUS_NONE
	shoot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shoot.pressed.connect(take)
	buttons.add_child(shoot)
	var out := MenuTheme.button("SALIR", 28)
	out.focus_mode = Control.FOCUS_NONE
	out.pressed.connect(close)
	buttons.add_child(out)
	_hint = MenuTheme.label("WASD mover  ·  Q / E bajar y subir  ·  Arrastrar girar  ·  Rueda zoom  ·  Enter foto  ·  H ocultar  ·  F salir", 20, MenuTheme.FONT_SEMI, Color(1, 1, 1, 0.85))
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = -46
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_hint.add_theme_constant_override("outline_size", 6)
	_root.add_child(_hint)
	_toast = MenuTheme.label("", 26, MenuTheme.FONT_BOLD, MenuTheme.ACCENT_2)
	_toast.position = Vector2(48, 40)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_toast.add_theme_constant_override("outline_size", 6)
	_root.add_child(_toast)


func _slider(col: VBoxContainer, key: String, text: String, lo: float, hi: float, step: float, flip: bool = false) -> void:
	var row := HBoxContainer.new()
	var l := MenuTheme.label(text, 22, MenuTheme.FONT_SEMI)
	l.custom_minimum_size = Vector2(190, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(200, 26)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if flip:
		s.layout_direction = Control.LAYOUT_DIRECTION_RTL       # zoom in towards the right
	s.value_changed.connect(func(_v: float) -> void: _apply())
	row.add_child(s)
	_sliders[key] = s
	col.add_child(row)


func _val(key: String) -> float:
	return (_sliders[key] as HSlider).value


func _set_val(key: String, v: float) -> void:
	(_sliders[key] as HSlider).set_value_no_signal(v)


func _unhandled_input(event: InputEvent) -> void:
	if active:
		if event.is_action_pressed(&"photo_mode") or event.is_action_pressed(&"pause") or event.is_action_pressed(&"race_decline"):
			close()
		elif event.is_action_pressed(&"race_accept"):
			take()
		elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_H:
			_panel.visible = not _panel.visible
			_hint.visible = _panel.visible
		else:
			return
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"photo_mode") and not get_tree().paused and not _car.input_locked:
		open()
		get_viewport().set_input_as_handled()


func open() -> void:
	_was = get_viewport().get_camera_3d()
	if _was == null:
		return
	active = true
	get_tree().paused = true
	for n: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var l := n as CanvasLayer
		if l != self and l.visible:
			_hidden.append(l)
			l.visible = false
	var env := _day.environment
	_before = {"exposure": env.tonemap_exposure, "contrast": env.adjustment_contrast, "saturation": env.adjustment_saturation, "hour": _day.hour, "msaa": get_viewport().msaa_3d, "scale": get_viewport().scaling_3d_scale}
	_cam = Camera3D.new()
	_cam.near = 0.05
	_cam.far = _was.far
	_attr = CameraAttributesPractical.new()
	_cam.attributes = _attr
	add_child(_cam)
	_cam.global_transform = _was.global_transform
	_cam.make_current()
	var e := _was.global_basis.get_euler()
	_yaw = e.y
	_pitch = e.x
	_set_val("fov", _was.fov)
	_set_val("roll", 0.0)
	_set_val("focus", clampf(_cam.global_position.distance_to(_car.global_position), 0.5, 60.0))
	_set_val("blur", 0.0)
	_set_val("exposure", 1.0)
	_set_val("contrast", 1.0)
	_set_val("saturation", 1.0)
	_set_val("vignette", 0.0)
	_set_val("hour", _day.hour)
	_filter.select(0)
	_panel.visible = true
	_hint.visible = true
	_toast.text = ""
	visible = true
	get_viewport().msaa_3d = Viewport.MSAA_4X
	_apply()


func close() -> void:
	if not active or _busy:
		return
	active = false
	visible = false
	for l in _hidden:
		if is_instance_valid(l):
			l.visible = true
	_hidden.clear()
	_day.hour = _before["hour"]
	_day.refresh()
	var env := _day.environment
	env.adjustment_contrast = _before["contrast"]
	env.adjustment_saturation = _before["saturation"]
	get_viewport().msaa_3d = _before["msaa"]
	if is_instance_valid(_was):
		_was.make_current()
	_cam.queue_free()
	get_tree().paused = false


func _apply() -> void:
	if not active:
		return
	if absf(_day.hour - _val("hour")) > 0.01:
		_day.hour = _val("hour")
		_day.refresh()
		_before["exposure"] = _day.environment.tonemap_exposure
	var env := _day.environment
	env.tonemap_exposure = float(_before["exposure"]) * _val("exposure")
	env.adjustment_contrast = float(_before["contrast"]) * _val("contrast")
	env.adjustment_saturation = float(_before["saturation"]) * _val("saturation")
	_cam.fov = _val("fov")
	_cam.global_basis = Basis.from_euler(Vector3(_pitch, _yaw, deg_to_rad(-_val("roll"))))
	var blur := _val("blur")
	var d := _val("focus")
	_attr.dof_blur_amount = 0.02 + blur * 0.16
	_attr.dof_blur_far_enabled = blur > 0.01
	_attr.dof_blur_far_distance = d * 1.15 + 0.4
	_attr.dof_blur_far_transition = d * 1.4 + 2.0
	_attr.dof_blur_near_enabled = blur > 0.01 and d > 1.5
	_attr.dof_blur_near_distance = d * 0.75
	_attr.dof_blur_near_transition = d * 0.5
	var m := _grade.material as ShaderMaterial
	m.set_shader_parameter(&"mode", int(FILTERS[_filter.selected][1]))
	m.set_shader_parameter(&"vignette", _val("vignette"))
	_grade.visible = _filter.selected > 0 or _val("vignette") > 0.0


func _on_drag(event: InputEvent) -> void:
	var b := event as InputEventMouseButton
	if b:
		if b.button_index == MOUSE_BUTTON_LEFT:
			_dragging = b.pressed
		elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_set_val("fov", _val("fov") * (0.94 if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.064))
			_apply()
	var mm := event as InputEventMouseMotion
	if mm and _dragging:
		_turn(-mm.relative * look_speed * _val("fov") / 70.0)


func _turn(deg: Vector2) -> void:
	_yaw += deg_to_rad(deg.x)
	_pitch = clampf(_pitch + deg_to_rad(deg.y), -1.5, 1.5)
	_apply()


func _process(delta: float) -> void:
	if not active or _busy:
		return
	var move := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_A): move.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D): move.x += 1.0
	if Input.is_physical_key_pressed(KEY_W): move.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S): move.z += 1.0
	if Input.is_physical_key_pressed(KEY_E): move.y += 1.0
	if Input.is_physical_key_pressed(KEY_Q): move.y -= 1.0
	var left := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if left.length() > 0.15:
		move += Vector3(left.x, 0.0, left.y)
	move.y += maxf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT), 0.0) - maxf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT), 0.0)
	var right := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if right.length() > 0.15:
		_turn(-right * stick_speed * delta)
	if move.length() > 0.05:
		var speed := fly_speed * (fast_factor if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		var flat := Basis(Vector3.UP, _yaw)
		var dir := _cam.global_basis * Vector3(move.x, 0.0, move.z) if absf(_pitch) < 1.2 else flat * Vector3(move.x, 0.0, move.z)
		_go(_cam.global_position + (dir + Vector3.UP * move.y) * speed * delta)


## Moves the camera, near the car, over the ground and not through walls.
func _go(to: Vector3) -> void:
	var from := _cam.global_position
	var space := _car.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to + (to - from).normalized() * 0.3, CarCamera.BLOCK_LAYER)
	var hit := space.intersect_ray(q)
	if hit:
		var n: Vector3 = hit["normal"]
		to = from + (to - from).slide(n) * 0.5
	var gap := to - _car.global_position
	if gap.length() > max_distance:
		to = _car.global_position + gap.normalized() * max_distance
	var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(to + Vector3.UP * 3.0, to + Vector3.DOWN * min_height, CarCamera.BLOCK_LAYER))
	if down and to.y < float(down["position"].y) + min_height:
		to.y = float(down["position"].y) + min_height
	_cam.global_position = to


## Takes the picture: two frames at full resolution without the panel.
func take() -> void:
	if _busy:
		return
	_busy = true
	_root.visible = false
	_toast.text = ""
	var vp := get_viewport()
	vp.scaling_3d_scale = 1.0
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	GameManager.apply_settings()
	vp.msaa_3d = Viewport.MSAA_4X
	var path := save_image(img)
	_root.visible = true
	_flash.color.a = 0.85
	create_tween().tween_property(_flash, "color:a", 0.0, 0.35)
	AudioManager.play("shutter", 0.0, 1.0, &"Interfaz")
	_toast.text = "FOTO GUARDADA  ·  " + path if path != "" else "No se pudo guardar la foto"
	_busy = false
	if path != "":
		SaveManager.set_stat("photos", int(SaveManager.stat("photos", 0)) + 1)
		photo_taken.emit(path)


## In Pictures/Valle Alto; if that folder cannot be written, with the saved game.
func save_image(img: Image) -> String:
	var file := "ValleAlto_%s.png" % Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	for base: String in [OS.get_system_dir(OS.SYSTEM_DIR_PICTURES).path_join(folder), "user://fotos"]:
		if base.begins_with("/" + folder) or base == folder:
			continue
		if DirAccess.make_dir_recursive_absolute(base) != OK and not DirAccess.dir_exists_absolute(base):
			continue
		var full := base.path_join(file)
		if img.save_png(full) == OK:
			return ProjectSettings.globalize_path(full)
	return ""
