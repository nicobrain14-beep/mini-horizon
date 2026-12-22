class_name TownModels
extends Node3D
## The towns' buildings (real models from Sketchfab, see assets/models/buildings/library.json) and street
## furniture (Kenney, CC0: street lights, power poles, traffic lights), placed by
## tools/world/build_godot_world.py (front on the sidewalk, turned with the street). Each model is drawn as a
## MultiMesh per chunk (one draw call per material for all its copies there; small chunks so the near ones
## get the detailed mesh and the far ones the simpler automatic LOD), hidden beyond `view_distance`. Every
## building collides with its real shape (its own surfaces, shared per model) and every pole with a thin
## cylinder, so the car hits the walls themselves, not an invisible box around them.
## Shadows: the detailed buildings do not cast them (that was most of the cost: every material of every model,
## again for each shadow split). Instead each chunk has one invisible mesh of boxes, one per building, that only
## casts shadows: one draw call per chunk and split.
## Windows that are only holes in a model's walls (one would see the inside of the wall at the back) get glass
## panes (assets/models/buildings/glass.json, from tools/buildings/find_windows.py): all the panes of a chunk
## are one mesh with one glass material, so they cost one draw call per chunk.

@export var view_distance: float = 500.0       ## houses fade out beyond this (fog hides the edge)
@export var tall_view_distance: float = 1100.0  ## towers, churches and other tall buildings stay longer (the skyline)
@export var tall_height: float = 18.0
@export var prop_view_distance: float = 280.0
@export var tree_view_distance: float = 380.0  ## street and plaza trees
@export var small_prop_view_distance: float = 110.0   ## hydrants, bins, planters, bags: only seen up close
@export var car_view_distance: float = 220.0
@export_range(0.25, 2.0) var prop_view_scale: float = 1.0   ## multiplies the view distance the props library gives each model (doorstep and yard things)
@export var chunk_size: float = 250.0          ## small groups: culled finely, near ones detailed, far ones simpler
@export var prop_chunk_size: float = 300.0     ## street props: bigger groups (they are many and small, fewer draw calls)
@export var small_prop_chunk_size: float = 100.0   ## small things seen only up close (pots, chairs, yard things): small groups, so they stop drawing nearby and the farther groups use simpler meshes
@export var small_prop_view_limit: float = 160.0   ## props with a view distance up to this use the small groups
@export var shadow_box_height: float = 0.92    ## shadow boxes a bit lower than the roof ridge (gabled roofs)
@export var shadow_view_distance: float = 320.0
@export_group("Windows")
@export var glass_color: Color = Color(0.05, 0.065, 0.08)       ## the glass, a little brighter or darker per window
@export var curtain_color: Color = Color(0.42, 0.37, 0.3)       ## some windows have a curtain behind the glass
@export_range(0.0, 1.0) var curtain_chance: float = 0.3
@export_range(0.0, 1.0) var lit_chance: float = 0.46            ## windows with the light on at night
@export_group("Paint")
## Whitewashed houses (`paint` in assets/models/buildings/library.json: the name of their wall material) get the
## colours of a Mexican town, one per house, with damp at the foot of the walls (assets/shaders/house_paint.gdshader).
@export var paint_colors: PackedColorArray = PackedColorArray([Color(0.25, 0.42, 0.72), Color(0.88, 0.38, 0.55),
		Color(0.95, 0.76, 0.32), Color(0.8, 0.45, 0.3), Color(0.45, 0.68, 0.48), Color(0.95, 0.58, 0.28),
		Color(0.86, 0.66, 0.42), Color(0.66, 0.55, 0.78)])
@export_range(0.0, 1.0) var white_share: float = 0.18   ## houses left white
@export_range(0.0, 1.0) var paint_amount: float = 0.85
@export_group("Own houses")
## The game's own Mexican houses (assets/models/casas/) take their wall colour from the palette of the place.
@export var vivid_colors: PackedColorArray = PackedColorArray([Color(0.93, 0.67, 0.24), Color(0.85, 0.32, 0.26), Color(0.92, 0.5, 0.25),
		Color(0.2, 0.42, 0.62), Color(0.9, 0.47, 0.53), Color(0.93, 0.89, 0.8), Color(0.47, 0.66, 0.5), Color(0.74, 0.24, 0.24),
		Color(0.95, 0.77, 0.42), Color(0.36, 0.6, 0.66), Color(0.8, 0.42, 0.3), Color(0.62, 0.42, 0.6)])     ## San Lucero: all colours
