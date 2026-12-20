class_name IconButton
extends Button
## Round HUD button with a vector icon drawn in code (no image assets needed).
## kinds: pause, hint, rot_l, rot_r, back, close, restart, play

var kind := "pause"
var glow := 0.0


func _init(icon_kind := "pause", diameter := 76.0) -> void:
	kind = icon_kind
	custom_minimum_size = Vector2(diameter, diameter)
	focus_mode = Control.FOCUS_NONE
	var n := UiTheme.box(Color(0.04, 0.06, 0.14, 0.45), Color(1, 1, 1, 0.18), int(diameter * 0.5), 0)
	var h := UiTheme.box(Color(0.08, 0.1, 0.2, 0.6), Color(UiTheme.GOLD, 0.6), int(diameter * 0.5), 0)
	var p := UiTheme.box(Color(UiTheme.GOLD, 0.25), UiTheme.GOLD, int(diameter * 0.5), 0)
	add_theme_stylebox_override("normal", n)
	add_theme_stylebox_override("hover", h)
	add_theme_stylebox_override("pressed", p)
	add_theme_stylebox_override("hover_pressed", p)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	add_theme_stylebox_override("disabled", n)
	pressed.connect(func(): Audio.play("ui", 0.05, -8.0))


func _process(_d: float) -> void:
	if glow > 0.0:
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.22
	var col := UiTheme.INK if not disabled else Color(UiTheme.INK, 0.35)
	var w := maxf(3.0, size.x * 0.045)
	if glow > 0.0:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 260.0)
		draw_arc(c, size.x * 0.5 - 2.0, 0.0, TAU, 48, Color(UiTheme.GOLD, glow * (0.35 + 0.4 * pulse)), 3.0, true)
	match kind:
		"pause":
			draw_rect(Rect2(c + Vector2(-r * 0.72, -r), Vector2(r * 0.48, r * 2.0)), col)
			draw_rect(Rect2(c + Vector2(r * 0.24, -r), Vector2(r * 0.48, r * 2.0)), col)
		"play":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.6, -r), c + Vector2(r, 0), c + Vector2(-r * 0.6, r)]), col)
		"hint":
			draw_arc(c, r * 1.05, 0.0, TAU, 40, Color(col, 0.6), w * 0.7, true)
			draw_circle(c, r * 0.42, UiTheme.GOLD)
			for i in 4:
				var a := i * PI * 0.5 + PI * 0.25
				draw_line(c + Vector2.from_angle(a) * r * 0.62, c + Vector2.from_angle(a) * r * 0.86, UiTheme.GOLD, w * 0.6, true)
		"rot_l", "rot_r":
			var s := -1.0 if kind == "rot_l" else 1.0
			var a0 := -PI * 0.85
			var a1 := PI * 0.35
			draw_arc(c, r, a0, a1, 28, col, w, true)
			var tip_a := a1 if s > 0 else a0
			var tip := c + Vector2.from_angle(tip_a) * r
			var tangent := Vector2.from_angle(tip_a + PI * 0.5 * s)
			var normal := Vector2.from_angle(tip_a)
			draw_colored_polygon(PackedVector2Array([tip + tangent * r * 0.55, tip + normal * r * 0.42, tip - normal * r * 0.42]), col)
		"back":
			draw_polyline(PackedVector2Array([c + Vector2(r * 0.4, -r), c + Vector2(-r * 0.5, 0), c + Vector2(r * 0.4, r)]), col, w, true)
		"close":
			draw_line(c + Vector2(-r, -r) * 0.8, c + Vector2(r, r) * 0.8, col, w, true)
			draw_line(c + Vector2(r, -r) * 0.8, c + Vector2(-r, r) * 0.8, col, w, true)
		"restart":
			draw_arc(c, r, -PI * 0.3, PI * 1.45, 28, col, w, true)
			var tip2 := c + Vector2.from_angle(-PI * 0.3) * r
			draw_colored_polygon(PackedVector2Array([tip2 + Vector2(r * 0.5, -r * 0.1), tip2 + Vector2(-r * 0.25, -r * 0.45), tip2 + Vector2(-r * 0.05, r * 0.4)]), col)
