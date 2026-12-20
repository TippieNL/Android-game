extends Control
## Boot splash: dark sky, the title breathing in, then the main menu. Settings,
## localisation, save data and audio buses are already initialised by autoloads.


func _ready() -> void:
	theme = UiTheme.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("0a0e1e")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	center.add_child(v)
	var t := UiTheme.label("ECHOES", 64, UiTheme.INK, HORIZONTAL_ALIGNMENT_CENTER)
	t.add_theme_font_override("font", UiTheme.title_font())
	v.add_child(t)
	var s := UiTheme.label(Loc.t("title_sub").to_upper(), 22, UiTheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	s.add_theme_font_override("font", UiTheme.spaced_font())
	v.add_child(s)
	v.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(v, "modulate:a", 1.0, 0.9)
	tw.tween_interval(0.8)
	await tw.finished
	Router.to_menu()
