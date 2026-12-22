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

@export_group("Terrain")
## Texture repeats per vertex for each terrain texture, in the order of area_a.json "textures".
@export var terrain_uv_scales: PackedFloat32Array = PackedFloat32Array([0.3, 0.4, 0.13, 0.42, 0.2, 0.16, 0.22, 0.3, 0.4, 0.5, 0.34, 0.5])
## Tint of the loose gravel beside the roads and on the dirt roads.
@export var road_dust: Color = Color(1.06, 0.99, 0.88)
## Tint for each terrain texture (real ground photos are dull; a tint keeps the detail and adds life).
@export var terrain_tints: PackedColorArray = PackedColorArray([Color(0.95, 0.95, 0.66), Color(0.86, 0.93, 0.66), Color(1.08, 0.98, 0.88), Color(1.05, 1.0, 0.86),
		Color(1, 1, 1), Color(1.05, 1.0, 0.92), Color(1, 1, 1), Color(1, 1, 1), Color(1, 1, 1), Color(1, 0.98, 0.92),
		Color(0.8, 0.79, 0.78), Color(0.88, 0.87, 0.88)])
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
var day: DayNight
var weather: Weather
var bounds: Rect2                                ## the built area (x, z)
var spots: RoadSpots                             ## the nearest road to a point
var _town: TownModels
var _water: Dictionary = {}                      # Vector2i (WATER_CELL m) -> PackedVector3Array of water surface points
const WATER_CELL: float = 16.0


func _ready() -> void:
	info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "area_a.json"))
	bounds = Rect2(float(info["area"]["x0"]), float(info["area"]["z0"]), float(info["area"]["size"]), float(info["area"]["size"]))
	spots = RoadSpots.new()
	spots.load_json(MapData.WORLD_DIR + "roads.json", bounds)
	_build_sky()
	_build_terrain()
	_build_meshes()
	_build_town()
	_build_vegetation()
	_build_setpieces()
	_build_sea()
	_build_far_land()
	_spawn_player()
	_build_festival()
	var grass := Grass.new()
	grass.name = "Grass"
	add_child(grass)
	grass.build(terrain as WorldTerrain, info["textures"], DIR + "grass_mask.bin", get_node("Car") as Node3D)
	_open()


## From the menu: the arrival flight (whole the first time, a swoop afterwards), then the car. Opened directly
## (from the editor or a test): straight into the car.
func _open() -> void:
	var hud := get_node("CarHud") as CarHud
	if not GameManager.arriving:
		hud.show_hints()
		get_tree().create_timer(3.0).timeout.connect(AudioManager.start_radio)
		return
	GameManager.arriving = false
	var full := not bool(SaveManager.stat("arrived", false))
	SaveManager.set_stat("arrived", true)
	var arrival := Arrival.new()
	arrival.name = "Arrival"
	arrival.setup(get_node("Car") as CarController, get_node("CarCamera") as CarCamera, day, weather, full,
			[get_node("Races"), get_node("Missions"), get_node("Challenges")])
	arrival.finished.connect(hud.show_hints)
	add_child(arrival)
	get_tree().create_timer(0.6).timeout.connect(AudioManager.start_radio)


# ---------------------------------------------------------------- sky, light, weather
func _build_sky() -> void:
	day = DayNight.new()
	day.name = "DayNight"
	add_child(day)
	weather = Weather.new()
	weather.name = "Weather"
	weather.day_path = NodePath("../DayNight")
	add_child(weather)


# ---------------------------------------------------------------- terrain
func _build_terrain() -> void:
	var area: Dictionary = info["area"]
	var n := int(info["vertices"])
	var t := WorldTerrain.new()
	t.name = "Ground"
	t.road_dust = road_dust
	add_child(t)
	t.build(area, n, FileAccess.get_file_as_bytes(DIR + "height_a.bin"), FileAccess.get_file_as_bytes(DIR + "control_a.bin"), info["textures"],
			terrain_uv_scales, terrain_tints, macro_variation_1, macro_variation_2,
			load(TEX_DIR + "terrain_albedo_array.webp") as TextureLayered, load(TEX_DIR + "terrain_normal_array.webp") as TextureLayered,
			info.get("ground_chunks", []), _road_map())
	(t.get_node("Ground") as StaticBody3D).collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER   # people stand on it too
	terrain = t


