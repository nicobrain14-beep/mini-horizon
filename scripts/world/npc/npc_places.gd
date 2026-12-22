class_name NpcPlaces
extends RefCounted
## Places in the streets where people stay: the seats of benches, café tables and bus stops, behind and in front
## of food carts, at the public phones. Read from the street things of the town (area_a.json props), so wherever
## there is a bench there can be somebody on it. NpcManager puts people in them and takes them away.

## By kind of thing: who can be there, in the thing's own space (its front is +Z): [x, z, yaw, what they do, chance].
## A seated person's hips are 0.33 m behind their origin, at the height of a 45 cm seat.
const SEATED: Array[String] = ["Sitting_Idle", "Sitting_Idle", "Sitting_Talking"]
const SELLING: Array[String] = ["Interact", "Idle_Talking", "Idle", "PickUp_Table", "Yes"]
const BUYING: Array[String] = ["Consume", "Idle", "Idle_Talking", "Consume", "Idle_FoldArms"]
const WAITING: Array[String] = ["Idle", "Idle_FoldArms", "Idle_TalkingPhone", "Idle"]
const TALKING: Array[String] = ["Idle_Talking", "Idle", "Idle_Talking", "Idle_FoldArms", "Yes"]
const CALLING: Array[String] = ["Idle_TalkingPhone"]
const SEATS: Dictionary = {
	"prop_bench": [[-0.38, 0.4, 0.0, SEATED, 0.8], [0.38, 0.4, 0.0, SEATED, 0.65]],
	"prop_cafe": [[0.0, -0.25, 0.0, SEATED, 0.85], [0.0, 0.25, PI, SEATED, 0.75]],
	"prop_busstop": [[-1.2, 0.9, 0.0, SEATED, 0.8], [0.2, 0.9, 0.0, SEATED, 0.8], [2.5, 1.35, 0.0, WAITING, 0.9], [-2.4, 1.6, 0.2, WAITING, 0.7]],
	"prop_phone": [[0.0, 0.62, PI, CALLING, 0.35]],
}
## The three food carts are built differently (file name -> the same list).
const CARTS: Dictionary = {
	"new_york_hot_dog_cart_d36390": [[-1.1, 0.0, PI * 0.5, SELLING, 1.0], [1.25, 0.3, -PI * 0.5, BUYING, 0.8], [1.6, -0.55, -1.4, BUYING, 0.55]],
	"low_poly_african_market_cartfruit_36fd56": [[-1.4, 0.2, PI * 0.5, SELLING, 1.0], [1.45, 0.0, -PI * 0.5, BUYING, 0.8], [1.6, 0.95, -1.8, BUYING, 0.5]],
	"new_hot_dog_cart_f5afcc": [[0.1, -1.2, 0.0, SELLING, 1.0], [0.0, 1.25, PI, BUYING, 0.8], [0.85, 1.45, 3.3, BUYING, 0.55]],
}
const CELL := 50.0

var pos := PackedVector3Array()
var yaw := PackedFloat32Array()
var clips: Array = []                             # Array[Array] of clip names
var thing := PackedInt32Array()                   # places at the same bench or cart share this number
var loose: Dictionary = {}                        # places whose height is only known roughly: NpcManager looks for the ground
var taken := PackedByteArray()                    # 1: somebody is there; 2: the bench or cart was knocked over
var _cells: Dictionary = {}                       # Vector2i -> PackedInt32Array
var _knocked: Array[int] = []


## models, props: as in area_a.json. rng picks which places are used at all (the `chance`).
func setup(models: Array, props: Array, rng: RandomNumberGenerator) -> void:
	for pi in props.size():
		var e: Array = props[pi]
		var m: Dictionary = models[int(e[0])]
		var kit := String(m["kit"])
		var list: Array = SEATS.get(kit, []) if kit != "prop_vendor" else CARTS.get(String(m["path"]).get_file().get_basename(), [])
		if list.is_empty():
			continue
		var b := Basis(Vector3.UP, float(e[4]))
		for q: Array in list:
			if rng.randf() < float(q[4]):
				add(Vector3(float(e[1]), float(e[2]), float(e[3])) + b * Vector3(float(q[0]), 0.0, float(q[1])), float(e[4]) + float(q[2]), q[3], pi)


## Groups of friends talking in the squares (`meeting` in area_a.json: x, y, z, yaw).
func add_meeting(spots: Array) -> void:
	var group := -1
	for e: Array in spots:
		var p := Vector3(float(e[0]), float(e[1]), float(e[2]))
		if pos.is_empty() or pos[pos.size() - 1].distance_to(p) > 2.0:
			group -= 1
		loose[pos.size()] = true
		add(p, float(e[3]), TALKING, group)


## The other free places of the same group of friends (none for benches and carts).
func friends_of(k: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if thing[k] < -1:
		for i in range(maxi(k - 4, 0), mini(k + 5, pos.size())):
			if i != k and thing[i] == thing[k] and taken[i] == 0:
				out.append(i)
	return out


func add(p: Vector3, turned: float, what: Array, of_thing: int = -1) -> void:
	var i := pos.size()
	pos.append(p)
	yaw.append(turned)
	clips.append(what)
	thing.append(of_thing)
	taken.append(0)
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if not _cells.has(c):
		_cells[c] = PackedInt32Array()
	var list: PackedInt32Array = _cells[c]
	list.append(i)
	_cells[c] = list


## Free places between r0 and r1 metres from p.
func free_near(p: Vector3, r0: float, r1: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := int(ceil(r1 / CELL))
	var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			for k: int in _cells.get(c + Vector2i(i, j), PackedInt32Array()):
				if taken[k] == 0:
					var d := pos[k].distance_squared_to(p)
					if d > r0 * r0 and d < r1 * r1:
						out.append(k)
	return out


## A bench or a cart was knocked over at `where`: nobody uses it until the player is far away.
func knock(where: Vector3) -> void:
	for k: int in _cells.get(Vector2i(floori(where.x / CELL), floori(where.z / CELL)), PackedInt32Array()):
		if pos[k].distance_squared_to(where) < 9.0 and taken[k] != 2:
			taken[k] = 2
			_knocked.append(k)


## Things knocked over are back in place far from the player (StreetProps), and so are their seats.
func restore_far(p: Vector3, distance: float) -> void:
	for i in range(_knocked.size() - 1, -1, -1):
		if pos[_knocked[i]].distance_to(p) > distance:
			taken[_knocked[i]] = 0
			_knocked.remove_at(i)
