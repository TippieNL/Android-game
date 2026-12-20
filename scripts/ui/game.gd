extends Node
## In-level screen: hosts the LevelController and its minimal HUD (pause, optional
## hints, fragment counter, camera buttons on rotatable levels), title card, tutorial
## prompts, pause menu, completion card, discovery toasts and the finale epilogue.
## Saves a snapshot whenever the app is backgrounded or the player leaves mid-level.

var level_id := ""
var ctrl: LevelController
var _layer: CanvasLayer
var _hud: Control
var _msg: PanelContainer
var _msg_label: Label
var _msg_token := 0
var _counter: Label
var _hint_btn: IconButton
var _pause_btn: IconButton
var _overlay: Control
var _hint_index := 0
var _idle := 0.0
var _toast_queue: Array[String] = []
var _toasting := false
var _types := {}


func _ready() -> void:
	get_tree().paused = false
	level_id = str(Router.params.get("level", Progress.order[0] if not Progress.order.is_empty() else "w1_l1"))
	var snap: Dictionary = Progress.get_snapshot(level_id) if Router.params.get("snapshot", false) else {}
	Settings.in_game = true
	ctrl = LevelController.new()
	ctrl.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(ctrl)
	ctrl.sensitivity = Settings.sensitivity
	ctrl.setup(Progress.level_path(level_id), snap, Settings.quality)
	for it in ctrl.model.items:
		_types[it["id"]] = it["type"]
	ctrl.item_collected.connect(_on_item)
	ctrl.hint_shown.connect(_on_hint)
	ctrl.completed.connect(_on_completed)
	ctrl.interaction_started.connect(func(): _idle = 0.0)
	Progress.discovered.connect(_queue_toast)
	Settings.changed.connect(func(): ctrl.sensitivity = Settings.sensitivity)
	var wkey := str(Progress.worlds[ctrl.model.world - 1]["key"]) if ctrl.model.world - 1 < Progress.worlds.size() else "foundations"
	Audio.music(wkey)
	Audio.ambience(wkey)
	Progress.data["last_level"] = level_id
	_layer = CanvasLayer.new()
	_layer.layer = 10
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	_build_hud()
	_title_card()


# ============================================================================ HUD

