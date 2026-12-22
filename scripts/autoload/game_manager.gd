extends Node
## Global game state. Also registers the default controls, so the project works
## without editing the Input Map by hand (they can still be changed there).

const DEFAULT_KEYS: Dictionary = {
	"accelerate": [KEY_W, KEY_UP],
	"brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"handbrake": [KEY_SPACE],
	"camera_next": [KEY_C],
	"reset_car": [KEY_T],
	"rewind": [KEY_R],
	"horn": [KEY_H],
	"radio_next": [KEY_N],
	"radio_toggle": [KEY_B],
	"photo_mode": [KEY_F],
	"gear_up": [KEY_X],
	"gear_down": [KEY_Z],
	"race_accept": [KEY_ENTER, KEY_KP_ENTER],
	"race_decline": [KEY_BACKSPACE],
	"fly_up": [KEY_E],
	"fly_down": [KEY_Q],
	"fly_fast": [KEY_SHIFT],
	"menu_prev": [KEY_Q],
	"menu_next": [KEY_E],
	"pause": [KEY_ESCAPE, KEY_P],
}

const PAD_BUTTONS: Dictionary = {
	"handbrake": [JOY_BUTTON_A], "rewind": [JOY_BUTTON_Y], "camera_next": [JOY_BUTTON_RIGHT_SHOULDER], "horn": [JOY_BUTTON_LEFT_STICK],
	"radio_next": [JOY_BUTTON_DPAD_RIGHT], "photo_mode": [JOY_BUTTON_DPAD_UP], "reset_car": [JOY_BUTTON_DPAD_DOWN],
	"menu_prev": [JOY_BUTTON_LEFT_SHOULDER], "menu_next": [JOY_BUTTON_RIGHT_SHOULDER], "pause": [JOY_BUTTON_START],
	"race_accept": [JOY_BUTTON_X], "race_decline": [JOY_BUTTON_B], "gear_up": [JOY_BUTTON_B], "gear_down": [JOY_BUTTON_X],
}
## Triggers and stick: action -> [axis, direction].
const PAD_AXES: Dictionary = {
	"accelerate": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	"steer_left": [JOY_AXIS_LEFT_X, -1.0], "steer_right": [JOY_AXIS_LEFT_X, 1.0],
}

## 3D render scale for the quality setting (Baja, Media, Alta); FSR upscales the rest.
@export var quality_scales: PackedFloat32Array = PackedFloat32Array([0.6, 0.77, 1.0])
@export var fsr_softness: float = 0.9               ## 0 = sharpest (halos round everything) .. 2 = softest

var arriving: bool = false                          ## the menu's Play was pressed: the world opens with the arrival flight
var _fps_label: Label


func _ready() -> void:
	_register_default_input()
	for action: String in PAD_BUTTONS:
		for b: JoyButton in PAD_BUTTONS[action]:
			_add_pad_button(action, b)
	for action: String in PAD_AXES:
		var m := InputEventJoypadMotion.new()
		m.axis = PAD_AXES[action][0]
		m.axis_value = PAD_AXES[action][1]
		InputMap.action_add_event(action, m)
		InputMap.action_set_deadzone(action, 0.12)
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fps_label = Label.new()
	_fps_label.position = Vector2(12, 8)
	_fps_label.add_theme_font_size_override("font_size", 18)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.visible = false
	layer.add_child(_fps_label)
	apply_settings.call_deferred()


func _process(_delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()


## Apple's own upscaler, which also smooths edges and leaves over time: only on a Mac.
func can_smooth() -> bool:
	return RenderingServer.get_current_rendering_driver_name() == "metal"


## Applies the saved settings (quality, full screen, FPS counter).
func apply_settings() -> void:
	var q: int = clampi(int(SaveManager.setting("quality", 1)), 0, quality_scales.size() - 1)
	var vp := get_viewport()
	vp.scaling_3d_scale = quality_scales[q]
	vp.fsr_sharpness = fsr_softness
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if quality_scales[q] < 0.99 else Viewport.SCALING_3D_MODE_BILINEAR
	var smooth: bool = can_smooth() and bool(SaveManager.setting("metalfx", false))
	if smooth:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
	vp.msaa_3d = Viewport.MSAA_2X if q == 2 and not smooth else Viewport.MSAA_DISABLED      # thin edges of the car and rails
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if smooth else Viewport.SCREEN_SPACE_AA_FXAA
	RenderingServer.directional_shadow_atlas_set_size([1536, 2048, 4096][q], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
			RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM][q])
	get_tree().call_group(&"day_night", &"apply_quality", q)
	get_tree().call_group(&"quality", &"apply_quality", q)
	var full: bool = bool(SaveManager.setting("fullscreen", false))
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	if full and mode != DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not full and mode == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	_fps_label.visible = bool(SaveManager.setting("show_fps", false))


func _add_pad_button(action: String, button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _register_default_input() -> void:
	for action: String in DEFAULT_KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.2)
		for key: Key in DEFAULT_KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
