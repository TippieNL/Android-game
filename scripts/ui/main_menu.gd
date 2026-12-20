extends Node
## Main menu: a live, non-interactive diorama of the furthest world reached behind a
## minimal title column (Continue, New Game, Levels, Settings, Credits).

var _bg: LevelController
var _layer: CanvasLayer
var _root: Control
var _column: VBoxContainer
var _panel: Control
var _drift := 0.0
var _was_portrait := false


func _ready() -> void:
	Settings.in_game = false
	get_tree().paused = false
	_layer = CanvasLayer.new()
	_layer.layer = 10
	add_child(_layer)
	_build_background()
	_build_ui()
	Loc.changed.connect(_build_ui)
	var world_key := _bg_world_key()
	Audio.music("menu")
	Audio.ambience(world_key)
	if Router.params.get("show", "") == "credits":
		_open_credits()
	elif Router.params.get("show", "") == "levels":
		_open_levels()


func _bg_world_key() -> String:
	var lvl := Progress.continue_level()
	var w := Progress.world_of(lvl) if lvl != "" else 1
	return str(Progress.worlds[w - 1]["key"]) if w - 1 < Progress.worlds.size() else "foundations"


func _build_background() -> void:
	var lvl := Progress.continue_level()
	var w := Progress.world_of(lvl) if lvl != "" else 1
	var first := str(Progress.worlds[w - 1]["levels"][0]) if w - 1 < Progress.worlds.size() else "w1_l1"
	_bg = LevelController.new()
	_bg.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_bg)
	_bg.setup(Progress.level_path(first), {}, Settings.quality)
	_bg.lock_input(true)
	_frame_background()
	get_viewport().size_changed.connect(_frame_background)


func _frame_background() -> void:
	# Keep the diorama clear of the title column: right side in landscape, top in portrait.
	if _bg == null or _bg.rig == null:
		return
	if _root and _portrait() != _was_portrait and _panel == null:
		_build_ui()  # orientation flipped: relayout the title column
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var s := _bg.rig.base_size * _menu_zoom()
	if _portrait():
		_bg.rig.pan_target = Vector2(0.0, -s * 0.2)
	else:
		_bg.rig.pan_target = Vector2(-s * aspect * 0.17, 0.0)


func _process(delta: float) -> void:
	# Slow, subtle camera breathing behind the menu.
	_drift += delta
	if _bg and _bg.rig:
		_bg.rig.zoom_target = _menu_zoom() + 0.025 * sin(_drift * 0.25)


func _menu_zoom() -> float:
	return 1.05 if _portrait() else 1.3


func _portrait() -> bool:
	var s := get_viewport().get_visible_rect().size
	return s.y > s.x


func _build_ui() -> void:
	if _root:
		_root.queue_free()
	_panel = null
	_was_portrait = _portrait()
	_root = Control.new()
	_root.theme = UiTheme.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)
	var shade := TextureRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.02, 0.03, 0.09, 0.78), Color(0.02, 0.03, 0.09, 0.0)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0.5) if not _portrait() else Vector2(0.5, 1.0)
	gt.fill_to = Vector2(0.62, 0.5) if not _portrait() else Vector2(0.5, 0.35)
	shade.texture = gt
	_root.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 64 if side == "left" else 40)
	_root.add_child(margin)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 10)
	_column.alignment = BoxContainer.ALIGNMENT_CENTER if not _portrait() else BoxContainer.ALIGNMENT_END
	_column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if not _portrait() else Control.SIZE_SHRINK_CENTER
	margin.add_child(_column)
	var t1 := UiTheme.label("ECHOES", 66, UiTheme.INK)
	t1.add_theme_font_override("font", UiTheme.title_font())
	t1.autowrap_mode = TextServer.AUTOWRAP_OFF
	_column.add_child(t1)
	var t2 := UiTheme.label(Loc.t("title_sub").to_upper(), 26, UiTheme.GOLD)
	t2.add_theme_font_override("font", UiTheme.spaced_font())
	t2.autowrap_mode = TextServer.AUTOWRAP_OFF
	_column.add_child(t2)
	var tag := UiTheme.label(Loc.t("tagline"), 20, UiTheme.INK_DIM)
	tag.custom_minimum_size = Vector2(420, 0)
	_column.add_child(tag)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	_column.add_child(spacer)
	var first: Button = null
	if Progress.has_continue():
		first = UiTheme.button(Loc.t("menu_continue"), _continue)
		first.add_theme_color_override("font_color", UiTheme.GOLD)
		_column.add_child(first)
	var ng := UiTheme.button(Loc.t("menu_new"), _new_game)
	_column.add_child(ng)
	_column.add_child(UiTheme.button(Loc.t("menu_levels"), _open_levels))
	_column.add_child(UiTheme.button(Loc.t("menu_settings"), _open_settings))
	_column.add_child(UiTheme.button(Loc.t("menu_credits"), _open_credits))
	if not OS.has_feature("mobile") and not OS.has_feature("web"):
		_column.add_child(UiTheme.button(Loc.t("menu_quit"), func(): get_tree().quit()))
	var tc := Progress.total_counts()
	if tc["done"] > 0:
		var stat := UiTheme.label("%s  %d/%d     ◆ %d/%d     ◎ %d/%d" % [Loc.t("passages"), tc["done"], Progress.order.size(), tc["fragments"], tc["fragments_total"], tc["glyphs"], tc["glyphs_total"]], 18, UiTheme.INK_DIM)
		_column.add_child(stat)
	(first if first else ng).call_deferred("grab_focus")
	_column.modulate.a = 0.0
	create_tween().tween_property(_column, "modulate:a", 1.0, 0.8).set_delay(0.2)


