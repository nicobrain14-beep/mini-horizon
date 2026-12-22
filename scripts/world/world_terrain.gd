class_name WorldTerrain
extends Node3D
## The open world's ground, built without plugins (macOS on the development Mac blocks unsigned add-ons such
## as Terrain3D, and the account has no administrator rights to allow them).
## - Drawing: 256 m chunks, each with three levels of detail (2 m, 8 m and 32 m between vertices) that share
##   the same flat grid meshes; the shader lifts them from the height map and paints them from the control
##   map with the twelve ground textures (assets/shaders/terrain.gdshader).
## - Collision: one HeightMapShape3D per chunk (129 x 129 samples, 2 m apart), surface "grass".
## - height_at(x, z): the ground height anywhere (bilinear, the same surface the roads are laid on).

@export_group("Levels of detail")
@export var lod0_distance: float = 380.0      ## full detail (2 m) up to here
@export var lod1_distance: float = 1300.0     ## 8 m up to here, 32 m beyond
@export var far_distance: float = 9000.0
@export var lod1_drop: float = 0.25           ## metres the coarse levels sit lower
@export var lod2_drop: float = 1.2
@export var morph0_length: float = 110.0      ## metres over which the full level eases into the 8 m one (no pop)
@export var morph1_length: float = 320.0      ## and the 8 m level into the 32 m one
@export_group("Look")
@export var blend_sharpness: float = 0.75
@export var normal_strength: float = 1.0
@export var macro_scale: float = 0.0016
@export var road_dust: Color = Color(1.06, 0.99, 0.88)      ## gravel beside the roads and on the dirt roads (set by the level)

const CHUNK_CELLS: int = 128

var origin := Vector2.ZERO
var spacing: float = 2.0
var size: int = 0                             # samples per side
var heights: PackedFloat32Array


var _material: ShaderMaterial

func build(area: Dictionary, n: int, height_bytes: PackedByteArray, control_bytes: PackedByteArray, texture_names: Array,
		uv_scales: PackedFloat32Array, tints: PackedColorArray, macro1: Color, macro2: Color, albedo_array: TextureLayered,
		normal_array: TextureLayered, ground_ranges: Array = [], road_map: Texture2D = null) -> void:
	origin = Vector2(float(area["x0"]), float(area["z0"]))
	spacing = float(area["spacing"])
	size = n
	heights = height_bytes.to_float32_array()
	var himg := Image.create_from_data(n, n, false, Image.FORMAT_RF, height_bytes)
	var cimg := Image.create_from_data(n, n, false, Image.FORMAT_RF, control_bytes)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	var ntex := NoiseTexture2D.new()
	ntex.width = 256
	ntex.height = 256
	ntex.seamless = true
	ntex.generate_mipmaps = true
	ntex.noise = noise
	var scales: Array[float] = []
	var tint_v: Array[Vector3] = []
	for i in 16:
		scales.append(uv_scales[i] if i < uv_scales.size() else 0.2)
		var c: Color = tints[i] if i < tints.size() else Color.WHITE
		tint_v.append(Vector3(c.r, c.g, c.b))
	var shader: Shader = load("res://assets/shaders/terrain.gdshader")
	var mats: Array[ShaderMaterial] = []
	var steps := [1, 4, 16]
	var drops := [0.0, lod1_drop, lod2_drop]
	for l in 3:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("heightmap", ImageTexture.create_from_image(himg))
		m.set_shader_parameter("controlmap", ImageTexture.create_from_image(cimg))
		m.set_shader_parameter("albedo_array", albedo_array)
		m.set_shader_parameter("normal_array", normal_array)
		m.set_shader_parameter("macro_noise", ntex)
		m.set_shader_parameter("road_map", road_map)
		m.set_shader_parameter("dust_tint", Vector3(road_dust.r, road_dust.g, road_dust.b))
		m.set_shader_parameter("area_origin", origin)
		m.set_shader_parameter("spacing", spacing)
		m.set_shader_parameter("map_size", n)
		m.set_shader_parameter("lod_step", float(steps[l]))
		m.set_shader_parameter("lod_drop", drops[l])
		# geomorphing: done before the next level takes over (its visibility range switches within the 20 m margin)
		var lod_end: float = [lod0_distance, lod1_distance, far_distance][l]
		var morph_len: float = [morph0_length, morph1_length, 0.0][l]
		m.set_shader_parameter("morph_start", lod_end - 20.0 - morph_len if l < 2 else 1e9)
		m.set_shader_parameter("morph_end", lod_end - 20.0 if l < 2 else 2e9)
		m.set_shader_parameter("next_step", float(steps[mini(l + 1, 2)]))
		m.set_shader_parameter("next_drop", drops[mini(l + 1, 2)])
		m.set_shader_parameter("morph_down_only", l == 0)
		m.set_shader_parameter("uv_scales", scales)
		m.set_shader_parameter("tints", tint_v)
		m.set_shader_parameter("macro_variation_1", macro1)
		m.set_shader_parameter("macro_variation_2", macro2)
		m.set_shader_parameter("macro_scale", macro_scale)
		m.set_shader_parameter("blend_sharpness", blend_sharpness)
		m.set_shader_parameter("normal_strength", normal_strength)
		mats.append(m)
	# one material per level is shared by all chunks: share the textures too (no copies in memory)
	for l in range(1, 3):
		mats[l].set_shader_parameter("heightmap", mats[0].get_shader_parameter("heightmap"))
		mats[l].set_shader_parameter("controlmap", mats[0].get_shader_parameter("controlmap"))
	_material = mats[0]
	var meshes: Array[ArrayMesh] = [_grid(CHUNK_CELLS, spacing), _grid(CHUNK_CELLS / 4, spacing * 4.0), _grid(CHUNK_CELLS / 16, spacing * 16.0)]
	var ranges := [[0.0, lod0_distance], [lod0_distance, lod1_distance], [lod1_distance, far_distance]]
	var chunks := int(ceil(float(n - 1) / CHUNK_CELLS))
	var chunk_m := CHUNK_CELLS * spacing
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.set_meta(&"surface", "grass")
	add_child(body)
	var ranges_y: Dictionary = {}
	for e: Array in ground_ranges:
		ranges_y[Vector2i(int(e[0]), int(e[1]))] = Vector2(float(e[2]), float(e[3]))
	for cz in chunks:
		for cx in chunks:
			var data := PackedFloat32Array()
			for r in CHUNK_CELLS + 1:
				var iz := mini(cz * CHUNK_CELLS + r, n - 1)
				var x0 := cx * CHUNK_CELLS
				var x1 := mini(x0 + CHUNK_CELLS + 1, n)
				var row := heights.slice(iz * n + x0, iz * n + x1)
				var last := row[row.size() - 1]
				while row.size() < CHUNK_CELLS + 1:
					row.append(last)                        # past the area's edge: the edge height
				data.append_array(row)
			var yr: Vector2 = ranges_y.get(Vector2i(cx, cz), Vector2(-100.0, 1200.0))
			var lo := yr.x
			var hi := yr.y
			var pos := Vector3(origin.x + cx * chunk_m, 0.0, origin.y + cz * chunk_m)
			for l in 3:
				var mi := MeshInstance3D.new()
				mi.name = "Ground_%d_%d_L%d" % [cx, cz, l]
				mi.mesh = meshes[l]
				mi.material_override = mats[l]
				mi.position = pos
				mi.custom_aabb = AABB(Vector3(0.0, lo - 12.0, 0.0), Vector3(chunk_m, hi - lo + 14.0, chunk_m))
				mi.set_instance_shader_parameter(&"chunk_centre", pos + mi.custom_aabb.get_center())
				mi.visibility_range_begin = ranges[l][0]
				mi.visibility_range_end = ranges[l][1]
				# no margins: with them neither level showed near the switching distance right after a teleport or a
				# spawn (a hole in the ground with the sky in it); the geomorphing already hides the change
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if l < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
			var shape := HeightMapShape3D.new()
			shape.map_width = CHUNK_CELLS + 1
			shape.map_depth = CHUNK_CELLS + 1
			shape.map_data = data
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position = pos + Vector3(chunk_m * 0.5, 0.0, chunk_m * 0.5)
			cs.scale = Vector3(spacing, 1.0, spacing)
			body.add_child(cs)


