class_name Garland
extends RefCounted
## Things hung on a string between two points: papel picado and light bulbs. Several strings make one mesh.

const COLORS: Array[Color] = [Color("#f23a82"), Color("#ffbe2e"), Color("#12b5b0"), Color("#ff5a1f"), Color("#7a4be0"), Color("#59b63a"), Color("#2b7be0")]
static var _paper: ShaderMaterial


static func _at(a: Vector3, b: Vector3, sag: float, t: float) -> Vector3:
	return a.lerp(b, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)


## Cut paper along each string [a, b]: one mesh with the strings and the papers.
static func papel_picado(strings: Array, sag: float = 0.6, width: float = 0.46, height: float = 0.36, gap: float = 0.08) -> MeshInstance3D:
	if _paper == null:
		_paper = ShaderMaterial.new()
		_paper.shader = load("res://assets/shaders/papel_picado.gdshader")
		_paper.set_shader_parameter("mask", load("res://assets/textures/festival/papel_picado.png"))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var k := 0
	for s: Array in strings:
		var a: Vector3 = s[0]
		var b: Vector3 = s[1]
		var n := maxi(int(a.distance_to(b) / (width + gap)), 1)
		for i in n:
			var p := _at(a, b, sag, (float(i) + 0.06) / n)
			var q := _at(a, b, sag, (float(i) + 0.94) / n)
			var c := COLORS[k % COLORS.size()].srgb_to_linear()
			var nrm := (q - p).cross(Vector3.DOWN).normalized()
			var u := float(k % 4) * 0.25
			k += 1
			var pts := [p, q, q + Vector3.DOWN * height, p + Vector3.DOWN * height]
			var uvs := [Vector2(u + 0.005, 0.0), Vector2(u + 0.245, 0.0), Vector2(u + 0.245, 1.0), Vector2(u + 0.005, 1.0)]
			for j: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(Color(c.r, c.g, c.b, 0.0 if j < 2 else 1.0))
				st.set_uv(uvs[j])
				st.set_normal(nrm)
				st.add_vertex(pts[j])
	var mi := MeshInstance3D.new()
	mi.name = "PapelPicado"
	mi.mesh = st.commit()
	mi.mesh.surface_set_material(0, _paper)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 260.0
	return mi


## Bulbs along each string, with their cable.
static func bulbs(strings: Array, sag: float = 0.7, step: float = 0.75, color: Color = Color(1.0, 0.8, 0.5), radius: float = 0.055) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_TRIANGLES)
	var oct := [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
	var faces := [2, 4, 0, 2, 0, 5, 2, 5, 1, 2, 1, 4, 3, 0, 4, 3, 5, 0, 3, 1, 5, 3, 4, 1]
	var lc := color.srgb_to_linear()
	for s: Array in strings:
		var a: Vector3 = s[0]
		var b: Vector3 = s[1]
		var n := maxi(int(a.distance_to(b) / step), 2)
		for i in n:
			var p := _at(a, b, sag, (float(i) + 0.5) / n) + Vector3.DOWN * 0.09
			for f: int in faces:
				st.set_color(Color(lc.r, lc.g, lc.b, 0.0))
				st.set_normal(oct[f])
				st.add_vertex(p + oct[f] * radius)
		var m := 12
		for i in m:
			var p := _at(a, b, sag, float(i) / m)
			var q := _at(a, b, sag, float(i + 1) / m)
			for off: Vector3 in [Vector3.UP * 0.008, (q - p).cross(Vector3.UP).normalized() * 0.008]:
				for v: Vector3 in [p - off, p + off, q + off, p - off, q + off, q - off]:
					wire.set_color(Color(0.01, 0.01, 0.012, 0.0))
					wire.set_normal(Vector3.UP)
					wire.add_vertex(v)
	var mesh := st.commit()
	mesh.surface_set_material(0, KitMaterials.get_material("light"))
	wire.commit(mesh)
	mesh.surface_set_material(1, KitMaterials.get_material("cloth"))
	var mi := MeshInstance3D.new()
	mi.name = "Bulbs"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 420.0
	return mi
