class_name TrafficCar
extends RefCounted
## One car of the traffic. It keeps the road ahead of it as one smooth line: lanes joined by curves
## through the junctions, picked at random as it goes (busier roads and going straight more often).
## Far from the player it slides along that line by itself, without physics ("rail": cheap);
## near the player a CarController drives it with pedals and steering, like a rival does.
## Traffic (the manager) decides the speed it wants (road limit, curves, the car in front, junctions)
## and when it moves over to go around something stopped in its lane (`shift_target`).

var car: CarController
var net: TrafficNetwork
var id: int = 0
var role: String = "car"               ## car, taxi, bus or truck
var half := Vector2(0.95, 2.3)         ## half width, half length
var avoid_kinds := PackedStringArray() ## roads a big one does not turn into while there is another way
var dist: float = 0.0                  ## metres to the player (a few times a second)
var stride: int = 1                    ## far away it moves every 2nd or 4th physics step
var every: int = 1                     ## and thinks on every 4th brain step
var debt: float = 0.0                  ## seconds it has to catch up on
var shadow: bool = true
var covered: bool = false              ## behind a house now, seen from the camera
var model: Node3D
var meshes: Array[GeometryInstance3D] = []
var colors := PackedColorArray()       ## what it may be painted
var active: bool = false
var physics: bool = false
var pace: float = 1.0                  ## this driver's share of the speed limit
var s: float = 0.0                     ## metres along the path
var v: float = 0.0                     ## m/s along the path
var target: float = 0.0                ## m/s it wants (set by Traffic)
var ride: float = 0.7                  ## height of the car's origin over the road line
var wait: float = 0.0                  ## seconds it has been held at a junction
var stuck: float = 0.0                 ## seconds it wants to go and does not move (physics)
var off_path: float = 0.0              ## metres from where it should be (physics)
var markers: Array[Dictionary] = []    ## junctions ahead: s, s0 (where its curve starts), node, rank, road (if it goes straight on), lane in
var forced_node: int = -1              ## a junction it goes through after waiting too long
var shift: float = 0.0                 ## metres right (+) or left (-) of its line: going around something
var shift_target: float = 0.0
var pass_end: float = 0.0              ## s where it goes back to its lane
var blocked: float = 0.0               ## seconds stopped behind the player's car
var held: float = 0.0                  ## seconds it has not moved, for whatever reason
var why: String = ""                   ## what sets its speed right now (for tests)
var pinned: float = 0.0                ## seconds pushing against something without moving (physics)
var backing: float = 0.0               ## seconds left of backing away from it
var waits_for: TrafficCar = null       ## the traffic car it is stopped behind (null: none)
var standoff: float = 0.0              ## seconds it and that car have each waited for the other
var ignore: TrafficCar = null          ## a car it goes past for a moment to end a stand-off
var ignore_left: float = 0.0

var path := PackedVector3Array()
var cum := PackedFloat64Array()
var vmax := PackedFloat32Array()       ## speed limit at each point: road limit, curve, junction turn
var room_l := PackedFloat32Array()     ## metres it can move left of its line and stay on the road
var room_r := PackedFloat32Array()     ## and right
var swerve := PackedFloat32Array()     ## metres its line moves off the lane here for parked cars (narrow spots)
var _last_lane: int = -1
var _last_len: float = 0.0

# set by Traffic
var horizon: float = 220.0             ## metres of road it keeps ahead
var cut: float = 6.5                   ## metres of each lane end replaced by the curve through a junction
var cut_right: float = 4.0             ## the same for a right turn (tighter: it must not clip the corner)
var corner_accel: float = 3.2
var turn_speed: float = 7.0
var turn_angle: float = 0.6
var look_ahead: Vector2 = Vector2(3.5, 0.35)   ## pure pursuit: metres + seconds of travel
var line_gain: float = 0.15            ## extra steering per metre off the line
var back_after: float = 1.5
var back_seconds: float = 1.6


func reset(lane: int, from_point: int, rng: RandomNumberGenerator) -> void:
	path.clear()
	cum.clear()
	vmax.clear()
	room_l.clear()
	room_r.clear()
	swerve.clear()
	markers.clear()
	shift = 0.0
	shift_target = 0.0
	blocked = 0.0
	held = 0.0
	forced_node = -1
	s = 0.0
	wait = 0.0
	stuck = 0.0
	waits_for = null
	standoff = 0.0
	pinned = 0.0
	backing = 0.0
	ignore = null
	ignore_left = 0.0
	_last_lane = -1
	_append(lane, from_point)
	extend(rng)


