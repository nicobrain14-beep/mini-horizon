class_name RoadGraph
extends RefCounted
## The road network as a graph for the GPS: junctions are nodes, the road between two junctions is an
## edge. A* runs on the real length of each road (not the straight line), and a route comes back as the
## road's own points, so the line on the map follows every curve.
## Data: assets/world/roads.json (written by tools/world/build_roads.py).


class _Search:
	extends AStar3D
	var lengths: Dictionary = {}

	func _compute_cost(from_id: int, to_id: int) -> float:
		var key := Vector2i(mini(from_id, to_id), maxi(from_id, to_id))
		if lengths.has(key):
			return lengths[key]
		return get_point_position(from_id).distance_to(get_point_position(to_id))

	func _estimate_cost(from_id: int, end_id: int) -> float:
		return get_point_position(from_id).distance_to(get_point_position(end_id))


var nodes: PackedVector2Array = PackedVector2Array()
var _search := _Search.new()
var _paths: Dictionary = {}          # Vector2i(a, b), a < b -> PackedVector2Array of points from a to b


func load_json(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("RoadGraph: cannot open %s" % path)
		return false
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary:
		push_error("RoadGraph: bad JSON in %s" % path)
		return false
	var roads: Array = data["roads"]
	var graph: Dictionary = data["graph"]
	for n: Array in graph["nodes"]:
		var i := nodes.size()
		nodes.append(Vector2(n[0], n[2]))
		_search.add_point(i, Vector3(n[0], 0.0, n[2]))
	for e: Array in graph["edges"]:
		var a := int(e[0])
		var b := int(e[1])
		var length := float(e[5])
		var key := Vector2i(mini(a, b), maxi(a, b))
		if _search.lengths.has(key) and float(_search.lengths[key]) <= length:
			continue                                  # two roads join the same junctions: keep the shorter
		var line := PackedVector2Array()
		if int(e[2]) < 0:                             # a short connector between two roads: a straight line
			line.append(nodes[a])
			line.append(nodes[b])
		else:
			var pts: Array = roads[int(e[2])]["pts"]
			for k in range(int(e[3]), int(e[4]) + 1):
				var p: Array = pts[k]
				line.append(Vector2(p[0], p[2]))
		if a > b:
			line.reverse()
		_search.lengths[key] = length
		_paths[key] = line
		if not _search.are_points_connected(a, b):
			_search.connect_points(a, b)
	return true


## The closest junction to a world point (x, z).
func nearest_node(p: Vector2) -> int:
	var near := nearest_nodes(p, 1)
	return near[0] if not near.is_empty() else -1


## The `count` closest junctions to a world point, closest first.
func nearest_nodes(p: Vector2, count: int) -> PackedInt32Array:
	var best: Array[Vector2] = []                     # (distance², node)
	for i in nodes.size():
		var d := nodes[i].distance_squared_to(p)
		if best.size() < count or d < best[best.size() - 1].x:
			best.append(Vector2(d, i))
			best.sort()
			if best.size() > count:
				best.pop_back()
	var out := PackedInt32Array()
	for b in best:
		out.append(int(b.y))
	return out


## The route along the roads from one world point to another, as world points (x, z).
## Empty when the two points are on roads that do not connect.
func find_route(from: Vector2, to: Vector2) -> PackedVector2Array:
	# the nearest junction can sit on a short street that joins nothing: then try the next ones
	var ids := PackedInt64Array()
	for a in nearest_nodes(from, 6):
		for b in nearest_nodes(to, 6):
			ids = _search.get_id_path(a, b)
			if not ids.is_empty():
				break
		if not ids.is_empty():
			break
	if ids.is_empty():
		return PackedVector2Array()
	var out := PackedVector2Array([from])
	for k in ids.size() - 1:
		var i := int(ids[k])
		var j := int(ids[k + 1])
		var seg: PackedVector2Array = _paths.get(Vector2i(mini(i, j), maxi(i, j)), PackedVector2Array()).duplicate()
		if i > j:
			seg.reverse()
		out.append_array(seg)
	out.append(to)
	return out


static func polyline_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for k in points.size() - 1:
		total += points[k].distance_to(points[k + 1])
	return total