## Where the roads run, for the ground's gravel shoulders and wheel ruts (tools/world/smooth_roads.py).
func _road_map() -> Texture2D:
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(DIR + "road_map.bin")) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Ground height at a world point (x, z).
func height_at(x: float, z: float) -> float:
	return (terrain as WorldTerrain).height_at(x, z) if terrain is WorldTerrain else 0.0


## Height of the water's surface at (x, z), or -INF where there is none.
func water_level(x: float, z: float) -> float:
	var c := Vector2i(floori(x / WATER_CELL), floori(z / WATER_CELL))
	var best := -INF
	var best_d := 14.0 * 14.0
	for cx in range(-1, 2):
		for cz in range(-1, 2):
			for v: Vector3 in _water.get(c + Vector2i(cx, cz), PackedVector3Array()):
				var d := (v.x - x) * (v.x - x) + (v.z - z) * (v.z - z)
				if d < best_d:
					best_d = d
					best = v.y
	if height_at(x, z) < 0.0:
		best = maxf(best, 0.0)
	return best


## Metres to the nearest water within `reach` (x) and whether it is the sea or the lake (y = 1) or a river (0).
func water_near(p: Vector3, reach: float) -> Vector2:
	var best := INF
	var open_water := 0.0
	var c := Vector2i(floori(p.x / WATER_CELL), floori(p.z / WATER_CELL))
	var n := ceili(reach / WATER_CELL)
	for cx in range(-n, n + 1):
		for cz in range(-n, n + 1):
			var k := c + Vector2i(cx, cz)
			if _water.has(k):
				var d := Vector2(cx, cz).length() * WATER_CELL
				if d < best:
					best = d
					open_water = 1.0 if absf((_water[k] as PackedVector3Array)[0].y - float(info.get("lake_level", 42.0))) < 0.6 else 0.0
	for a in 12:
		for r: float in [30.0, 80.0, reach]:
			var q := Vector2(p.x, p.z) + Vector2.from_angle(TAU * a / 12.0) * r
			if r < best and height_at(q.x, q.y) < -0.3:
				best = r
				open_water = 1.0
	return Vector2(best, open_water)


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
		if kind == "water":
			for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				var wc := Vector2i(floori(v.x / WATER_CELL), floori(v.z / WATER_CELL))
				var list: PackedVector3Array = _water.get(wc, PackedVector3Array())
				list.append(v)
				_water[wc] = list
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
	m.set_shader_parameter("asphalt_albedo", load("res://assets/textures/road_clean/asphalt_diff.jpg"))
	m.set_shader_parameter("asphalt_normal", load("res://assets/textures/road_clean/asphalt_nor_gl.jpg"))
	m.set_shader_parameter("asphalt_arm", load("res://assets/textures/road_clean/asphalt_arm.jpg"))
	m.set_shader_parameter("cobble_albedo", load(PH + "cobblestone_floor_08/cobblestone_floor_08_diff_1k.jpg"))
	m.set_shader_parameter("cobble_normal", load(PH + "cobblestone_floor_08/cobblestone_floor_08_nor_gl_1k.jpg"))
	m.set_shader_parameter("cobble_arm", load(PH + "cobblestone_floor_08/cobblestone_floor_08_arm_1k.jpg"))
	m.set_shader_parameter("wear_tex", load(ROAD + "road_wear.png"))
	m.set_shader_parameter("crossing_tex", load(ROAD + "crossings_diff.jpg"))
	m.set_shader_parameter("bike_tex", load(ROAD + "bike_lane_diff.jpg"))
	var ground: ShaderMaterial = (terrain as WorldTerrain).ground_material()
	var gravel := (info["textures"] as Array).find("gravel")
	m.set_shader_parameter("ground_array", ground.get_shader_parameter("albedo_array"))
	m.set_shader_parameter("gravel_layer", float(gravel))
	var tint := (ground.get_shader_parameter("tints") as Array)[gravel] as Vector3
	m.set_shader_parameter("gravel_tint", tint * Vector3(road_dust.r, road_dust.g, road_dust.b))
	return m


func _bridge_material() -> ShaderMaterial:
	var dir := "res://assets/textures/polyhaven/concrete_pavement_02/concrete_pavement_02_"
	return _concrete(dir + "diff_1k.jpg", dir + "arm_1k.jpg", dir + "nor_gl_1k.jpg", bridge_scale, bridge_tint)


