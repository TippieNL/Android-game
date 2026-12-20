class_name LevelSelect
extends PanelContainer
## World / level browser with completion, memory fragments and hidden glyphs per
## level, plus the list of discoveries. Locked levels stay visible but disabled.

signal closed
signal chosen(level_id: String)

var _body: VBoxContainer
var _showing_disc := false


func _ready() -> void:
	theme = UiTheme.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 18)
	add_child(_body)
	_build()


func _build() -> void:
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	_body.add_child(head)
	var title := UiTheme.label(Loc.t("discoveries_title" if _showing_disc else "levels_title"), 34, UiTheme.GOLD)
	title.add_theme_font_override("font", UiTheme.spaced_font())
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(title)
	var tc := Progress.total_counts()
	var summary := UiTheme.label("◆ %d/%d    ◎ %d/%d" % [tc["fragments"], tc["fragments_total"], tc["glyphs"], tc["glyphs_total"]], 22, UiTheme.INK_DIM)
	summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	summary.autowrap_mode = TextServer.AUTOWRAP_OFF
	summary.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _portrait():
		_body.add_child(summary)  # no room beside the title; sits under the header
	else:
		head.add_child(summary)
	var toggle := UiTheme.button(Loc.t("levels_title" if _showing_disc else "discoveries_title"), func():
		_showing_disc = not _showing_disc
		_build(), 240)
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(toggle)
	var close := IconButton.new("close", 60)
	close.pressed.connect(func(): closed.emit())
	head.add_child(close)
	if _showing_disc:
		_build_discoveries()
	else:
		_build_worlds()


func _scroll_height() -> float:
	return clampf(get_viewport_rect().size.y - 250.0, 300.0, 900.0)


func _portrait() -> bool:
	var s := get_viewport_rect().size
	return s.y > s.x


func _build_worlds() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, _scroll_height())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 1 if _portrait() else 4
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 16)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for wi in Progress.worlds.size():
		var w: Dictionary = Progress.worlds[wi]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.box(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.1), 18, 16))
		card.custom_minimum_size = Vector2(250, 0)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(card)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		card.add_child(v)
		v.add_child(UiTheme.label(Loc.t("world_num", [wi + 1]).to_upper(), 16, Color(UiTheme.GOLD, 0.75)))
		var wn := UiTheme.label(Loc.t("world_%s" % w["key"]), 24, UiTheme.INK)
		if not _portrait():
			wn.custom_minimum_size.y = 64  # two lines, so level rows align across cards
		v.add_child(wn)
		for id in w["levels"]:
			v.add_child(_level_button(str(id)))


func _level_button(id: String) -> Control:
	var unlocked := Progress.is_unlocked(id)
	var info := Progress.level_info(id)
	var tot: Dictionary = Progress._level_totals(id)
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 84)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not unlocked
	b.clip_text = true
	var idx := str(id).get_slice("_l", 1)
	var name := Loc.t("name_%s" % id) if unlocked else Loc.t("locked")
	var marks := ""
	if info.get("done", false):
		marks = "◆ %d/%d" % [info.get("fragments", []).size(), tot["fragments"]]
		if tot["glyphs"] > 0:
			marks += "   " + ("◎" if info.get("glyph", false) else "○")
	b.text = "%s · %s\n%s" % [idx, name, marks if marks != "" else (Loc.t("new_level") if unlocked else "")]
	b.add_theme_font_size_override("font_size", 21)
	if info.get("done", false):
		b.add_theme_color_override("font_color", UiTheme.INK)
	elif unlocked:
		b.add_theme_color_override("font_color", UiTheme.GOLD)
	b.pressed.connect(func():
		Audio.play("ui", 0.04, -6.0)
		chosen.emit(id))
	return b


func _build_discoveries() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, _scroll_height())
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 1 if _portrait() else 2
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for key in Progress.DISCOVERIES:
		var have := Progress.has_discovery(key)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.custom_minimum_size = Vector2(440, 0)
		var dot := UiTheme.label("✦" if have else "·", 30, UiTheme.GOLD if have else UiTheme.INK_DIM)
		dot.custom_minimum_size = Vector2(34, 0)
		h.add_child(dot)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiTheme.label(Loc.t("disc_%s" % key) if have else "? ? ?", 23, UiTheme.INK if have else UiTheme.INK_DIM))
		v.add_child(UiTheme.label(Loc.t("disc_%s_d" % key), 18, UiTheme.INK_DIM))
		grid.add_child(h)