## Adds lanes until `horizon` metres are ahead, and drops the road far behind.
func extend(rng: RandomNumberGenerator) -> void:
	var guard := 0
	while cum[cum.size() - 1] - s < horizon and guard < 12:
		guard += 1
		_append(_choose(net.lane_next[_last_lane], rng), 0)
	if s > 120.0:
		var k := index_at(s - 40.0)
		if k > 30:
			path = path.slice(k)
			cum = cum.slice(k)
			vmax = vmax.slice(k)
			room_l = room_l.slice(k)
			room_r = room_r.slice(k)
			swerve = swerve.slice(k)
	while not markers.is_empty() and float(markers[0]["s"]) < s - 25.0:
		markers.pop_front()


func index_at(d: float) -> int:
	return clampi(cum.bsearch(d, true) - 1, 0, path.size() - 2)


func at(d: float) -> Vector3:
	var i := index_at(d)
	var span := cum[i + 1] - cum[i]
	var t := clampf((d - cum[i]) / span, 0.0, 1.0) if span > 0.001 else 0.0
	return path[i].lerp(path[i + 1], t)


func forward_at(d: float) -> Vector3:
	var f := at(d + 2.0) - at(d - 2.0)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


func right_at(d: float) -> Vector3:
	var f := forward_at(d)
	return Vector3(-f.z, 0.0, f.x).normalized()


## How far it can move off its line at d: left for a negative shift, right for a positive one.
func room_at(d: float, side: float) -> float:
	var i := index_at(d)
	return room_l[i] if side < 0.0 else room_r[i]


## Metres ahead to the first narrow spot (its line squeezed off the lane by parked cars), INF if none
## within `reach`; 0 if it is in one now.
func narrow_ahead(reach: float) -> float:
	var i := index_at(s)
	while i < path.size():
		var d := cum[i] - s
		if d > reach:
			break
		if absf(swerve[i]) > 0.35:
			return maxf(d, 0.0)
		i += 1
	return INF


func position() -> Vector3:
	return car.global_position if physics else at(s) + right_at(s) * shift + Vector3.UP * ride


## The fastest it can go from here: every point ahead within braking distance, braking at `decel`.
func speed_ahead(decel: float, top: float) -> float:
	var i := index_at(s)
	var best := minf(vmax[i] * pace, top)
	var reach := v * v / (2.0 * decel) + 12.0
	while i < path.size():
		var d := cum[i] - s
		if d > reach:
			break
		var vm := minf(vmax[i] * pace, top)
		best = minf(best, sqrt(vm * vm + 2.0 * decel * maxf(d, 0.0)))
		i += 1
	return best


## Shadows only near the player (each car is a dozen draws for every shadow cascade).
func set_shadow(on: bool) -> void:
	if on == shadow:
		return
	shadow = on
	for m in meshes:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Behind houses (Traffic looks): not drawn at all.
func set_covered(on: bool) -> void:
	if on == covered:
		return
	covered = on
	if model != null:
		model.visible = not on


## Rail: slide along the line toward `target`.
func move_rail(delta: float, accel: float, decel: float) -> void:
	if target > v:
		v = minf(v + accel * delta, target)
	else:
		v = maxf(v - decel * delta, target)
	s += v * delta
	shift = move_toward(shift, shift_target, 1.5 * delta)
	car.global_transform = Transform3D(Basis.looking_at(forward_at(s), Vector3.UP), position())