## Sidewalks: concrete slabs with a worn kerb (textures from the "City Road Layout Mockup", CC BY).
func _sidewalk_material() -> ShaderMaterial:
	return _concrete(ROAD + "sidewalk_diff.jpg", ROAD + "sidewalk_orm.jpg", ROAD + "sidewalk_nor_gl.jpg", sidewalk_scale, Color.WHITE)


func _concrete(albedo: String, orm: String, normal: String, scale: float, tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/triplanar_wet.gdshader")
	m.set_shader_parameter("albedo_tex", load(albedo))
	m.set_shader_parameter("orm_tex", load(orm))
	m.set_shader_parameter("normal_tex", load(normal))
	m.set_shader_parameter("scale", scale)
	m.set_shader_parameter("tint", tint)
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
	_town = town
	var lamps := StreetLamps.new()                        # light at night
	lamps.name = "StreetLamps"
	add_child(lamps)
	lamps.build(town.lamps)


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


## The rest of the valley on the horizon.
func _build_far_land() -> void:
	var far := FarLand.new()
	far.name = "FarLand"
	add_child(far)
	far.build(DIR + "height_far.bin", info["area"])


## The festival, the balloons, each town's big letters and the barriers where the roads end.
func _build_festival() -> void:
	if info.has("festival_site"):
		var fest := Festival.new()
		fest.name = "Festival"
		fest.car_path = NodePath("../Car")
		add_child(fest)
		fest.build(self, info["festival_site"])
		fest.add_places((get_node("People") as NpcManager).places)
	var air := Balloons.new()
	air.name = "Balloons"
	add_child(air)
	air.build(self)
	var side := Roadside.new()
	side.name = "Roadside"
	add_child(side)
	side.build(DIR + "roadside.json")
	var shore := LakeShore.new()
	shore.name = "LakeShore"
	add_child(shore)
	shore.build(DIR + "shore.json", (get_node("People") as NpcManager).places)
	var papel := StreetGarlands.new()
	papel.name = "StreetGarlands"
	add_child(papel)
	papel.build(MapData.WORLD_DIR + "garlands.json")
	var ends := ClosedRoads.new()
	ends.name = "ClosedRoads"
	add_child(ends)
	ends.build(DIR + "road_ends.json", self)
	for l: Dictionary in info.get("landmarks", []):
		KitMaterials.place(self, String(l["model"]).get_file().get_basename(),
				Transform3D(Basis(Vector3.UP, float(l["yaw"])), Vector3(l["x"], l["y"], l["z"])), 500.0)


# ---------------------------------------------------------------- player
func _spawn_player() -> void:
	var s: Dictionary = info["spawn"]
	var car: CarController = load("res://scenes/vehicles/car.tscn").instantiate()
	car.name = "Car"
	var car_id: String = SaveManager.selected_car()          # the car and skin chosen in the menu
	var spec: Dictionary = CarCatalog.get_car(car_id)
	if not spec.is_empty():
		(car_tuning if car_tuning else CarTuning.get_default()).apply(car, spec, SaveManager.equipped_skin(car_id))
	car.apply_assists()
	SaveManager.setting_changed.connect(car.on_setting)
	car.position = Vector3(s["x"], s["y"], s["z"])
	car.rotation.y = -float(s["heading"])
	car.add_to_group(&"player_car")
	var home := Transform3D(Basis(Vector3.UP, -float(s["heading"])), car.position)
	car.home_respawn = func() -> Transform3D:             # "volver a la calle": the nearest road, not under water
		var f := -car.global_basis.z
		return spots.nearest(car.global_position, Vector2(f.x, f.z), home, 0.6)
	car.festival_spot = home
	add_child(car)
	var cam := CarCamera.new()
	cam.name = "CarCamera"
	cam.car_path = NodePath("../Car")
	add_child(cam)
	_add_car_systems()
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
	people.setup_places(info.get("models", []), info.get("props", []))
	people.places.add_meeting(info.get("meeting", []))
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
	var breakables := StreetProps.new()                  # chairs, pots, signs, lamps... fly when you hit them
	breakables.name = "StreetProps"
	breakables.car_path = NodePath("../Car")
	breakables.skills_path = NodePath("../Skills")
	add_child(breakables)
	breakables.setup(_town)
	breakables.broke.connect(people.on_broke)
	breakables.lamp_broken.connect((get_node("StreetLamps") as StreetLamps).set_broken)
	var skill_hud := SkillHud.new()
	skill_hud.name = "SkillHud"
	skill_hud.chain_path = NodePath("../Skills")
	add_child(skill_hud)
	var guard := WorldGuard.new()                        # water, the edge of the map, falling through
	guard.name = "WorldGuard"
	guard.car_path = NodePath("../Car")
	guard.world = self
	add_child(guard)
	guard.rescued.connect(func(why: String) -> void: feed.post("DE VUELTA AL CAMINO", why, MenuTheme.ACCENT_2))
	weather.changed.connect(func(kind: String, text: String) -> void:
		if kind != "clear":
			feed.post("CLIMA", text + ("  ·  el piso se pone resbaloso" if kind in ["rain", "storm"] else ""), Color(0.55, 0.75, 1.0)))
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
	_add_horizon_functions(feed, skills)


## Horizon-style functions: arrows on the road, slipstream, fast travel, roads discovered, feats and photo mode.
func _add_horizon_functions(feed: GameFeed, skills: SkillChain) -> void:
	var line := RoadLine.new()
	line.name = "RoadLine"
	line.car_path = NodePath("../Car")
	add_child(line)
	var tow := Slipstream.new()
	tow.name = "Slipstream"
	tow.car_path = NodePath("../Car")
	tow.skills_path = NodePath("../Skills")
	add_child(tow)
	var roads := RoadDiscovery.new()
	roads.name = "RoadDiscovery"
	roads.car_path = NodePath("../Car")
	add_child(roads)
	roads.milestone.connect(func(percent: int) -> void:
		feed.banner("%d %% DE LOS CAMINOS" % percent, "+1 giro gratis", MenuTheme.ACCENT_2))
	var travel := FastTravel.new()
	travel.name = "FastTravel"
	travel.car_path = NodePath("../Car")
	travel.spots = spots
	add_child(travel)
	travel.refused.connect(func(why: String) -> void: feed.post("VIAJE RÁPIDO", why, MenuTheme.ACCENT_2))
	(get_node("WorldMap") as WorldMap).can_travel = true
	var feats := Feats.new()
	feats.name = "Feats"
	feats.car_path = NodePath("../Car")
	add_child(feats)
	feats.watch(skills)
	feats.reached.connect(func(f: Dictionary) -> void:
		feed.post("HAZAÑA  ·  +%s CR" % MenuTheme.format_credits(int(f["cr"])), String(f["name"]), MenuTheme.ACCENT_2))
	(get_node("StreetProps") as StreetProps).broke.connect(func(_kind: String, _where: Vector3, _heavy: bool) -> void: Feats._add("props", 1))
	var photo := PhotoMode.new()                         # last, so it hears the keys first
	photo.name = "PhotoMode"
	photo.car_path = NodePath("../Car")
	photo.day_path = NodePath("../DayNight")
	add_child(photo)
	photo.photo_taken.connect(func(path: String) -> void: feed.post("FOTO GUARDADA", path, MenuTheme.ACCENT_2))


## What makes the car sound, shine and rewind.
func _add_car_systems() -> void:
	var sound := CarAudio.new()
	sound.name = "CarAudio"
	sound.car_path = NodePath("../Car")
	add_child(sound)
	var others := NearCarsAudio.new()
	others.name = "NearCarsAudio"
	others.car_path = NodePath("../Car")
	add_child(others)
	var place := Ambience.new()
	place.name = "Ambience"
	place.car_path = NodePath("../Car")
	place.people_path = NodePath("../People")
	add_child(place)
	var lights := CarLights.new()
	lights.name = "CarLights"
	lights.car_path = NodePath("../Car")
	add_child(lights)
	var sparks := CarSparks.new()
	sparks.name = "CarSparks"
	sparks.car_path = NodePath("../Car")
	add_child(sparks)
	var blur := SpeedBlur.new()
	blur.name = "SpeedBlur"
	blur.car_path = NodePath("../Car")
	add_child(blur)
	var rewind := Rewind.new()
	rewind.name = "Rewind"
	rewind.car_path = NodePath("../Car")
	add_child(rewind)
	var world_hud := WorldHud.new()
	world_hud.name = "WorldHud"
	world_hud.day_path = NodePath("../DayNight")
	world_hud.weather_path = NodePath("../Weather")
	add_child(world_hud)
