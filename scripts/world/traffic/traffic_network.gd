class_name TrafficNetwork
extends RefCounted
## The paved roads of the play area as one-way lanes for the traffic (data: assets/world/roads.json).
## Every road between two junctions (an edge of the GPS graph) gives two lanes, one each way, on the
## right-hand side of the road. At a junction a lane goes on to the lanes that leave it, but never back
## the way it came, never sharply back, and never to a road at another height (a bridge over it).
## Lanes that can only end in a dead end are dropped, so a car never has to turn around.
## Narrow town streets (`one_way_kinds`) are one-way, like many in Mexican towns: one lane in the middle,
## so there is room between the cars parked on both sides. Each street gets its way from a few tries,
## the one that leaves the most of the town reachable.
## Things that stand still in the street (parked cars and road works from the town builder) bend the
## lanes around them: each lane point moves over just enough to clear them (ramping in and out), and a
## road they leave too narrow to get through is closed to traffic.
## Spawn points sit in 100 m cells, so road near the player is found quickly.

const CELL := 100.0
const OBS_CELL := 40.0
const RANKS := {"hwy": 6, "ring": 5, "avenue": 4, "road": 3, "calle": 2, "street": 1}

var area: Rect2 = Rect2(-2572.0, -1172.0, 3944.0, 3944.0)   ## x, z of the built world up to the closed roads (ClosedRoads)
var lane_offset: Dictionary = {}       ## metres right of the centre line, by road kind
var speed_limit: Dictionary = {}       ## km/h by road kind
var spawn_spacing: Dictionary = {}     ## metres between spawn points, by road kind (wider = less traffic)
var max_step: float = 1.6              ## metres of height between two lanes that still join at a junction
var max_turn_deg: float = 140.0        ## sharper than this a lane does not go on to the other
var pass_width: float = 2.5            ## metres of free road a car needs to get past an obstacle
var edge_margin: float = 0.3           ## metres off the road's edge it keeps
var car_half: Vector2 = Vector2(0.95, 2.3)   ## half width and half length of a traffic car
var obstacle_margin: float = 0.3       ## metres of air beside a parked car
var swerve_slope: float = 0.2          ## metres sideways per metre along when a lane bends around something
var one_way_kinds: PackedStringArray = PackedStringArray(["street"])
var one_way_tries: int = 12

## Obstacles: [position, long axis (unit, flat), half width, half length]
## Spots the traffic keeps out of for now (rivals waiting on a race grid, which fill the road): a car
## takes no lane that passes within `closure_clear` metres of one, unless it has no other way.
var closures := PackedVector3Array()
var closure_clear: float = 3.2
var obstacles: Array = []
var closed_roads: int = 0              ## road stretches closed by obstacles (for the log)

# per lane: lane 2*e runs along edge e the way its points go, lane 2*e + 1 the other way
var lane_road := PackedInt32Array()
var lane_from := PackedInt32Array()
var lane_to := PackedInt32Array()
var lane_next: Array[PackedInt32Array] = []
var lane_alive := PackedByteArray()
var lane_length := PackedFloat32Array()
var alive_count: int = 0
var node_degree: Dictionary = {}       ## node -> roads with traffic that meet there (2: a road just goes on)

var _roads: Array = []
var _i0 := PackedInt32Array()          # per edge: first and last road point
var _i1 := PackedInt32Array()
var _cache: Dictionary = {}            # lane -> PackedVector3Array (offset points)
var _dev: Dictionary = {}              # lane -> PackedFloat32Array: metres moved off the lane at each point (- left)
var _cells: Dictionary = {}            # Vector2i -> Array of Vector2i(lane, point index on the lane)
var _obs_cells: Dictionary = {}        # Vector2i -> Array of obstacle indices
var _closed: Dictionary = {}           # lane -> bool, for the current closures


## roads_path: roads.json. models, props: the town builder's lists (area_a.json); props whose model
## kit is in `obstacle_kits` stand in the way.
func load_json(path: String, models: Array = [], props: Array = [], obstacle_kits: PackedStringArray = PackedStringArray()) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		push_error("TrafficNetwork: cannot read %s" % path)
		return false
	_roads = data["roads"]
	var edges: Array = data["graph"]["edges"]
	for e: Array in edges:
		var ri := int(e[2])
		var ok := ri >= 0 and RANKS.has(String(_roads[ri]["kind"])) and int(e[0]) != int(e[1])
		if ok:
			var pts: Array = _roads[ri]["pts"]
			for k in range(int(e[3]), int(e[4]) + 1):
				var p: Array = pts[k]
				if not area.has_point(Vector2(p[0], p[2])):
					ok = false
					break
		_i0.append(int(e[3]))
		_i1.append(int(e[4]))
		for way in 2:
			lane_road.append(ri)
			lane_from.append(int(e[0]) if way == 0 else int(e[1]))
			lane_to.append(int(e[1]) if way == 0 else int(e[0]))
			lane_alive.append(1 if ok else 0)
			lane_next.append(PackedInt32Array())
			lane_length.append(float(e[5]))
	_join_lanes()
	_load_obstacles(models, props, obstacle_kits)
	_close_blocked_roads()
	_one_way_streets()
	_drop_dead_ends()
	_build_spawn_cells()
	for e in lane_road.size() / 2:
		if lane_alive[2 * e] or lane_alive[2 * e + 1]:
			for n in [lane_from[2 * e], lane_to[2 * e]]:
				node_degree[n] = int(node_degree.get(n, 0)) + 1
	return true


