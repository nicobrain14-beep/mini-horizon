class_name Festival
extends Node3D
## The Festival Horizonte, the player's base by the lake road: an arch over the way in, a round plaza to slide
## around with the sun painted on it, the stage with its screens, music and people dancing, the ferris wheel,
## food trucks and market tents, the workshop with show cars, flags, papel picado, strings of bulbs, and
## fireworks at night. Every model is the game's own (tools/festival). Site: tools/world/build_festival.py.

@export var car_path: NodePath
@export_group("Alive")
@export var wheel_turn_seconds: float = 95.0
@export var crowd_size: int = 26
@export var crowd_distance: float = 170.0          ## people dance in front of the stage when you are this close
@export var music_reach: float = 230.0
@export var songs: PackedStringArray = PackedStringArray(["funky_house", "fever_stadium", "gravity_turn"])
@export_group("Night")
@export var lights_energy: float = 3.2

const HUB: float = 15.6
const RAD: float = 13.2
const GONDOLAS: int = 16
var centre: Vector3
var level: float = 0.0
var _world: Node
var _car: CarController
var _wheel: Node3D
var _gondolas: MultiMesh
var _gondola_node: MultiMeshInstance3D
var _podiums: Array[Node3D] = []
var _beams: Array[MeshInstance3D] = []
var _lamps: Array[Light3D] = []
var _music: AudioStreamPlayer3D
var _song: int = 0
var _angle: float = 0.0
var _crowd: Array[Npc] = []
var _crowd_t := PackedFloat32Array()
var _crowd_wait: float = 0.0
var _stage_t: Transform3D
var _seats: Array = []                             # [transform, kind]: what people can sit at, buy from or look at (add_places)


func build(world: Node, site: Dictionary) -> void:
	_world = world
	_car = get_node(car_path) as CarController
	level = float(site["level"])
	centre = Vector3(float(site["centre"][0]), level, float(site["centre"][1]))
	_ground()
	_entrance()
	_stage()
	_big_wheel()
	_food()
	_workshop()
	_decorate()
	_night_lights()
	var works := Fireworks.new()
	works.name = "Fireworks"
	add_child(works)
	works.global_position = centre + Vector3(85, 0, -20)


func _y(x: float, z: float) -> float:
	return float(_world.call(&"height_at", x, z))


## A spot of the site: metres east (x) and south (z) of the plaza's middle, on the ground, turned by degrees.
func _at(x: float, z: float, deg: float = 0.0, up: float = 0.0) -> Transform3D:
	var p := centre + Vector3(x, 0.0, z)
	return Transform3D(Basis(Vector3.UP, deg_to_rad(deg)), Vector3(p.x, _y(p.x, p.z) + up, p.z))


