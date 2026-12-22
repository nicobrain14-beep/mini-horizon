class_name MenuSounds
extends Node
## Small menu sounds made in code (no files): a tick for each card passing in the spin, a
## click for buttons and a rising chord for the reveal (brighter for rarer cars).

@export var volume_db: float = -10.0

var _tick: AudioStreamPlayer
var _click: AudioStreamPlayer
var _reveal: AudioStreamPlayer
const RATE: int = 22050


func _ready() -> void:
	_tick = _player(_tone([2400.0], 0.025, 0.9))
	_click = _player(_tone([900.0, 1350.0], 0.05, 0.5))
	_reveal = _player(_tone([523.25, 659.25, 783.99], 0.9, 0.35))


func tick() -> void:
	_tick.pitch_scale = randf_range(0.95, 1.05)
	_tick.play()


func click() -> void:
	_click.play()


## level 0 (common) .. 4 (mythic): the chord goes up.
func reveal(level: int) -> void:
	_reveal.pitch_scale = pow(2.0, float(level) * 2.0 / 12.0)
	_reveal.play()


func _player(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	p.bus = &"Interfaz"
	add_child(p)
	return p


## A short sound: the frequencies together, with a quick attack and an exponential decay.
static func _tone(freqs: Array, seconds: float, amp: float) -> AudioStreamWAV:
	var n: int = int(seconds * RATE)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i: int in n:
		var t: float = float(i) / RATE
		var env: float = minf(t / 0.004, 1.0) * exp(-t * 5.0 / seconds)
		var v: float = 0.0
		for f: float in freqs:
			v += sin(TAU * f * t)
		v = v / freqs.size() * env * amp
		bytes.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w
