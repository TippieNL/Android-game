extends SceneTree
## Headless test-suite:  godot --headless -s tests/run_tests.gd [-- level_id ...]
## 1. projection / rotation math
## 2. every level: parses cleanly, start exists, solver proves it solvable, respects the
##    designed minimum number of mechanism uses, every collectible is reachable, and no
##    reachable state is a soft-lock.

var failures := 0
var warnings := 0


func _init() -> void:
	_test_math()
	var only := OS.get_cmdline_user_args()
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/index.json"))
	for w in idx["worlds"]:
		for id in w["levels"]:
			if not only.is_empty() and not only.has(str(id)):
				continue
			_test_level(str(id))
	print("\n==== %s: %d failure(s), %d warning(s) ====" % ["PASS" if failures == 0 else "FAIL", failures, warnings])
	quit(1 if failures > 0 else 0)


func _fail(msg: String) -> void:
	failures += 1
	print("  FAIL ", msg)


func _warn(msg: String) -> void:
	warnings += 1
	print("  warn ", msg)


func _test_math() -> void:
	print("math")
	for axis in 3:
		for q in 4:
			for v in [Vector3i(1, 2, 3), Vector3i(-2, 0, 5), Vector3i(0, -1, 1)]:
				var a := Iso.rot_q(v, axis, q)
				var b := Basis(Iso.axis_vector(axis), q * PI * 0.5) * Vector3(v)
				if not Vector3(a).is_equal_approx(b.round()):
					_fail("rot_q axis %d q %d %s -> %s vs %s" % [axis, q, v, a, b])
	for vi in 4:
		var view := Iso.view_dir(vi)
		var p := Vector3i(3, 1, -2)
		if Iso.key(p, view) != Iso.key(p + view * 2, view):
			_fail("key invariance view %d" % vi)


func _test_level(id: String) -> void:
	var path := "res://data/levels/%s.json" % id
	if not FileAccess.file_exists(path):
		_fail("%s: missing file" % id)
		return
	var t0 := Time.get_ticks_msec()
	var m := LevelModel.load_file(path)
	if m == null:
		_fail("%s: parse error" % id)
		return
	for e in m.errors:
		_fail("%s: %s" % [id, e])
	var ws := m.initial_state()
	var nav := m.nav(ws)
	if not nav.nodes.has(m.start_id()):
		_fail("%s: start %s is not standable" % [id, m.start_id()])
		return
	# Edge symmetry (walk edges must be mutual).
	for a in nav.edges:
		for e in nav.edges[a]:
			if nav.edge_between(e.to, a) == null:
				_fail("%s: one-way edge %s -> %s" % [id, a, e.to])
	var solver := LevelSolver.new(m)
	var r := solver.solve()
	var ms := Time.get_ticks_msec() - t0
	var expect: Dictionary = m.data.get("expect", {})
	var line := "%s  solvable=%s ops=%d explored=%d dead=%d items=%d/%d  (%d ms)" % [
		id, r["solvable"], r["min_ops"], r["explored"], r["dead_ends"], r["items"].size(), m.items.size(), ms]
	print(line)
	if r.has("error"):
		_fail("%s: %s" % [id, r["error"]])
	if not r["solvable"]:
		_fail("%s: NOT SOLVABLE" % id)
		return
	if r["truncated"]:
		_warn("%s: state space truncated" % id)
	if expect.has("min_ops") and r["min_ops"] < int(expect["min_ops"]):
		_fail("%s: solvable in %d ops, designed minimum is %d (shortcut!)" % [id, r["min_ops"], int(expect["min_ops"])])
	if expect.has("max_ops") and r["min_ops"] > int(expect["max_ops"]):
		_fail("%s: needs %d ops, more than designed %d" % [id, r["min_ops"], int(expect["max_ops"])])
	for it in m.items:
		if not r["items"].has(it["id"]):
			_fail("%s: item %s unreachable" % [id, it["id"]])
	if r["dead_ends"] > int(expect.get("dead_ends_ok", 0)):
		_warn("%s: %d reachable states cannot reach the exit (restart needed)" % [id, r["dead_ends"]])
	var plan_s: PackedStringArray = []
	for st in r["plan"]:
		plan_s.append("%s %s" % [st["kind"], st.get("group", st.get("id", st.get("dir", "")))] + ("->%d" % st["stop"] if st.has("stop") else ""))
	print("    plan: ", ", ".join(plan_s))
