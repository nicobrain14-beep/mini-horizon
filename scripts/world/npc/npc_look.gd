class_name NpcLook
extends RefCounted
## What a person looks like: one of the scanned people in assets/models/characters/people (Sketchfab, CC BY,
## credits in CREDITS.md), each with their own face, clothes and textures. tools/people/build_people.py gave
## them the skeleton of the animation clips (same bone names and axes), so all ~300 clips play on every one;
## Skeleton3D.motion_scale moves the hips as far as that person's legs are long.

const DIR := "res://assets/models/characters/people/"
## Men and women mixed, so people next to each other in the pool look different.
const PEOPLE: Array[String] = ["eric", "sophia", "man_tshirt_cargo", "carla", "nathan", "ariadna", "man_bald_jacket", "claudia",
		"manuel", "valery", "man_polo_shorts"]
## Hip height of the skeleton the clips were made on (their hip moves are that tall).
const CLIP_HIP := 0.9167


static func count() -> int:
	return PEOPLE.size()


## A new body: person `index` (wraps around), with its own copies of the materials (the fade-in changes them).
static func make_body(index: int) -> Node3D:
	var name := PEOPLE[posmod(index, PEOPLE.size())]
	var body: Node3D = (load(DIR + name + "/" + name + ".gltf") as PackedScene).instantiate()
	for old in body.find_children("*", "AnimationPlayer", true, false):
		old.queue_free()                                   # the people share one animation library instead
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as BaseMaterial3D
			if m != null:
				mi.set_surface_override_material(s, m.duplicate() as BaseMaterial3D)
	var sk: Skeleton3D = body.find_children("*", "Skeleton3D", true, false)[0]
	sk.motion_scale = sk.get_bone_global_rest(sk.find_bone("pelvis")).origin.y / CLIP_HIP
	return body