@export var village_colors: PackedColorArray = PackedColorArray([Color(0.93, 0.91, 0.85), Color(0.94, 0.92, 0.87), Color(0.93, 0.9, 0.82),
		Color(0.95, 0.93, 0.89), Color(0.93, 0.89, 0.78), Color(0.92, 0.72, 0.4), Color(0.5, 0.68, 0.76), Color(0.9, 0.58, 0.45)])   ## the villages: mostly whitewash with a red band
@export var city_colors: PackedColorArray = PackedColorArray([Color(0.9, 0.86, 0.76), Color(0.88, 0.74, 0.52), Color(0.83, 0.54, 0.38),
		Color(0.92, 0.9, 0.85), Color(0.72, 0.76, 0.74), Color(0.86, 0.63, 0.38), Color(0.78, 0.4, 0.32), Color(0.55, 0.65, 0.72),
		Color(0.93, 0.8, 0.6), Color(0.68, 0.74, 0.6), Color(0.88, 0.66, 0.6)])                             ## Ciudad Alta
@export_range(0.0, 0.6) var sun_bleach: float = 0.2       ## how faded the paint is
@export var vivid_centre: Vector2 = Vector2(-1700.0, 1450.0)
@export var vivid_radius: float = 950.0
@export var city_west_edge: float = 200.0           ## east of this it is the city
@export_group("Foundations")
## A stone plinth under every building, as wide as its walls where they meet the ground
## (assets/models/buildings/footprints.json, from tools/buildings/footprints.py). Where the ground runs lower than
## the building's base (far away the terrain is coarser and sits lower) the house stands on a foundation, as on a
## real hillside, instead of floating. Up close it is under the ground.
@export var foundation_depth: float = 6.0      ## metres the plinth goes down from the building's base
@export var foundation_inset: float = 0.05     ## metres inside the walls (no flicker where they meet)
@export var foundation_texture_size: float = 2.4   ## metres one repeat of the stone texture covers
@export var foundation_tint: Color = Color(0.8, 0.78, 0.74)

const GLASS_PATH := "res://assets/models/buildings/glass.json"
const GLASS_SHADER := preload("res://assets/shaders/window_glass.gdshader")
const FOOTPRINTS_PATH := "res://assets/models/buildings/footprints.json"
const OWN_PROPS_DIR := "res://assets/models/props/own/"      # made by tools/festival/build_street.py, with the KitMaterials
const LIBRARY_PATH := "res://assets/models/buildings/library.json"
const PAINT_SHADER := preload("res://assets/shaders/house_paint.gdshader")
const CASA_DIR := "res://assets/models/casas/"          ## the game's own houses (tools/buildings/build_casas.py)
const CASA_TEXTURES := "res://assets/textures/casas/"
const STONE_ALBEDO := "res://assets/textures/polyhaven/stone_wall/stone_wall_diff_1k.jpg"
const STONE_NORMAL := "res://assets/textures/polyhaven/stone_wall/stone_wall_nor_gl_1k.jpg"

## Where the street lamps stand (their feet), for StreetLamps.
var lamps := PackedVector3Array()

## Every loose thing on the streets, for StreetProps (which makes them fly when a car hits them): one entry each.
var loose_mesh: Array[MultiMesh] = []
var loose_index := PackedInt32Array()          # which copy in that MultiMesh
var loose_model := PackedInt32Array()          # index in `models`
var loose_at: Array[Transform3D] = []
var loose_shape: Array[CollisionShape3D] = []  # its collision, or null when it had none
var models_info: Array = []