func rank(lane: int) -> int:
	return int(RANKS.get(kind(lane), 1))


func kind(lane: int) -> String:
	return String(_roads[lane_road[lane]]["kind"])


## Metres a car can move left of the lane's line and keep its wheels on the road.
func room_left(lane: int) -> float:
	return float(lane_offset.get(kind(lane), 2.0)) + half_width(lane) - 1.1


## The same to the right (toward the road's edge on its own side).
func room_right(lane: int) -> float:
	return maxf(half_width(lane) - float(lane_offset.get(kind(lane), 2.0)) - 1.1, 0.0)


func half_width(lane: int) -> float:
	return float(_roads[lane_road[lane]]["hw"])


## Indices of the obstacles in the cells within r of p.
func obstacles_near(p: Vector3, r: float) -> Array:
	var out: Array = []
	var c0 := Vector2i(floori((p.x - r) / OBS_CELL), floori((p.z - r) / OBS_CELL))
	var c1 := Vector2i(floori((p.x + r) / OBS_CELL), floori((p.z + r) / OBS_CELL))
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var list: Variant = _obs_cells.get(Vector2i(cx, cz))
			if list != null:
				out.append_array(list)
	return out


## How wide an obstacle is across a way going along f (a car parked across the road is long across it).
static func across(o: Array, f: Vector3) -> Vector2:
	var axis: Vector3 = o[1]
	var c := absf(axis.dot(f))
	var sn := sqrt(maxf(1.0 - c * c, 0.0))
	return Vector2(float(o[2]) * c + float(o[3]) * sn, float(o[3]) * c + float(o[2]) * sn)   # half across, half along


## Speed limit of a lane in m/s.
func limit(lane: int) -> float:
	return float(speed_limit.get(kind(lane), 40.0)) / 3.6


## The lane's points, moved to its side of the road and around what stands in it (cached).
func lane_points(lane: int) -> PackedVector3Array:
	if _cache.has(lane):
		return _cache[lane]
	var c := _centre(lane)
	var off := float(lane_offset.get(kind(lane), 2.0))
	var n := c.size()
	var hw := half_width(lane)
	var lo := -hw + car_half.x + edge_margin
	var hi := hw - car_half.x - edge_margin
	var nrm := PackedVector3Array()
	var dev := PackedFloat32Array()
	nrm.resize(n)
	dev.resize(n)
	for k in n:
		var f := c[mini(k + 1, n - 1)] - c[maxi(k - 1, 0)]
		f.y = 0.0
		f = f.normalized()
		nrm[k] = Vector3(-f.z, 0.0, f.x)
		# where the car's centre may be across the road here, and the place closest to its lane
		var spans: Array[Vector2] = []
		for oi: int in obstacles_near(c[k], hw + 6.0):
			var o: Array = obstacles[oi]
			var rel: Vector3 = o[0] - c[k]
			var size := across(o, f)
			# the lane is straight between its points (4 m apart): clear the obstacle a point early and late
			if absf(rel.dot(f)) > size.y + car_half.y + 4.5 or absf(rel.y) > 3.0:
				continue
			var lat := rel.dot(nrm[k])
			var w := size.x + car_half.x + obstacle_margin
			spans.append(Vector2(lat - w, lat + w))
		dev[k] = _closest_free(off, lo, hi, spans) - off
	# ramp in and out: never more than swerve_slope sideways per metre
	var left := PackedFloat32Array()
	var right := PackedFloat32Array()
	left.resize(n)
	right.resize(n)
	for k in n:
		left[k] = minf(dev[k], 0.0)
		right[k] = maxf(dev[k], 0.0)
	for k in range(1, n):
		var step := c[k].distance_to(c[k - 1]) * swerve_slope
		left[k] = minf(left[k], left[k - 1] + step)
		right[k] = maxf(right[k], right[k - 1] - step)
	for k in range(n - 2, -1, -1):
		var step := c[k].distance_to(c[k + 1]) * swerve_slope
		left[k] = minf(left[k], left[k + 1] + step)
		right[k] = maxf(right[k], right[k + 1] - step)
	var out := PackedVector3Array()
	out.resize(n)
	for k in n:
		dev[k] = left[k] + right[k]
		out[k] = c[k] + nrm[k] * (off + dev[k])
	_cache[lane] = out
	_dev[lane] = dev
	return out


