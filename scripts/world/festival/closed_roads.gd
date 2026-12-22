class_name ClosedRoads
extends Node3D
## Where the roads leave the built area: concrete barriers, a striped barricade with blinking lamps and a
## "CAMINO EN OBRAS" sign, so the edge of the map makes sense. Data: tools/world/build_far_land.py.

func build(path: String, world: Node) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		return
	var jersey: Array[Transform3D] = []
	var boards: Array[Transform3D] = []
	var signs: Array[Transform3D] = []
	var body := StaticBody3D.new()
	body.set_meta(&"surface", "asphalt")
	add_child(body)
	for e: Array in data:
		var hw := float(e[5])
		var dir := Vector3(float(e[3]), 0.0, float(e[4]))
		var side := dir.cross(Vector3.UP)
		var basis := Basis(side * -1.0, Vector3.UP, -dir)          # +Z of the models looks back at the road
		basis = Basis(Vector3.UP, atan2(-dir.x, -dir.z))
		var at := Vector3(e[0], e[1], e[2])
		var ground := func(p: Vector3) -> Vector3:
			return Vector3(p.x, maxf(at.y, float(world.call(&"height_at", p.x, p.z))) if absf(p.y - at.y) < 0.01 and p.distance_to(at) < hw else float(world.call(&"height_at", p.x, p.z)), p.z)
		var n := ceili((hw * 2.0 + 1.0) / 3.05)
		for i in n:
			var off := (float(i) - (n - 1) * 0.5) * 3.05
			jersey.append(Transform3D(basis, ground.call(at + side * off + dir * 1.6)))
		var m := maxi(int(hw * 2.0 / 2.7), 1)
		for i in m:
			var off := (float(i) - (m - 1) * 0.5) * 2.7
			boards.append(Transform3D(basis, ground.call(at + side * off)))
		signs.append(Transform3D(basis, ground.call(at + dir * 2.4)))
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(n * 3.05, 1.6, 0.7)
		cs.shape = box
		body.add_child(cs)
		cs.transform = Transform3D(basis, at + dir * 1.6 + Vector3.UP * 0.6)
	KitMaterials.scatter(self, "jersey", jersey, 500.0)
	KitMaterials.scatter(self, "barricade", boards, 500.0)
	KitMaterials.scatter(self, "closed_sign", signs, 400.0)
