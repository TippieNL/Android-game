class_name WorldEnv
extends Node3D
## Lighting, environment and atmospheric particles for a world palette, scaled by the
## graphics quality setting (0 = low, 1 = medium, 2 = high).

var env: Environment
var light: DirectionalLight3D
var motes: CPUParticles3D


func setup(pal: Dictionary, quality: int, bounds: AABB) -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = pal["sky_top"]
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = pal["ambient"]
	env.ambient_light_energy = pal["ambient_energy"]
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = quality >= 1
	env.glow_intensity = 0.55
	env.glow_strength = 0.9
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	we.environment = env
	add_child(we)

	light = DirectionalLight3D.new()
	light.light_color = pal["light"]
	light.light_energy = pal["light_energy"]
	var lv: Vector3 = pal["light_vec"]
	light.basis = Basis.looking_at(-lv.normalized(), Vector3.UP if absf(lv.normalized().y) < 0.99 else Vector3.FORWARD)
	light.shadow_enabled = quality >= 1
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	light.shadow_blur = 1.5
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 120.0
	light.shadow_opacity = 0.75
	add_child(light)

	if quality >= 1:
		_build_motes(pal, bounds, 28 if quality == 1 else 48)


func _build_motes(pal: Dictionary, bounds: AABB, amount: int) -> void:
	motes = CPUParticles3D.new()
	motes.amount = amount
	motes.lifetime = 14.0
	motes.preprocess = 14.0
	motes.mesh = MatLib.quad()
	motes.material_override = MatLib.glow(pal["dust"], 0.55)
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	var b := bounds.grow(2.0)
	motes.position = b.get_center()
	motes.emission_box_extents = b.size * 0.5
	motes.direction = Vector3(0.2, 1, 0.1)
	motes.spread = 25.0
	motes.gravity = Vector3.ZERO
	motes.initial_velocity_min = 0.05
	motes.initial_velocity_max = 0.18
	motes.scale_amount_min = 0.06
	motes.scale_amount_max = 0.16
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.2, 1.0))
	curve.add_point(Vector2(0.8, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	motes.scale_amount_curve = curve
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