# ---------------------------------------------------------------- asphalt
func _ground() -> void:
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/festival_ground.gdshader")
	var dir := "res://assets/textures/road_clean/asphalt_"
	m.set_shader_parameter("albedo_tex", load(dir + "diff.jpg"))
	m.set_shader_parameter("orm_tex", load(dir + "arm.jpg"))
	m.set_shader_parameter("normal_tex", load(dir + "nor_gl.jpg"))
	m.set_shader_parameter("grime", KitMaterials.grime())
	m.set_shader_parameter("centre", centre)
	m.set_shader_parameter("radius", 23.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		for v: Vector3 in [a, b, c]:
			st.set_normal(Vector3.UP)
			st.set_tangent(Plane(1, 0, 0, -1))
			st.set_uv(Vector2(v.x, v.z))
			st.add_vertex(v)
	var lift := func(x: float, z: float, h: float) -> Vector3:
		return Vector3(x, _y(x, z) + h, z)
	var rings := [0.0, 6.0, 12.0, 18.0, 23.0]
	var n := 56
	for k in rings.size() - 1:
		for i in n:
			var a0 := TAU * i / n
			var a1 := TAU * (i + 1) / n
			var p := func(r: float, a: float) -> Vector3: return lift.call(centre.x + cos(a) * r, centre.z + sin(a) * r, 0.07)
			var q0: Vector3 = p.call(rings[k], a0)
			var q1: Vector3 = p.call(rings[k], a1)
			var q2: Vector3 = p.call(rings[k + 1], a1)
			var q3: Vector3 = p.call(rings[k + 1], a0)
			if k > 0:
				tri.call(q0, q2, q1)
			tri.call(q0, q3, q2)
	# the avenue from the lake road to the plaza, opening a little at the road
	var x0 := centre.x - 55.0
	var x1 := centre.x - 21.5
	var steps := 17
	for i in steps:
		var xa := lerpf(x0, x1, float(i) / steps)
		var xb := lerpf(x0, x1, float(i + 1) / steps)
		var wa := 5.5 + 4.5 * pow(maxf(1.0 - float(i) / 3.0, 0.0), 2.0)
		var wb := 5.5 + 4.5 * pow(maxf(1.0 - float(i + 1) / 3.0, 0.0), 2.0)
		for s in 4:
			var ta := -1.0 + 0.5 * s
			var tb := ta + 0.5
			var h := 0.06
			var a: Vector3 = lift.call(xa, centre.z + wa * ta, h)
			var b: Vector3 = lift.call(xa, centre.z + wa * tb, h)
			var c: Vector3 = lift.call(xb, centre.z + wb * tb, h)
			var d: Vector3 = lift.call(xb, centre.z + wb * ta, h)
			tri.call(a, c, b)
			tri.call(a, d, c)
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	var mi := MeshInstance3D.new()
	mi.name = "Asphalt"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 900.0
	add_child(mi)
	var body := StaticBody3D.new()
	body.set_meta(&"surface", "asphalt")
	body.collision_layer = 1 | NpcManager.GROUND_LAYER | CarCamera.BLOCK_LAYER
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	(cs.shape as ConcavePolygonShape3D).backface_collision = true
	body.add_child(cs)
	mi.add_child(body)


func _entrance() -> void:
	KitMaterials.place(self, "festival_arch", _at(-41.0, 0.0, 90.0), 1200.0)
	KitMaterials.place(self, "letters_horizonte", _at(-47.0, -20.0, -90.0), 500.0)


# ---------------------------------------------------------------- stage
func _stage() -> void:
	_stage_t = _at(52.0, 0.0, -90.0)
	KitMaterials.place(self, "festival_stage", _stage_t, 1400.0)
	var cone := CylinderMesh.new()
	cone.top_radius = 3.2
	cone.bottom_radius = 0.12
	cone.height = 48.0
	cone.radial_segments = 20
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var bm := ShaderMaterial.new()
	bm.shader = load("res://assets/shaders/light_beam.gdshader")
	cone.material = bm
	for i in 8:
		var pivot := Node3D.new()
		add_child(pivot)
		var a := PI * (0.2 + 0.6 * i / 7.0)
		pivot.transform = _stage_t * Transform3D(Basis(), Vector3(-14.0 * cos(a), 5.0 + 6.6 * sin(a), 8.0 if i % 2 == 0 else 0.5))
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.position = Vector3(0, -24.0, 0)
		mi.rotation.x = PI
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 700.0
		mi.set_instance_shader_parameter(&"beam_color", Garland.COLORS[i % 5])
		pivot.add_child(mi)
		_beams.append(mi)
	_music = AudioStreamPlayer3D.new()
	_music.bus = &"Musica"
	_music.unit_size = 24.0
	_music.max_distance = music_reach
	_music.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
	_music.attenuation_filter_cutoff_hz = 3500.0
	_music.volume_db = 4.0
	add_child(_music)
	_music.global_position = _stage_t * Vector3(0, 6, 6)
	_music.finished.connect(_next_song)


func _next_song() -> void:
	_song = (_song + 1) % songs.size()
	_music.stream = AudioManager.stream(songs[_song], AudioManager.MUSIC)
	_music.play()


# ---------------------------------------------------------------- ferris wheel
func _big_wheel() -> void:
	var t := _at(8.0, -49.0, -38.0)
	KitMaterials.place(self, "wheel_frame", t, 1600.0)
	_wheel = KitMaterials.place(self, "wheel", t * Transform3D(Basis(), Vector3(0, HUB, 0)), 1800.0, false)
	var spots: Array[Transform3D] = []
	for i in GONDOLAS:
		spots.append(Transform3D())
	_gondola_node = KitMaterials.scatter(self, "gondola", spots, 900.0)
	_gondolas = _gondola_node.multimesh
	_gondolas.custom_aabb = AABB(Vector3(-16, -18, -3), Vector3(32, 34, 6))
	_gondola_node.transform = t * Transform3D(Basis(), Vector3(0, HUB, 0))
	_turn_wheel()


func _turn_wheel() -> void:
	_wheel.basis = Basis(Vector3.BACK, _angle)
	for i in GONDOLAS:
		var a := _angle + TAU * i / GONDOLAS
		_gondolas.set_instance_transform(i, Transform3D(Basis(Vector3.BACK, sin(_angle * 7.0 + i) * 0.03), Vector3(cos(a) * RAD, sin(a) * RAD, 0)))


# ---------------------------------------------------------------- food, market, workshop
func _food() -> void:
	_stall("tent_tacos", _at(-30.0, -11.5, 0.0))
	_stall("tent_aguas", _at(-23.5, -17.0, 20.0))
	_stall("tent_artesanias", _at(-30.0, 11.5, 180.0))
	_stall("tent_elotes", _at(-23.5, 17.0, 160.0))
	# a second row of stalls behind, towards the lake road
	for e: Array in [["tent_elotes", -38.0, -21.0, 0.0], ["tent_artesanias", -31.0, -23.5, 10.0], ["tent_aguas", -38.0, 21.0, 180.0], ["tent_tacos", -31.0, 23.5, 170.0],
			["tent_artesanias", 36.0, -31.0, -50.0], ["tent_aguas", 40.0, 26.0, -120.0], ["tent_tacos", 43.5, 32.5, -110.0]]:
		_stall(String(e[0]), _at(e[1], e[2], e[3]))
	_stall("truck_birria", _at(-9.0, -31.0, -90.0))
	_stall("truck_mariscos", _at(31.0, -22.0, -140.0))
	_stall("bleachers", _at(27.0, 33.0, 205.0), 500.0)
	# tables with parasols between the trucks and the plaza (the town's own furniture)
	var table := "res://assets/models/props/picnic/wooden_picnic_table.gltf"
	if ResourceLoader.exists(table):
		for p: Vector2 in [Vector2(-4, -26.5), Vector2(1.5, -27.0), Vector2(-15, -27.0)]:
			var t: Node3D = (load(table) as PackedScene).instantiate()
			add_child(t)
			t.transform = _at(p.x, p.y, p.x * 17.0)
			_seats.append([t.transform, "picnic"])
			for mi: MeshInstance3D in t.find_children("*", "MeshInstance3D", true, false):
				mi.visibility_range_end = 160.0


func _stall(kind: String, t: Transform3D, view: float = 420.0) -> void:
	KitMaterials.place(self, kind, t, view)
	_seats.append([t, kind.get_slice("_", 0)])


## Where people stay at the festival, for NpcManager: selling and buying at the stalls and trucks, eating at the
## tables, watching from the stand, in the queue of the wheel and around the cars on show.
func add_places(places: NpcPlaces) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var put := func(t: Transform3D, x: float, z: float, turn: float, what: Array, up: float = -1.0) -> void:
		var p := t * Vector3(x, 0.0, z)
		p.y = _y(p.x, p.z) if up < 0.0 else t.origin.y + up
		places.add(p, t.basis.get_euler().y + turn, what)
	for e: Array in _seats:
		var t: Transform3D = e[0]
		match String(e[1]):
			"tent":
				put.call(t, rng.randf_range(-0.9, 0.9), 0.2, 0.0, NpcPlaces.SELLING)
				for k in rng.randi_range(1, 3):
					put.call(t, -1.1 + 1.1 * k + rng.randf_range(-0.2, 0.2), 2.3 + rng.randf_range(0.0, 0.5), PI + rng.randf_range(-0.4, 0.4), NpcPlaces.BUYING)
			"truck":
				for k in 4:                                     # a queue at the window
					put.call(t, 2.3 + 0.15 * (k % 2), -1.0 + 0.85 * k, -PI * 0.5 + rng.randf_range(-0.3, 0.3), NpcPlaces.BUYING if k < 2 else NpcPlaces.WAITING)
			"picnic":
				for q: Array in [[-0.4, -0.75, PI * 0.5], [-0.4, 0.45, PI * 0.5], [0.4, -0.4, -PI * 0.5], [0.4, 0.8, -PI * 0.5]]:
					put.call(t, q[0], q[1], q[2], NpcPlaces.SEATED)
			"bleachers":
				for row in 5:
					for k in 5:
						if rng.randf() < 0.55:
							put.call(t, -4.6 + 2.2 * k + rng.randf_range(-0.6, 0.6), 0.33 - 0.8 * row, 0.0, NpcPlaces.SEATED, 0.03 + 0.42 * row)
			"podium":
				for k in 4:
					var a := TAU * (k + rng.randf_range(0.1, 0.7)) / 4.0
					put.call(t, sin(a) * 4.6, cos(a) * 4.6, a + PI, NpcPlaces.WAITING)
	var wheel := _at(8.0, -49.0, -38.0)
	for k in 6:                                             # the queue of the ferris wheel
		put.call(wheel, 1.6 + 0.8 * k, 5.4 + 0.15 * (k % 2), -PI * 0.5 + rng.randf_range(-0.3, 0.3), NpcPlaces.WAITING)


func _workshop() -> void:
	var t := _at(-4.0, 47.0, 180.0)
	KitMaterials.place(self, "workshop", t, 900.0)
	_show_car("a", t * Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.08, 1.0)))
	_show_car("b", t * Transform3D(Basis(Vector3.UP, PI + 0.12), Vector3(6.4, 0.08, 1.0)))
	_show_car("c", t * Transform3D(Basis(Vector3.UP, PI), Vector3(-6.4, 0.95, -0.6)))
	for p: Vector3 in [Vector3(-26.0, 0, 30.0), Vector3(24.0, 0, -35.0)]:
		var pt := _at(p.x, p.z)
		KitMaterials.place(self, "podium", pt, 400.0)
		var holder := Node3D.new()
		add_child(holder)
		holder.transform = pt * Transform3D(Basis(), Vector3(0, 0.31, 0))
		_show_car("p%d" % _podiums.size(), Transform3D(), holder)
		_podiums.append(holder)
		_seats.append([pt, "podium"])


