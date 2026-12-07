class_name RivalDriver
extends RefCounted
## Drives a CarController along a RaceRoute, the way the rivals race (and the player's car rolls to a stop
## after the finish line):
## - steering: pure pursuit of a point ahead on the route (farther ahead the faster it goes), in its own
##   lane, moving over to pass a slower car in the way;
## - speed: a profile of the route worked out from the car's grip (each corner's limit, and braking early
##   enough before it), times `pace` (the race sets it: the rival's skill and a little catch-up);
## - recovery: stuck, far off the road or upside down for a moment -> put back on the route.
## RaceSession calls drive() every physics step, after working out where the car is on the route.

var car: CarController
var route: RaceRoute
var pace: float = 1.0                 ## multiplies every speed target
var lane: float = 0.0                 ## metres to the right of the route line it likes to drive
var others: Array[CarController] = [] ## the other cars, to pass and not to push
var driving: bool = false             ## false: waits on the brake (grid, countdown)
var cooling_down: bool = false        ## past the finish: slows down along the route and stops
var respawns: int = 0
var last_respawn: String = ""         ## why and where it was last put back (for tests)
var target_speed: float = 0.0         ## m/s it aims for right now (for tests)
var last_input: Vector3 = Vector3.ZERO  ## throttle, brake, steer sent last step (for tests)

var look_ahead_min: float = 7.0       ## metres
var look_ahead_time: float = 0.42     ## seconds of travel
var steer_gain: float = 1.15
var corner_grip: float = 0.8          ## share of the tyres' grip used in corners
var brake_decel: float = 7.5          ## m/s² planned when braking for a corner
var reaction: float = 0.0             ## seconds before it moves at the start
var stuck_seconds: float = 2.5
var off_road_metres: float = 12.0     ## past the road's edge before it is put back
var pass_distance: float = 16.0
var brake_gain: float = 0.45          ## brake per m/s over the target speed
var brake_anticipation: float = 0.4   ## seconds ahead it reads the target speed
var follow_gap: float = 6.5           ## metres it keeps behind a car right in front (it never runs into it)
var follow_gain: float = 0.9          ## m/s more than the car in front for every metre over the gap
var cooldown_speed: float = 14.0      ## m/s it keeps for a moment after the finish

var _profile: PackedFloat32Array
var _lane_now: float = 0.0
var _stuck: float = 0.0
var _off: float = 0.0
var _flip: float = 0.0
var _go_timer: float = 0.0
var _cool: float = 0.0


func _init(p_car: CarController, p_route: RaceRoute, surface: String, top_speed: float, grip_share: float = 0.8) -> void:
	car = p_car
	route = p_route
	corner_grip = grip_share
	var mu := minf(car.front_grip, car.rear_grip) * float(car.surface_grip.get(surface, 1.0))
	_profile = route.speed_profile(mu * 9.81 * corner_grip, minf(brake_decel, mu * 9.81 * 0.7), top_speed)


func start(delay: float) -> void:
	driving = true
	reaction = delay
	_go_timer = 0.0


func cool_down() -> void:
	cooling_down = true
	_cool = 0.0