func _continue() -> void:
	var snap: Dictionary = Progress.data.get("snapshot", {})
	var lvl := Progress.continue_level()
	Router.to_level(lvl, not snap.is_empty() and str(snap.get("level", "")) == lvl)


func _new_game() -> void:
	if Progress.data.get("started", false) and Progress.total_counts()["done"] > 0:
		_root.add_child(ConfirmBox.make(Loc.t("confirm_new"), Loc.t("confirm_yes"), Loc.t("confirm_no"), func(yes: bool):
			if yes:
				_start_new()))
	else:
		_start_new()


func _start_new() -> void:
	Progress.start_new_game()
	_column.visible = false
	var s := StoryOverlay.new()
	for i in range(1, 5):
		s.lines.append(Loc.t("pro_%d" % i))
	_root.add_child(s)
	await s.done
	Router.to_level(Progress.order[0])


func _show_panel(p: Control) -> void:
	if _panel:
		_panel.queue_free()
	_panel = p
	_column.visible = false
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	center.add_child(p)
	p.tree_exited.connect(func():
		if is_instance_valid(center):
			center.queue_free())
	p.modulate.a = 0.0
	create_tween().tween_property(p, "modulate:a", 1.0, 0.25)


func _close_panel() -> void:
	if _panel:
		_panel.queue_free()
		_panel = null
	Audio.play("ui_back", 0.04, -6.0)
	_column.visible = true


func _open_levels() -> void:
	var ls := LevelSelect.new()
	ls.custom_minimum_size = Vector2(minf(1180, get_viewport().get_visible_rect().size.x - 60), 0)
	ls.closed.connect(_close_panel)
	ls.chosen.connect(func(id):
		var snap := Progress.get_snapshot(id)
		Router.to_level(id, not snap.is_empty()))
	_show_panel(ls)


func _open_settings() -> void:
	var sp := SettingsPanel.new()
	sp.closed.connect(_close_panel)
	sp.progress_reset.connect(func(): _build_ui())
	_show_panel(sp)


func _open_credits() -> void:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(minf(760, get_viewport().get_visible_rect().size.x - 32), 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UiTheme.label(Loc.t("menu_credits"), 34, UiTheme.GOLD)
	title.add_theme_font_override("font", UiTheme.spaced_font())
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := IconButton.new("close", 60)
	close.pressed.connect(_close_panel)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, clampf(get_viewport().get_visible_rect().size.y - 260.0, 300.0, 900.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var body := UiTheme.label(Loc.t("credits_body") + "\n\n" + Engine.get_license_text().get_slice("\n\n", 0), 20, UiTheme.INK)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scroll.add_child(body)
	_show_panel(p)


func on_back() -> void:
	for c in _root.get_children():
		if c is ConfirmBox:
			c._answer(false)
			return
	if _panel:
		_close_panel()
	else:
		get_tree().quit()


func on_app_pause() -> void:
	Progress.save_game()