## A car on show: just its model, always one the player does not have to know yet (picked by a fixed seed).
func _show_car(key: String, t: Transform3D, parent: Node3D = null) -> void:
	var cars: Array = CarCatalog.cars().filter(func(c: Dictionary) -> bool:
		return String(c.get("rarity", "")) in ["epic", "legendary"] and ResourceLoader.exists(String(c.get("scene", ""))))
	if cars.is_empty():
		return
	var spec: Dictionary = cars[absi(hash("feria" + key)) % cars.size()]
	var m := CarModel.new()
	m.name = "ShowCar_" + key
	m.paint_color = Color(spec.get("color", "#c03030"))
	m.skin = CarSkins.shader_params(CarSkins.DEFAULT_SKIN, m.paint_color)
	(parent if parent else self).add_child(m)
	m.load_model(load(String(spec["scene"])) as PackedScene)
	m.transform = t
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 180.0
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = m.body_aabb.size if m.body_aabb.size != Vector3.ZERO else Vector3(1.8, 1.3, 4.3)
	cs.shape = box
	cs.position = Vector3(0, box.size.y * 0.5, 0)
	body.add_child(cs)
	m.add_child(body)


# ---------------------------------------------------------------- flags, paper, bulbs, fences
func _decorate() -> void:
	var flags: Array[Transform3D] = []
	for i in 9:                                            # along the lake road, both sides of the way in
		for s: float in [-1.0, 1.0]:
			flags.append(_at(-49.5, s * (13.0 + 6.0 * i), 90.0))
	for i in 20:                                           # around the plaza, leaving the avenue and the stage open
		var a := TAU * (i + 0.5) / 20.0
		if absf(sin(a)) < 0.35:
			continue
		flags.append(_at(cos(a) * 24.4, sin(a) * 24.4, -rad_to_deg(a)))
	KitMaterials.scatter(self, "feather_flag", flags, 420.0, PackedColorArray(Garland.COLORS))
	# poles: two rows along the avenue and a ring around the plaza
	var poles: Array[Transform3D] = []
	var paper: Array = []
	var bulbs: Array = []
	var top := Vector3.UP * 5.9
	for i in 3:
		var x := -37.0 + i * 6.5
		var a := _at(x, -7.4)
		var b := _at(x, 7.4)
		poles.append(a)
		poles.append(b)
		paper.append([a.origin + top, b.origin + top])
		if i > 0:
			for z: float in [-7.4, 7.4]:
				bulbs.append([_at(x - 6.5, z).origin + top, _at(x, z).origin + top])
			paper.append([_at(x - 6.5, -7.4).origin + top, b.origin + top])
	var ring: Array[Vector3] = []
	for i in 12:
		var a := TAU * (i + 0.5) / 12.0
		var t := _at(cos(a) * 27.0, sin(a) * 27.0)
		poles.append(t)
		ring.append(t.origin + top)
	for i in 12:
		if i != 11 and i != 5:                             # not across the stage nor the avenue
			bulbs.append([ring[i], ring[(i + 1) % 12]])
	KitMaterials.scatter(self, "string_pole", poles, 420.0)
	add_child(Garland.papel_picado(paper, 0.7))
	add_child(Garland.bulbs(bulbs, 0.9))
	var fences: Array[Transform3D] = []
	for i in 12:                                           # along the lake road, inside the flags
		for s: float in [-1.0, 1.0]:
			fences.append(_at(-48.4, s * (21.5 + 2.6 * i) + (4.0 if s > 0 else -8.0), 90.0))
	KitMaterials.scatter(self, "fence", fences, 260.0)


