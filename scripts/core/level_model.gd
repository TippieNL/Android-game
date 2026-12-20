class_name LevelModel
extends RefCounted
## Data model of one handcrafted level, parsed from data/levels/*.json.
##
## Pure logic, no scene tree: the same code drives the game, the hint system and the
## automated solver used by the test-suite to prove every level is solvable.

enum GroupType { STATIC, ROTATOR, SLIDER }
enum BlockKind { CUBE, STAIR }

const STATIC_ID := "static"
const ECHO_SUFFIX := "~echo"


class BlockDef:
	var cell: Vector3i
	var kind: int = BlockKind.CUBE
	var dir: Vector3i = Vector3i(1, 0, 0)   # stair: ascending direction (local)
	var up: Vector3i = Vector3i(0, 1, 0)    # stair: up (local)
	var mat: String = "stone"
	var walk: bool = true
	var faces: Array[Vector3i] = [Vector3i(0, 1, 0)]
	var memory: int = 0
	var requires: String = ""
	var until: String = ""
	var inset: bool = true                 # draw walkable tile inlay


class GroupDef:
	var id: String
	var type: int = GroupType.STATIC
	var axis: int = 1                       # rotator axis 0/1/2
	var slide: Vector3i = Vector3i(0, 1, 0) # slider direction
	var pivot2: Vector3i = Vector3i.ZERO    # doubled pivot (rotators)
	var stops: Array[int] = [0]
	var initial: int = 0
	var control: String = "none"            # drag | none | locked
	var blocks: Array[BlockDef] = []
	var raw: Dictionary = {}
	var echo: bool = false
	var wraps: bool = false                 # rotator with all 4 quarter stops

	func cell_at(local: Vector3i, stop: int) -> Vector3i:
		var v: int = stops[clampi(stop, 0, stops.size() - 1)]
		match type:
			GroupType.ROTATOR:
				var rel := local * 2 - pivot2
				var r := pivot2 + Iso.rot_q(rel, axis, v)
				@warning_ignore("integer_division")
				return Vector3i(r.x / 2, r.y / 2, r.z / 2)
			GroupType.SLIDER:
				return local + slide * v
		return local

	func dir_at(local_dir: Vector3i, stop: int) -> Vector3i:
		if type == GroupType.ROTATOR:
			return Iso.rot_q(local_dir, axis, stops[clampi(stop, 0, stops.size() - 1)])
		return local_dir

	## Continuous transform for a mechanism value (quarter turns or slide offset).
	func transform_for(value: float) -> Transform3D:
		match type:
			GroupType.ROTATOR:
				var p := Vector3(pivot2) * 0.5
				var b := Basis(Iso.axis_vector(axis), value * PI * 0.5)
				return Transform3D(b, p - b * p)
			GroupType.SLIDER:
				return Transform3D(Basis.IDENTITY, Vector3(slide) * value)
		return Transform3D.IDENTITY

	func value_of(stop: int) -> float:
		return float(stops[clampi(stop, 0, stops.size() - 1)])

	func min_value() -> float:
		return float(stops.min())

	func max_value() -> float:
		return float(stops.max())

	## Nearest stop index for a continuous value.
	func nearest_stop(value: float) -> int:
		var best := 0
		var best_d := INF
		for i in stops.size():
			var d := absf(_wrapped_delta(value, float(stops[i])))
			if d < best_d:
				best_d = d
				best = i
		return best

	func _wrapped_delta(a: float, b: float) -> float:
		var d := a - b
		if wraps:
			d = fposmod(d + 2.0, 4.0) - 2.0
		return d


class Occ:
	var group: String
	var block: BlockDef
	var gdef: GroupDef
	var stop: int
	var solid_only: bool = false  # e.g. a bell standing on a tile


var id: String = ""
var world: int = 1
var index: int = 1
var data: Dictionary = {}
var groups: Array[GroupDef] = []
var group_by_id: Dictionary = {}
var items: Array = []
var plates: Array = []
var bells: Array = []
var triggers: Array = []
var links: Array = []
var start: Dictionary = {}
var goal: Dictionary = {}
var errors: PackedStringArray = []