var _meshes: Dictionary = {}                  # model index -> Mesh
var _shapes: Dictionary = {}                  # model index -> ConcavePolygonShape3D (the building's real shape)
var _glass_material: ShaderMaterial
var _stone_material: StandardMaterial3D
var _casa_mat: ShaderMaterial
var _paint: Dictionary = {}                   # model path -> name of its wall material to paint


## How far a street prop stays visible: from the props library (doorstep and yard things), else by its kind.
func _prop_view(m: Dictionary, kit: String) -> float:
	if m.has("view"):
		return float(m["view"]) * prop_view_scale
	return {"prop_tree": tree_view_distance, "prop_tree_plaza": tree_view_distance, "prop_car": car_view_distance,
			"prop_clutter": small_prop_view_distance, "prop_pot": small_prop_view_distance, "prop_planter": small_prop_view_distance,
			"prop_hydrant": small_prop_view_distance, "prop_bin": small_prop_view_distance, "prop_shrub": small_prop_view_distance,
			"prop_works": small_prop_view_distance * 1.6, "prop_planter_tree": tree_view_distance,
			"prop_cafe": small_prop_view_distance, "prop_chair": small_prop_view_distance, "prop_picnic": small_prop_view_distance}.get(kit, prop_view_distance)


func build(models: Array, buildings: Array, props: Array) -> void:
	models_info = models
	var groups: Dictionary = {}               # Vector3i(model, cx, cz) -> Array of entries
	var n_buildings := buildings.size()
	var all: Array = buildings + props
	for k in all.size():
		var e: Array = all[k]
		var cs := chunk_size
		if k >= n_buildings:
			var pm: Dictionary = models[int(e[0])]
			cs = small_prop_chunk_size if _prop_view(pm, String(pm["kit"])) <= small_prop_view_limit else prop_chunk_size
		var key := Vector3i(int(e[0]), floori(float(e[1]) / cs), floori(float(e[3]) / cs))
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(e)
	var bodies: Dictionary = {}               # Vector3i (chunk x, chunk z, 1 = props) -> StaticBody3D
	var boxes: Dictionary = {}                # Vector2i chunk -> Array of Vector3 (shadow boxes' corners)
	var panes := _load_panes()                # model path -> Array of panes (4 corners each, model space)
	var glass: Dictionary = {}                # Vector3i(chunk x, chunk z, tall) -> Array of Vector3 (4 per pane)
	var plinths: Dictionary = {}              # Vector3i(chunk x, chunk z, tall) -> Array of Vector3 (8 corners each)
	var footprints := _load_footprints()      # model path -> [x0, z0, x1, z1] where its walls meet the ground
	_paint = _load_paint()
	for key: Vector3i in groups:
		var m: Dictionary = models[key.x]
		var mesh := _mesh(key.x, m["path"])
		if mesh == null:
			continue
		var list: Array = groups[key]
		var kit := String(m["kit"])
		var is_prop := kit == "roads" or kit.begins_with("prop_")
		var collide := String(m.get("collide", ""))     # none / box / post from the props library; "" = by kit
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		var painted := _paint.has(String(m["path"]))
		var own := String(m["path"]).begins_with(CASA_DIR)
		mm.use_custom_data = painted or own
		mm.instance_count = list.size()
		var ck := Vector2i(key.y, key.z)
		var bk := Vector3i(ck.x, ck.y, 1 if is_prop else 0)
		if not bodies.has(bk):
			var b := StaticBody3D.new()
			b.name = "Colliders_%d_%d%s" % [ck.x, ck.y, "_props" if is_prop else ""]
			b.set_meta(&"surface", "asphalt")
			if not is_prop:
				b.collision_layer = 1 | CarCamera.BLOCK_LAYER    # the chase camera stays out of buildings, not posts
			add_child(b)
			bodies[bk] = b
		var body: StaticBody3D = bodies[bk]
		var mn: Array = m["min"]
		var mx: Array = m["max"]
		var model_panes: Array = panes.get(String(m["path"]), [])
		var glass_key := Vector3i(ck.x, ck.y, 1 if float(mx[1]) - float(mn[1]) > tall_height else 0)
		var foot: Array = footprints.get(String(m["path"]), [mn[0], mn[2], mx[0], mx[2]])
		for i in list.size():
			var e: Array = list[i]
			var sc := float(e[5])
			var basis := Basis(Vector3.UP, float(e[4]))
			if e.size() > 7:                                # leaning with the ground under it (its normal's x and z)
				var up := Vector3(float(e[6]), 0.0, float(e[7]))
				up.y = sqrt(maxf(1.0 - up.x * up.x - up.z * up.z, 0.0))
				basis = Basis(Quaternion(Vector3.UP, up)) * basis
			var origin := Vector3(float(e[1]), float(e[2]), float(e[3]))
			mm.set_instance_transform(i, Transform3D(basis.scaled_local(Vector3.ONE * sc), origin))
			if own:
				mm.set_instance_custom_data(i, _own_look(m["look"]) if m.has("look") else _casa_look(origin))
			elif painted:
				mm.set_instance_custom_data(i, _paint_for(origin))
			if not is_prop and foundation_depth > 0.0:
				if not plinths.has(glass_key):
					plinths[glass_key] = []
				var top := float(mn[1]) * sc + 0.02
				for c in 8:                                     # bit 0 = x, bit 1 = y, bit 2 = z (as the shadow boxes)
					var fx := float(foot[2]) * sc - foundation_inset if c & 1 else float(foot[0]) * sc + foundation_inset
					var fz := float(foot[3]) * sc - foundation_inset if c & 4 else float(foot[1]) * sc + foundation_inset
					(plinths[glass_key] as Array).append(origin + basis * Vector3(fx, top if c & 2 else top - foundation_depth, fz))
			if not model_panes.is_empty() and not is_prop:
				var xf := Transform3D(basis.scaled_local(Vector3.ONE * sc), origin)
				if not glass.has(glass_key):
					glass[glass_key] = []
				for pane: Array in model_panes:
					for c: Array in pane:
						(glass[glass_key] as Array).append(xf * Vector3(float(c[0]), float(c[1]), float(c[2])))
			var loose: bool = is_prop and StreetProps.is_loose(kit, String(m["path"]))
			if loose:
				loose_mesh.append(mm)
				loose_index.append(i)
				loose_model.append(key.x)
				loose_at.append(Transform3D(basis.scaled_local(Vector3.ONE * sc), origin))
				loose_shape.append(null)
			if kit == "prop_lamp":
				lamps.append(origin)
			if collide == "none" or kit in ["prop_clutter", "prop_pot", "prop_shrub", "prop_works", "prop_chair"]:
				continue                                        # small things: they fly (StreetProps), nothing to stop the car
			var shape := CollisionShape3D.new()
			if collide == "post" or (collide == "" and is_prop and kit not in ["prop_car", "prop_utility", "prop_bench", "prop_barrier", "prop_planter", "prop_cafe", "prop_cart", "prop_picnic"]):
				var cyl := CylinderShape3D.new()                # posts and trunks
				cyl.radius = float(m["radius"]) if m.has("radius") else {"prop_tree": 0.35, "prop_tree_plaza": 0.5, "prop_bin": 0.3, "prop_hydrant": 0.16, "prop_planter_tree": 0.8}.get(kit, 0.15)
				cyl.height = minf((float(mx[1]) - float(mn[1])) * sc, 6.0)
				shape.shape = cyl
				shape.transform = Transform3D(Basis(), origin + Vector3(0, cyl.height * 0.5, 0))
			else:
				if is_prop:
					var box := BoxShape3D.new()
					box.size = Vector3(float(mx[0]) - float(mn[0]), float(mx[1]) - float(mn[1]), float(mx[2]) - float(mn[2])) * sc
					shape.shape = box
					var centre := Vector3(float(mn[0]) + float(mx[0]), float(mn[1]) + float(mx[1]), float(mn[2]) + float(mx[2])) * 0.5 * sc
					shape.transform = Transform3D(basis, origin + basis * centre)
				else:
					# buildings: their real shape (walls, porches, corners), one shared shape per model
					shape.shape = _collision_shape(key.x, mesh)
					shape.transform = Transform3D(basis.scaled_local(Vector3.ONE * sc), origin)
				if not is_prop and not boxes.has(ck):
					boxes[ck] = []
				if own:                                          # its own boxes, a little inside the walls
					for q: Array in m.get("shadows", []):
						for c in 8:
							(boxes[ck] as Array).append(origin + basis * (Vector3(float(q[3] if c & 1 else q[0]), float(q[1]) if c & 2 else float(mn[1]), float(q[4] if c & 4 else q[2])) * sc))
					body.add_child(shape)
					continue
				var lo := Vector3(float(mn[0]), float(mn[1]), float(mn[2])) * sc
				var hi := Vector3(float(mx[0]), float(mn[1]) + (float(mx[1]) - float(mn[1])) * shadow_box_height, float(mx[2])) * sc
				for c in (8 if not is_prop else 0):          # props cast their own shadows
					var corner := Vector3(hi.x if c & 1 else lo.x, hi.y if c & 2 else lo.y, hi.z if c & 4 else lo.z)
					(boxes[ck] as Array).append(origin + basis * corner)
			body.add_child(shape)
			if loose:
				loose_shape[loose_shape.size() - 1] = shape
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [String(m["path"]).get_file().get_basename(), key.y, key.z]
		mmi.multimesh = mm
		var tall := float(mx[1]) - float(mn[1]) > tall_height
		var view := tall_view_distance if tall else view_distance
		if is_prop:
			view = _prop_view(m, kit)
		mmi.visibility_range_end = view
		mmi.visibility_range_end_margin = 60.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not is_prop or (kit not in ["prop_tree", "prop_tree_plaza", "prop_car", "prop_planter_tree"] and not bool(m.get("shadow", false))):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # buildings: shadow boxes; small props: none (cheap)
		add_child(mmi)
	for ck: Vector2i in boxes:
		add_child(_shadow_boxes(PackedVector3Array(boxes[ck]), ck))
	for gk: Vector3i in glass:
		add_child(_glass_panes(PackedVector3Array(glass[gk]), gk))
	for pk: Vector3i in plinths:
		add_child(_plinths(PackedVector3Array(plinths[pk]), pk))