## Physics: work out where it is on the line, then pedals and steering toward `target`.
func drive(delta: float) -> void:
	_project(car.global_position)
	var speed := car.linear_velocity.length()
	v = maxf(car.linear_velocity.dot(forward_at(s)), 0.0)
	shift = move_toward(shift, shift_target, 1.5 * delta)
	# pure pursuit from the rear axle, plus a little pull back onto the line
	var la := look_ahead.x + speed * look_ahead.y
	var local := car.global_transform.affine_inverse() * (at(s + la) + right_at(s + la) * shift)
	local.z -= car.wheelbase * 0.5
	var dist := maxf(Vector2(local.x, local.z).length(), 1.0)
	var alpha := atan2(-local.x, -local.z)
	var wheel_angle := atan2(2.0 * car.wheelbase * sin(alpha), dist)
	var max_angle := deg_to_rad(lerpf(car.max_steer_deg, car.high_speed_steer_deg, clampf(speed * 3.6 / car.steer_falloff_kmh, 0.0, 1.0)))
	var err := (car.global_position - at(s) - right_at(s) * shift).dot(right_at(s))
	var steer := clampf(wheel_angle / max_angle + clampf(err * line_gain, -0.3, 0.3), -1.0, 1.0)
	if backing > 0.0:
		# pushed against a wall or a post (the player shoved it there): back up, wheels turned the other
		# way so the nose swings toward its line (in reverse the brake pedal drives it backwards)
		backing -= delta
		car.input_locked = false
		car.set_ai_input(0.0, 0.6 if target > 0.3 else 0.0, -steer)
		stuck = stuck + delta if speed < 1.0 else 0.0
		return
	var throttle := 0.0
	var brake := 0.0
	var dv := target - v
	if dv > 0.0:
		throttle = clampf(0.15 + dv * 0.3, 0.0, 0.85)
	elif dv < -0.6 or target < 0.3:
		brake = clampf(-dv * 0.35 + (0.4 if target < 0.3 else 0.0), 0.0, 1.0)
	if speed < 0.8 and target < 0.3:
		brake = 0.0                               # a brake at a standstill would pick reverse: just wait
	car.input_locked = speed < 0.8 and target < 0.3
	car.set_ai_input(throttle, brake, steer)
	stuck = stuck + delta if speed < 1.0 and target > 3.0 else 0.0
	pinned = pinned + delta if speed < 0.5 and target > 3.0 and throttle > 0.5 else 0.0
	if pinned > back_after:
		pinned = 0.0
		backing = back_seconds


## On its line at s (and its shift), at its ride height.
func ground_transform() -> Transform3D:
	return Transform3D(Basis.looking_at(forward_at(s), Vector3.UP), at(s) + right_at(s) * shift + Vector3.UP * ride)