var _nav_cache: Dictionary = {}


static func load_file(path: String) -> LevelModel:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Cannot open level %s" % path)
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary:
		push_error("Invalid level JSON %s" % path)
		return null
	var m := LevelModel.new()
	m.parse(parsed)
	return m


func parse(d: Dictionary) -> void:
	data = d
	id = str(d.get("id", "level"))
	world = int(d.get("world", 1))
	index = int(d.get("index", 1))
	for gd in d.get("groups", []):
		_parse_group(gd)
	if not group_by_id.has(STATIC_ID):
		var s := GroupDef.new()
		s.id = STATIC_ID
		groups.push_front(s)
		group_by_id[STATIC_ID] = s
	for it in d.get("items", []):
		items.append(_loc(it).merged({"id": str(it.get("id", "item%d" % items.size())), "type": str(it.get("type", "fragment")), "raw": it}))
	for p in d.get("plates", []):
		plates.append(_loc(p).merged({"id": str(p.get("id", "plate%d" % plates.size())), "actions": p.get("actions", []), "once": bool(p.get("once", false)), "raw": p}))
	for b in d.get("bells", []):
		var bl := _loc(b)
		bl["id"] = str(b.get("id", "bell%d" % bells.size()))
		bl["from"] = Iso.vec3i(b.get("from", b.get("at")))
		bl["actions"] = b.get("actions", [])
		bl["style"] = str(b.get("style", "bell"))
		bl["raw"] = b
		bells.append(bl)
	for t in d.get("triggers", []):
		var cells: Array = []
		for c in t.get("cells", []):
			cells.append(Iso.vec3i(c))
		triggers.append({"id": str(t.get("id", "trig%d" % triggers.size())), "group": str(t.get("group", STATIC_ID)),
			"cells": cells, "up": Iso.parse_dir(t.get("up", "+y")), "actions": t.get("actions", []),
			"once": bool(t.get("once", true)), "raw": t})
	for l in d.get("links", []):
		var a: Dictionary = l.get("from", {})
		var b2: Dictionary = l.get("to", {})
		if a is Dictionary and b2 is Dictionary:
			links.append({"type": str(l.get("type", "ladder")), "from": _loc(a), "to": _loc(b2), "raw": l})
	start = _loc(d.get("start", {"at": [0, 1, 0]}))
	goal = _loc(d.get("goal", {"at": [0, 1, 0]}))


func _loc(d: Dictionary) -> Dictionary:
	return {
		"group": str(d.get("group", STATIC_ID)),
		"at": Iso.vec3i(d.get("at", [0, 0, 0])),
		"up": Iso.parse_dir(d.get("up", "+y")),
	}


func _parse_group(gd: Dictionary) -> void:
	var g := GroupDef.new()
	g.id = str(gd.get("id", "g%d" % groups.size()))
	g.raw = gd
	match str(gd.get("type", "static")):
		"rotator":
			g.type = GroupType.ROTATOR
			g.axis = Iso.axis_index(Iso.parse_dir(gd.get("axis", "+y")))
			var p = gd.get("pivot", [0, 0, 0])
			g.pivot2 = Vector3i(roundi(float(p[0]) * 2.0), roundi(float(p[1]) * 2.0), roundi(float(p[2]) * 2.0))
		"slider":
			g.type = GroupType.SLIDER
			g.slide = Iso.parse_dir(gd.get("axis", "+y"))
		_:
			g.type = GroupType.STATIC
	var stops: Array[int] = []
	for s in gd.get("stops", [0]):
		stops.append(int(s))
	if stops.is_empty():
		stops.append(0)
	g.stops = stops
	g.initial = clampi(int(gd.get("initial", 0)), 0, stops.size() - 1)
	g.control = str(gd.get("control", "drag" if g.type != GroupType.STATIC else "none"))
	g.echo = bool(gd.get("echo", false))
	if g.type == GroupType.ROTATOR:
		var set := {}
		for s in stops:
			set[posmod(s, 4)] = true
		g.wraps = set.size() == 4
		# Rotation must keep the lattice: perpendicular pivot coords share parity.
		var comps := [g.pivot2.x, g.pivot2.y, g.pivot2.z]
		comps.remove_at(g.axis)
		if posmod(comps[0], 2) != posmod(comps[1], 2):
			errors.append("Rotator %s: pivot parity breaks the grid" % g.id)
	var def_mat := str(gd.get("mat", "stone"))
	for bd in gd.get("blocks", []):
		_parse_blocks(g, bd, def_mat, gd)
	groups.append(g)
	group_by_id[g.id] = g


