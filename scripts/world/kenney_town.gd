class_name KenneyTown
extends Node3D
## The towns' buildings and street furniture from the Kenney city kits (CC0): shops, houses, warehouses,
## street lights, power poles and traffic lights, placed by tools/world/build_godot_world.py (front on the
## sidewalk, turned with the street). Each model is drawn as a MultiMesh per 500 m chunk (one draw call for
## all its copies there), hidden beyond `view_distance`; every building has a box collider and every pole a
## thin one, so the car crashes into them.

@export var view_distance: float = 1000.0
@export var prop_view_distance: float = 320.0
@export var chunk_size: float = 500.0

var _meshes: Dictionary = {}                  # model index -> Mesh


func build(models: Array, buildings: Array, props: Array) -> void:
	var groups: Dictionary = {}               # Vector3i(model, cx, cz) -> Array of entries
	for e: Array in buildings + props:
		var key := Vector3i(int(e[0]), floori(float(e[1]) / chunk_size), floori(float(e[3]) / chunk_size))
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(e)
	var bodies: Dictionary = {}               # Vector2i chunk -> StaticBody3D
	for key: Vector3i in groups:
		var m: Dictionary = models[key.x]
		var mesh := _mesh(key.x, m["path"])
		if mesh == null:
			continue
		var list: Array = groups[key]
		var is_prop := String(m["kit"]) == "roads"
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
			if is_prop:
				var cyl := CylinderShape3D.new()
				cyl.radius = 0.18
				cyl.height = (float(mx[1]) - float(mn[1])) * sc
				shape.shape = cyl
				shape.transform = Transform3D(Basis(), origin + Vector3(0, cyl.height * 0.5, 0))
			else:
				var box := BoxShape3D.new()
				box.size = Vector3(float(mx[0]) - float(mn[0]), float(mx[1]) - float(mn[1]), float(mx[2]) - float(mn[2])) * sc
				shape.shape = box
				var centre := Vector3(float(mn[0]) + float(mx[0]), float(mn[1]) + float(mx[1]), float(mn[2]) + float(mx[2])) * 0.5 * sc
				shape.transform = Transform3D(basis, origin + basis * centre)
			body.add_child(shape)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [String(m["path"]).get_file().get_basename(), key.y, key.z]
		mmi.multimesh = mm
		mmi.visibility_range_end = prop_view_distance if is_prop else view_distance
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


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
