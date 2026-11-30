class_name NpcRagdoll
extends RefCounted
## Rag-doll physics for a person who gets hit: capsules on the main bones (hips, back, chest, head, arms,
## legs) joined by limited joints, built only at the moment of the hit and removed when the person gets up
## (so standing people cost nothing). The bodies take the car's speed, fly, tumble and come to rest on the
## ground, roads and walls.

## bone -> [child bone that sets its length (or "" for a fixed length), radius, mass]
const BONES: Dictionary = {
	"pelvis": ["spine_02", 0.14, 11.0], "spine_02": ["spine_03", 0.13, 9.0], "spine_03": ["neck_01", 0.15, 11.0],
	"Head": ["", 0.11, 5.0],
	"upperarm_l": ["lowerarm_l", 0.055, 2.4], "lowerarm_l": ["hand_l", 0.045, 1.6],
	"upperarm_r": ["lowerarm_r", 0.055, 2.4], "lowerarm_r": ["hand_r", 0.045, 1.6],
	"thigh_l": ["calf_l", 0.075, 8.0], "calf_l": ["foot_l", 0.055, 4.0],
	"thigh_r": ["calf_r", 0.075, 8.0], "calf_r": ["foot_r", 0.055, 4.0],
}
const LAYER: int = 1 << 3                      # people's bodies: layer 4
const MASK: int = 1                            # they land on the world and hit the car


## Builds the rag-doll on `skeleton` and starts it, every part moving at `velocity` (plus some spin).
static func start(skeleton: Skeleton3D, velocity: Vector3, rng: RandomNumberGenerator) -> PhysicalBoneSimulator3D:
	var sim := PhysicalBoneSimulator3D.new()
	sim.name = "Ragdoll"
	skeleton.add_child(sim)
	for bone_name: String in BONES:
		var b := skeleton.find_bone(bone_name)
		if b < 0:
			continue
		var spec: Array = BONES[bone_name]
		var child := skeleton.find_bone(spec[0]) if spec[0] != "" else -1
		var d: Vector3 = skeleton.get_bone_rest(child).origin if child >= 0 else Vector3(0, 0.22, 0)
		var length := maxf(d.length(), 0.08)
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + bone_name
		pb.set("bone_name", bone_name)
		pb.mass = spec[2]
		pb.friction = 0.8
		pb.linear_damp = 0.1
		pb.angular_damp = 1.5
		pb.collision_layer = LAYER
		pb.collision_mask = MASK | LAYER
		var align := Basis(Quaternion(Vector3.UP, d.normalized())) if d.length() > 0.001 else Basis()
		pb.body_offset = Transform3D(align, d * 0.5)
		pb.joint_offset = Transform3D(Basis(), Vector3(0, -length * 0.5, 0))   # the joint sits at the start of the bone
		pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE if not bone_name.begins_with("lowerarm") and not bone_name.begins_with("calf") else PhysicalBone3D.JOINT_TYPE_HINGE
		if pb.joint_type == PhysicalBone3D.JOINT_TYPE_CONE:
			pb.set("joint_constraints/swing_span", 50.0 if bone_name.begins_with("spine") or bone_name == "Head" else 75.0)
			pb.set("joint_constraints/twist_span", 25.0)
		else:
			pb.set("joint_constraints/angular_limit_enabled", true)
			pb.set("joint_constraints/angular_limit_upper", 140.0)
			pb.set("joint_constraints/angular_limit_lower", 0.0)
		var shape := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = spec[1]
		cap.height = maxf(length + spec[1], spec[1] * 2.0 + 0.01)
		shape.shape = cap
		pb.add_child(shape)
		sim.add_child(pb)
	sim.physical_bones_start_simulation()
	for pb: PhysicalBone3D in sim.get_children():
		pb.linear_velocity = velocity * rng.randf_range(0.75, 1.0) + Vector3(0, rng.randf_range(1.5, 3.5), 0)
		pb.angular_velocity = Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6))
	return sim


static func stop(sim: PhysicalBoneSimulator3D) -> void:
	if sim == null or not is_instance_valid(sim):
		return
	sim.physical_bones_stop_simulation()
	sim.queue_free()
