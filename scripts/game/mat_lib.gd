class_name MatLib
extends RefCounted
## Shared materials. Everything in a level uses a handful of shader instances so the
## renderer batches well on mobile GPUs.

const ARCH := preload("res://shaders/architecture.gdshader")
const GLOW := preload("res://shaders/glow.gdshader")
const GHOST := preload("res://shaders/ghost.gdshader")
const NERA := preload("res://shaders/nera.gdshader")
const SKY := preload("res://shaders/sky.gdshader")

static var _cache := {}
static var _pal: Dictionary = {}
static var _fog := Vector2(-1.0, -8.0)
static var quad_mesh: QuadMesh


static func configure(pal: Dictionary, fog_top: float, fog_bottom: float) -> void:
	_cache.clear()
	_pal = pal
	_fog = Vector2(fog_top, fog_bottom)


static func _apply_common(m: ShaderMaterial) -> void:
	m.set_shader_parameter("sky_top", _pal.get("sky_top", Color.BLACK))
	m.set_shader_parameter("sky_mid", _pal.get("sky_mid", Color.BLACK))
	m.set_shader_parameter("sky_bottom", _pal.get("sky_bottom", Color.BLACK))
	m.set_shader_parameter("fog_top", _fog.x)
	m.set_shader_parameter("fog_bottom", _fog.y)
	m.set_shader_parameter("glow_color", _pal.get("glow", Color.WHITE))


## Vertex-coloured block material. `unique` gives an own instance (for dissolve).
static func arch(unique := false) -> ShaderMaterial:
	if not unique and _cache.has("arch"):
		return _cache["arch"]
	var m := ShaderMaterial.new()
	m.shader = ARCH
	_apply_common(m)
	if not unique:
		_cache["arch"] = m
	return m


## Flat-tinted material for primitive decor meshes.
static func decor(color: Color, emissive := 0.0, bg := 0.0) -> ShaderMaterial:
	var k := "decor_%s_%.2f_%.2f" % [color.to_html(), emissive, bg]
	if _cache.has(k):
		return _cache[k]
	var m := ShaderMaterial.new()
	m.shader = ARCH
	_apply_common(m)
	m.set_shader_parameter("use_vertex_color", 0.0)
	m.set_shader_parameter("use_uv_details", 0.0)
	m.set_shader_parameter("tint", color)
	m.set_shader_parameter("grain", 0.015)
	m.set_shader_parameter("bg_mix", bg)
	if emissive > 0.0:
		m.set_shader_parameter("glow_color", color)
		m.set_shader_parameter("glow_strength", emissive)
	_cache[k] = m
	return m


static func decor_named(mat: String, emissive := 0.0) -> ShaderMaterial:
	return decor(Palettes.material_color(_pal, mat), emissive if emissive > 0.0 else (1.6 if mat == "glow" else 0.0))


static func glow(color: Color, intensity := 1.0, unique := false) -> ShaderMaterial:
	var k := "glow_%s_%.2f" % [color.to_html(), intensity]
	if not unique and _cache.has(k):
		return _cache[k]
	var m := ShaderMaterial.new()
	m.shader = GLOW
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("intensity", intensity)
	m.render_priority = 2
	if not unique:
		_cache[k] = m
	return m


static func ghost(color: Color, alpha := 0.6) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = GHOST
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("alpha", alpha)
	m.render_priority = 1
	return m


static func quad() -> QuadMesh:
	if quad_mesh == null:
		quad_mesh = QuadMesh.new()
		quad_mesh.size = Vector2.ONE
	return quad_mesh


## A camera-facing additive glow sprite.
static func glow_sprite(color: Color, size: float, intensity := 1.0, unique := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = quad()
	mi.material_override = glow(color, intensity, unique)
	mi.scale = Vector3.ONE * size
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
