class_name TownBuilder
extends Node3D
## Builds the town houses of an area from area_a.json "houses": [x, z, width, depth, angle, base_y, height,
## colour, floors]. One MultiMesh of boxes per 500 m chunk (one draw call each) with the house shader, and
## a box collider per house so the car stops at the walls. Chunks hide beyond `view_distance`.

## Wall colours: azul añil, rosa mexicano, amarillo, terracota, blanco, verde, naranja.
@export var palette: PackedColorArray = PackedColorArray([Color(0.2, 0.38, 0.66), Color(0.86, 0.32, 0.5), Color(0.93, 0.74, 0.26),
		Color(0.72, 0.36, 0.22), Color(0.9, 0.88, 0.82), Color(0.36, 0.6, 0.42), Color(0.92, 0.52, 0.22)])
@export var view_distance: float = 900.0
@export var chunk_size: float = 500.0


func build(houses: Array) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/house.gdshader")
	mat.set_shader_parameter("plaster", load("res://assets/textures/polyhaven/clay_plaster/clay_plaster_diff_1k.jpg"))
	mat.set_shader_parameter("plaster_normal", load("res://assets/textures/polyhaven/clay_plaster/clay_plaster_nor_gl_1k.jpg"))
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = mat
	var chunks: Dictionary = {}
	for hdata: Array in houses:
		var key := Vector2i(floori(float(hdata[0]) / chunk_size), floori(float(hdata[1]) / chunk_size))
		if not chunks.has(key):
			chunks[key] = []
		(chunks[key] as Array).append(hdata)
	for key: Vector2i in chunks:
		var list: Array = chunks[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = box
		mm.instance_count = list.size()
		var body := StaticBody3D.new()
		body.set_meta(&"surface", "asphalt")
		body.collision_layer = 1 | CarCamera.BLOCK_LAYER
		for i in list.size():
			var hd: Array = list[i]
			var w := float(hd[2])
			var d := float(hd[3])
			var hgt := float(hd[6])
			var basis := Basis(Vector3.UP, float(hd[4]))
			var origin := Vector3(float(hd[0]), float(hd[5]) + hgt * 0.5, float(hd[1]))
			mm.set_instance_transform(i, Transform3D(basis * Basis.from_scale(Vector3(d, hgt, w)), origin))
			var c: Color = palette[int(hd[7]) % palette.size()]
			mm.set_instance_custom_data(i, Color(c.r, c.g, c.b, float(hd[8]) / 4.0))
			var shape := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(d, hgt, w)
			shape.shape = bs
			shape.transform = Transform3D(basis, origin)
			body.add_child(shape)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Houses_%d_%d" % [key.x, key.y]
		mmi.multimesh = mm
		mmi.visibility_range_end = view_distance
		mmi.visibility_range_end_margin = 60.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)
		add_child(body)
