extends Node
## Sound for the whole game (Autoload): the mixer buses with the volumes from Ajustes, short sounds by
## name (2D or somewhere in the world) and the radio. Files: tools/audio/build_sounds.py and
## tools/audio/build_engines.py. Everything loads on first use and stays loaded.

signal track_changed(title: String, artist: String)        ## empty title: the radio is off

const SFX: String = "res://assets/audio/sfx/"
const AMBIENCE: String = "res://assets/audio/ambience/"
const MUSIC: String = "res://assets/audio/music/"
const BUSES: PackedStringArray = ["Motor", "Efectos", "Ambiente", "Musica", "Interfaz"]
## Short sounds with several takes: one is picked at random.
const VARIANTS: Dictionary = {"crash": 3, "scrape_hit": 4, "metal_fall": 3, "wood_break": 2, "soft_hit": 2, "firework": 6}
const TRACKS: Array[Dictionary] = [
	{"file": "hot_roadway", "title": "Hot Roadway", "artist": "MintoDog"},
	{"file": "funky_house", "title": "Funky House", "artist": "Of Far Different Nature"},
	{"file": "a_flawless_getaway", "title": "A Flawless Getaway", "artist": "vitalezzz"},
	{"file": "funked_up", "title": "Funked Up", "artist": "Joth"},
	{"file": "gravity_turn_calm", "title": "Gravity Turn (Calm)", "artist": "vitalezzz"},
	{"file": "fever_stadium", "title": "Fever Stadium", "artist": "MintoDog"},
	{"file": "gravity_turn", "title": "Gravity Turn", "artist": "vitalezzz"},
]

@export_group("Volume (dB at 100 %)")
@export var bus_trim_db: Dictionary = {"Motor": -3.0, "Efectos": 0.0, "Ambiente": -2.0, "Musica": -7.0, "Interfaz": -2.0}
@export var default_volume: Dictionary = {"Master": 0.9, "Motor": 0.8, "Efectos": 0.8, "Ambiente": 0.8, "Musica": 0.55, "Interfaz": 0.8}
@export_group("Voices")
@export var voices_3d: int = 14
@export var voices_2d: int = 6

var _cache: Dictionary = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _next_3d: int = 0
var _next_2d: int = 0
var _radio: AudioStreamPlayer
var _track: int = -1
## How loud the festival's stage is where the car is (0..1): the radio makes room for it.
var stage: float = 0.0
var _duck: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b: String in BUSES:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")
	var limit := AudioEffectHardLimiter.new()               # many sounds at once never clip
	limit.ceiling_db = -0.5
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, limit)
	for i in voices_3d:
		var p := AudioStreamPlayer3D.new()
		p.bus = &"Efectos"
		p.unit_size = 9.0
		p.max_distance = 220.0
		add_child(p)
		_pool_3d.append(p)
	for i in voices_2d:
		var p := AudioStreamPlayer.new()
		p.bus = &"Efectos"
		add_child(p)
		_pool_2d.append(p)
	_radio = AudioStreamPlayer.new()
	_radio.bus = &"Musica"
	_radio.finished.connect(next_track)
	add_child(_radio)
	apply_volumes()


# ---------------------------------------------------------------- volumes
func volume(bus: String) -> float:
	return clampf(float(SaveManager.setting("vol_" + bus, default_volume.get(bus, 0.8))), 0.0, 1.0)


func set_volume(bus: String, value: float) -> void:
	SaveManager.set_setting("vol_" + bus, clampf(value, 0.0, 1.0))
	apply_volumes()


func apply_volumes() -> void:
	for b: String in ["Master"] + Array(BUSES):
		var i := AudioServer.get_bus_index(b)
		var v := volume(b)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v * v, 0.00001)) + float(bus_trim_db.get(b, 0.0)))
		AudioServer.set_bus_mute(i, v < 0.01)


# ---------------------------------------------------------------- sounds
## A sound of the game by name ("crash", "wood_break"...). With several takes, one at random.
func stream(name: String, dir: String = SFX) -> AudioStream:
	var file := name
	if VARIANTS.has(name):
		file = "%s_%d" % [name, randi() % int(VARIANTS[name])]
	var path := dir + file + ".ogg"
	if not _cache.has(path):
		_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _cache[path]


## The same, repeating for ever (its own copy, so a one-shot of the file is not changed).
func loop(name: String, dir: String = SFX) -> AudioStream:
	var key := "loop:" + dir + name
	if not _cache.has(key):
		var s := stream(name, dir)
		if s:
			s = s.duplicate()
			if s is AudioStreamOggVorbis:
				(s as AudioStreamOggVorbis).loop = true
		_cache[key] = s
	return _cache[key]


func play_at(name: String, where: Vector3, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var s := stream(name)
	if s == null:
		return
	var p := _pool_3d[_next_3d]
	_next_3d = (_next_3d + 1) % _pool_3d.size()
	p.stream = s
	p.global_position = where
	p.volume_db = volume_db
	p.pitch_scale = pitch * randf_range(0.95, 1.05)
	p.play()


func play(name: String, volume_db: float = 0.0, pitch: float = 1.0, bus: StringName = &"Efectos") -> void:
	var s := stream(name)
	if s == null:
		return
	var p := _pool_2d[_next_2d]
	_next_2d = (_next_2d + 1) % _pool_2d.size()
	p.stream = s
	p.bus = bus
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


# ---------------------------------------------------------------- radio
func radio_on() -> bool:
	return _radio.playing or _radio.stream_paused


## Starts the radio where it was left (or at a random song), unless the player turned it off.
func start_radio() -> void:
	if not bool(SaveManager.setting("radio", true)) or _radio.playing:
		return
	if _track < 0:
		_track = randi() % TRACKS.size() - 1
	next_track()


func next_track() -> void:
	_track = (_track + 1) % TRACKS.size()
	var t := TRACKS[_track]
	var s := stream(t["file"], MUSIC)
	if s == null:
		return
	_radio.stream = s
	_radio.play()
	track_changed.emit(t["title"], t["artist"])


## The radio button: on and to the next song; after the last one it turns off.
func radio_button() -> void:
	if not _radio.playing:
		SaveManager.set_setting("radio", true)
		next_track()
	else:
		next_track()


func stop_radio(remember: bool = true) -> void:
	_radio.stop()
	if remember:
		SaveManager.set_setting("radio", false)
	track_changed.emit("", "")


func toggle_radio() -> void:
	if _radio.playing:
		stop_radio()
	else:
		radio_button()


## Turns the music down while someone talks (seconds).
func duck(seconds: float) -> void:
	_duck = maxf(_duck, seconds)


func _process(delta: float) -> void:
	_duck = maxf(_duck - delta, 0.0)
	var want := minf(-9.0 if _duck > 0.0 else 0.0, -50.0 * stage)
	_radio.volume_db = move_toward(_radio.volume_db, want, delta * 24.0)
