class_name CarTuning
extends Resource
## Turns a catalogue car (CarCatalog: power, weight, top speed, drive, body type) into the
## physics values of a CarController: torque from the power, gearing that reaches the top speed
## near the redline, drag that stops the car there, grip by body type and rarity, brakes and
## springs scaled with the weight. Every number here can be tuned in the inspector (or in a
## .tres made from this resource).

@export_group("Grip")
@export var body_grip: Dictionary = {
	"race": 1.58, "super": 1.5, "sport": 1.42, "rally": 1.36, "hotrod": 1.24, "muscle": 1.26, "compact": 1.32,
	"sedan": 1.26, "classic": 1.2, "offroad": 1.22, "pickup": 1.16, "van": 1.12, "truck": 1.05, "cart": 1.15,
}
@export var rarity_grip_bonus: Dictionary = {
	"common": 0.0, "rare": 0.03, "epic": 0.06, "legendary": 0.09, "mythic": 0.12, "secret": 0.1,
}
@export_range(0.5, 1.2) var front_share: float = 0.95      ## front grip = grip * this
@export_range(0.8, 1.3) var rear_share: float = 1.02
## Bodies that keep more grip on dirt and grass.
@export var dirt_bodies: PackedStringArray = PackedStringArray(["offroad", "rally", "pickup", "truck"])
@export var dirt_surface_grip: Dictionary = {"asphalt": 0.96, "wet": 0.76, "dirt": 0.9, "grass": 0.76}

@export_group("Engine")
@export var redline_by_body: Dictionary = {
	"race": 8600.0, "super": 8000.0, "sport": 7800.0, "rally": 7600.0, "compact": 7000.0, "sedan": 6400.0,
	"muscle": 6200.0, "hotrod": 6000.0, "classic": 5800.0, "offroad": 5600.0, "pickup": 5400.0, "van": 5200.0,
	"truck": 4400.0, "cart": 4800.0,
}
@export_range(0.5, 1.0) var peak_power_rpm: float = 0.85      ## share of the redline where power peaks
@export_range(0.8, 1.0) var top_speed_rpm: float = 0.95       ## engine at this share of the redline at top speed
@export var drivetrain_efficiency: float = 0.85
## Below 1 the car gets to its top speed sooner (the redline in top gear still caps it there).
@export_range(0.3, 1.0) var drag_scale: float = 0.75
@export var six_speed_bodies: PackedStringArray = PackedStringArray(["race", "super", "sport", "rally", "muscle"])

@export_group("Chassis")
@export var brake_per_kg: float = 11.5            ## N of brake force per kg
@export var spring_per_kg: float = 23.7           ## N/m per wheel, per kg
@export var body_stiffness: Dictionary = {"race": 1.35, "super": 1.25, "sport": 1.15, "offroad": 0.75, "van": 0.9, "truck": 0.9, "pickup": 0.85, "classic": 0.9}
@export var body_rest_length: Dictionary = {"race": 0.24, "super": 0.26, "offroad": 0.4, "pickup": 0.36, "truck": 0.36, "van": 0.32, "rally": 0.33}
@export var body_downforce: Dictionary = {"race": 2.2, "super": 1.6, "sport": 1.0}
@export var tall_bodies: PackedStringArray = PackedStringArray(["van", "truck", "offroad", "pickup"])

static var _default: CarTuning


static func get_default() -> CarTuning:
	if _default == null:
		_default = CarTuning.new()
	return _default


static func base_grip(c: Dictionary) -> float:
	return get_default().grip_for(c)


func grip_for(c: Dictionary) -> float:
	return float(body_grip.get(c.get("body", "sedan"), 1.25)) + float(rarity_grip_bonus.get(c.get("rarity", "common"), 0.0))


## Sets up a car (before it enters the tree) as catalogue car c with the given skin.
func apply(car: CarController, c: Dictionary, skin_id: String = CarSkins.DEFAULT_SKIN) -> void:
	var body: String = c.get("body", "sedan")
	var mass: float = float(c.get("mass", 1300))
	var hp: float = float(c.get("hp", 150))
	var top_v: float = float(c.get("top_kmh", 200)) / 3.6
	var radius: float = float(c.get("wheel_radius", 0.32))
	var k_mass: float = mass / 1350.0

	car.model_scene = load(c["scene"]) as PackedScene
	car.car_mass = mass
	car.paint_color = Color(c.get("color", "#cccccc"))
	car.skin = CarSkins.shader_params(skin_id, car.paint_color)
	match c.get("drive", "RWD"):
		"AWD": car.drivetrain = CarController.Drivetrain.AWD
		"FWD": car.drivetrain = CarController.Drivetrain.FWD
		_: car.drivetrain = CarController.Drivetrain.RWD

	# engine and gearbox
	var redline: float = float(redline_by_body.get(body, 6500.0))
	car.redline_rpm = redline
	car.engine_family = EngineBank.family_for(c)
	car.shift_up_rpm = redline * 0.93
	car.shift_down_rpm = redline * 0.45
	car.drivetrain_efficiency = drivetrain_efficiency
	if body in six_speed_bodies:
		car.gear_ratios = PackedFloat32Array([3.3, 2.2, 1.62, 1.27, 1.03, 0.86])
	elif body == "cart":
		car.gear_ratios = PackedFloat32Array([3.0, 1.9, 1.3, 1.0])
	else:
		car.gear_ratios = PackedFloat32Array([3.3, 2.1, 1.45, 1.1, 0.88])
	var power: float = hp * 745.7
	var w_peak: float = peak_power_rpm * redline * TAU / 60.0
	car.max_torque = power / (0.94 * w_peak)
	var w_top: float = top_speed_rpm * redline * TAU / 60.0
	var top_ratio: float = car.gear_ratios[car.gear_ratios.size() - 1]
	car.final_drive = w_top * radius / (top_v * top_ratio)
	# drag: what is left of the power at top speed (engine at top_speed_rpm) holds the car there
	var p_top: float = car.max_torque * 0.86 * w_top * drivetrain_efficiency
	car.drag_coefficient = maxf((p_top - car.rolling_resistance * top_v) / pow(top_v, 3.0), 0.05) * drag_scale
	car.engine_braking = 900.0 * k_mass

	# tires, brakes, suspension
	var g: float = grip_for(c)
	car.front_grip = g * front_share
	car.rear_grip = g * rear_share
	if body in dirt_bodies:
		car.surface_grip = dirt_surface_grip.duplicate()
	car.brake_force = brake_per_kg * mass
	car.handbrake_force = 4500.0 * k_mass
	var stiff: float = float(body_stiffness.get(body, 1.0))
	car.spring_stiffness = spring_per_kg * mass * stiff
	var damp: float = sqrt(stiff) * k_mass
	car.damping_bump = 3600.0 * damp
	car.damping_rebound = 4400.0 * damp
	car.anti_roll = 9000.0 * k_mass * stiff
	car.rest_length = float(body_rest_length.get(body, 0.3))
	car.downforce = float(body_downforce.get(body, 0.6))
	if body in tall_bodies:
		car.center_of_mass_offset = Vector3(0.0, -0.18, 0.05)
		car.max_steer_deg = 33.0