## Metres the lane moves off its usual line at each point to clear parked cars (- left, + right).
func lane_swerve(lane: int) -> PackedFloat32Array:
	if not _dev.has(lane):
		lane_points(lane)
	return _dev[lane]


## The place in [lo, hi] outside every span that is closest to want (want itself if nothing fits).
static func _closest_free(want: float, lo: float, hi: float, spans: Array[Vector2]) -> float:
	if spans.is_empty():
		return clampf(want, lo, hi)
	spans.sort()
	var best := want
	var best_d := INF
	var edge := lo
	var gaps: Array[Vector2] = []
	for sp: Vector2 in spans:
		if sp.x > edge:
			gaps.append(Vector2(edge, minf(sp.x, hi)))
		edge = maxf(edge, sp.y)
	if edge < hi:
		gaps.append(Vector2(edge, hi))
	for g: Vector2 in gaps:
		if g.y < g.x:
			continue
		var p := clampf(want, g.x, g.y)
		if absf(p - want) < best_d:
			best_d = absf(p - want)
			best = p
	return best


## Spawn points (Vector2i(lane, point)) in the cells within r1 of p. Callers check the exact distance.
## New closed spots; false if they are the same as before (within a metre).
func set_closures(spots: PackedVector3Array) -> bool:
	if spots.size() == closures.size():
		var same := true
		for i in spots.size():
			if spots[i].distance_to(closures[i]) > 1.0:
				same = false
				break
		if same:
			return false
	closures = spots
	_closed.clear()
	return true


