extends Node
## Plays every level through the real LevelController using the solver's plan:
## explore (collect items, fire triggers), walk to each operation's standing tile,
## perform the operation through the same code paths touch input uses, then walk to the
## exit and wait for the completion signal.
##   godot --headless res://tests/autoplay.tscn [-- level_id ...]

var failures := 0


func _ready() -> void:
	Engine.time_scale = 6.0
	var only := OS.get_cmdline_user_args()
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/index.json"))
	for w in idx["worlds"]:
		for id in w["levels"]:
			if not only.is_empty() and not only.has(str(id)):
				continue
			await _play(str(id))
	print("\n==== AUTOPLAY %s: %d failure(s) ====" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(1 if failures > 0 else 0)


func _idle(c: LevelController, timeout := 60.0) -> bool:
	var t := 0.0
	while t < timeout:
		await get_tree().process_frame
		t += get_process_delta_time()
		if not c._walking and c._busy.is_empty() and c._input_locked == 0 and not c._falling:
			return true
	return false


func _walk(c: LevelController, target: String) -> bool:
	if c.node_id == target:
		return true
	if c.nav.find_path(c.node_id, target).is_empty():
		return false
	c._walk_to(target)
	if not await _idle(c):
		return false
	return c.node_id == target or c.is_done()


func _explore(c: LevelController) -> void:
	# Mirror the solver's closure: visit reachable items and triggers.
	var guard := 0
	while guard < 20:
		guard += 1
		var r := c.nav.reach(c.node_id)
		var target := ""
		for it in c.model.items:
			var nid := c.model.item_node(it)
			if not c.ws.collected.has(it["id"]) and r.has(nid):
				target = nid
				break
		if target == "":
			for t in c.model.triggers:
				if c.ws.fired.has(t["id"]):
					continue
				for nid in c.model.trigger_nodes(t):
					if r.has(nid):
						target = nid
						break
				if target != "":
					break
		if target == "":
			return
		var back := c.node_id
		await _walk(c, target)
		await _idle(c)
		if c.nav.nodes.has(back) and c.nav.find_path(c.node_id, back).size() > 0:
			pass


func _play(id: String) -> void:
	if not FileAccess.file_exists("res://data/levels/%s.json" % id):
		print("%s  MISSING" % id)
		failures += 1
		return
	var m := LevelModel.load_file("res://data/levels/%s.json" % id)
	var plan: Array = LevelSolver.new(m).solve()["plan"]
	var c := LevelController.new()
	add_child(c)
	c.setup("res://data/levels/%s.json" % id, {}, 0)
	await get_tree().process_frame
	var done := [false]
	c.completed.connect(func(_s): done[0] = true)
	var ok := true
	var step_i := 0
	for st in plan:
		step_i += 1
		await _explore(c)
		var stand: String = st["stand"]
		if not await _walk(c, stand):
			print("  %s step %d: cannot reach %s" % [id, step_i, stand])
			ok = false
			break
		match st["kind"]:
			"drag":
				var gid: String = st["group"]
				var g: LevelModel.GroupDef = m.group_by_id[gid]
				c._drag = {"group": gid, "start_value": c.view.group_views[gid].value, "locked": false, "last_click": 0.0}
				c._set_group_value(gid, g.value_of(int(st["stop"])))
				c._end_drag(false)
			"press":
				pass  # standing on the plate already triggered it
			"ring":
				for b in m.bells:
					if b["id"] == st["id"]:
						c._go_to_bell(b)
			"camera":
				await c.rotate_camera(int(st["dir"]))
		await _idle(c)
		await get_tree().create_timer(0.2).timeout
	if ok:
		await _explore(c)
		if not await _walk(c, m.goal_id()) and not c.is_done():
			print("  %s: cannot reach exit at the end of the plan" % id)
			ok = false
	var t := 0.0
	while ok and not done[0] and t < 20.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	if not done[0]:
		ok = false
	var got := c.ws.collected.size()
	print("%s  autoplay %s  (%d ops, items %d/%d)" % [id, "OK" if ok else "FAILED", plan.size(), got, m.items.size()])
	if not ok:
		failures += 1
	c.queue_free()
	await get_tree().process_frame
