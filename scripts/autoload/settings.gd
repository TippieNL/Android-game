extends Node
## Persistent player settings (user://settings.cfg) and their application:
## audio bus volumes, graphics quality, render scale with adaptive resolution,
## frame-rate cap (battery saver), orientation, haptics and language.

signal changed

const PATH := "user://settings.cfg"
const RENDER_SCALE := [0.7, 0.85, 1.0]

var music_volume := 0.8
var sfx_volume := 0.9
var ambience_volume := 0.7
var quality := 1
var sensitivity := 1.0
var language := ""
var haptics := true
var hints_enabled := true
var battery_saver := false
var orientation := "landscape"   # landscape | auto | portrait
var adaptive_resolution := true

var _scale := 1.0
var _slow_time := 0.0
var _fast_time := 0.0
var in_game := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	quality = 1 if OS.has_feature("mobile") else 2
	load_settings()
	apply()


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	music_volume = float(cf.get_value("audio", "music", music_volume))
	sfx_volume = float(cf.get_value("audio", "sfx", sfx_volume))
	ambience_volume = float(cf.get_value("audio", "ambience", ambience_volume))
	quality = clampi(int(cf.get_value("graphics", "quality", quality)), 0, 2)
	battery_saver = bool(cf.get_value("graphics", "battery_saver", battery_saver))
	adaptive_resolution = bool(cf.get_value("graphics", "adaptive", adaptive_resolution))
	sensitivity = clampf(float(cf.get_value("controls", "sensitivity", sensitivity)), 0.5, 1.6)
	haptics = bool(cf.get_value("controls", "haptics", haptics))
	hints_enabled = bool(cf.get_value("game", "hints", hints_enabled))
	language = str(cf.get_value("game", "language", language))
	orientation = str(cf.get_value("display", "orientation", orientation))


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "music", music_volume)
	cf.set_value("audio", "sfx", sfx_volume)
	cf.set_value("audio", "ambience", ambience_volume)
	cf.set_value("graphics", "quality", quality)
	cf.set_value("graphics", "battery_saver", battery_saver)
	cf.set_value("graphics", "adaptive", adaptive_resolution)
	cf.set_value("controls", "sensitivity", sensitivity)
	cf.set_value("controls", "haptics", haptics)
	cf.set_value("game", "hints", hints_enabled)
	cf.set_value("game", "language", language)
	cf.set_value("display", "orientation", orientation)
	cf.save(PATH)


func set_value(key: String, value) -> void:
	set(key, value)
	apply()
	save_settings()
	changed.emit()


func apply() -> void:
	_set_bus("Music", music_volume)
	_set_bus("SFX", sfx_volume)
	_set_bus("Ambience", ambience_volume)
	Engine.max_fps = 30 if battery_saver else 60
	var vp := get_viewport()
	if vp:
		_scale = RENDER_SCALE[quality]
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = _scale
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][quality]
	if OS.has_feature("mobile"):
		match orientation:
			"portrait":
				DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_PORTRAIT)
			"auto":
				DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR)
			_:
				DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)


func _set_bus(bus: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(idx, linear <= 0.001)


## Adaptive resolution: drop the 3D render scale when the frame rate sags, restore it
## once the device keeps up again. UI is always drawn at native resolution.
func _process(delta: float) -> void:
	if not adaptive_resolution or not in_game:
		return
	var target := 30.0 if battery_saver else 60.0
	var fps := Engine.get_frames_per_second()
	var vp := get_viewport()
	if fps < target * 0.85:
		_slow_time += delta
		_fast_time = 0.0
	elif fps >= target * 0.97:
		_fast_time += delta
		_slow_time = 0.0
	if _slow_time > 2.5 and vp.scaling_3d_scale > 0.55:
		vp.scaling_3d_scale = maxf(0.55, vp.scaling_3d_scale - 0.1)
		_slow_time = 0.0
	elif _fast_time > 8.0 and vp.scaling_3d_scale < RENDER_SCALE[quality]:
		vp.scaling_3d_scale = minf(RENDER_SCALE[quality], vp.scaling_3d_scale + 0.05)
		_fast_time = 0.0
