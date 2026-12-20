extends Node
## Audio service: Music / SFX / Ambience buses, a voice pool for one-shots with pitch
## variation, cross-faded music and ambience loops per world, and ducking.
## All audio files are generated offline by tools/audio/generate_audio.py.

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"

## name -> number of variants (name.ogg, name_2.ogg, ...)
const SFX := {
	"step": 4, "tap": 1, "deny": 1, "grab": 1, "tick": 1, "snap": 1, "thunk": 1,
	"rumble": 1, "living": 1, "plate": 1, "bell": 1, "reveal": 1, "fragment": 1,
	"glyph": 1, "gravity": 1, "gravity_move": 1, "echo_record": 1, "echo_fade": 1,
	"fall": 1, "appear": 1, "complete": 1, "hint": 1, "camera": 1, "ui": 1,
	"ui_back": 1, "note": 1, "discovery": 1,
}

var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _music: Array[AudioStreamPlayer] = []
var _music_idx := 0
var _music_key := ""
var _amb: AudioStreamPlayer
var _amb_key := ""
var _duck_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	for i in 10:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)
	_amb = AudioStreamPlayer.new()
	_amb.bus = "Ambience"
	add_child(_amb)
	for key in SFX:
		var arr: Array[AudioStream] = []
		for v in int(SFX[key]):
			var path: String = SFX_DIR + str(key) + ("" if v == 0 else "_%d" % (v + 1)) + ".ogg"
			if ResourceLoader.exists(path):
				arr.append(load(path))
		_streams[key] = arr
	Settings.apply()


func play(sfx_name: String, pitch_var := 0.0, volume_db := 0.0, pitch := 1.0) -> void:
	var arr: Array = _streams.get(sfx_name, [])
	if arr.is_empty():
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = arr[randi() % arr.size()]
	p.volume_db = volume_db
	p.pitch_scale = pitch * (1.0 + randf_range(-pitch_var, pitch_var))
	p.play()


## NERA hums a pentatonic note when tapped; seven taps form a little phrase.
func play_note(i: int) -> void:
	var scale := [0, 2, 4, 7, 9, 12, 14, 16, 19, 21]
	var phrase := [0, 4, 7, 9, 7, 12, 14]
	var semis: int = phrase[(i - 1) % phrase.size()] if i > 0 else scale[0]
	play("note", 0.0, -4.0, pow(2.0, semis / 12.0))


func music(key: String, fade := 2.5) -> void:
	if key == _music_key:
		return
	_music_key = key
	var path := MUSIC_DIR + key + ".ogg"
	var old := _music[_music_idx]
	_music_idx = 1 - _music_idx
	var nxt := _music[_music_idx]
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(old, "volume_db", -60.0, fade)
	if ResourceLoader.exists(path):
		var s: AudioStream = load(path)
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		nxt.stream = s
		nxt.volume_db = -60.0
		nxt.play()
		tw.tween_property(nxt, "volume_db", 0.0, fade).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_callback(old.stop)


func ambience(key: String) -> void:
	if key == _amb_key:
		return
	_amb_key = key
	var path := MUSIC_DIR + "amb_" + key + ".ogg"
	if not ResourceLoader.exists(path):
		_amb.stop()
		return
	var s: AudioStream = load(path)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	_amb.stream = s
	_amb.volume_db = -40.0
	_amb.play()
	create_tween().tween_property(_amb, "volume_db", -6.0, 3.0)


## Temporarily lower the music (completion stingers, discoveries).
func duck(db := -10.0, hold := 2.0) -> void:
	var m := _music[_music_idx]
	if _duck_tween:
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_property(m, "volume_db", db, 0.3)
	_duck_tween.tween_interval(hold)
	_duck_tween.tween_property(m, "volume_db", 0.0, 2.0)


func set_paused_mix(paused: bool) -> void:
	var m := _music[_music_idx]
	create_tween().tween_property(m, "volume_db", -9.0 if paused else 0.0, 0.4)