## One physics step. d: where the car is along the route (RaceSession works it out).
func drive(delta: float, d: float) -> void:
	if not driving:
		car.set_ai_input(0.0, 0.0, 0.0)
		return
	_go_timer += delta
	if _go_timer < reaction:
		car.set_ai_input(0.0, 0.0, 0.0)
		return
	var v := car.linear_velocity.length()
	var hw := route.half_width_at(d)
	# lane: its own, or beside the car in front if that one is slower
	var want := lane
	var block := _blocker(d, v)
	if not is_nan(block):
		want = block - 2.8 if block > _lane_now else block + 2.8
		if absf(want) > hw - 1.2:                  # no room on that side: the other side
			want = block + 2.8 if block <= _lane_now else block - 2.8
	_lane_now = move_toward(_lane_now, clampf(want, -(hw - 1.3), hw - 1.3), 1.6 * delta)
	# steering: pure pursuit
	var la := look_ahead_min + v * look_ahead_time
	var target := route.position_at(d + la) + route.right_at(d + la) * _lane_now
	var local := car.global_transform.affine_inverse() * target
	var dist := maxf(Vector2(local.x, local.z).length(), 1.0)
	var alpha := atan2(-local.x, -local.z)
	var wheel_angle := atan2(2.0 * car.wheelbase * sin(alpha), dist)
	var kmh := v * 3.6
	var max_angle := deg_to_rad(lerpf(car.max_steer_deg, car.high_speed_steer_deg, clampf(kmh / car.steer_falloff_kmh, 0.0, 1.0)))
	var steer := clampf(wheel_angle / max_angle * steer_gain, -1.0, 1.0)
	# speed
	var vt := route.profile_at(_profile, d + v * brake_anticipation) * pace
	var front := _car_in_front(v)
	if front.x < INF:                              # a car right in front: no faster than it, slower when close
		vt = minf(vt, maxf(front.y + (front.x - follow_gap) * follow_gain, 0.0))
	if cooling_down:
		_cool += delta
		vt = minf(vt, maxf(cooldown_speed - _cool * 2.5, 0.0))
		if not route.closed:                       # and stopped before the route runs out
			vt = minf(vt, sqrt(maxf(2.0 * 5.0 * (route.length - d - 12.0), 0.0)))
	var throttle := 0.0
	var brake := 0.0
	var err := vt - v
	if err > 0.0:
		throttle = clampf(0.3 + err * 0.35, 0.0, 1.0)
		if absf(steer) > 0.92:
			throttle = minf(throttle, 0.3)         # full lock: no more speed until the car points the right way
	elif err < -0.8:
		brake = clampf(-err * brake_gain, 0.0, 1.0)
	if v < 1.0:
		brake = 0.0                                # a brake at a standstill would select reverse
	if cooling_down and vt < 0.5:
		car.input_locked = true                    # stopped: hold it there
	target_speed = vt
	last_input = Vector3(throttle, brake, steer)
	car.set_ai_input(throttle, brake, steer)
	_recover(delta, d, v, hw, vt)


## The nearest car right in front (in its path, seen from the car): Vector2(gap in metres, its speed
## along this car's way), or INF if none.
func _car_in_front(v: float) -> Vector2:
	var best := Vector2(INF, 0.0)
	var inv := car.global_transform.affine_inverse()
	var reach := 12.0 + v * 1.2
	for o: CarController in others:
		if o == null or not is_instance_valid(o):
			continue
		var local := inv * o.global_position
		var gap := -local.z - 4.4                  # nose to tail, about
		if gap < -2.5 or gap > reach or absf(local.x) > 2.1:
			continue
		if gap < best.x:
			best = Vector2(maxf(gap, 0.0), o.linear_velocity.dot(-car.global_basis.z))
	return best


## Lateral offset of a slower car just ahead in its way (NAN if none).
func _blocker(d: float, v: float) -> float:
	var fwd := -car.global_basis.z
	for o: CarController in others:
		if o == null or not is_instance_valid(o):
			continue
		var rel := o.global_position - car.global_position
		var ahead := rel.dot(fwd)
		if ahead < 2.0 or ahead > pass_distance:
			continue
		var o_lane := route.offset_from(o.global_position, d + ahead)
		if absf(o_lane - _lane_now) > 2.4:
			continue
		if o.linear_velocity.length() < v + 1.5:
			return o_lane
	return NAN


func _recover(delta: float, d: float, v: float, hw: float, vt: float) -> void:
	# stuck: it wants to go and does not move (waiting behind a car does not count)
	_stuck = _stuck + delta if v < 2.0 and vt > 3.0 and not cooling_down else 0.0
	_off = _off + delta if absf(route.offset_from(car.global_position, d)) > hw + off_road_metres else 0.0
	_flip = _flip + delta if car.global_basis.y.y < 0.35 else 0.0
	if _stuck > stuck_seconds or _off > 2.0 or _flip > 1.2:
		last_respawn = "%s at d %.0f (%.0f, %.0f)" % ["stuck" if _stuck > stuck_seconds else ("off road" if _off > 2.0 else "flipped"), d, car.global_position.x, car.global_position.z]
		put_back(d)


## Back on the route a little behind where it was, in its lane, stopped.
func put_back(d: float) -> void:
	_stuck = 0.0
	_off = 0.0
	_flip = 0.0
	respawns += 1
	_lane_now = lane
	car.place(route.transform_at(d - 4.0, lane, 0.9))
