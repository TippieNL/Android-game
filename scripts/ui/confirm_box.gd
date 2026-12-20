class_name ConfirmBox
extends Control
## Modal yes/no dialog that dims the screen behind it.

var _cb: Callable


static func make(text: String, yes: String, no: String, cb: Callable) -> ConfirmBox:
	var c := ConfirmBox.new()
	c._cb = cb
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.theme = UiTheme.theme()
	var dim := ColorRect.new()
	dim.color = UiTheme.SHADE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(560, 0)
	center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 26)
	p.add_child(v)
	v.add_child(UiTheme.label(text, 26, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER))
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 20)
	v.add_child(h)
	h.add_child(UiTheme.button(no, func(): c._answer(false), 200))
	var y := UiTheme.button(yes, func(): c._answer(true), 200)
	y.add_theme_color_override("font_color", UiTheme.CORAL)
	h.add_child(y)
	return c


func _answer(yes: bool) -> void:
	queue_free()
	_cb.call(yes)
