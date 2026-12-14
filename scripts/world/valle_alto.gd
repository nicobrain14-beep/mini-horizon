class_name ValleAlto
extends Node3D
## The open world, area A (4 x 4 km): the festival, San Lucero, Tlacotal, the lake and the volcano.
## Everything comes from files written by tools/world/build_godot_world.py (assets/world/godot/):
## - the terrain (WorldTerrain, no plugins: 2 m between vertices), painted by rules with twelve real Poly Haven textures;
## - the roads: asphalt with painted lines (cobblestone in San Lucero), sidewalks with curbs in towns,
##   concrete bridges with parapets and piers, with collision (surface "asphalt"), in 500 m chunks that hide in
##   the distance;
## - water: the sea, the lake and the rivers;
## - the car starts at the festival; the minimap, the map (M) and the GPS use the real position;
## - races with rivals start at the columns of light (RaceEvents, routes in races.json).
## - everyday traffic on the paved roads around the player (Traffic, lanes from roads.json).

const DIR: String = MapData.WORLD_DIR + "godot/"
const TEX_DIR: String = "res://assets/textures/terrain/"
const PH: String = "res://assets/textures/polyhaven/"
const ROAD: String = "res://assets/textures/road_mockup/"

@export_group("Sky and light")
@export var hdri: Texture2D = preload("res://assets/hdri/kloppenheim_06_puresky_2k.hdr")
@export_range(0.1, 4.0) var exposure: float = 1.0
@export var sun_rotation_deg: Vector3 = Vector3(-16.0, 139.0, 0.0)
@export var sun_energy: float = 2.0
@export var sun_color: Color = Color(1.0, 0.8, 0.58)
@export var shadow_distance: float = 220.0
@export var fog_density: float = 0.00045
@export_group("Terrain")
## Texture repeats per vertex for each terrain texture, in the order of area_a.json "textures".
@export var terrain_uv_scales: PackedFloat32Array = PackedFloat32Array([0.25, 0.22, 0.12, 0.16, 0.16, 0.2, 0.14, 0.14, 0.2, 0.22, 0.34, 0.5])
## Tint for each terrain texture (real ground photos are dull; a tint keeps the detail and adds life).
@export var terrain_tints: PackedColorArray = PackedColorArray([Color(0.62, 0.86, 0.5), Color(0.72, 0.86, 0.62), Color(1, 1, 1), Color(1, 0.96, 0.9),
		Color(0.9, 0.95, 0.8), Color(1, 1, 1), Color(1, 1, 1), Color(0.85, 0.85, 0.85), Color(1, 1, 1), Color(0.95, 0.95, 0.92),
		Color(0.8, 0.84, 0.9), Color(0.9, 0.9, 0.95)])
## Large-scale colour variation over the ground, so wide slopes are never one flat colour.
@export var macro_variation_1: Color = Color(0.9, 1.0, 0.85)
@export var macro_variation_2: Color = Color(1.0, 0.92, 0.82)
@export_group("Roads and water")
@export var road_view_distance: float = 1400.0
@export var setpiece_view_distance: float = 1500.0
@export var sidewalk_scale: float = 0.3     ## sidewalk texture repeats per metre (one slab about 0.8 m)
@export var bridge_scale: float = 0.25      ## bridge concrete texture repeats per metre
@export var bridge_tint: Color = Color(0.86, 0.85, 0.82)
@export var sea_size: float = 16000.0
@export_group("Player car")
## Turns the catalogue car chosen in the menu into physics values (default values if empty).
@export var car_tuning: CarTuning

var info: Dictionary
var terrain: Node3D


func _ready() -> void:
	info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "area_a.json"))
	_build_environment()
	_build_sun()
	_build_terrain()
	_build_meshes()
	_build_town()
	_build_vegetation()
	_build_setpieces()
	_build_sea()
	_spawn_player()


# ---------------------------------------------------------------- sky, light
func _build_environment() -> void:
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = hdri
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = exposure
	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssr_enabled = true
	env.ssr_max_steps = 32
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.86, 0.8, 0.72)
	env.fog_density = fog_density
	env.fog_sky_affect = 0.1
	env.fog_aerial_perspective = 0.7
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)


func _build_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = sun_rotation_deg
	sun.light_energy = sun_energy
	sun.light_color = sun_color
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = shadow_distance
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 0.5
	add_child(sun)