## The one material of all the game's own houses.
static func casa_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/casa.gdshader")
	m.set_shader_parameter("albedo_array", load(CASA_TEXTURES + "casas_albedo.jpg"))
	m.set_shader_parameter("normal_array", load(CASA_TEXTURES + "casas_normal.webp"))
	m.set_shader_parameter("signs", load(CASA_TEXTURES + "rotulos.jpg"))
	m.set_shader_parameter("murals", load(CASA_TEXTURES + "murales.jpg"))
	return m


## One of the game's own houses: its wall colour (rgb, linear) and its seed (a), from which the shader draws the rest.
func _casa_look(p: Vector3) -> Color:
	var h := absf(sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453)
	var set_ := village_colors
	if Vector2(p.x, p.z).distance_to(vivid_centre) < vivid_radius:
		set_ = vivid_colors
	elif p.x > city_west_edge:
		set_ = city_colors
	var c := set_[int(fposmod(h * 13.7, 1.0) * set_.size()) % set_.size()]
	c = c.lerp(Color(0.9, 0.86, 0.78), sun_bleach * lerpf(0.4, 1.6, fposmod(h * 5.1, 1.0))) * lerpf(0.94, 1.05, fposmod(h * 3.3, 1.0))
	c = c.srgb_to_linear()
	c.a = fposmod(h * 7.77, 1.0)
	return c


