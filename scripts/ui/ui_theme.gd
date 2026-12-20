class_name UiTheme
extends RefCounted
## Builds the shared UI theme in code (no binary theme assets): translucent midnight
## panels, warm ivory type, gold focus accents, large touch-friendly controls.

const INK := Color("f3ead8")
const INK_DIM := Color(0.95, 0.92, 0.85, 0.55)
const GOLD := Color("f2c46b")
const CORAL := Color("ee8a6a")
const PANEL := Color(0.05, 0.07, 0.16, 0.82)
const PANEL_EDGE := Color(0.95, 0.86, 0.62, 0.20)
const SHADE := Color(0.02, 0.03, 0.08, 0.55)

static var _theme: Theme
static var _title_font: FontVariation
static var _light_font: FontVariation


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 24
	var base := ThemeDB.fallback_font

	# Buttons -----------------------------------------------------------------
	var normal := box(Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.16), 16)
	var hover := box(Color(1, 1, 1, 0.13), Color(GOLD, 0.55), 16)
	var pressed := box(Color(GOLD.r, GOLD.g, GOLD.b, 0.24), GOLD, 16)
	var disabled := box(Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.06), 16)
	var focus := box(Color(0, 0, 0, 0), Color(GOLD, 0.85), 16)
	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("hover", cls, hover)
		t.set_stylebox("pressed", cls, pressed)
		t.set_stylebox("hover_pressed", cls, pressed)
		t.set_stylebox("disabled", cls, disabled)
		t.set_stylebox("focus", cls, focus)
		t.set_color("font_color", cls, INK)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, GOLD)
		t.set_color("font_hover_pressed_color", cls, GOLD)
		t.set_color("font_focus_color", cls, INK)
		t.set_color("font_disabled_color", cls, Color(INK, 0.3))
		t.set_font_size("font_size", cls, 25)
	t.set_constant("h_separation", "Button", 14)

	# Panels and labels ----------------------------------------------------------
	t.set_stylebox("panel", "PanelContainer", box(PANEL, PANEL_EDGE, 26, 30))
	t.set_stylebox("panel", "Panel", box(PANEL, PANEL_EDGE, 26, 0))
	t.set_color("font_color", "Label", INK)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.35))
	t.set_constant("shadow_offset_y", "Label", 2)
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("line_spacing", "Label", 4)
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_font_size("normal_font_size", "RichTextLabel", 24)

	# Sliders --------------------------------------------------------------------
	var track := box(Color(1, 1, 1, 0.12), Color(0, 0, 0, 0), 6, 0)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var fill := box(Color(GOLD, 0.75), Color(0, 0, 0, 0), 6, 0)
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	t.set_icon("grabber", "HSlider", _disc_texture(30, INK, GOLD))
	t.set_icon("grabber_highlight", "HSlider", _disc_texture(30, Color.WHITE, GOLD))
	t.set_icon("grabber_disabled", "HSlider", _disc_texture(30, INK_DIM, INK_DIM))

	# Toggles ---------------------------------------------------------------------
	for cls in ["CheckButton"]:
		t.set_icon("checked", cls, _switch_texture(true))
		t.set_icon("unchecked", cls, _switch_texture(false))
		t.set_icon("checked_disabled", cls, _switch_texture(true))
		t.set_icon("unchecked_disabled", cls, _switch_texture(false))
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
			t.set_stylebox(st, cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, INK)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, INK)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, INK)
		t.set_font_size("font_size", cls, 24)

	# Popups (OptionButton) -----------------------------------------------------------
	t.set_stylebox("panel", "PopupMenu", box(Color(0.06, 0.08, 0.18, 0.97), PANEL_EDGE, 14, 10))
	t.set_stylebox("hover", "PopupMenu", box(Color(GOLD, 0.18), Color(0, 0, 0, 0), 10, 6))
	t.set_color("font_color", "PopupMenu", INK)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_font_size("font_size", "PopupMenu", 26)
	t.set_constant("v_separation", "PopupMenu", 18)

	# Scrolling ----------------------------------------------------------------------
	var sb := box(Color(1, 1, 1, 0.04), Color(0, 0, 0, 0), 4, 0)
	var grab := box(Color(1, 1, 1, 0.22), Color(0, 0, 0, 0), 4, 0)
	t.set_stylebox("scroll", "VScrollBar", sb)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab)

	_title_font = FontVariation.new()
	_title_font.base_font = base
	_title_font.spacing_glyph = 7
	_title_font.variation_embolden = 0.35
	_light_font = FontVariation.new()
	_light_font.base_font = base
	_light_font.spacing_glyph = 2
	_theme = t
	return t


static func title_font() -> Font:
	theme()
	return _title_font


static func spaced_font() -> Font:
	theme()
	return _light_font


static func box(bg: Color, edge: Color, radius := 14, margin := 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(2 if edge.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.corner_detail = 6
	s.anti_aliasing = true
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	return s


static func label(text: String, size := 24, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, cb: Callable, min_w := 320.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 58)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func():
		Audio.play("ui", 0.04, -6.0)
		cb.call())
	return b


static func _disc_texture(d: int, fill: Color, ring: Color) -> ImageTexture:
	var img := Image.create_empty(d, d, false, Image.FORMAT_RGBA8)
	var c := Vector2(d, d) * 0.5
	for y in d:
		for x in d:
			var r := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a := clampf(d * 0.5 - r, 0.0, 1.0)
			var col := ring if r > d * 0.5 - 3.0 else fill
			img.set_pixel(x, y, Color(col, a))
	return ImageTexture.create_from_image(img)


static func _switch_texture(on: bool) -> ImageTexture:
	var w := 64
	var h := 34
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var track := Color(GOLD, 0.8) if on else Color(1, 1, 1, 0.18)
	var knob_x := w - h * 0.5 if on else h * 0.5
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var cx := clampf(p.x, h * 0.5, w - h * 0.5)
			var dt := p.distance_to(Vector2(cx, h * 0.5))
			var a := clampf(h * 0.5 - dt, 0.0, 1.0)
			var col := Color(track, track.a * a)
			var dk := p.distance_to(Vector2(knob_x, h * 0.5))
			var ka := clampf(h * 0.5 - 4.0 - dk, 0.0, 1.0)
			if ka > 0.0:
				col = col.lerp(Color(INK, 1.0), ka)
				col.a = maxf(col.a, ka)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)
