extends SceneTree
## Renders the picture of every car for the menu cards (assets/ui/cars/<id>.png, transparent
## background, three-quarter front view, the car's own colour). Needs a display:
##   godot --path . --rendering-driver opengl3 --resolution 1280x720 -s tools/cars/render_thumbs.gd
## ONLY="id1,id2" renders just those cars.

const OUT_DIR: String = "res://assets/ui/cars/"
const SIZE: Vector2i = Vector2i(640, 384)        # rendered, then halved (smooth edges)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	var sky := Sky.new()
	var pano := PanoramaSkyMaterial.new()
	pano.panorama = load("res://assets/hdri/kloppenheim_06_puresky_2k.hdr")
	sky.sky_material = pano
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
	key.light_energy = 1.7
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, 150.0, 0.0)
	fill.light_energy = 0.5
	vp.add_child(fill)
	var cam := Camera3D.new()
	cam.fov = 26.0
	vp.add_child(cam)
	var only: PackedStringArray = OS.get_environment("ONLY").split(",", false)
	for c: Dictionary in CarCatalog.cars():
		if not only.is_empty() and not c["id"] in only:
			continue
		var model := CarModel.new()
		model.paint_color = Color(c["color"])
		model.skin = CarSkins.shader_params(CarSkins.DEFAULT_SKIN, Color(c["color"]))
		vp.add_child(model)
		model.load_model(load(c["scene"]) as PackedScene)
		var box: AABB = model.body_aabb
		var center: Vector3 = box.get_center()
		var radius: float = box.size.length() * 0.5
		var dir := Vector3(-0.62, 0.32, -0.72).normalized()      # front-left, a little above (front is -Z)
		var dist: float = radius / sin(deg_to_rad(cam.fov * 0.5)) * 0.64
		cam.look_at_from_position(center + dir * dist, center + Vector3(0.0, -0.05 * box.size.y, 0.0))
		for i: int in 6:
			await process_frame
		var img: Image = vp.get_texture().get_image()
		img.resize(SIZE.x / 2, SIZE.y / 2, Image.INTERPOLATE_LANCZOS)
		img.save_png(ProjectSettings.globalize_path(OUT_DIR + c["id"] + ".png"))
		print("thumb ", c["id"])
		model.queue_free()
		await process_frame
	quit()