## The buildings of the plazas have a colour of their own: [r, g, b, seed] from casas.json.
func _own_look(look: Array) -> Color:
	var c := Color(float(look[0]), float(look[1]), float(look[2])).srgb_to_linear()
	c.a = float(look[3])
	return c


## One house's paint (rgb) and how much of it (a), the same every time for the same spot.
func _paint_for(p: Vector3) -> Color:
	var h := absf(sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453)
	var r := h - floorf(h)
	if r < white_share or paint_colors.is_empty():
		return Color(1, 1, 1, 0)
	var c := paint_colors[int(fposmod(h * 13.7, 1.0) * paint_colors.size()) % paint_colors.size()]
	c.a = paint_amount * lerpf(0.85, 1.0, fposmod(h * 3.3, 1.0))
	return c


func _load_paint() -> Dictionary:
	var out := {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIBRARY_PATH))
	if data is Dictionary:
		for e: Dictionary in (data as Dictionary).get("models", []):
			if e.has("paint"):
				out[String(e["path"])] = String(e["paint"])
	return out


## The model's wall material (named in the library) swapped for the paint shader, keeping its textures.
func _painted(mesh: Mesh, wall: String) -> Mesh:
	var copy := mesh.duplicate() as Mesh
	for sidx in copy.get_surface_count():
		var orig := copy.surface_get_material(sidx) as BaseMaterial3D
		if orig == null or orig.resource_name != wall:
			continue
		var mat := ShaderMaterial.new()
		mat.shader = PAINT_SHADER
		mat.set_shader_parameter("albedo_tex", orig.albedo_texture)
		mat.set_shader_parameter("albedo_color", orig.albedo_color)
		if orig.normal_enabled and orig.normal_texture != null:
			mat.set_shader_parameter("normal_tex", orig.normal_texture)
			mat.set_shader_parameter("use_normal", true)
		mat.set_shader_parameter("roughness", clampf(orig.roughness + 0.3, 0.0, 1.0))
		(copy as ArrayMesh).surface_set_material(sidx, mat)
	return copy


