class_name FarLand
extends Node3D
## What you see past the edge of the built area: the rest of the valley as one coarse mesh with the satellite
## map on it (one draw call, no collision), so the world never ends in a cliff. Data: tools/world/build_far_land.py.

@export var sink: float = 3.0                    ## metres under the real ground, where the two overlap
@export var overlap: float = 48.0                ## how far it reaches under the built area
const N: int = 251
const STEP: float = 32.0
const HALF: float = 4000.0


func build(path: String, area: Dictionary) -> void:
	var raw := FileAccess.get_file_as_bytes(path)
	if raw.size() < N * N * 2:
		return
	var a := Rect2(float(area["x0"]), float(area["z0"]), float(area["size"]), float(area["size"])).grow(-overlap)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(N * N)
	uvs.resize(N * N)
	for r in N:
		for c in N:
			var i := r * N + c
			var h := float(raw.decode_u16(i * 2)) / 32.0 - 64.0
			verts[i] = Vector3(c * STEP - HALF, h - sink, r * STEP - HALF)
			uvs[i] = Vector2(float(c) / (N - 1), float(r) / (N - 1))
	var idx := PackedInt32Array()
	for r in N - 1:
		for c in N - 1:
			var i := r * N + c
			var q := Rect2(verts[i].x, verts[i].z, STEP, STEP)
			if a.encloses(q):
				continue
			if maxf(maxf(verts[i].y, verts[i + 1].y), maxf(verts[i + N].y, verts[i + N + 1].y)) < -8.0:
				continue                                        # deep sea: the water hides it
			idx.append_array([i, i + 1, i + N, i + 1, i + N + 1, i + N])
	var st := SurfaceTool.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	st.create_from_arrays(arrays)
	st.generate_normals()
	var mesh := st.commit()
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/far_land.gdshader")
	m.set_shader_parameter("map", load("res://assets/world/map/far_1024.jpg"))
	mesh.surface_set_material(0, m)
	var mi := MeshInstance3D.new()
	mi.name = "Land"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
