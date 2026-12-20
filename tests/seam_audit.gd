extends SceneTree
## Lists every perspective seam (a walk between two tiles that only meet on screen) that
## NERA can use in any state the solver can reach, per level, with the mechanism stops
## and camera view it appears in. Rejected (not visible) joints are listed too.
##   godot --headless -s tests/seam_audit.gd [-- level_id ...]
func _init() -> void:
	var only := OS.get_cmdline_user_args()
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/index.json"))
	for w in idx["worlds"]:
		for id in w["levels"]:
			if only.is_empty() or only.has(str(id)):
				_audit(str(id))
	quit()


func _audit(id: String) -> void:
	var m := LevelModel.load_file("res://data/levels/%s.json" % id)
	var sv := LevelSolver.new(m)
	sv.collect_states = true
	var res := sv.solve()
	var used := {}
	var rejected := {}
	for st in res.get("states", []):
		var ws: WorldState = st[0]
		var nav := m.nav(ws)
		var reach := nav.reach(st[1])
		var tag := _state_tag(m, ws)
		for a in reach:
			for e in nav.edges[a]:
				if e.kind == NavGraph.EdgeKind.WALK and e.teleports():
					var k := "%s -> %s" % [_cell(nav, a), _cell(nav, e.to)]
					if not used.has(k):
						used[k] = {}
					used[k][tag] = true
		for pr in nav.rejected_seams:
			if reach.has(pr[0]):
				var k2 := "%s -> %s" % [_cell(nav, pr[0]), _cell(nav, pr[1])]
				if not rejected.has(k2):
					rejected[k2] = {}
				rejected[k2][tag] = true
	print("%s  solvable=%s  ops=%d  seams used=%d  rejected=%d" % [id, res["solvable"], res["min_ops"], used.size(), rejected.size()])
	for k in used:
		print("    seam      %s   [%s]" % [k, ", ".join(PackedStringArray(used[k].keys().slice(0, 4)))])
	for k in rejected:
		print("    REJECTED  %s   [%s]" % [k, ", ".join(PackedStringArray(rejected[k].keys().slice(0, 4)))])


func _cell(nav: NavGraph, nid: String) -> String:
	var n: NavGraph.NavNode = nav.nodes[nid]
	var c := n.cell
	var s := "%s(%d,%d,%d)" % [n.group, c.x, c.y, c.z]
	if n.up != Vector3i.UP:
		s += "^%d,%d,%d" % [n.up.x, n.up.y, n.up.z]
	return s


func _state_tag(m: LevelModel, ws: WorldState) -> String:
	var parts: PackedStringArray = []
	for g in m.groups:
		if g.stops.size() > 1:
			parts.append("%s=%d" % [g.id, m.group_stop(ws, g.id)])
	parts.append("v%d" % ws.view)
	return " ".join(parts)
