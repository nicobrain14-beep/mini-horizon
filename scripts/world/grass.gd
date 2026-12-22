class_name Grass
extends Node3D
## 3D grass around the camera: a ring of small tiles with fine tufts, and a wider one with coarser tufts that takes
## over farther away. All the tiles of a ring share one MultiMesh; only their positions change as you drive, and
## the shader reads the terrain's maps to stand every blade on the ground (assets/shaders/grass.gdshader). No
## shadows, no nodes per plant. Graphics quality "Baja" leaves only the far ring.

@export_group("Near ring")
@export var near_tile: float = 8.0
@export var near_tiles: int = 9
@export var near_tufts: int = 460                     ## per tile
@export var near_reach: float = 32.0
@export_group("Far ring")
@export var far_tile: float = 20.0
@export var far_tiles: int = 9
@export var far_tufts: int = 620
@export var far_reach: float = 84.0
## By terrain texture name: how thick, how tall (m), how dry, how many flowers.
@export var kinds: Dictionary = {
	"grass": Vector4(1.0, 0.4, 0.06, 0.09), "forest": Vector4(0.55, 0.38, 0.3, 0.05), "dry": Vector4(0.6, 0.36, 0.85, 0.03),
	"farm": Vector4(0.5, 0.3, 0.45, 0.0), "gravel": Vector4(0.12, 0.25, 0.7, 0.02), "mud": Vector4(0.3, 0.5, 0.2, 0.0), "rock": Vector4(0.1, 0.22, 0.6, 0.03),
}

var _car: Node3D
var _rings: Array[Dictionary] = []
var _mats: Array[ShaderMaterial] = []
var _terrain: WorldTerrain


func build(terrain: WorldTerrain, textures: Array, mask_path: String, car: Node3D) -> void:
	_car = car
	_terrain = terrain
	var ground: ShaderMaterial = terrain.ground_material()
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(mask_path)) != OK:
		return
	var mask := ImageTexture.create_from_image(img)
	var k := []
	for t: String in textures:
		k.append(kinds.get(t, Vector4.ZERO))
	while k.size() < 16:
		k.append(Vector4.ZERO)
	var low := int(SaveManager.setting("quality", 1)) == 0
	var specs := [[near_tile, near_tiles, near_tufts, _tuft(6, 0.042, 2), Vector2(-2.0, -1.0), Vector2(near_reach - 9.0, near_reach)],
			[far_tile, far_tiles, far_tufts, _tuft(4, 0.1, 1), Vector2(near_reach - 11.0, near_reach - 3.0), Vector2(far_reach - 26.0, far_reach)]]
	for i in 2:
		if low and i == 0:
			continue
		var s: Array = specs[i]
		var m := ShaderMaterial.new()
		m.shader = load("res://assets/shaders/grass.gdshader")
		for p: String in ["heightmap", "controlmap", "albedo_array", "macro_noise", "tints", "macro_variation_1", "macro_variation_2", "macro_scale", "area_origin", "spacing", "map_size"]:
			m.set_shader_parameter(p, ground.get_shader_parameter(p))
		m.set_shader_parameter("mask", mask)
		m.set_shader_parameter("kinds", k)
		m.set_shader_parameter("fade_in", Vector2(-2.0, -1.0) if low else s[4])
		m.set_shader_parameter("fade_out", s[5])
		_mats.append(m)
		_rings.append(_ring(s[0], s[1], s[2], s[3], m, 40 + i))


## A tuft: blades around its middle, each a few triangles narrowing to a point, and a flower's head.
func _tuft(blades: int, width: float, segments: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for b in blades:
		var a := TAU * (float(b) + rng.randf_range(-0.3, 0.3)) / blades
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a + 0.6), 0, cos(a + 0.6)) * width * 0.5
		var foot := out * rng.randf_range(0.02, 0.12)
		var tall := rng.randf_range(0.65, 1.0)
		var lean := rng.randf_range(0.12, 0.34)
		var at := func(t: float) -> Vector3: return foot + out * lean * t * t + Vector3.UP * tall * t
		for s in segments:
			var t0 := float(s) / segments
			var t1 := float(s + 1) / segments
			var w0 := side * (1.0 - t0 * 0.75)
			var w1 := side * (1.0 - t1 * 0.75) if s < segments - 1 else Vector3.ZERO
			var p0: Vector3 = at.call(t0)
			var p1: Vector3 = at.call(t1)
			var quad := [[p0 - w0, t0], [p0 + w0, t0], [p1 + w1, t1], [p0 - w0, t0], [p1 + w1, t1], [p1 - w1, t1]]
			for v: Array in (quad.slice(0, 3) if s == segments - 1 else quad):
				st.set_uv(Vector2(0.5, v[1]))
				st.set_uv2(Vector2.ZERO)
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
	for f in 2:                                             # flower: two crossed diamonds
		var u := Vector3(0.035, 0, 0) if f == 0 else Vector3(0, 0, 0.035)
		var c := Vector3(0.03, 1.02, 0.02)
		for v: Vector3 in [c - u, c + Vector3.UP * 0.07, c + u, c - u, c + u, c - Vector3.UP * 0.06]:
			st.set_uv(Vector2(0.5, 0.95))
			st.set_uv2(Vector2(1, 0))
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	st.index()
	return st.commit()


func _ring(tile: float, tiles: int, tufts: int, mesh: ArrayMesh, mat: ShaderMaterial, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = tufts
	var side := ceili(sqrt(tufts))
	for i in tufts:                                          # a jittered grid: even cover, no rows
		var cell := Vector2(i % side, i / side)
		var p := (cell + Vector2(rng.randf(), rng.randf())) / side * tile
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, 0.0, p.y)))
	var nodes: Array[MultiMeshInstance3D] = []
	for i in tiles * tiles:
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.custom_aabb = AABB(Vector3(-1, -14, -1), Vector3(tile + 2, 28, tile + 2))
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(mi)
		nodes.append(mi)
	return {"tile": tile, "tiles": tiles, "nodes": nodes, "at": Vector2i(1 << 30, 0)}


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _rings.is_empty():
		return
	var eye := cam.global_position
	for m in _mats:
		m.set_shader_parameter("car_pos", _car.global_position)
		m.set_shader_parameter("car_dir", _car.global_basis.z)
	for r: Dictionary in _rings:
		var tile: float = r["tile"]
		var n: int = r["tiles"]
		var c := Vector2i(floori(eye.x / tile), floori(eye.z / tile))
		if c == r["at"]:
			continue
		r["at"] = c
		var nodes: Array[MultiMeshInstance3D] = r["nodes"]
		for i in nodes.size():                               # each node keeps its place modulo n: only the edge moves
			var gx := c.x - n / 2 + posmod(i % n - (c.x - n / 2), n)
			var gz := c.y - n / 2 + posmod(i / n - (c.y - n / 2), n)
			var at := Vector3(gx * tile, 0.0, gz * tile)
			at.y = _terrain.height_at(at.x + tile * 0.5, at.z + tile * 0.5)
			if nodes[i].position != at:
				nodes[i].position = at