## True if the stretch a-b passes a closed spot (at its height: not one on a bridge above).
func segment_closed(a: Vector3, b: Vector3) -> bool:
	for q in closures:
		if absf(q.y - (a.y + b.y) * 0.5) > 4.0:
			continue
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var aq := Vector2(q.x - a.x, q.z - a.z)
		var t := clampf(aq.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if (aq - ab * t).length() < closure_clear:
			return true
	return false


func lane_closed(lane: int) -> bool:
	if closures.is_empty():
		return false
	if _closed.has(lane):
		return _closed[lane]
	var pts := lane_points(lane)
	var hit := false
	for i in pts.size() - 1:
		if segment_closed(pts[i], pts[i + 1]):
			hit = true
			break
	_closed[lane] = hit
	return hit


func spawn_candidates(p: Vector3, r1: float) -> Array:
	var out: Array = []
	var c0 := Vector2i(floori((p.x - r1) / CELL), floori((p.z - r1) / CELL))
	var c1 := Vector2i(floori((p.x + r1) / CELL), floori((p.z + r1) / CELL))
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var list: Variant = _cells.get(Vector2i(cx, cz))
			if list != null:
				out.append_array(list)
	return out


func _centre(lane: int) -> PackedVector3Array:
	var e := lane >> 1
	var raw: Array = _roads[lane_road[lane]]["pts"]
	var out := PackedVector3Array()
	for k in range(_i0[e], _i1[e] + 1):
		var p: Array = raw[k]
		out.append(Vector3(p[0], p[1], p[2]))
	if lane & 1:
		out.reverse()
	return out


func _join_lanes() -> void:
	var leaving: Dictionary = {}                  # node -> lanes that start there
	for l in lane_road.size():
		if lane_alive[l]:
			if not leaving.has(lane_from[l]):
				leaving[lane_from[l]] = []
			leaving[lane_from[l]].append(l)
	var limit_dot := cos(deg_to_rad(max_turn_deg))
	for l in lane_road.size():
		if not lane_alive[l]:
			continue
		var a := _centre(l)
		var end_y := a[a.size() - 1].y
		var din := _dir(a[maxi(a.size() - 3, 0)], a[a.size() - 1])
		var next := PackedInt32Array()
		for m: int in leaving.get(lane_to[l], []):
			if m == (l ^ 1):
				continue
			var b := _centre(m)
			if absf(b[0].y - end_y) > max_step:
				continue                          # a road at another height: a bridge over or under
			if din.dot(_dir(b[0], b[mini(2, b.size() - 1)])) < limit_dot:
				continue
			next.append(m)
		lane_next[l] = next


func _load_obstacles(models: Array, props: Array, kits: PackedStringArray) -> void:
	for p: Array in props:
		var m: Dictionary = models[int(p[0])]
		if not kits.has(String(m["kit"])):
			continue
		var sc := float(p[5])
		var mn: Array = m["min"]
		var mx: Array = m["max"]
		var yaw := float(p[4])
		var o := [Vector3(p[1], p[2], p[3]), Vector3(sin(yaw), 0.0, cos(yaw)),
				maxf(absf(mn[0]), absf(mx[0])) * sc, maxf(absf(mn[2]), absf(mx[2])) * sc]
		var cell := Vector2i(floori(o[0].x / OBS_CELL), floori(o[0].z / OBS_CELL))
		if not _obs_cells.has(cell):
			_obs_cells[cell] = []
		_obs_cells[cell].append(obstacles.size())
		obstacles.append(o)


## A road stretch where the obstacles leave no gap of `pass_width` is closed (both ways).
func _close_blocked_roads() -> void:
	if obstacles.is_empty():
		return
	for e in lane_road.size() / 2:
		if not lane_alive[2 * e] and not lane_alive[2 * e + 1]:
			continue
		var c := _centre(2 * e)
		var hw := half_width(2 * e) - edge_margin
		var blocked := false
		for k in c.size():
			var f := c[mini(k + 1, c.size() - 1)] - c[maxi(k - 1, 0)]
			f.y = 0.0
			f = f.normalized()
			var n := Vector3(-f.z, 0.0, f.x)
			var spans: Array[Vector2] = []
			for oi: int in obstacles_near(c[k], hw + 4.0):
				var o: Array = obstacles[oi]
				var rel: Vector3 = o[0] - c[k]
				var size := across(o, f)
				if absf(rel.dot(f)) > size.y + 2.0 or absf(rel.y) > 3.0:
					continue
				var lat := rel.dot(n)
				spans.append(Vector2(lat - size.x, lat + size.x))
			if spans.is_empty():
				continue
			spans.sort()
			var widest := 0.0
			var edge := -hw
			for sp: Vector2 in spans:
				widest = maxf(widest, sp.x - edge)
				edge = maxf(edge, sp.y)
			widest = maxf(widest, hw - edge)
			if widest < pass_width:
				blocked = true
				break
		if blocked:
			lane_alive[2 * e] = 0
			lane_alive[2 * e + 1] = 0
			closed_roads += 1


## Picks a way for every one-way street: of `one_way_tries` random choices (fixed seeds, so the town
## is the same every time), the one where the fewest lanes end up dropped as dead ends.
func _one_way_streets() -> void:
	var roads: Dictionary = {}                    # road index -> true (one-way roads that have lanes)
	for l in range(0, lane_road.size(), 2):
		if lane_alive[l] and one_way_kinds.has(kind(l)):
			roads[lane_road[l]] = true
	if roads.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	var best_alive := lane_alive
	var best_count := -1
	for t in one_way_tries:
		rng.seed = 1000 + t
		var way: Dictionary = {}
		for r: int in roads:
			way[r] = rng.randi() & 1
		var alive := lane_alive.duplicate()
		for l in lane_road.size():
			if alive[l] and way.has(lane_road[l]) and (l & 1) != int(way[lane_road[l]]):
				alive[l] = 0
		var count := _prune(alive)
		if count > best_count:
			best_count = count
			best_alive = alive
	lane_alive = best_alive


func _drop_dead_ends() -> void:
	alive_count = _prune(lane_alive)
	for l in lane_road.size():
		var next := PackedInt32Array()
		for m in lane_next[l]:
			if lane_alive[m]:
				next.append(m)
		lane_next[l] = next


## Kills (in place) every lane that can only lead to a dead end; returns how many are left.
func _prune(alive: PackedByteArray) -> int:
	var n := lane_road.size()
	var outs := PackedInt32Array()
	outs.resize(n)
	var into: Array[PackedInt32Array] = []
	into.resize(n)
	for l in n:
		if not alive[l]:
			continue
		for m in lane_next[l]:
			if alive[m]:
				outs[l] += 1
				into[m].append(l)
	var queue := PackedInt32Array()
	for l in n:
		if alive[l] and outs[l] == 0:
			alive[l] = 0
			queue.append(l)
	var qi := 0
	while qi < queue.size():
		var m := queue[qi]
		qi += 1
		for l in into[m]:
			if alive[l]:
				outs[l] -= 1
				if outs[l] == 0:
					alive[l] = 0
					queue.append(l)
	var count := 0
	for l in n:
		count += alive[l]
	return count


func _build_spawn_cells() -> void:
	for l in lane_road.size():
		if not lane_alive[l]:
			continue
		var c := _centre(l)
		var step := maxi(roundi(float(spawn_spacing.get(kind(l), 40.0)) / 4.0), 1)
		var k := step / 2
		while k < c.size() - 2:
			var cell := Vector2i(floori(c[k].x / CELL), floori(c[k].z / CELL))
			if not _cells.has(cell):
				_cells[cell] = []
			_cells[cell].append(Vector2i(l, k))
			k += step


static func _dir(a: Vector3, b: Vector3) -> Vector2:
	return Vector2(b.x - a.x, b.z - a.z).normalized()