func _project(p: Vector3) -> void:
	var i := index_at(s)
	var best := INF
	var best_s := s
	for k in range(maxi(i - 2, 0), mini(i + 8, path.size() - 1)):
		var a := path[k]
		var b := path[k + 1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var ap := Vector2(p.x - a.x, p.z - a.z)
		var t := clampf(ap.dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var d := (ap - ab * t).length()
		if d < best:
			best = d
			best_s = cum[k] + (cum[k + 1] - cum[k]) * t
	s = best_s
	off_path = maxf(best - absf(shift), 0.0)


## Its road ahead runs into a closed spot: from the first junction it can still turn at (more than
## `keep` metres ahead) it takes another way, if there is one. False if it still runs into one.
func avoid_closures(rng: RandomNumberGenerator, keep: float) -> bool:
	var hit := INF
	for i in range(index_at(s), path.size() - 1):
		if net.segment_closed(path[i], path[i + 1]):
			hit = cum[i]
			break
	if hit == INF:
		return true
	for k in markers.size():
		var m: Dictionary = markers[k]
		var s0: float = m["s0"]
		if s0 > hit:
			return false
		if s0 < s + keep:
			continue
		var open := false
		for o in net.lane_next[int(m["lane"])]:
			if not net.lane_closed(o):
				open = true
		if not open:
			continue
		# back to where the curve through that junction starts, and on from there another way
		var n := cum.bsearch(s0 + 0.001)
		path.resize(n)
		cum.resize(n)
		vmax.resize(n)
		room_l.resize(n)
		room_r.resize(n)
		swerve.resize(n)
		markers.resize(k)
		_last_lane = int(m["lane"])
		_last_len = net.lane_length[_last_lane]
		extend(rng)
		return true
	return false


func _choose(options: PackedInt32Array, rng: RandomNumberGenerator) -> int:
	if not net.closures.is_empty():
		var open := PackedInt32Array()
		for m in options:
			if not net.lane_closed(m):
				open.append(m)
		if not open.is_empty():
			options = open
	if options.size() > 1 and not avoid_kinds.is_empty():
		var wide := PackedInt32Array()
		for m in options:
			if not avoid_kinds.has(net.kind(m)):
				wide.append(m)
		if not wide.is_empty():
			options = wide
	if options.size() == 1:
		return options[0]
	var weights := PackedFloat32Array()
	var total := 0.0
	for m in options:
		var w := 1.0 + net.rank(m) * 0.6
		if net.lane_road[m] == net.lane_road[_last_lane]:
			w += 3.0                              # the same road goes on: most cars keep to it
		weights.append(w)
		total += w
	var r := rng.randf() * total
	for i in options.size():
		r -= weights[i]
		if r <= 0.0:
			return options[i]
	return options[options.size() - 1]


func _append(lane: int, from_point: int) -> void:
	var pts := net.lane_points(lane)
	var sw := net.lane_swerve(lane)
	var lim := net.limit(lane)
	var left := net.room_left(lane)
	var right := net.room_right(lane)
	var k := from_point
	var start := path.size()
	if not path.is_empty():
		# which way it turns, from the lane ends
		var n := path.size()
		var din := path[n - 1] - path[maxi(n - 3, 0)]
		var dout := pts[mini(2, pts.size() - 1)] - pts[0]
		var turn := Vector2(din.x, din.z).angle_to(Vector2(dout.x, dout.z))   # > 0: a right turn
		var c := cut_right if turn > 0.35 else cut
		# take the ends off, then join them with a curve through the junction
		var trim := minf(c, _last_len * 0.4)
		var end_d := cum[cum.size() - 1] - trim
		while path.size() > 2 and cum[path.size() - 2] > maxf(end_d, s + 4.0):
			path.resize(path.size() - 1)
			cum.resize(cum.size() - 1)
			vmax.resize(vmax.size() - 1)
			room_l.resize(room_l.size() - 1)
			room_r.resize(room_r.size() - 1)
			swerve.resize(swerve.size() - 1)
		var skip := minf(c, net.lane_length[lane] * 0.4)
		var acc := 0.0
		while k < pts.size() - 2 and acc < skip:
			acc += pts[k].distance_to(pts[k + 1])
			k += 1
		start = path.size()
		var s0 := cum[cum.size() - 1]
		var a := path[path.size() - 1]
		var ta := (a - path[path.size() - 2]).normalized()
		var b := pts[k]
		var tb := (pts[k + 1] - b).normalized()
		var span := a.distance_to(b)
		var c1 := a + ta * span * 0.4
		var c2 := b - tb * span * 0.4
		var steps := maxi(ceili(span / 2.0), 2)
		var slow := minf(lim, vmax[vmax.size() - 1])
		if absf(turn) > turn_angle:
			slow = minf(slow, turn_speed)
		var mid_s := 0.0
		for j in range(1, steps):
			var t := float(j) / steps
			var u := 1.0 - t
			_add(a * u * u * u + c1 * 3.0 * u * u * t + c2 * 3.0 * u * t * t + b * t * t * t, slow, 0.0, 0.0, 0.0)
			if j == steps / 2:
				mid_s = cum[cum.size() - 1]
		var same := net.lane_road[lane] == net.lane_road[_last_lane]
		if int(net.node_degree.get(net.lane_to[_last_lane], 0)) >= 3:   # a real junction (2: the road just goes on)
			markers.append({"s": mid_s, "s0": s0, "node": net.lane_to[_last_lane], "rank": net.rank(_last_lane),
				"road": net.lane_road[lane] if same else -1, "lane": _last_lane})
	for j in range(k, pts.size()):
		_add(pts[j], lim, left - maxf(-sw[j], 0.0), right - maxf(sw[j], 0.0), sw[j])
	_curves(maxi(start - 3, 1))
	_last_lane = lane
	_last_len = net.lane_length[lane]


func _add(p: Vector3, lim: float, left: float, right: float, sw: float) -> void:
	cum.append(0.0 if path.is_empty() else cum[cum.size() - 1] + path[path.size() - 1].distance_to(p))
	path.append(p)
	vmax.append(lim)
	room_l.append(maxf(left, 0.0))
	room_r.append(maxf(right, 0.0))
	swerve.append(sw)


## Caps vmax by the curve at each point: v = sqrt(corner_accel / curvature).
func _curves(from: int) -> void:
	for i in range(maxi(from, 2), path.size() - 2):
		var a := path[i - 2]
		var b := path[i]
		var c := path[i + 2]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var bc := Vector2(c.x - b.x, c.z - b.z)
		var chord := Vector2(c.x - a.x, c.z - a.z).length()
		if chord < 0.5:
			continue
		var k := 2.0 * sin(absf(ab.angle_to(bc))) / chord
		if k > 0.0005:
			vmax[i] = minf(vmax[i], sqrt(corner_accel / k))
