class_name RaceProps
extends RefCounted
## The things a race puts in the world, built from simple meshes (no files to load):
## - beacon(): a column of light in the event's colour over the start, seen from far away;
## - ring(): a glowing circle on the ground where the player stops to join;
## - arch(): the SALIDA / META arch over the road, festival colours, chequered banner;
## - gate(): a checkpoint (two posts, a banner and a see-through curtain of light).
## Materials are made once and shared.

const BEACON_SHADER: Shader = preload("res://assets/shaders/beacon.gdshader")
const FESTIVAL_PINK: Color = Color(1.0, 0.25, 0.55)
const FESTIVAL_ORANGE: Color = Color(1.0, 0.45, 0.1)

static var _mats: Dictionary = {}


static func glow_material(color: Color, strength: float = 1.0, pulse: float = 0.0, bands: float = 0.0, height_fade: float = 1.6, near_fade: float = 0.0) -> ShaderMaterial:
	var key := "%s_%.2f_%.2f_%.2f_%.2f_%.1f" % [color.to_html(), strength, pulse, bands, height_fade, near_fade]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = BEACON_SHADER
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("pulse", pulse)
	m.set_shader_parameter("bands", bands)
	m.set_shader_parameter("height_fade", height_fade)
	m.set_shader_parameter("near_fade", near_fade)
	_mats[key] = m
	return m


static func solid_material(color: Color, emission: float = 0.0, rough: float = 0.5) -> StandardMaterial3D:
	var key := "solid_%s_%.2f_%.2f" % [color.to_html(), emission, rough]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	_mats[key] = m
	return m


static func checker_material() -> StandardMaterial3D:
	if _mats.has("checker"):
		return _mats["checker"]
	var img := Image.create(16, 4, false, Image.FORMAT_RGB8)
	for x in 16:
		for y in 4:
			img.set_pixel(x, y, Color.WHITE if (x + y) % 2 == 0 else Color(0.05, 0.05, 0.06))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.emission_enabled = true
	m.emission_texture = m.albedo_texture
	m.emission_energy_multiplier = 0.6
	_mats["checker"] = m
	return m


## A column of light, `height` metres tall, seen from far away (it fades at the top).
static func beacon(color: Color, height: float = 170.0, radius: float = 1.5) -> MeshInstance3D:
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.7
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 20
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.name = "Beacon"
	mi.mesh = cyl
	mi.material_override = glow_material(color, 0.62, 0.0, 6.0, 2.2, 45.0)
	mi.position.y = height * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 4000.0
	mi.extra_cull_margin = 50.0
	return mi


## A glowing circle on the ground, with a low wall of light around it.
static func ring(color: Color, radius: float = 6.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Ring"
	var wall := CylinderMesh.new()
	wall.top_radius = radius
	wall.bottom_radius = radius
	wall.height = 1.4
	wall.radial_segments = 48
	wall.rings = 1
	wall.cap_top = false
	wall.cap_bottom = false
	var w := MeshInstance3D.new()
	w.mesh = wall
	w.material_override = glow_material(color, 1.3, 0.8, 0.0, 1.2, 10.0)
	w.position.y = 0.7
	w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(w)
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.18
	torus.outer_radius = radius + 0.18
	torus.rings = 48
	torus.ring_segments = 6
	var t := MeshInstance3D.new()
	t.mesh = torus
	t.material_override = solid_material(color, 3.0)
	t.scale = Vector3(1.0, 0.25, 1.0)
	t.position.y = 0.06
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(t)
	return root


## The start or finish arch over the road (width: metres between the posts).
static func arch(width: float, text: String, color: Color = FESTIVAL_PINK) -> Node3D:
	var root := Node3D.new()
	root.name = "Arch"
	var h := 6.2
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.7, h, 0.7)
		post.mesh = pm
		post.material_override = solid_material(Color(0.1, 0.1, 0.12), 0.0, 0.4)
		post.position = Vector3(side * width * 0.5, h * 0.5, 0.0)
		root.add_child(post)
		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.74, h * 0.8, 0.2)
		stripe.mesh = sm
		stripe.material_override = solid_material(color, 2.2)
		stripe.position = Vector3(side * width * 0.5, h * 0.45, 0.3)
		root.add_child(stripe)
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width + 0.7, 1.5, 0.5)
	beam.mesh = bm
	beam.material_override = solid_material(Color(0.08, 0.08, 0.1), 0.0, 0.4)
	beam.position = Vector3(0.0, h + 0.4, 0.0)
	root.add_child(beam)
	var chk := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(width + 0.72, 0.45, 0.52)
	chk.mesh = cm
	chk.material_override = checker_material()
	chk.position = Vector3(0.0, h - 0.5, 0.0)
	root.add_child(chk)
	for z in [-0.27, 0.27]:
		var lbl := Label3D.new()
		lbl.text = text
		lbl.font = MenuTheme.FONT_TITLE
		lbl.font_size = 160
		lbl.pixel_size = 0.0075
		lbl.modulate = color.lightened(0.3)
		lbl.outline_size = 0
		lbl.position = Vector3(0.0, h + 0.42, z)
		lbl.rotation.y = 0.0 if z > 0.0 else PI
		lbl.double_sided = false
		lbl.shaded = false
		root.add_child(lbl)
	return root


## A checkpoint gate across the road (width: metres between the posts).
static func gate(width: float, color: Color) -> Node3D:
	var root := Node3D.new()
	root.name = "Gate"
	var h := 4.6
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.16
		pm.bottom_radius = 0.22
		pm.height = h
		pm.radial_segments = 10
		post.mesh = pm
		post.material_override = solid_material(color, 3.0)
		post.position = Vector3(side * width * 0.5, h * 0.5, 0.0)
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(post)
	var curtain := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(width, h)
	curtain.mesh = qm
	curtain.material_override = glow_material(color, 0.55, 0.0, 3.0, 1.0)
	curtain.position = Vector3(0.0, h * 0.5, 0.0)
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(curtain)
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, 0.32, 0.12)
	bar.mesh = bm
	bar.material_override = solid_material(color, 3.0)
	bar.position = Vector3(0.0, h, 0.0)
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bar)
	return root
