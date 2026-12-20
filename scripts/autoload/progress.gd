extends Node
## Local save game (user://save.json): level completion, memory fragments, hidden
## glyphs, discoveries, lifetime stats and a mid-level snapshot for "Continue".
## Writes are atomic (temp file + rename) so a killed app never corrupts the save.

signal discovered(key: String)

const PATH := "user://save.json"
const VERSION := 1
const INDEX_PATH := "res://data/levels/index.json"

const DISCOVERIES := [
	"first_light", "world_1", "world_2", "world_3", "finale",
	"all_fragments", "all_glyphs", "listener", "wanderer", "unguided",
	"inverted", "afterimage",
]

var data: Dictionary = {}
var worlds: Array = []      # [{key, levels:[ids]}]
var order: Array[String] = []


func _ready() -> void:
	_load_index()
	load_game()


func _load_index() -> void:
	var f := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		worlds = d.get("worlds", [])
	order.clear()
	for w in worlds:
		for l in w["levels"]:
			order.append(str(l))


func _fresh() -> Dictionary:
	return {"version": VERSION, "levels": {}, "discoveries": {}, "stats": {"steps": 0, "wall_steps": 0, "nera_taps": 0},
		"snapshot": {}, "last_level": "", "started": false}


func load_game() -> void:
	data = _fresh()
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary and int(d.get("version", 0)) == VERSION:
		for k in data:
			if d.has(k):
				data[k] = d[k]


func save_game() -> void:
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save")
		return
	f.store_string(JSON.stringify(data))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(PATH))


func reset() -> void:
	data = _fresh()
	save_game()


func level_path(id: String) -> String:
	return "res://data/levels/%s.json" % id


func level_info(id: String) -> Dictionary:
	return data["levels"].get(id, {})


func is_done(id: String) -> bool:
	return bool(level_info(id).get("done", false))


func is_unlocked(id: String) -> bool:
	var i := order.find(id)
	if i <= 0:
		return true
	return is_done(order[i - 1]) or is_done(id)


func next_level(id: String) -> String:
	var i := order.find(id)
	if i < 0 or i + 1 >= order.size():
		return ""
	return order[i + 1]


func world_of(id: String) -> int:
	for wi in worlds.size():
		if worlds[wi]["levels"].has(id):
			return wi + 1
	return 1


func has_continue() -> bool:
	return bool(data.get("started", false)) and (not data["snapshot"].is_empty() or continue_level() != "")


func continue_level() -> String:
	var snap: Dictionary = data.get("snapshot", {})
	if not snap.is_empty():
		return str(snap.get("level", ""))
	for id in order:
		if not is_done(id):
			return id
	return str(data.get("last_level", order[0] if not order.is_empty() else ""))


func start_new_game() -> void:
	var keep_disc: Dictionary = data.get("discoveries", {})
	data = _fresh()
	data["discoveries"] = keep_disc
	data["started"] = true
	save_game()


func save_snapshot(snap: Dictionary) -> void:
	data["snapshot"] = snap
	data["last_level"] = snap.get("level", data.get("last_level", ""))
	data["started"] = true
	save_game()


func clear_snapshot() -> void:
	data["snapshot"] = {}


func get_snapshot(level_id: String) -> Dictionary:
	var s: Dictionary = data.get("snapshot", {})
	return s if s.get("level", "") == level_id else {}


func total_counts() -> Dictionary:
	var out := {"fragments": 0, "fragments_total": 0, "glyphs": 0, "glyphs_total": 0, "done": 0}
	for id in order:
		var info := level_info(id)
		out["fragments"] += info.get("fragments", []).size()
		out["glyphs"] += 1 if info.get("glyph", false) else 0
		out["done"] += 1 if info.get("done", false) else 0
		var tot: Dictionary = _level_totals(id)
		out["fragments_total"] += tot["fragments"]
		out["glyphs_total"] += tot["glyphs"]
	return out


var _totals_cache := {}

func _level_totals(id: String) -> Dictionary:
	if _totals_cache.has(id):
		return _totals_cache[id]
	var t := {"fragments": 0, "glyphs": 0}
	var f := FileAccess.open(level_path(id), FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			for it in d.get("items", []):
				if str(it.get("type", "fragment")) == "fragment":
					t["fragments"] += 1
				else:
					t["glyphs"] += 1
	_totals_cache[id] = t
	return t


## Record a finished level. `collected` holds item ids gathered this run.
func complete_level(id: String, stats: Dictionary, collected: Array, item_types: Dictionary) -> Array:
	var info: Dictionary = data["levels"].get(id, {})
	info["done"] = true
	var frags: Array = info.get("fragments", [])
	for c in collected:
		if item_types.get(c, "") == "fragment" and not frags.has(c):
			frags.append(c)
		elif item_types.get(c, "") == "glyph":
			info["glyph"] = true
	info["fragments"] = frags
	var t := float(stats.get("time", 0.0))
	info["best_time"] = minf(float(info.get("best_time", t)), t)
	info["hints"] = mini(int(info.get("hints", 99)), int(stats.get("hints", 0)))
	data["levels"][id] = info
	data["snapshot"] = {}
	data["last_level"] = id
	var st: Dictionary = data["stats"]
	st["steps"] = int(st.get("steps", 0)) + int(stats.get("steps", 0))
	st["wall_steps"] = int(st.get("wall_steps", 0)) + int(stats.get("wall_steps", 0))
	var new_disc := _check_discoveries(id, stats)
	save_game()
	return new_disc


func discover(key: String) -> bool:
	if data["discoveries"].has(key):
		return false
	data["discoveries"][key] = Time.get_unix_time_from_system()
	discovered.emit(key)
	return true


func has_discovery(key: String) -> bool:
	return data["discoveries"].has(key)


func _world_done(w: int) -> bool:
	if w - 1 >= worlds.size():
		return false
	for l in worlds[w - 1]["levels"]:
		if not is_done(str(l)):
			return false
	return true


func _check_discoveries(id: String, stats: Dictionary) -> Array:
	var got := []
	var check := func(key: String, cond: bool):
		if cond and discover(key):
			got.append(key)
	check.call("first_light", true)
	for w in range(1, 5):
		check.call("world_%d" % w if w < 4 else "finale", _world_done(w))
	var tc := total_counts()
	check.call("all_fragments", tc["fragments_total"] > 0 and tc["fragments"] >= tc["fragments_total"])
	check.call("all_glyphs", tc["glyphs_total"] > 0 and tc["glyphs"] >= tc["glyphs_total"])
	check.call("listener", int(stats.get("taps_nera", 0)) >= 7)
	check.call("wanderer", int(data["stats"].get("steps", 0)) >= 1000)
	check.call("inverted", int(data["stats"].get("wall_steps", 0)) >= 40)
	check.call("afterimage", bool(stats.get("echo_cross", false)))
	var w := world_of(id)
	var unguided := _world_done(w)
	if unguided:
		for l in worlds[w - 1]["levels"]:
			if int(level_info(str(l)).get("hints", 99)) > 0:
				unguided = false
	check.call("unguided", unguided)
	return got