func _parse_blocks(g: GroupDef, bd: Dictionary, def_mat: String, gd: Dictionary) -> void:
	var cells: Array[Vector3i] = []
	if bd.has("box"):
		var b: Array = bd["box"]
		for x in range(mini(b[0], b[3]), maxi(b[0], b[3]) + 1):
			for y in range(mini(b[1], b[4]), maxi(b[1], b[4]) + 1):
				for z in range(mini(b[2], b[5]), maxi(b[2], b[5]) + 1):
					cells.append(Vector3i(x, y, z))
	elif bd.has("at"):
		cells.append(Iso.vec3i(bd["at"]))
	for c in cells:
		var b := BlockDef.new()
		b.cell = c
		b.kind = BlockKind.STAIR if str(bd.get("kind", "cube")) == "stair" else BlockKind.CUBE
		b.dir = Iso.parse_dir(bd.get("dir", "+x"))
		b.up = Iso.parse_dir(bd.get("up", "+y"))
		b.mat = str(bd.get("mat", def_mat))
		b.walk = bool(bd.get("walk", true))
		b.inset = bool(bd.get("inset", b.walk))
		var faces: Array[Vector3i] = []
		for f in bd.get("faces", ["+y"]):
			faces.append(Iso.parse_dir(f))
		b.faces = faces
		b.memory = int(bd.get("memory", gd.get("memory", 0)))
		b.requires = str(bd.get("requires", gd.get("requires", "")))
		b.until = str(bd.get("until", gd.get("until", "")))
		g.blocks.append(b)


# --------------------------------------------------------------------------- state

func initial_state() -> WorldState:
	var ws := WorldState.new()
	for g in groups:
		ws.groups[g.id] = g.initial
	ws.view = int(data.get("camera", {}).get("view", 0))
	return ws


func block_exists(b: BlockDef, ws: WorldState) -> bool:
	if b.memory > ws.fragments:
		return false
	if b.requires != "" and not ws.flags.has(b.requires):
		return false
	if b.until != "" and ws.flags.has(b.until):
		return false
	return true


func group_stop(ws: WorldState, gid: String) -> int:
	return int(ws.groups.get(gid, 0))


func is_group_controllable(ws: WorldState, gid: String) -> bool:
	var g: GroupDef = group_by_id.get(gid)
	if g == null or g.type == GroupType.STATIC:
		return false
	if g.control == "drag":
		return true
	return g.control == "locked" and ws.unlocked.has(gid)


## World cell -> Occ for the given state (echo ghosts included).
func build_occupancy(ws: WorldState) -> Dictionary:
	var occ := {}
	for g in groups:
		var stop := group_stop(ws, g.id)
		_add_group_occ(occ, g, stop, g.id, ws)
		if ws.echoes.has(g.id):
			var es := int(ws.echoes[g.id]["stop"])
			if es != stop:
				_add_group_occ(occ, g, es, g.id + ECHO_SUFFIX, ws)
	for b in bells:
		var g: GroupDef = group_by_id.get(b["group"])
		if g == null:
			continue
		var o := Occ.new()
		o.group = b["group"]
		o.gdef = g
		o.stop = group_stop(ws, g.id)
		o.solid_only = true
		occ[g.cell_at(b["at"], o.stop)] = o
	return occ


func _add_group_occ(occ: Dictionary, g: GroupDef, stop: int, gid: String, ws: WorldState) -> void:
	for b in g.blocks:
		if not block_exists(b, ws):
			continue
		var o := Occ.new()
		o.group = gid
		o.block = b
		o.gdef = g
		o.stop = stop
		occ[g.cell_at(b.cell, stop)] = o


