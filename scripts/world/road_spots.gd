class_name RoadSpots
extends RefCounted
## Where the nearest road is: its middle, its height and its direction. For putting the car back on the road.

const CELL: float = 48.0
var _pts := PackedVector3Array()
var _dirs := PackedVector2Array()
var _cells: Dictionary = {}


func load_json(path: String, area: Rect2) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		return
	var r := area.grow(-80.0)
	for road: Dictionary in data["roads"]:
		var pts: Array = road["pts"]
		for k in range(1, pts.size() - 1, 2):
			var p: Array = pts[k]
			var at := Vector2(p[0], p[2])
			if not r.has_point(at):
				continue
			var d := Vector2(float(pts[k + 1][0]) - float(pts[k - 1][0]), float(pts[k + 1][2]) - float(pts[k - 1][2]))
			if d.length_squared() < 0.01:
				continue
			var c := Vector2i(floori(at.x / CELL), floori(at.y / CELL))
			if not _cells.has(c):
				_cells[c] = []
			(_cells[c] as Array).append(_pts.size())
			_pts.append(Vector3(p[0], p[1], p[2]))
			_dirs.append(d.normalized())


## The closest point of a road, looking the way `facing` looks (x, z). Falls back to `fallback`.
func nearest(p: Vector3, facing: Vector2, fallback: Transform3D, min_height: float = -INF) -> Transform3D:
	var best := -1
	var best_d := INF
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	for ring in 14:
		for x in range(-ring, ring + 1):
			for z in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring:
					continue
				for i: int in _cells.get(c + Vector2i(x, z), []):
					if _pts[i].y < min_height:
						continue
					# a road far above or below (a bridge, the other side of a cliff) counts as further away
					var d := Vector2(_pts[i].x - p.x, _pts[i].z - p.z).length() + absf(_pts[i].y - p.y) * 0.6
					if d < best_d:
						best_d = d
						best = i
		if best >= 0 and best_d < float(ring) * CELL:
			break
	if best < 0:
		return fallback
	var dir := _dirs[best]
	if dir.dot(facing) < 0.0:
		dir = -dir
	return Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y) + PI), _pts[best] + Vector3.UP * 0.9)