# ---------------------------------------------------------------- terrain
func _build_terrain() -> void:
	var area: Dictionary = info["area"]
	var n := int(info["vertices"])
	var t := WorldTerrain.new()
	t.name = "Ground"
	add_child(t)
	t.build(area, n, FileAccess.get_file_as_bytes(DIR + "height_a.bin"), FileAccess.get_file_as_bytes(DIR + "control_a.bin"), info["textures"],
			terrain_uv_scales, terrain_tints, macro_variation_1, macro_variation_2,
			load(TEX_DIR + "terrain_albedo_array.webp") as TextureLayered, load(TEX_DIR + "terrain_normal_array.webp") as TextureLayered,
			info.get("ground_chunks", []))
	(t.get_node("Ground") as StaticBody3D).collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER   # people stand on it too
	terrain = t


## Ground height at a world point (x, z).
func height_at(x: float, z: float) -> float:
	return (terrain as WorldTerrain).height_at(x, z) if terrain is WorldTerrain else 0.0


# ---------------------------------------------------------------- roads, sidewalks, water
func _build_meshes() -> void:
	var blob := FileAccess.get_file_as_bytes(DIR + "meshes_a.bin")
	var mats := {
		"asphalt": _road_material(),
		"sidewalk": _sidewalk_material(),
		"bridge": _bridge_material(),
		"water": _water_material(),
	}
	var holder := Node3D.new()
	holder.name = "Roads"
	add_child(holder)
	for e: Dictionary in info["meshes"]:
		var kind: String = e["material"]
		var mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vec3s(_floats(blob, e["pos"]))
		arrays[Mesh.ARRAY_NORMAL] = _vec3s(_floats(blob, e["nrm"]))
		arrays[Mesh.ARRAY_TEX_UV] = _vec2s(_floats(blob, e["uv"]))
		arrays[Mesh.ARRAY_COLOR] = _colors(_floats(blob, e["col"]))
		if e.has("uv2"):                                        # asphalt: how much further back to draw it (under another road)
			arrays[Mesh.ARRAY_TEX_UV2] = _vec2s(_floats(blob, e["uv2"]))
		arrays[Mesh.ARRAY_INDEX] = blob.slice(e["idx"][0], e["idx"][0] + e["idx"][1]).to_int32_array()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mats[kind])
		var mi := MeshInstance3D.new()
		mi.name = "%s_%d_%d" % [kind, e["chunk"][0], e["chunk"][1]]
		mi.mesh = mesh
		mi.visibility_range_end = road_view_distance * (2.0 if kind == "water" else 1.0)
		mi.visibility_range_end_margin = 80.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if kind == "water":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(mi)
		if kind != "water":                                     # the car drives on roads and sidewalks
			var body := StaticBody3D.new()
			body.set_meta(&"surface", "asphalt")
			body.collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER      # people stand on them too
			var shape := CollisionShape3D.new()
			shape.shape = mesh.create_trimesh_shape()
			body.add_child(shape)
			mi.add_child(body)


func _floats(blob: PackedByteArray, rng: Array) -> PackedFloat32Array:
	return blob.slice(int(rng[0]), int(rng[0]) + int(rng[1])).to_float32_array()


