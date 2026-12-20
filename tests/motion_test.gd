extends Node
## NERA motion sanity on every stair, ladder and gravity edge of every level, plus
## re-routing (a new tap) while she is mid-edge:
##   - no pops: per-frame movement stays within walking/climbing speed
##   - feet and body never inside solid stone (stairs checked against their steps)
##   - after a re-route she ends on the tapped tile, where the path said she would
##   godot --headless res://tests/motion_test.tscn [-- level_id ...]

const DT := 1.0 / 60.0
const MAX_STEP := 0.12  # max allowed movement per frame (walk 0.042, stair step-up ~0.07)

var failures := 0
var checked := 0


func _ready() -> void:
	var only := OS.get_cmdline_user_args()
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/index.json"))
	for w in idx["worlds"]:
		for id in w["levels"]:
			if only.is_empty() or only.has(str(id)):
				await _level(str(id))
	if only.is_empty() or only.has("reroute"):
		await _reroute("w1_l2")  # ladder
		await _reroute("w1_l1")  # stairs
		await _reroute("w2_l2")  # wall walking
	print("\n==== MOTION %s: %d edge walk(s), %d failure(s) ====" % ["PASS" if failures == 0 else "FAIL", checked, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _fail(msg: String) -> void:
	failures += 1
	print("  FAIL ", msg)


func _make(id: String) -> LevelController:
	var c := LevelController.new()
	add_child(c)
	c.setup("res://data/levels/%s.json" % id, {}, 0)
	return c


func _stand(c: LevelController, nid: String) -> void:
	c.node_id = nid
	c._path.clear()
	c._walking = false
	var n: NavGraph.NavNode = c.nav.nodes[nid]
	c.nera.set_pose(c.view.node_feet(n), c.view.node_up(n), true)
	for i in 3:
		c._process(DT)


func _level(id: String) -> void:
	# Two world states: as the level starts, and with every memory structure solid
	# (memory stairs/bridges only exist once enough fragments are carried).
	for variant in ["start", "memory"]:
		var m := LevelModel.load_file("res://data/levels/%s.json" % id)
		var ws := m.initial_state()
		if variant == "memory":
			ws.fragments = 99
		var nav := m.nav(ws)
		var todo: Array = []
		for a in nav.nodes:
			for e in nav.edges[a]:
				var na: NavGraph.NavNode = nav.nodes[a]
				var nb: NavGraph.NavNode = nav.nodes[e.to]
				var stairs: bool = na.kind == NavGraph.Kind.STAIR or nb.kind == NavGraph.Kind.STAIR
				if e.kind != NavGraph.EdgeKind.WALK or stairs:
					todo.append([a, e.to])
		if todo.is_empty():
			continue
		var c := _make(id)
		if variant == "memory":
			c.ws.fragments = 99
			c._state_changed()
		await get_tree().process_frame
		var bad := 0
		for pair in todo:
			_stand(c, pair[0])
			c._path = [pair[1]] as Array[String]
			c._start_next_edge()
			bad += _run(c, "%s[%s] %s -> %s" % [id, variant, _short(pair[0]), _short(pair[1])])
		print("%-6s %-6s %3d stair/ladder/gravity edges  %s" % [id, variant, todo.size(), "ok" if bad == 0 else "%d bad" % bad])
		c.queue_free()
		await get_tree().process_frame


## Step the controller frame by frame until NERA stops; returns number of problems.
func _run(c: LevelController, label: String, max_frames := 1200) -> int:
	checked += 1
	var bad := 0
	var prev := c.nera.global_position
	var frames := 0
	while (c._walking or frames == 0) and frames < max_frames:
		c._process(DT)
		frames += 1
		var p := c.nera.global_position
		var jump := p.distance_to(prev)
		if jump > MAX_STEP and bad < 3:
			bad += 1
			_fail("%s: pop of %.2f at frame %d" % [label, jump, frames])
		var why := _inside_stone(c, p)
		if why != "" and bad < 3:
			bad += 1
			_fail("%s: %s at frame %d (%.2f, %.2f, %.2f)" % [label, why, frames, p.x, p.y, p.z])
		prev = p
	if frames >= max_frames:
		bad += 1
		_fail("%s: never finished" % label)
	return bad


## Probe two points above the feet (soles and mid-body) against the solid cells.
func _inside_stone(c: LevelController, feet: Vector3) -> String:
	var up: Vector3 = c.nera.basis.y.normalized()
	for probe in [[0.07, "feet in stone"], [0.4, "body in stone"]]:
		var q: Vector3 = feet + up * float(probe[0])
		var cell := Vector3i(floori(q.x + 0.5), floori(q.y + 0.5), floori(q.z + 0.5))
		var o = c.nav.occ.get(cell)
		if o == null:
			continue
		var b: LevelModel.BlockDef = o.block
		if b == null:
			return probe[1]
		if b.kind == LevelModel.BlockKind.STAIR:
			# Inside the step profile? (canonical stair space: s along dir, h along up)
			var n_id := NavGraph.make_id(o.group, b.cell, b.up)
			var n: NavGraph.NavNode = c.nav.nodes.get(n_id)
			if n == null:
				continue
			var ctr := c.view.node_feet(n)
			var dir := Vector3(n.dir)
			var su := Vector3(n.up)
			var s := (q - ctr).dot(dir) + 0.5
			var h := (q - ctr).dot(su)
			var tread := -0.5 + float(clampi(floori(s * 4.0) + 1, 1, 4)) / 4.0
			if s > 0.0 and s < 1.0 and h < tread - 0.03:
				return probe[1] + " (stair step)"
			continue
		return probe[1]
	return ""


func _reroute(id: String) -> void:
	var c := _make(id)
	await get_tree().process_frame
	var nav := c.nav
	var cases := 0
	for a in nav.nodes:
		for e in nav.edges[a]:
			var na: NavGraph.NavNode = nav.nodes[a]
			var nb: NavGraph.NavNode = nav.nodes[e.to]
			var special: bool = e.kind != NavGraph.EdgeKind.WALK or na.kind == NavGraph.Kind.STAIR or nb.kind == NavGraph.Kind.STAIR
			if not special or (e.kind == NavGraph.EdgeKind.WALK and e.teleports()):
				continue
			# Targets: the tile she is heading to, a tile further on, and one back where she came from.
			var further := ""
			for nid in nav.reach(e.to):
				var p := nav.find_path(e.to, nid)
				if p.size() >= 3 and not p.has(a):
					further = nid
					break
			for target in [e.to, further, a]:
				if target == "":
					continue
				_stand(c, a)
				c._path = [e.to] as Array[String]
				c._start_next_edge()
				for i in 12:
					c._process(DT)
				c._walk_to(target)
				var label := "%s reroute %s -> %s, tap %s" % [id, _short(a), _short(e.to), _short(target)]
				_run(c, label)
				if c.node_id != target:
					_fail("%s: ended on %s" % [label, _short(c.node_id)])
				else:
					var n: NavGraph.NavNode = c.nav.nodes[target]
					var dist := c.nera.global_position.distance_to(c.view.node_feet(n))
					if dist > 0.3:
						_fail("%s: stands %.2f away from the tile" % [label, dist])
				cases += 1
	print("%-6s %3d re-route cases" % [id, cases])
	c.queue_free()
	await get_tree().process_frame


func _short(nid: String) -> String:
	var parts := nid.split("|")
	return "%s(%s)" % [parts[0], parts[1]] if parts.size() > 1 else nid
