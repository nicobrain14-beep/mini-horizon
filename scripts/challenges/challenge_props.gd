class_name ChallengeProps
extends RefCounted
## The things the challenges put in the world, built from simple meshes (and two Poly Haven textures):
## - radar(): a yellow pole with a speed camera and a purple sign beside the road, and a glowing line across it;
## - zone_gate(): the start or end of a zone (RaceProps.gate in the challenge's colour) with a sign;
## - ramp(): a wooden ramp with a striped lip (with collision: the wheels drive up it);
## - board(): a bonus board on two posts, and board_pieces() when the car smashes it;
## - barn(): an old wooden barn with a tin roof, open doors and a floor the car can drive onto;
## - viewpoint(): a glowing ring and a sign where the road reaches a high point.
## Each is built in its own frame: the origin on the road, +Z the direction of travel (yaw as in challenges.json).

const PH: String = "res://assets/textures/polyhaven/"
const PURPLE: Color = Color(0.62, 0.34, 0.94)
const PINK: Color = Color(0.95, 0.36, 0.66)

static var _mats: Dictionary = {}


static func textured(id: String, scale: float, tint: Color = Color.WHITE) -> ORMMaterial3D:
	var key := "%s_%.3f_%s" % [id, scale, tint.to_html()]
	if _mats.has(key):
		return _mats[key]
	var m := ORMMaterial3D.new()
	m.albedo_texture = load(PH + "%s/%s_diff_1k.jpg" % [id, id])
	m.albedo_color = tint
	var arm := PH + "%s/%s_arm_1k.jpg" % [id, id]
	if ResourceLoader.exists(arm):                            # some textures come without one (stone_wall)
		m.orm_texture = load(arm)
	m.normal_enabled = true
	m.normal_texture = load(PH + "%s/%s_nor_gl_1k.jpg" % [id, id])
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(scale, scale, scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[key] = m
	return m


static func _box(size: Vector3, pos: Vector3, mat: Material, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _post(height: float, radius: float, pos: Vector3, mat: Material, parent: Node3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 10
	mi.mesh = c
	mi.material_override = mat
	mi.position = pos + Vector3(0.0, height * 0.5, 0.0)
	parent.add_child(mi)
	return mi


static func _sign_text(text: String, size: int, color: Color, pos: Vector3, parent: Node3D, rot_y: float = 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = MenuTheme.FONT_TITLE
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = color
	l.outline_size = 0
	l.position = pos
	l.rotation.y = rot_y
	l.double_sided = false
	parent.add_child(l)
	return l


## A thin glowing strip across the road (start lines, the radar line).
static func line(width: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(width, 0.04, 0.5)
	mi.mesh = b
	mi.material_override = RaceProps.solid_material(color, 2.5)
	mi.position.y = 0.04
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The speed camera: on the right side of the road (half width hw), looking at the cars that come.
static func radar(hw: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Radar"
	var x := hw + 1.6
	var yellow := RaceProps.solid_material(Color(0.95, 0.75, 0.1), 0.0, 0.5)
	var dark := RaceProps.solid_material(Color(0.08, 0.08, 0.1), 0.0, 0.35)
	_post(4.2, 0.1, Vector3(-x, 0.0, 0.0), yellow, root)
	_box(Vector3(0.5, 0.42, 0.75), Vector3(-x, 4.0, 0.0), dark, root)          # the camera box
	var lens := _box(Vector3(0.24, 0.24, 0.06), Vector3(-x, 4.0, -0.4), RaceProps.solid_material(Color(0.6, 0.85, 1.0), 2.0), root)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_box(Vector3(1.6, 1.0, 0.08), Vector3(-x, 2.6, 0.0), RaceProps.solid_material(PURPLE, 0.6), root)
	_sign_text("RADAR", 64, Color.WHITE, Vector3(-x, 2.62, -0.05), root, PI)
	root.add_child(line(hw * 2.0, PURPLE))
	return root


## The start (or end) of a zone: a gate across the road with the zone's name over it.
## `back`: what it says to those who come the other way ("" = nothing).
static func zone_gate(hw: float, text: String, back: String = "") -> Node3D:
	var root := Node3D.new()
	root.name = "ZoneGate"
	var g := RaceProps.gate(hw * 2.0 + 1.0, PURPLE)
	root.add_child(g)
	_sign_text(text, 90, Color.WHITE, Vector3(0.0, 5.4, 0.0), root, PI)
	if back != "":
		_sign_text(back, 90, Color.WHITE, Vector3(0.0, 5.4, 0.0), root, 0.0)
	root.add_child(line(hw * 2.0, PURPLE))
	return root


## A wooden ramp: starts at z = 0 on the road and rises to `height` at z = `length` (+Z = the way to jump).
static func ramp(width: float, length: float, height: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Ramp"
	body.set_meta(&"surface", "asphalt")
	body.collision_layer = 1 | NpcManager.GROUND_LAYER
	var w := width * 0.5
	var v := PackedVector3Array([
		Vector3(-w, -0.05, 0.0), Vector3(w, -0.05, 0.0), Vector3(-w, height, length), Vector3(w, height, length),
		Vector3(-w, -0.05, length), Vector3(w, -0.05, length)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri: Array in [[0, 2, 1], [1, 2, 3], [4, 5, 2], [5, 3, 2], [0, 4, 2], [1, 3, 5]]:
		for i: int in tri:
			st.add_vertex(v[i])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = textured("weathered_plank_siding", 0.45, Color(0.85, 0.75, 0.62))
	body.add_child(mi)
	var lip := _box(Vector3(width, 0.08, 0.45), Vector3(0.0, height + 0.01, length - 0.25), RaceProps.checker_material(), body)
	lip.rotation.x = -atan2(height, length)
	var shape := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	convex.points = v
	shape.shape = convex
	body.add_child(shape)
	for side: float in [-1.0, 1.0]:                          # chevron boards at the sides
		_box(Vector3(0.12, 0.9, 1.2), Vector3(side * (w + 0.4), 0.45, -1.5), RaceProps.solid_material(Color(1.0, 0.75, 0.1), 0.8), body)
	return body


## A bonus board facing +Z: two posts and a festival-coloured panel.
static func board() -> Node3D:
	var root := Node3D.new()
	root.name = "Board"
	var wood := textured("weathered_plank_siding", 0.6)
	for side: float in [-1.2, 1.2]:
		_post(3.2, 0.09, Vector3(side, 0.0, 0.0), wood, root)
	_box(Vector3(3.2, 1.7, 0.12), Vector3(0.0, 2.25, 0.0), RaceProps.solid_material(RaceProps.FESTIVAL_PINK, 0.5), root)
	_box(Vector3(3.0, 0.32, 0.13), Vector3(0.0, 1.62, 0.0), RaceProps.solid_material(RaceProps.FESTIVAL_ORANGE, 0.7), root)
	_sign_text("FESTIVAL\nHORIZONTE", 58, Color.WHITE, Vector3(0.0, 2.46, 0.07), root)
	_sign_text("BONUS", 40, Color(0.1, 0.05, 0.1), Vector3(0.0, 1.62, 0.075), root)
	_sign_text("FESTIVAL\nHORIZONTE", 58, Color.WHITE, Vector3(0.0, 2.46, -0.07), root, PI)
	return root


## The pieces of a smashed board, flying the way the car went. They go away by themselves.
static func board_pieces(at: Transform3D, push: Vector3, parent: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	var mats := [RaceProps.solid_material(RaceProps.FESTIVAL_PINK, 0.5), RaceProps.solid_material(RaceProps.FESTIVAL_ORANGE, 0.7),
			textured("weathered_plank_siding", 0.6)]
	var parts := [[Vector3(1.6, 0.85, 0.12), Vector3(-0.8, 2.6, 0.0), 0], [Vector3(1.6, 0.85, 0.12), Vector3(0.8, 2.6, 0.0), 0],
			[Vector3(1.6, 0.85, 0.12), Vector3(-0.8, 1.9, 0.0), 0], [Vector3(1.6, 0.85, 0.12), Vector3(0.8, 1.9, 0.0), 1],
			[Vector3(0.18, 3.2, 0.18), Vector3(-1.2, 1.6, 0.0), 2], [Vector3(0.18, 3.2, 0.18), Vector3(1.2, 1.6, 0.0), 2]]
	for p: Array in parts:
		var rb := RigidBody3D.new()
		rb.collision_layer = 0
		rb.collision_mask = 1
		rb.mass = 8.0
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = p[0]
		shape.shape = bs
		rb.add_child(shape)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[0]
		mi.mesh = bm
		mi.material_override = mats[p[2]]
		rb.add_child(mi)
		parent.add_child(rb)
		rb.global_transform = at * Transform3D(Basis(), p[1])
		rb.linear_velocity = push * rng.randf_range(0.6, 1.0) + Vector3(rng.randf_range(-2, 2), rng.randf_range(3, 7), rng.randf_range(-2, 2))
		rb.angular_velocity = Vector3(rng.randf_range(-8, 8), rng.randf_range(-8, 8), rng.randf_range(-8, 8))
		var tw := rb.create_tween()
		tw.tween_interval(5.0)
		tw.tween_callback(rb.queue_free)


## An old barn, its open doors facing +Z. 10 m wide, 14 m deep; the floor is at y = 0.
static func barn() -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Barn"
	body.set_meta(&"surface", "asphalt")
	body.collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER
	var planks := textured("weathered_plank_siding", 0.5, Color(0.72, 0.34, 0.26))
	var inner := textured("weathered_plank_siding", 0.5, Color(0.35, 0.28, 0.24))
	var tin := textured("rusty_corrugated_iron", 0.35)
	var stone := textured("stone_wall", 0.35)
	var W := 10.0
	var D := 14.0
	var H := 4.6
	var t := 0.25
	var door := 4.6
	var door_h := 3.8
	var walls := [
		[Vector3(t, H, D), Vector3(-W * 0.5, H * 0.5, 0.0)],                         # left
		[Vector3(t, H, D), Vector3(W * 0.5, H * 0.5, 0.0)],                          # right
		[Vector3(W, H, t), Vector3(0.0, H * 0.5, -D * 0.5)],                         # back
		[Vector3((W - door) * 0.5, H, t), Vector3(-(W + door) * 0.25, H * 0.5, D * 0.5)],   # front, beside the door
		[Vector3((W - door) * 0.5, H, t), Vector3((W + door) * 0.25, H * 0.5, D * 0.5)],
		[Vector3(door, H - door_h, t), Vector3(0.0, door_h + (H - door_h) * 0.5, D * 0.5)],  # over the door
	]
	for w: Array in walls:
		_box(w[0], w[1], planks, body)
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w[0]
		shape.shape = bs
		shape.position = w[1]
		body.add_child(shape)
	# gable ends (triangles) and the roof
	var peak := 2.6
	var prism := PrismMesh.new()
	prism.size = Vector3(W, peak, t)
	for z: float in [-D * 0.5, D * 0.5]:
		var gi := MeshInstance3D.new()
		gi.mesh = prism
		gi.material_override = planks
		gi.position = Vector3(0.0, H + peak * 0.5, z)
		body.add_child(gi)
	var slope := sqrt(pow(W * 0.5 + 0.5, 2) + peak * peak)
	var ang := atan2(peak, W * 0.5 + 0.5)
	for side: float in [-1.0, 1.0]:
		var r := _box(Vector3(slope, 0.1, D + 1.2), Vector3(side * (W * 0.25 + 0.25), H + peak * 0.5 + 0.05, 0.0), tin, body)
		r.rotation.z = -side * ang
	# floor, a stone footing down into the ground, the open doors and some hay
	_box(Vector3(W, 0.2, D), Vector3(0.0, -0.1, 0.0), inner, body)
	var floor_shape := CollisionShape3D.new()
	var fs := BoxShape3D.new()
	fs.size = Vector3(W, 0.2, D)
	floor_shape.shape = fs
	floor_shape.position = Vector3(0.0, -0.1, 0.0)
	body.add_child(floor_shape)
	_box(Vector3(W + 0.4, 3.0, D + 0.4), Vector3(0.0, -1.7, 0.0), stone, body)
	_box(Vector3(door + 1.0, 0.3, 3.0), Vector3(0.0, -0.25, D * 0.5 + 1.4), inner, body).rotation.x = -0.08
	var open := 1.25                                         # the door leaves swing out about 70 degrees
	for side: float in [-1.0, 1.0]:
		var leaf := _box(Vector3(door * 0.5, door_h, 0.12), Vector3.ZERO, planks, body)
		leaf.position = Vector3(side * (door * 0.5 + cos(open) * door * 0.25), door_h * 0.5, D * 0.5 + sin(open) * door * 0.25)
		leaf.rotation.y = -side * open
	var hay := RaceProps.solid_material(Color(0.78, 0.66, 0.36), 0.0, 0.95)
	for p: Vector3 in [Vector3(-3.6, 0.45, -5.0), Vector3(-3.6, 0.45, -3.6), Vector3(-3.6, 1.35, -4.3), Vector3(3.5, 0.45, -5.5)]:
		_box(Vector3(1.2, 0.9, 1.3), p, hay, body)
	return body


## The viewpoint marker: a glowing ring on the ground and a small wooden sign.
static func viewpoint() -> Node3D:
	var root := Node3D.new()
	root.name = "Viewpoint"
	var ring := RaceProps.ring(PINK, 7.0)
	ring.position.y = 0.05
	root.add_child(ring)
	var wood := textured("weathered_plank_siding", 0.6)
	_post(2.4, 0.08, Vector3(0.0, 0.0, -8.5), wood, root)
	_box(Vector3(1.8, 0.6, 0.08), Vector3(0.0, 2.0, -8.5), RaceProps.solid_material(PINK, 0.6), root)
	_sign_text("MIRADOR", 52, Color.WHITE, Vector3(0.0, 2.0, -8.45), root)
	_sign_text("MIRADOR", 52, Color.WHITE, Vector3(0.0, 2.0, -8.55), root, PI)
	return root