func _night_lights() -> void:
	for l: Array in [[Vector3(-30, 2.2, -10), 9.0, Color(1, 0.78, 0.5)], [Vector3(-30, 2.2, 10), 9.0, Color(1, 0.78, 0.5)], [Vector3(-9, 2.6, -27), 10.0, Color(1, 0.8, 0.55)],
			[Vector3(34, 7.0, 0), 30.0, Color(1.0, 0.35, 0.55)], [Vector3(0, 9.0, 0), 34.0, Color(1.0, 0.72, 0.45)], [Vector3(12, 8.0, -44), 22.0, Color(0.5, 0.7, 1.0)],
			[Vector3(-4, 4.6, 45), 15.0, Color(0.95, 0.97, 1.0)], [Vector3(-46, 5.0, 0), 16.0, Color(1.0, 0.55, 0.3)]]:
		var o := OmniLight3D.new()
		o.light_color = l[2]
		o.omni_range = l[1]
		o.omni_attenuation = 1.2
		o.shadow_enabled = false
		o.light_energy = 0.0
		o.distance_fade_enabled = true
		o.distance_fade_begin = 160.0
		o.distance_fade_length = 50.0
		add_child(o)
		var p := centre + (l[0] as Vector3)
		o.global_position = p
		_lamps.append(o)