func _load_footprints() -> Dictionary:
	if not FileAccess.file_exists(FOOTPRINTS_PATH):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(FOOTPRINTS_PATH))
	return (data as Dictionary).get("footprints", {}) if data is Dictionary else {}


## One mesh of stone plinths (8 corners per building, bit 0 = x, bit 1 = y, bit 2 = z): the four sides and the top,
## each face with its own vertices so the stone is lit flat; the texture is laid on in world space (triplanar).
func _plinths(corners: PackedVector3Array, pk: Vector3i) -> MeshInstance3D:
	const FACES := [[0, 2, 6, 4], [1, 3, 7, 5], [2, 3, 7, 6], [0, 1, 3, 2], [4, 5, 7, 6]]   # x0, x1, top, z0, z1 (no bottom)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	for b in corners.size() / 8:
		var o := b * 8
		var centre := Vector3.ZERO
		for k in 8:
			centre += corners[o + k] / 8.0
		for f: Array in FACES:
			var q := [corners[o + f[0]], corners[o + f[1]], corners[o + f[2]], corners[o + f[3]]]
			var nrm: Vector3 = ((q[1] - q[0]) as Vector3).cross(q[3] - q[0]).normalized()
			if nrm.dot((q[0] + q[2]) * 0.5 - centre) < 0.0:
				q.reverse()                                 # loop counter-clockwise seen from outside
				nrm = -nrm
			var v := verts.size()
			for k in 4:
				verts.append(q[k])
				normals.append(nrm)
			idx.append_array([v, v + 2, v + 1, v, v + 3, v + 2])   # clockwise from outside: Godot's front faces
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _stone_material == null:
		_stone_material = StandardMaterial3D.new()
		_stone_material.albedo_texture = load(STONE_ALBEDO)
		_stone_material.albedo_color = foundation_tint
		_stone_material.normal_enabled = true
		_stone_material.normal_texture = load(STONE_NORMAL)
		_stone_material.roughness = 0.92
		_stone_material.uv1_triplanar = true
		_stone_material.uv1_world_triplanar = true
		_stone_material.uv1_scale = Vector3.ONE / foundation_texture_size
		_stone_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(0, _stone_material)
	var mi := MeshInstance3D.new()
	mi.name = "Foundations_%d_%d%s" % [pk.x, pk.y, "_tall" if pk.z == 1 else ""]
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = tall_view_distance if pk.z == 1 else view_distance
	mi.visibility_range_end_margin = 60.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return mi


func _load_panes() -> Dictionary:
	if not FileAccess.file_exists(GLASS_PATH):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(GLASS_PATH))
	return (data as Dictionary).get("panes", {}) if data is Dictionary else {}


