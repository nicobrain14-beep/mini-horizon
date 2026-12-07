class_name RaceRoute
extends RefCounted
## A race's line along the roads (assets/world/races.json, made by tools/world/build_races.py): a point
## every `step` metres with the road's half width. Distances along it are the race's ruler: where a car
## is (project), what lies ahead (position_at, direction_at) and how fast a corner can be taken
## (speed_profile). A circuit is closed: distances wrap around; a sprint is open and stops at its ends.

var points: PackedVector3Array = PackedVector3Array()
var half_widths: PackedFloat32Array = PackedFloat32Array()
var step: float = 3.0
var length: float = 0.0
var closed: bool = false


static func from_dict(d: Dictionary, p_step: float) -> RaceRoute:
	var r := RaceRoute.new()
	r.step = p_step
	r.closed = bool(d.get("circuit", false))
	for p: Array in d["pts"]:
		r.points.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	for w: Variant in d["hw"]:
		r.half_widths.append(float(w))
	r.step = float(d.get("step", p_step))
	r.length = r.points.size() * r.step if r.closed else (r.points.size() - 1) * r.step
	return r


func count() -> int:
	return points.size()


## A distance brought into the route: wrapped on a circuit, held at the ends of a sprint.
func wrap_d(d: float) -> float:
	return fposmod(d, length) if closed else clampf(d, 0.0, (points.size() - 1) * step)


func _index(d: float) -> Vector2:                  # (index, fraction to the next point)
	var x := wrap_d(d) / step
	var i := int(floor(x))
	if not closed:
		i = mini(i, points.size() - 2)
	return Vector2(i, x - i)


func _at(i: int) -> int:
	return posmod(i, points.size()) if closed else clampi(i, 0, points.size() - 1)


func position_at(d: float) -> Vector3:
	var k := _index(d)
	return points[_at(int(k.x))].lerp(points[_at(int(k.x) + 1)], k.y)


## The way the route goes at d, flat (y = 0) and of length 1.
func direction_at(d: float) -> Vector3:
	var a := position_at(d - step)
	var b := position_at(d + step)
	var v := Vector3(b.x - a.x, 0.0, b.z - a.z)
	return v.normalized() if v.length() > 0.001 else Vector3.FORWARD


## To the right of the route at d (flat).
func right_at(d: float) -> Vector3:
	var f := direction_at(d)
	return Vector3(-f.z, 0.0, f.x)


func half_width_at(d: float) -> float:
	var k := _index(d)
	return lerpf(half_widths[_at(int(k.x))], half_widths[_at(int(k.x) + 1)], k.y)


## A transform standing on the route at d, `side` metres to the right, facing along it (a car faces -Z).
func transform_at(d: float, side: float = 0.0, lift: float = 0.0) -> Transform3D:
	var f := direction_at(d)
	var p := position_at(d) + right_at(d) * side + Vector3.UP * lift
	return Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), p)


## The distance along the route closest to p. With hint >= 0 only `window` metres either side of the
## hint are searched (fast, and a car never jumps to another part of a route that passes near itself).
func project(p: Vector3, hint: float = -1.0, window: float = 60.0) -> float:
	var n := points.size()
	var i0 := 0
	var i1 := n - 1 if closed else n - 2
	if hint >= 0.0:
		var c := int(wrap_d(hint) / step)
		var w := int(ceil(window / step))
		i0 = c - w
		i1 = c + w
		if not closed:
			i0 = maxi(i0, 0)
			i1 = mini(i1, n - 2)
	var best := INF
	var best_d := 0.0
	var q := Vector2(p.x, p.z)
	for i in range(i0, i1 + 1):
		var a3 := points[_at(i)]
		var b3 := points[_at(i + 1)]
		var a := Vector2(a3.x, a3.z)
		var b := Vector2(b3.x, b3.z)
		var ab := b - a
		var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var dist := q.distance_squared_to(a + ab * t)
		if dist < best:
			best = dist
			best_d = (float(i) + t) * step
	return wrap_d(best_d)


## Metres from p to the route line at distance d (sideways, flat).
func offset_from(p: Vector3, d: float) -> float:
	var c := position_at(d)
	return Vector2(p.x - c.x, p.z - c.z).dot(Vector2(right_at(d).x, right_at(d).z))


## Radius of the turn at point i (metres; large on straights), from the points `span` steps either side.
func turn_radius(i: int, span: int = 4) -> float:
	var a := points[_at(i - span)]
	var b := points[_at(i)]
	var c := points[_at(i + span)]
	var p := Vector2(a.x, a.z)
	var q := Vector2(b.x, b.z)
	var r := Vector2(c.x, c.z)
	var cross := absf((q - p).cross(r - p))
	if cross < 1e-4:
		return 10000.0
	return (p.distance_to(q) * q.distance_to(r) * r.distance_to(p)) / (2.0 * cross)


## The highest speed (m/s) at every point for a car that turns with `lateral_accel` (m/s²) and brakes
## with `brake_decel` (m/s²): each corner's own limit, lowered before it so there is room to brake.
func speed_profile(lateral_accel: float, brake_decel: float, top_speed: float) -> PackedFloat32Array:
	var n := points.size()
	var v := PackedFloat32Array()
	v.resize(n)
	for i in n:
		var r := minf(minf(turn_radius(i, 2), turn_radius(i, 3)), turn_radius(i, 6))   # tight street corners too
		v[i] = minf(sqrt(lateral_accel * maxf(r, 4.0)), top_speed)
	var passes := 2 if closed else 1
	var last := n - 1 if closed else n - 2
	for _p in passes:
		for k in range(last, -1, -1):
			var nxt := v[_at(k + 1)]
			# downhill, gravity takes some of the braking away
			var down := maxf((points[k].y - points[_at(k + 1)].y) / step, 0.0)
			var decel := maxf(brake_decel - 9.81 * down, 1.5)
			v[k] = minf(v[k], sqrt(nxt * nxt + 2.0 * decel * step))
	return v


## A speed from a profile at distance d.
func profile_at(profile: PackedFloat32Array, d: float) -> float:
	var k := _index(d)
	return lerpf(profile[_at(int(k.x))], profile[_at(int(k.x) + 1)], k.y)


## The route as map points (x, z), for the minimap. upto: a sprint's line ends there (its finish), not at the end of the route.
func map_points(every: int = 4, upto: float = -1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var last := points.size() - 1 if upto < 0.0 or closed else mini(int(upto / step), points.size() - 1)
	for i in range(0, last + 1, every):
		out.append(Vector2(points[i].x, points[i].z))
	if closed:
		out.append(Vector2(points[0].x, points[0].z))
	else:
		var p := position_at(upto) if upto >= 0.0 else points[last]
		out.append(Vector2(p.x, p.z))
	return out