# ---------------------------------------------------------------- alive
func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var d := cam.global_position.distance_to(centre)
	if d < 1500.0:
		_angle = fposmod(_angle + TAU / wheel_turn_seconds * delta, TAU)
		_turn_wheel()
	var night := DayNight.night
	for l in _lamps:
		l.light_energy = lights_energy * night
		l.visible = night > 0.03 and d < 260.0
	if d < 700.0:
		var t := Time.get_ticks_msec() * 0.001
		for i in _beams.size():
			_beams[i].visible = night > 0.35
			var pivot := _beams[i].get_parent() as Node3D
			pivot.rotation = Vector3(sin(t * 0.7 + i * 0.8) * 0.55, deg_to_rad(-90.0), PI * 0.86 * float(i % 2) + cos(t * 0.53 + i * 1.3) * 0.5)
		for i in _podiums.size():
			_podiums[i].rotate_y(delta * 0.25)
	_play_music(d)
	_dance(delta, d)


func _play_music(d: float) -> void:
	if d < music_reach + 20.0:
		if not _music.playing:
			_next_song()
	elif _music.playing:
		_music.stop()
	AudioManager.stage = 1.0 - smoothstep(60.0, music_reach * 0.8, d)       # the radio goes down near the stage


## People in front of the stage: made one per frame when you arrive, gone when you leave.
func _dance(delta: float, d: float) -> void:
	if d > crowd_distance + 60.0:
		if not _crowd.is_empty():
			for n in _crowd:
				n.queue_free()
			_crowd.clear()
			_crowd_t.clear()
		return
	if d < crowd_distance and _crowd.size() < crowd_size:
		_crowd_wait -= delta
		if _crowd_wait <= 0.0:
			_crowd_wait = 0.12
			_add_dancer(_crowd.size())
	for i in _crowd.size():
		var n := _crowd[i]
		if n.state == Npc.State.RAGDOLL or n.state == Npc.State.GET_UP:
			n.tick(delta)
			continue
		n.state = Npc.State.STAND
		_crowd_t[i] -= delta
		if _crowd_t[i] <= 0.0 or not n.anim.is_playing():
			var pool: Array[String] = RaceCrowd.CHEERING if randf() < 0.75 else RaceCrowd.WAITING
			n.play(pool[randi() % pool.size()], 0.25, randf_range(0.9, 1.1))
			_crowd_t[i] = randf_range(2.0, 6.0)


func _add_dancer(i: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + i
	var n := Npc.new()
	n.name = "Dancer%d" % i
	add_child(n)
	n.setup(900 + i, load(RaceCrowd.LIBRARY), 77 + i * 13)
	var row := i / 6
	var p := _stage_t * Vector3((float(i % 6) - 2.5) * 2.6 + rng.randf_range(-0.7, 0.7), 0, 13.4 + row * 1.9 + rng.randf_range(-0.4, 0.4))
	p.y = _y(p.x, p.z) + 0.02
	n.global_position = p
	n.rotation.y = deg_to_rad(90.0) + rng.randf_range(-0.4, 0.4)
	n.state = Npc.State.STAND
	_crowd.append(n)
	_crowd_t.append(rng.randf_range(0.0, 1.0))