func nav(ws: WorldState) -> NavGraph:
	var k := ws.nav_key()
	if _nav_cache.has(k):
		return _nav_cache[k]
	var g := NavGraph.build(self, ws)
	if _nav_cache.size() > 512:
		_nav_cache.clear()
	_nav_cache[k] = g
	return g


func node_id_of(loc: Dictionary) -> String:
	return NavGraph.make_id(loc["group"], loc["at"], loc["up"])


func start_id() -> String:
	return node_id_of(start)


func goal_id() -> String:
	return node_id_of(goal)


func item_node(item: Dictionary) -> String:
	return node_id_of(item)


func plate_nodes() -> Dictionary:
	var out := {}
	for p in plates:
		out[node_id_of(p)] = p
	return out


func bell_stand_id(b: Dictionary) -> String:
	return NavGraph.make_id(b["group"], b["from"], b["up"])


func trigger_nodes(t: Dictionary) -> Array:
	var out := []
	for c in t["cells"]:
		out.append(NavGraph.make_id(t["group"], c, t["up"]))
	return out


# --------------------------------------------------------------------------- rules

## Can group `gid` move to `stop` while the player stands on node `player_id`?
func move_allowed(ws: WorldState, gid: String, stop: int, player_id: String) -> bool:
	var g: GroupDef = group_by_id.get(gid)
	if g == null or stop < 0 or stop >= g.stops.size():
		return false
	if group_stop(ws, gid) == stop:
		return true
	var nav_now := nav(ws)
	var n_now: NavGraph.NavNode = nav_now.nodes.get(player_id)
	var nws := ws.copy()
	nws.groups[gid] = stop
	var nav2 := nav(nws)
	var n2: NavGraph.NavNode = nav2.nodes.get(player_id)
	if n2 == null:
		return false
	if n_now != null and n_now.up != n2.up:
		return false
	return true


## Applies a list of actions. Group moves that would strand the player are skipped.
## Returns the list of group ids that changed.
func apply_actions(ws: WorldState, actions: Array, player_id: String) -> Array:
	var moved := []
	for a in actions:
		if not a is Dictionary:
			continue
		var gid := str(a.get("group", ""))
		var g: GroupDef = group_by_id.get(gid)
		match str(a.get("do", "")):
			"set":
				if g and move_allowed(ws, gid, int(a.get("stop", 0)), player_id):
					if group_stop(ws, gid) != int(a.get("stop", 0)):
						moved.append(gid)
					ws.groups[gid] = int(a.get("stop", 0))
			"step":
				if g:
					var s := group_stop(ws, gid) + int(a.get("by", 1))
					s = posmod(s, g.stops.size()) if g.wraps or bool(a.get("wrap", true)) else clampi(s, 0, g.stops.size() - 1)
					if move_allowed(ws, gid, s, player_id):
						ws.groups[gid] = s
						moved.append(gid)
			"toggle":
				if g:
					var s := 1 - clampi(group_stop(ws, gid), 0, 1)
					if move_allowed(ws, gid, s, player_id):
						ws.groups[gid] = s
						moved.append(gid)
			"flag":
				ws.flags[str(a.get("flag", ""))] = true
			"unflag":
				ws.flags.erase(str(a.get("flag", "")))
			"toggle_flag":
				var f := str(a.get("flag", ""))
				if ws.flags.has(f):
					ws.flags.erase(f)
				else:
					ws.flags[f] = true
			"unlock":
				ws.unlocked[gid] = true
			"echo":
				if g:
					ws.echoes[gid] = {"stop": group_stop(ws, gid), "ops": 2}
	return moved


## Collect items at a node. Returns ids of newly collected items.
func collect_at(ws: WorldState, node_id: String) -> Array:
	var got := []
	for it in items:
		if ws.collected.has(it["id"]):
			continue
		if item_node(it) == node_id:
			ws.collected[it["id"]] = true
			got.append(it["id"])
			if it["type"] == "fragment":
				ws.fragments += 1
	return got


func fragment_total() -> int:
	var n := 0
	for it in items:
		if it["type"] == "fragment":
			n += 1
	return n


func has_glyph() -> bool:
	for it in items:
		if it["type"] == "glyph":
			return true
	return false
