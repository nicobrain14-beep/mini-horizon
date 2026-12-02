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

@export var view_distance: float = 500.0       ## houses fade out beyond this (fog hides the edge)
@export var tall_view_distance: float = 1100.0  ## towers, churches and other tall buildings stay longer (the skyline)
@export var tall_height: float = 18.0
@export var prop_view_distance: float = 280.0
@export var tree_view_distance: float = 380.0  ## street and plaza trees
@export var small_prop_view_distance: float = 110.0   ## hydrants, bins, planters, bags: only seen up close
@export var car_view_distance: float = 220.0
@export var chunk_size: float = 250.0          ## small groups: culled finely, near ones detailed, far ones simpler
@export var prop_chunk_size: float = 300.0     ## street props: bigger groups (they are many and small, fewer draw calls)
@export var shadow_box_height: float = 0.92    ## shadow boxes a bit lower than the roof ridge (gabled roofs)
@export var shadow_view_distance: float = 320.0

var _meshes: Dictionary = {}                  # model index -> Mesh
var _shapes: Dictionary = {}                  # model index -> ConcavePolygonShape3D (the building's real shape)


func build(models: Array, buildings: Array, props: Array) -> void:
	var groups: Dictionary = {}               # Vector3i(model, cx, cz) -> Array of entries
	var n_buildings := buildings.size()
	var all: Array = buildings + props
	for k in all.size():
		var e: Array = all[k]
		var cs := chunk_size if k < n_buildings else prop_chunk_size
		var key := Vector3i(int(e[0]), floori(float(e[1]) / cs), floori(float(e[3]) / cs))
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(e)
	var bodies: Dictionary = {}               # Vector2i chunk -> StaticBody3D
	var boxes: Dictionary = {}                # Vector2i chunk -> Array of Vector3 (shadow boxes' corners)
	for key: Vector3i in groups:
		var m: Dictionary = models[key.x]
		var mesh := _mesh(key.x, m["path"])
		if mesh == null:
			continue
		var list: Array = groups[key]
		var kit := String(m["kit"])
		var is_prop := kit == "roads" or kit.begins_with("prop_")
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		var ck := Vector2i(key.y, key.z)
		if not bodies.has(ck):
			var b := StaticBody3D.new()
			b.name = "Colliders_%d_%d" % [ck.x, ck.y]
			b.set_meta(&"surface", "asphalt")
			add_child(b)
			bodies[ck] = b
		var body: StaticBody3D = bodies[ck]
		var mn: Array = m["min"]
		var mx: Array = m["max"]
		for i in list.size():
			var e: Array = list[i]
			var sc := float(e[5])
			var basis := Basis(Vector3.UP, float(e[4]))
			var origin := Vector3(float(e[1]), float(e[2]), float(e[3]))
			mm.set_instance_transform(i, Transform3D(basis.scaled_local(Vector3.ONE * sc), origin))
			var shape := CollisionShape3D.new()
			if kit in ["prop_clutter", "prop_pot", "prop_shrub", "prop_works", "prop_chair"]:
				shape.free()                                    # small things: the car just drives through
				continue
			if is_prop and kit not in ["prop_car", "prop_utility", "prop_bench", "prop_barrier", "prop_planter", "prop_cafe", "prop_cart", "prop_picnic"]:
				var cyl := CylinderShape3D.new()                # posts and trunks
				cyl.radius = {"prop_tree": 0.35, "prop_tree_plaza": 0.5, "prop_bin": 0.3, "prop_hydrant": 0.16, "prop_planter_tree": 0.8}.get(kit, 0.15)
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
				var lo := Vector3(float(mn[0]), float(mn[1]), float(mn[2])) * sc
				var hi := Vector3(float(mx[0]), float(mn[1]) + (float(mx[1]) - float(mn[1])) * shadow_box_height, float(mx[2])) * sc
				for c in (8 if not is_prop else 0):          # props cast their own shadows
					var corner := Vector3(hi.x if c & 1 else lo.x, hi.y if c & 2 else lo.y, hi.z if c & 4 else lo.z)
					(boxes[ck] as Array).append(origin + basis * corner)
			body.add_child(shape)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [String(m["path"]).get_file().get_basename(), key.y, key.z]
		mmi.multimesh = mm
		var tall := float(mx[1]) - float(mn[1]) > tall_height
		var view := tall_view_distance if tall else view_distance
		if is_prop:
			view = {"prop_tree": tree_view_distance, "prop_tree_plaza": tree_view_distance, "prop_car": car_view_distance,
					"prop_clutter": small_prop_view_distance, "prop_pot": small_prop_view_distance, "prop_planter": small_prop_view_distance,
					"prop_hydrant": small_prop_view_distance, "prop_bin": small_prop_view_distance, "prop_shrub": small_prop_view_distance,
					"prop_works": small_prop_view_distance * 1.6, "prop_planter_tree": tree_view_distance,
					"prop_cafe": small_prop_view_distance, "prop_chair": small_prop_view_distance, "prop_picnic": small_prop_view_distance}.get(kit, prop_view_distance)
		mmi.visibility_range_end = view
		mmi.visibility_range_end_margin = 60.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if not is_prop or kit not in ["prop_tree", "prop_tree_plaza", "prop_car", "prop_planter_tree"]:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # buildings: shadow boxes; small props: none (cheap)
		add_child(mmi)
	for ck: Vector2i in boxes:
		add_child(_shadow_boxes(PackedVector3Array(boxes[ck]), ck))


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
		node.free()
	_meshes[index] = mesh
	return mesh