func _process(_delta: float) -> void:
	# the geomorphing measures from the camera (vegetation.gd sets the same global; this keeps it right without it)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		RenderingServer.global_shader_parameter_set(&"veg_camera", cam.global_position)


## The finest level's material (the grass reads the same maps).
func ground_material() -> ShaderMaterial:
	return _material


## Ground height at a world point (bilinear on the 2 m grid).
func height_at(x: float, z: float) -> float:
	if size == 0:
		return 0.0
	var fx := clampf((x - origin.x) / spacing, 0.0, size - 1.001)
	var fz := clampf((z - origin.y) / spacing, 0.0, size - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := heights[iz * size + ix]
	var b := heights[iz * size + ix + 1]
	var c := heights[(iz + 1) * size + ix]
	var d := heights[(iz + 1) * size + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)


## A flat grid of cells x cells quads `step` metres apart, from (0, 0) to the chunk's far corner, with a skirt
## (border vertices marked y = -1, the shader hangs them down) so neighbouring levels never show a crack.
func _grid(cells: int, step: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var k := cells + 1
	for r in k:
		for c in k:
			verts.append(Vector3(c * step, 0.0, r * step))
	for r in cells:
		for c in cells:
			var a := r * k + c
			idx.append_array([a, a + 1, a + k, a + 1, a + k + 1, a + k])
	# skirt: a strip down along each border, facing out
	var border: Array[int] = []
	for c in k: border.append(c)
	for r in range(1, k): border.append(r * k + cells)
	for c in range(cells - 1, -1, -1): border.append(cells * k + c)
	for r in range(cells - 1, 0, -1): border.append(r * k)
	var first := verts.size()
	for b in border:
		var v := verts[b]
		verts.append(Vector3(v.x, -1.0, v.z))
	var nb := border.size()
	for i in nb:
		var a := border[i]
		var b := border[(i + 1) % nb]
		var sa := first + i
		var sb := first + (i + 1) % nb
		idx.append_array([a, sa, b, b, sa, sb])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
