class_name SettingsPanel
extends PanelContainer
## Settings screen shared by the main menu and the pause menu. Every control writes
## straight through Settings.set_value(), which applies and persists immediately.

signal closed
signal progress_reset

var _rows: VBoxContainer
var _confirm: Control


func _ready() -> void:
	theme = UiTheme.theme()
	custom_minimum_size = Vector2(minf(760, get_viewport_rect().size.x - 32), 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 16)
	add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := UiTheme.label(Loc.t("settings_title"), 34, UiTheme.GOLD)
	title.add_theme_font_override("font", UiTheme.spaced_font())
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := IconButton.new("close", 60)
	close.pressed.connect(func(): closed.emit())
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, clampf(get_viewport_rect().size.y - 250.0, 300.0, 900.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 14)
	scroll.add_child(_rows)
	_build()


func _build() -> void:
	_section("set_audio")
	_slider("set_music", "music_volume", 0.0, 1.0)
	_slider("set_sfx", "sfx_volume", 0.0, 1.0)
	_slider("set_ambience", "ambience_volume", 0.0, 1.0)
	_section("set_display")
	_choice("set_quality", "quality", [Loc.t("q_low"), Loc.t("q_medium"), Loc.t("q_high")], [0, 1, 2])
	_toggle("set_adaptive", "adaptive_resolution")
	_toggle("set_battery", "battery_saver")
	if OS.has_feature("mobile"):
		_choice("set_orientation", "orientation", [Loc.t("or_landscape"), Loc.t("or_auto"), Loc.t("or_portrait")], ["landscape", "auto", "portrait"])
	_section("set_controls")
	_slider("set_sensitivity", "sensitivity", 0.5, 1.6)
	_toggle("set_haptics", "haptics")
	_toggle("set_hints", "hints_enabled")
	var codes: Array = Loc.LANGUAGES.keys()
	var names: Array = []
	for c in codes:
		names.append(Loc.LANGUAGES[c])
	_choice("set_language", "language", names, codes, func(v): Loc.set_language(str(v)))
	_section("set_progress")
	var reset := UiTheme.button(Loc.t("set_reset"), _ask_reset, 300)
	reset.add_theme_color_override("font_color", UiTheme.CORAL)
	_rows.add_child(reset)
	var ver := UiTheme.label("v%s" % ProjectSettings.get_setting("application/config/version", "1.0.0"), 18, UiTheme.INK_DIM)
	_rows.add_child(ver)


func _section(key: String) -> void:
	var l := UiTheme.label(Loc.t(key).to_upper(), 18, Color(UiTheme.GOLD, 0.8))
	l.add_theme_font_override("font", UiTheme.spaced_font())
	_rows.add_child(l)


func _row(key: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	var l := UiTheme.label(Loc.t(key), 24)
	l.custom_minimum_size = Vector2(300, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	_rows.add_child(h)
	return h


func _slider(key: String, prop: String, lo: float, hi: float) -> void:
	var h := _row(key)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.01
	s.value = float(Settings.get(prop))
	s.custom_minimum_size = Vector2(300, 48)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v): Settings.set_value(prop, v))
	s.drag_ended.connect(func(_c): Audio.play("tick", 0.1, -6.0))
	h.add_child(s)


func _toggle(key: String, prop: String) -> void:
	var h := _row(key)
	var c := CheckButton.new()
	c.button_pressed = bool(Settings.get(prop))
	c.focus_mode = Control.FOCUS_NONE
	c.toggled.connect(func(on):
		Audio.play("tick", 0.05, -6.0)
		Settings.set_value(prop, on))
	h.add_child(c)


func _choice(key: String, prop: String, labels: Array, values: Array, extra := Callable()) -> void:
	var h := _row(key)
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(300, 60)
	o.focus_mode = Control.FOCUS_NONE
	for i in labels.size():
		o.add_item(str(labels[i]), i)
	var cur = Settings.get(prop)
	if prop == "language":
		cur = Loc.lang
	o.selected = maxi(values.find(cur), 0)
	o.item_selected.connect(func(i):
		Audio.play("tick", 0.05, -6.0)
		if extra.is_valid():
			extra.call(values[i])
		else:
			Settings.set_value(prop, values[i]))
	h.add_child(o)


func _ask_reset() -> void:
	if _confirm:
		return
	_confirm = ConfirmBox.make(Loc.t("reset_confirm"), Loc.t("confirm_yes"), Loc.t("confirm_no"), func(yes: bool):
		_confirm = null
		if yes:
			Progress.reset()
			progress_reset.emit())
	get_parent().add_child(_confirm)
