extends SceneTree
## End-to-end flow test through the real scenes and autoloads:
##   new game -> play W1-1 to the end -> completion card -> level 2 unlocked
##   -> play part of W1-2 -> leave to menu (snapshot) -> Continue restores the state
##   -> pause / resume -> finale completion -> epilogue -> credits in the menu.
## Run under a display to also capture screenshots:
##   xvfb-run -a godot --rendering-driver opengl3 -s tests/flow_test.gd -- [shot_dir]
## Headless works too (no screenshots): godot --headless -s tests/flow_test.gd
## NOTE: resets the local save of this machine's project user dir.

var fails := 0
var shot_dir := ""
var P: Node
var R: Node


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	shot_dir = a[0] if a.size() > 0 else ""
	await process_frame
	P = root.get_node("Progress")
	R = root.get_node("Router")
	Engine.time_scale = 4.0
	P.reset()
	P.start_new_game()
	await _test_complete_first()
	await _test_snapshot_continue()
	await _test_pause()
	await _test_finale()
	print("\n==== FLOW %s: %d failure(s) ====" % ["PASS" if fails == 0 else "FAIL", fails])
	P.reset()
	quit(1 if fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + what)
	if not ok:
		fails += 1


func _wait(sec: float) -> void:
	var t := 0.0
	while t < sec:
		await process_frame
		t += 1.0 / 60.0


func _scene(name: String, timeout := 20.0) -> Node:
	var t := 0.0
	while t < timeout:
		await process_frame
		t += 1.0 / 60.0
		if current_scene and current_scene.name == name and not R._busy:
			return current_scene
	return null


func _shot(file: String) -> void:
	if shot_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(shot_dir.path_join(file))


func _idle(c, timeout := 60.0) -> bool:
	var t := 0.0
	while t < timeout:
		await process_frame
		t += 1.0 / 60.0
		if not c._walking and c._busy.is_empty() and c._input_locked == 0 and not c._falling:
			return true
	return false


func _test_complete_first() -> void:
	print("-- complete W1-1")
	R.to_level("w1_l1")
	var g = await _scene("Game")
	_check(g != null, "game scene opened")
	if g == null:
		return
	await _wait(1.0)
	var c = g.ctrl
	await _idle(c)
	for trig in c.model.triggers:  # W1-1's bridge rises when NERA crosses its trigger
		c._walk_to(str(c.model.trigger_nodes(trig)[0]))
		await _idle(c)
	await _wait(1.0)
	c._walk_to(c.model.goal_id())
	var t := 0.0
	while t < 30.0 and g._overlay == null:
		await process_frame
		t += 1.0 / 60.0
	_check(c.is_done(), "reached the exit")
	_check(g._overlay != null, "completion card shown")
	_check(P.is_done("w1_l1"), "progress marks W1-1 done")
	_check(P.is_unlocked("w1_l2"), "W1-2 unlocked")
	await _wait(1.0)
	await _shot("flow_complete.png")


func _test_snapshot_continue() -> void:
	print("-- snapshot + continue on W1-2")
	R.to_level("w1_l2")
	var g = await _scene("Game")
	_check(g != null, "W1-2 opened")
	if g == null:
		return
	await _wait(1.0)
	var c = g.ctrl
	await _idle(c)
	var plan: Array = LevelSolver.new(c.model).solve()["plan"]
	var st: Dictionary = plan[0]
	c._walk_to(str(st["stand"]))
	await _idle(c)
	var gid: String = st["group"]
	var gd: LevelModel.GroupDef = c.model.group_by_id[gid]
	c._drag = {"group": gid, "start_value": c.view.group_views[gid].value, "locked": false, "last_click": 0.0}
	c._set_group_value(gid, gd.value_of(int(st["stop"])))
	c._end_drag(false)
	await _idle(c)
	var want_stop: int = c.ws.groups[gid]
	var want_node: String = c.node_id
	g._leave("")
	var m = await _scene("MainMenu")
	_check(m != null, "back in the menu")
	_check(P.has_continue(), "Continue is offered")
	_check(P.continue_level() == "w1_l2", "Continue points at W1-2")
	_check(not P.data["snapshot"].is_empty(), "snapshot saved")
	var f := FileAccess.open(P.PATH, FileAccess.READ)
	_check(f != null and f.get_as_text().contains("w1_l2"), "save file on disk holds the snapshot")
	if m == null:
		return
	await _wait(0.5)
	m._continue()
	var g2 = await _scene("Game")
	_check(g2 != null, "Continue reopened the level")
	if g2 == null:
		return
	await _wait(0.5)
	_check(int(g2.ctrl.ws.groups[gid]) == want_stop, "mechanism position restored (%s = %d)" % [gid, want_stop])
	_check(g2.ctrl.node_id == want_node, "NERA's position restored")


func _test_pause() -> void:
	print("-- pause / resume")
	var g = current_scene
	g._pause()
	await _wait(0.6)
	_check(paused, "tree paused")
	_check(g._overlay != null and g._overlay.modulate.a > 0.9, "pause menu visible")
	await _shot("flow_pause.png")
	g._resume()
	await _wait(0.2)
	_check(not paused, "tree resumed")
	_check(g._overlay == null, "pause menu closed")


func _test_finale() -> void:
	print("-- finale -> epilogue -> credits")
	R.to_level("w4_l3")
	var g = await _scene("Game")
	_check(g != null, "finale opened")
	if g == null:
		return
	await _wait(1.0)
	g.ctrl.completed.emit({"fragments": 3, "fragments_total": 3, "glyph": true, "has_glyph": true, "time": 100.0})
	await _wait(1.5)
	var story = null
	for ch in g._layer.get_children():
		if ch.get_script() and ch.get_script().get_global_name() == &"StoryOverlay":
			story = ch
	_check(story != null, "epilogue overlay shown")
	_check(P.is_done("w4_l3"), "finale marked done")
	if story == null:
		return
	await _wait(1.0)
	await _shot("flow_epilogue.png")
	for i in 8:
		if is_instance_valid(story):
			story._busy = false
			story._next()
			await _wait(0.8)
	var m = await _scene("MainMenu")
	_check(m != null, "returned to the menu")
	if m:
		await _wait(0.5)
		_check(m._panel != null, "credits opened after the epilogue")