func _vec3s(f: PackedFloat32Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(f.size() / 3)
	for i in out.size():
		out[i] = Vector3(f[i * 3], f[i * 3 + 1], f[i * 3 + 2])
	return out


func _vec2s(f: PackedFloat32Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(f.size() / 2)
	for i in out.size():
		out[i] = Vector2(f[i * 2], f[i * 2 + 1])
	return out


func _colors(f: PackedFloat32Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(f.size() / 4)
	for i in out.size():
		out[i] = Color(f[i * 4], f[i * 4 + 1], f[i * 4 + 2], f[i * 4 + 3])
	return out


func _road_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/road.gdshader")
	m.set_shader_parameter("asphalt_albedo", load(PH + "asphalt_02/asphalt_02_diff_2k.jpg"))
	m.set_shader_parameter("asphalt_normal", load(PH + "asphalt_02/asphalt_02_nor_gl_2k.jpg"))
	m.set_shader_parameter("asphalt_arm", load(PH + "asphalt_02/asphalt_02_arm_2k.jpg"))
	m.set_shader_parameter("cobble_albedo", load(PH + "cobblestone_floor_08/cobblestone_floor_08_diff_1k.jpg"))
	m.set_shader_parameter("cobble_normal", load(PH + "cobblestone_floor_08/cobblestone_floor_08_nor_gl_1k.jpg"))
	m.set_shader_parameter("cobble_arm", load(PH + "cobblestone_floor_08/cobblestone_floor_08_arm_1k.jpg"))
	m.set_shader_parameter("wear_tex", load(ROAD + "road_wear.png"))
	m.set_shader_parameter("crossing_tex", load(ROAD + "crossings_diff.jpg"))
	m.set_shader_parameter("bike_tex", load(ROAD + "bike_lane_diff.jpg"))
	return m


## Sidewalks: concrete slabs with a worn kerb (textures from the "City Road Layout Mockup", CC BY).
func _bridge_material() -> ORMMaterial3D:
	var m := ORMMaterial3D.new()
	var dir := "res://assets/textures/polyhaven/concrete_pavement_02/concrete_pavement_02_"
	m.albedo_texture = load(dir + "diff_1k.jpg")
	m.albedo_color = bridge_tint
	m.orm_texture = load(dir + "arm_1k.jpg")
	m.normal_enabled = true
	m.normal_texture = load(dir + "nor_gl_1k.jpg")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(bridge_scale, bridge_scale, bridge_scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _sidewalk_material() -> ORMMaterial3D:
	var m := ORMMaterial3D.new()
	m.albedo_texture = load(ROAD + "sidewalk_diff.jpg")
	m.orm_texture = load(ROAD + "sidewalk_orm.jpg")
	m.normal_enabled = true
	m.normal_texture = load(ROAD + "sidewalk_nor_gl.jpg")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(sidewalk_scale, sidewalk_scale, sidewalk_scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _orm_material(id: String, scale: float) -> ORMMaterial3D:
	var m := ORMMaterial3D.new()
	m.albedo_texture = load(PH + "%s/%s_diff_1k.jpg" % [id, id])
	m.orm_texture = load(PH + "%s/%s_arm_1k.jpg" % [id, id])
	m.normal_enabled = true
	m.normal_texture = load(PH + "%s/%s_nor_gl_1k.jpg" % [id, id])
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _water_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/water.gdshader")
	for p: String in ["ripples_a", "ripples_b"]:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.02 if p == "ripples_a" else 0.035
		noise.seed = 3 if p == "ripples_a" else 11
		var tex := NoiseTexture2D.new()
		tex.width = 512
		tex.height = 512
		tex.seamless = true
		tex.as_normal_map = true
		tex.bump_strength = 6.0
		tex.noise = noise
		m.set_shader_parameter(p, tex)
	return m


func _build_town() -> void:
	var town := TownModels.new()
	town.name = "Town"
	add_child(town)
	town.build(info.get("models", []), info.get("buildings", []), info.get("props", []))


## Trees, palms, cacti, magueys and bushes by biome (WorldVegetation: full models near, impostors far, wind).
func _build_vegetation() -> void:
	var v: Dictionary = info.get("vegetation", {})
	if v.is_empty() or not FileAccess.file_exists(DIR + String(v["file"])):
		return
	var veg := WorldVegetation.new()
	veg.name = "Vegetation"
	veg.target_path = NodePath("../Car")
	add_child(veg)
	veg.build(String(v["library"]), DIR + String(v["file"]))


## Whole city blocks placed as they are (tools/world/setpieces.json); the ground under them is already flat.
func _build_setpieces() -> void:
	for e: Dictionary in info.get("setpieces", []):
		if not ResourceLoader.exists(str(e["path"])):
			continue
		var node: Node3D = (load(str(e["path"])) as PackedScene).instantiate()
		node.name = "SetPiece_" + str(e["name"])
		node.position = Vector3(float(e["x"]), float(e["y"]), float(e["z"]))
		node.rotation.y = float(e["yaw"])
		add_child(node)
		var body := StaticBody3D.new()
		body.set_meta(&"surface", "asphalt")
		body.collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER
		node.add_child(body)
		for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			mi.visibility_range_end = setpiece_view_distance
			var shape := CollisionShape3D.new()
			shape.shape = mi.mesh.create_trimesh_shape()
			shape.transform = node.global_transform.affine_inverse() * mi.global_transform
			body.add_child(shape)


func _build_sea() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(sea_size, sea_size)
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	var sea := MeshInstance3D.new()
	sea.name = "Sea"
	sea.mesh = plane
	sea.material_override = _water_material()
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position = Vector3(0.0, 0.0, 0.0)
	add_child(sea)


# ---------------------------------------------------------------- player
func _spawn_player() -> void:
	var s: Dictionary = info["spawn"]
	var car: CarController = load("res://scenes/vehicles/car.tscn").instantiate()
	car.name = "Car"
	var car_id: String = SaveManager.selected_car()          # the car and skin chosen in the menu
	var spec: Dictionary = CarCatalog.get_car(car_id)
	if not spec.is_empty():
		(car_tuning if car_tuning else CarTuning.get_default()).apply(car, spec, SaveManager.equipped_skin(car_id))
	car.position = Vector3(s["x"], s["y"], s["z"])
	car.rotation.y = -float(s["heading"])
	add_child(car)
	var cam := CarCamera.new()
	cam.name = "CarCamera"
	cam.car_path = NodePath("../Car")
	add_child(cam)
	var hud := CarHud.new()
	hud.name = "CarHud"
	hud.car_path = NodePath("../Car")
	add_child(hud)
	var link := MapLink.new()
	link.name = "MapLink"
	link.car_path = NodePath("../Car")
	link.world_origin = Vector2.ZERO                      # this scene is Valle Alto itself
	add_child(link)
	add_child(preload("res://scenes/ui/minimap.tscn").instantiate())
	add_child(preload("res://scenes/ui/world_map.tscn").instantiate())
	var people := NpcManager.new()                       # people on the town sidewalks
	people.name = "People"
	people.car_path = NodePath("../Car")
	add_child(people)
	people.setup(info.get("walkways", []), info.get("walkway_ends", []))
	var traffic := Traffic.new()                         # everyday cars on the paved roads
	traffic.name = "Traffic"
	traffic.car_path = NodePath("../Car")
	traffic.people_path = NodePath("../People")
	traffic.world_info = info
	add_child(traffic)
	var feed := GameFeed.new()                           # notifications: discoveries, levels, challenges
	feed.name = "Feed"
	add_child(feed)
	var rewards := DriveRewards.new()                    # credits for every kilometre
	rewards.name = "DriveRewards"
	rewards.car_path = NodePath("../Car")
	add_child(rewards)
	rewards.rewarded.connect(func(text: String) -> void: feed.post("RECORRIDO", text, MenuTheme.ACCENT_2))
	var skills := SkillChain.new()                       # drifts, near misses, jumps, speed -> Fama
	skills.name = "Skills"
	skills.car_path = NodePath("../Car")
	add_child(skills)
	var skill_hud := SkillHud.new()
	skill_hud.name = "SkillHud"
	skill_hud.chain_path = NodePath("../Skills")
	add_child(skill_hud)
	var discovery := EventDiscovery.new()                # "Nuevo evento descubierto"
	discovery.name = "Discovery"
	discovery.car_path = NodePath("../Car")
	add_child(discovery)
	discovery.discovered.connect(func(e: Dictionary) -> void:
		var type: Dictionary = MapData.TYPES.get(e.get("type", ""), MapData.TYPES["asfalto"])
		feed.post("NUEVO EVENTO DESCUBIERTO  ·  +%d FAMA" % discovery.fame_per_event, String(e["name"]), type["color"]))
	var challenges := ChallengeEvents.new()              # radars, zones, jumps, boards, barns, viewpoints
	challenges.name = "Challenges"
	challenges.car_path = NodePath("../Car")
	challenges.skills_path = NodePath("../Skills")
	add_child(challenges)
	challenges.announce.connect(func(text: String, sub: String, color: Color, stars: int) -> void:
		feed.banner(text, sub, color, 2.6, stars))
	challenges.note.connect(feed.post)
	var missions := MissionEvents.new()                  # the story: Mariana, Lupe, Don Chema
	missions.name = "Missions"
	missions.car_path = NodePath("../Car")
	add_child(missions)
	missions.announce.connect(func(text: String, sub: String, color: Color, stars: int) -> void:
		feed.banner(text, sub, color, 3.0, stars))
	missions.note.connect(feed.post)
	var secrets := SecretHunts.new()                     # the three secret cars
	secrets.name = "Secrets"
	secrets.car_path = NodePath("../Car")
	add_child(secrets)
	secrets.announce.connect(func(text: String, sub: String, color: Color, stars: int) -> void:
		feed.banner(text, sub, color, 3.5, stars))
	secrets.note.connect(feed.post)
	var races := RaceEvents.new()                        # race starts: rivals, crowd, card, the race itself
	races.name = "Races"
	races.car_path = NodePath("../Car")
	races.camera_path = NodePath("../CarCamera")
	add_child(races)
	RaceManager.race_unlocked.connect(func(id: String) -> void:
		var ev := RaceManager.event_of(id)
		feed.banner("¡NUEVA CARRERA!", String(ev.get("name", id)), MapData.TYPES.get(ev.get("type", "asfalto"), MapData.TYPES["asfalto"])["color"], 3.0))
	var busy := func(on: bool) -> void:                  # during a mission: no race cards, zones or hunts
		races.paused = on
		challenges.paused = on
		secrets.paused = on
	missions.mission_started.connect(func(_id: String) -> void: busy.call(true))
	missions.mission_ended.connect(func(_id: String) -> void: busy.call(false))
	var pause := PauseMenu.new()                         # Esc: continue, reset car, main menu
	pause.name = "PauseMenu"
	pause.car_path = NodePath("../Car")
	add_child(pause)