func _build_hud() -> void:
	_hud = Control.new()
	_hud.theme = UiTheme.theme()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_hud)
	var safe := _safe_margin()
	_pause_btn = IconButton.new("pause", 76)
	_pause_btn.position = Vector2(safe.x + 24, 24)
	_pause_btn.pressed.connect(_pause)
	_hud.add_child(_pause_btn)
	var has_hints: bool = not ctrl.model.data.get("hints", []).is_empty()
	_hint_btn = IconButton.new("hint", 76)
	_hint_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_hint_btn.position = Vector2(-100 - safe.y, 24)
	_hint_btn.visible = has_hints and Settings.hints_enabled
	_hint_btn.pressed.connect(_hint)
	_hud.add_child(_hint_btn)
	_counter = UiTheme.label("", 24, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_counter.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_counter.position.y = 36
	_counter.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_counter.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hud.add_child(_counter)
	_update_counter()
	if bool(ctrl.model.data.get("camera", {}).get("rotatable", false)):
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 18)
		box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		box.grow_vertical = Control.GROW_DIRECTION_BEGIN
		box.position = Vector2(-28 - safe.y, -28)
		_hud.add_child(box)
		for d in [-1, 1]:
			var b := IconButton.new("rot_l" if d < 0 else "rot_r", 84)
			b.pressed.connect(func(): ctrl.rotate_camera(d))
			box.add_child(b)
	_msg = PanelContainer.new()
	_msg.add_theme_stylebox_override("panel", UiTheme.box(Color(0.04, 0.05, 0.13, 0.72), Color(1, 1, 1, 0.12), 20, 22))
	_msg.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_msg.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_msg.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_msg.position.y = -34
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.modulate.a = 0.0
	_hud.add_child(_msg)
	_msg_label = UiTheme.label("", 23, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_msg_label.custom_minimum_size = Vector2(minf(820, get_viewport().get_visible_rect().size.x - 120), 0)
	_msg.add_child(_msg_label)


func _safe_margin() -> Vector2:
	# Left / right insets for display cut-outs on phones (landscape).
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	if safe.size.x <= 0 or screen.x <= 0:
		return Vector2.ZERO
	var k := get_viewport().get_visible_rect().size.x / float(screen.x)
	return Vector2(safe.position.x * k, (screen.x - safe.end.x) * k)


func _update_counter() -> void:
	var total := ctrl.model.fragment_total()
	var got := 0
	var glyph := false
	for it in ctrl.model.items:
		if ctrl.ws.collected.has(it["id"]):
			if it["type"] == "fragment":
				got += 1
			else:
				glyph = true
	var s := "◆ %d / %d" % [got, total] if total > 0 else ""
	if glyph:
		s += "    ◎"
	_counter.text = s


func _show_message(text: String, seconds := 5.5) -> void:
	_msg_token += 1
	var token := _msg_token
	_msg_label.text = text
	var tw := create_tween()
	tw.tween_property(_msg, "modulate:a", 1.0, 0.35)
	await get_tree().create_timer(seconds, true).timeout
	if token != _msg_token or not is_instance_valid(_msg):
		return
	create_tween().tween_property(_msg, "modulate:a", 0.0, 0.6)


func _title_card() -> void:
	var card := VBoxContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.position.y = 110
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_constant_override("separation", 6)
	_hud.add_child(card)
	var wkey := str(Progress.worlds[ctrl.model.world - 1]["key"]) if ctrl.model.world - 1 < Progress.worlds.size() else ""
	var w := UiTheme.label("%s  ·  %s" % [Loc.t("world_num", [ctrl.model.world]).to_upper(), Loc.t("world_%s" % wkey).to_upper()], 18, Color(UiTheme.GOLD, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	w.add_theme_font_override("font", UiTheme.spaced_font())
	w.autowrap_mode = TextServer.AUTOWRAP_OFF
	card.add_child(w)
	var n := UiTheme.label(Loc.t("name_%s" % level_id), 44, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER)
	n.add_theme_font_override("font", UiTheme.spaced_font())
	n.autowrap_mode = TextServer.AUTOWRAP_OFF
	card.add_child(n)
	card.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 1.0).set_delay(0.4)
	tw.tween_interval(2.4)
	tw.tween_property(card, "modulate:a", 0.0, 1.2)
	tw.tween_callback(card.queue_free)
	var tut := str(ctrl.model.data.get("tutorial", ""))
	if tut != "" and not Progress.is_done(level_id):
		get_tree().create_timer(3.6).timeout.connect(func():
			if not ctrl.is_done():
				_show_message(Loc.t(tut), 9.0))


func _process(delta: float) -> void:
	if get_tree().paused or ctrl == null or ctrl.is_done():
		return
	_idle += delta
	if _hint_btn.visible:
		_hint_btn.glow = clampf((_idle - 50.0) / 10.0, 0.0, 1.0)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventMouseButton:
		_idle = 0.0
	if e.is_action_pressed("ui_cancel"):
		on_back()
	elif e is InputEventKey and e.pressed and not e.echo and _overlay == null:
		# Desktop testing: Q / E turn the world where the level allows it.
		if e.keycode == KEY_Q or e.keycode == KEY_E:
			if bool(ctrl.model.data.get("camera", {}).get("rotatable", false)):
				ctrl.rotate_camera(-1 if e.keycode == KEY_Q else 1)


# ============================================================================ events

func _on_item(_id: String, type: String) -> void:
	_idle = 0.0
	_update_counter()
	_counter.pivot_offset = _counter.size * 0.5
	var tw := create_tween()
	tw.tween_property(_counter, "scale", Vector2.ONE * 1.25, 0.15)
	tw.tween_property(_counter, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)
	if type == "glyph":
		_show_message(Loc.t("glyph_msg"), 3.5)
	elif ctrl.ws.fragments > 0 and _has_memory_blocks():
		_show_message(Loc.t("memory_msg"), 3.5)


func _has_memory_blocks() -> bool:
	for g in ctrl.model.groups:
		for b in g.blocks:
			if b.memory == ctrl.ws.fragments:
				return true
	return false


func _hint() -> void:
	var hints: Array = ctrl.model.data.get("hints", [])
	if hints.is_empty():
		return
	ctrl.show_hint(_hint_index)
	_hint_index = (_hint_index + 1) % hints.size()
	_idle = 0.0


func _on_hint(_i: int, key: String) -> void:
	_show_message(Loc.t(key), 6.0)


func _queue_toast(key: String) -> void:
	_toast_queue.append(key)
	if not _toasting:
		_run_toasts()


func _run_toasts() -> void:
	_toasting = true
	while not _toast_queue.is_empty():
		var key: String = _toast_queue.pop_front()
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.box(Color(0.05, 0.06, 0.15, 0.9), Color(UiTheme.GOLD, 0.6), 18, 20))
		p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		p.position = Vector2(-24, 120)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var v := VBoxContainer.new()
		p.add_child(v)
		v.add_child(UiTheme.label("✦ " + Loc.t("discovery").to_upper(), 16, UiTheme.GOLD))
		v.add_child(UiTheme.label(Loc.t("disc_%s" % key), 24, UiTheme.INK))
		_layer.add_child(p)
		Audio.play("discovery", 0.0, -4.0)
		p.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(p, "modulate:a", 1.0, 0.4)
		tw.tween_interval(3.2)
		tw.tween_property(p, "modulate:a", 0.0, 0.6)
		await tw.finished
		p.queue_free()
	_toasting = false


# ============================================================================ pause

func _pause() -> void:
	if _overlay or ctrl.is_done():
		return
	get_tree().paused = true
	Audio.set_paused_mix(true)
	_overlay = _menu_overlay(Loc.t("pause_title"), [
		[Loc.t("resume"), _resume],
		[Loc.t("restart"), _restart],
		[Loc.t("menu_settings"), _open_settings],
		[Loc.t("menu_levels"), func(): _leave("levels")],
		[Loc.t("to_menu"), func(): _leave("")],
	])


func _resume() -> void:
	if _overlay:
		_overlay.queue_free()
		_overlay = null
	get_tree().paused = false
	Audio.set_paused_mix(false)


func _restart() -> void:
	Progress.clear_snapshot()
	Progress.save_game()
	get_tree().paused = false
	Router.to_level(level_id, false)


func _leave(show: String) -> void:
	if not ctrl.is_done():
		Progress.save_snapshot(ctrl.snapshot())
	get_tree().paused = false
	Audio.set_paused_mix(false)
	Router.to_menu({"show": show})


func _open_settings() -> void:
	if _overlay:
		_overlay.queue_free()
	var root := _dim_root()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var sp := SettingsPanel.new()
	sp.closed.connect(func():
		root.queue_free()
		_overlay = null
		_hint_btn.visible = not ctrl.model.data.get("hints", []).is_empty() and Settings.hints_enabled
		_pause())
	sp.progress_reset.connect(func(): _leave(""))
	center.add_child(sp)
	_overlay = root


func _dim_root() -> Control:
	var root := Control.new()
	root.theme = UiTheme.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = UiTheme.SHADE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	_layer.add_child(root)
	root.modulate.a = 0.0
	# Bind the fade to the overlay itself: the scene tree is paused while it shows.
	root.create_tween().tween_property(root, "modulate:a", 1.0, 0.25)
	return root


func _menu_overlay(title: String, items: Array) -> Control:
	var root := _dim_root()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var p := PanelContainer.new()
	center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	var t := UiTheme.label(title, 34, UiTheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	t.add_theme_font_override("font", UiTheme.spaced_font())
	v.add_child(t)
	var first := true
	for it in items:
		var b := UiTheme.button(str(it[0]), it[1], 360)
		v.add_child(b)
		if first:
			b.call_deferred("grab_focus")
			first = false
	return root


# ============================================================================ completion

func _on_completed(stats: Dictionary) -> void:
	var collected: Array = ctrl.ws.collected.keys()
	Progress.complete_level(level_id, stats, collected, _types)
	if bool(ctrl.model.data.get("finale", false)):
		_epilogue()
		return
	var root := _dim_root()
	_overlay = root
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(minf(720, get_viewport().get_visible_rect().size.x - 60), 0)
	center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	p.add_child(v)
	var t := UiTheme.label(Loc.t("complete_title").to_upper(), 20, UiTheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	t.add_theme_font_override("font", UiTheme.spaced_font())
	v.add_child(t)
	v.add_child(UiTheme.label(Loc.t("name_%s" % level_id), 40, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER))
	var insc := UiTheme.label("“%s”" % Loc.t("insc_%s" % level_id), 23, Color(UiTheme.INK, 0.85), HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(insc)
	var line := "◆ " + Loc.t("frag_found", [int(stats.get("fragments", 0)), int(stats.get("fragments_total", 0))])
	if stats.get("has_glyph", false):
		line += "      " + ("◎ " + Loc.t("glyph_found") if stats.get("glyph", false) else "○ " + Loc.t("glyph_missed"))
	v.add_child(UiTheme.label(line, 21, UiTheme.INK_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 16)
	v.add_child(h)
	h.add_child(UiTheme.button(Loc.t("to_menu"), func(): Router.to_menu(), 180))
	h.add_child(UiTheme.button(Loc.t("replay"), func(): Router.to_level(level_id, false), 180))
	var nxt := Progress.next_level(level_id)
	if nxt != "":
		var nb := UiTheme.button(Loc.t("next"), func(): Router.to_level(nxt, false), 220)
		nb.add_theme_color_override("font_color", UiTheme.GOLD)
		h.add_child(nb)
		nb.call_deferred("grab_focus")


func _epilogue() -> void:
	var s := StoryOverlay.new()
	s.dawn = true
	for i in range(1, 6):
		s.lines.append(Loc.t("epi_%d" % i))
	_layer.add_child(s)
	Audio.music("menu")
	await s.done
	Router.to_menu({"show": "credits"})


# ============================================================================ lifecycle

func on_back() -> void:
	if _overlay:
		for c in _overlay.get_children():
			if c is ConfirmBox:
				c._answer(false)
				return
		if ctrl.is_done():
			return
		_resume()
	else:
		_pause()


func on_app_pause() -> void:
	if ctrl and not ctrl.is_done():
		Progress.save_snapshot(ctrl.snapshot())
		if not get_tree().paused:
			_pause()