## One mesh of window panes (4 corners each: bottom left, bottom right, top right, top left, seen from outside),
## seen as far as the buildings they belong to (gk.z = 1: tall buildings).
func _glass_panes(corners: PackedVector3Array, gk: Vector3i) -> MeshInstance3D:
	var n := corners.size()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var sizes := PackedVector2Array()
	var idx := PackedInt32Array()
	normals.resize(n)
	colors.resize(n)
	uvs.resize(n)
	sizes.resize(n)
	for q in n / 4:
		var o := q * 4
		var nrm := (corners[o + 1] - corners[o]).cross(corners[o + 3] - corners[o]).normalized()
		var size := Vector2(corners[o].distance_to(corners[o + 1]), corners[o].distance_to(corners[o + 3]))
		var h := absf(sin(corners[o].dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453)
		var r1 := h - floorf(h)
		var r2 := fposmod(h * 7.31, 1.0)
		var tint := glass_color * lerpf(0.7, 1.35, r1)
		if r2 < curtain_chance:
			tint = glass_color.lerp(curtain_color, lerpf(0.35, 0.7, r1))
		var r3 := fposmod(h * 3.77, 1.0)
		tint.a = 0.15 + 0.85 * r3 / lit_chance if r3 < lit_chance else 0.0     # at night: how it is lit (window_glass.gdshader)
		for k in 4:
			normals[o + k] = nrm
			colors[o + k] = tint
			sizes[o + k] = size
		uvs[o] = Vector2(0, 0)
		uvs[o + 1] = Vector2(1, 0)
		uvs[o + 2] = Vector2(1, 1)
		uvs[o + 3] = Vector2(0, 1)
		idx.append_array([o, o + 2, o + 1, o, o + 3, o + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = sizes
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _glass_material == null:
		_glass_material = ShaderMaterial.new()
		_glass_material.shader = GLASS_SHADER
	mesh.surface_set_material(0, _glass_material)
	var mi := MeshInstance3D.new()
	mi.name = "Windows_%d_%d%s" % [gk.x, gk.y, "_tall" if gk.z == 1 else ""]
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = tall_view_distance if gk.z == 1 else view_distance
	mi.visibility_range_end_margin = 60.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return mi


## One mesh of closed boxes (8 corners per building, in order: bit 0 = x, bit 1 = y, bit 2 = z) that only casts shadows.
func _shadow_boxes(corners: PackedVector3Array, ck: Vector2i) -> MeshInstance3D:
	const FACES := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	var idx := PackedInt32Array()
	for b in corners.size() / 8:
		for f: Array in FACES:
			var o := b * 8
			idx.append_array([o + f[0], o + f[1], o + f[2], o + f[0], o + f[2], o + f[3]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "ShadowBoxes_%d_%d" % [ck.x, ck.y]
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mi.visibility_range_end = shadow_view_distance
	return mi


## The building's own surfaces as a collision shape, built once per model and shared by all its copies.
func _collision_shape(index: int, mesh: Mesh) -> Shape3D:
	if not _shapes.has(index):
		var shape := mesh.create_trimesh_shape()
		(shape as ConcavePolygonShape3D).backface_collision = true      # some models have walls facing in
		_shapes[index] = shape
	return _shapes[index]


func _mesh(index: int, path: String) -> Mesh:
	if _meshes.has(index):
		return _meshes[index]
	var scene := load(path) as PackedScene
	var mesh: Mesh = null
	if scene != null:
		var node := scene.instantiate()
		var mis := node.find_children("*", "MeshInstance3D", true, false)
		if not mis.is_empty():
			mesh = (mis[0] as MeshInstance3D).mesh
			if path.begins_with(CASA_DIR):
				if _casa_mat == null:
					_casa_mat = casa_material()
				mesh.surface_set_material(0, _casa_mat)
			elif path.begins_with(OWN_PROPS_DIR):
				mesh = KitMaterials.mesh(path)
			if _paint.has(path) and mesh is ArrayMesh:
				mesh = _painted(mesh, String(_paint[path]))
		node.free()
	_meshes[index] = mesh
	return mesh
