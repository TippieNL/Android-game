class_name StoryOverlay
extends Control
## Full-screen sequence of short story lines (prologue / epilogue). Lines fade in one
## after another; a tap advances, and the overlay calls `done` after the last line.

signal done

var lines: Array[String] = []
var dawn := false
var _label: Label
var _hint: Label
var _i := -1
var _busy := false
var _bg: TextureRect


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiTheme.theme()
	_bg = TextureRect.new()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.stretch_mode = TextureRect.STRETCH_SCALE
	_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var g := Gradient.new()
	if dawn:
		g.colors = PackedColorArray([Color("1b1640"), Color("6a4c8c"), Color("ee8a6a"), Color("f6d79a")])
		g.offsets = PackedFloat32Array([0.0, 0.45, 0.8, 1.0])
	else:
		g.colors = PackedColorArray([Color("070a18"), Color("141a3a"), Color("2a2550")])
		g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 1.0)
	_bg.texture = gt
	add_child(_bg)
	var motes := CPUParticles2D.new()
	motes.amount = 60 if dawn else 30
	motes.lifetime = 9.0
	motes.preprocess = 6.0
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = Vector2(900, 30)
	motes.direction = Vector2(0, -1)
	motes.spread = 25.0
	motes.gravity = Vector2.ZERO
	motes.initial_velocity_min = 18.0
	motes.initial_velocity_max = 46.0
	motes.scale_amount_min = 1.5
	motes.scale_amount_max = 4.0
	motes.color = Color(UiTheme.GOLD, 0.7)
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	motes.color_ramp = ramp
	add_child(motes)
	resized.connect(func(): motes.position = Vector2(size.x * 0.5, size.y + 20))
	motes.position = Vector2(get_viewport_rect().size.x * 0.5, get_viewport_rect().size.y + 20)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_label = UiTheme.label("", 34, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_label.custom_minimum_size = Vector2(minf(980, get_viewport_rect().size.x - 80), 0)
	_label.add_theme_font_override("font", UiTheme.spaced_font())
	_label.modulate.a = 0.0
	center.add_child(_label)
	_hint = UiTheme.label(Loc.t("tap_continue"), 18, UiTheme.INK_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -96.0
	_hint.offset_bottom = -60.0
	_hint.modulate.a = 0.0
	add_child(_hint)
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.8)
	await tw.finished
	_next()


func _gui_input(e: InputEvent) -> void:
	var tap: bool = (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed)
	if tap:
		accept_event()
		_next()


func _next() -> void:
	if _busy:
		return
	_busy = true
	if _i >= 0:
		var out := create_tween()
		out.tween_property(_label, "modulate:a", 0.0, 0.5)
		await out.finished
	_i += 1
	if _i >= lines.size():
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 0.9)
		await tw.finished
		done.emit()
		queue_free()
		return
	_label.text = lines[_i]
	Audio.play("note", 0.0, -10.0, [1.0, 1.122, 1.335, 1.498, 2.0][_i % 5])
	var tw2 := create_tween()
	tw2.tween_property(_label, "modulate:a", 1.0, 1.1)
	tw2.parallel().tween_property(_hint, "modulate:a", 0.8, 1.6)
	await tw2.finished
	_busy = false
