class_name Nera
extends Node3D
## NERA, the small traveller. Fully procedural geometry and animation:
## idle breathing, walking (stride driven by real distance), turning, interacting,
## climbing, falling, appearing and celebrating. Her companion light, Lumen,
## doubles as the hint pointer.

enum State { IDLE, WALK, CLIMB, FALL, CELEBRATE, INTERACT }

const BLOB := preload("res://shaders/blob_shadow.gdshader")

var state := State.IDLE
var body: Node3D
var head: Node3D
var cloak: MeshInstance3D
var foot_l: Node3D
var foot_r: Node3D
var lumen: Node3D
var lumen_glow: MeshInstance3D
var blob: MeshInstance3D
var _mats: Array[ShaderMaterial] = []
var _cloak_mat: ShaderMaterial
var _t := 0.0
var _stride := 0.0
var _walk_blend := 0.0
var _climb_blend := 0.0
var _up := Vector3.UP
var _up_target := Vector3.UP
var _fwd := Vector3(0, 0, 1)
var _fwd_target := Vector3(0, 0, 1)
var _pos := Vector3.ZERO
var _lumen_home := Vector3(0.3, 0.78, -0.12)
var _lumen_target: Variant = null  # world position or null
var _lumen_pos := Vector3.ZERO
var _look_cam := 0.0
var _flash := 0.0
var _spin := 0.0
var _hop := 0.0
var _lean := 0.0
var airborne := false  # set by the controller while on a ladder: hides the ground shadow


func _ready() -> void:
	_build()
	_lumen_pos = to_global(_lumen_home)


func _nera_mat(top: Color, bottom: Color, ylo: float, yhi: float, rim := 0.55, hem := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = MatLib.NERA
	m.set_shader_parameter("top_color", top)
	m.set_shader_parameter("bottom_color", bottom)
	m.set_shader_parameter("y_low", ylo)
	m.set_shader_parameter("y_high", yhi)
	m.set_shader_parameter("rim_strength", rim)
	m.set_shader_parameter("hem_strength", hem)
	m.set_shader_parameter("hem_height", 0.07)
	_mats.append(m)
	return m


func _part(mesh: Mesh, mat: Material, pos: Vector3, scl := Vector3.ONE, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	(parent if parent else body).add_child(mi)
	return mi


func _build() -> void:
	var c := Palettes.NERA
	blob = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 0.75)
	q.orientation = PlaneMesh.FACE_Y
	blob.mesh = q
	var bm := ShaderMaterial.new()
	bm.shader = BLOB
	blob.material_override = bm
	blob.position = Vector3(0, 0.012, 0)
	blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(blob)

	body = Node3D.new()
	add_child(body)

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.085
	cyl.bottom_radius = 0.27
	cyl.height = 0.5
	cyl.radial_segments = 28
	cyl.rings = 3
	_cloak_mat = _nera_mat(c["cloak_top"], c["cloak_bottom"], -0.25, 0.25, 0.6, 1.4)
	cloak = _part(cyl, _cloak_mat, Vector3(0, 0.25, 0))

	var hem := TorusMesh.new()
	hem.inner_radius = 0.255
	hem.outer_radius = 0.285
	hem.rings = 32
	hem.ring_segments = 6
	_part(hem, MatLib.decor(c["seam"], 2.2), Vector3(0, 0.02, 0), Vector3(1, 0.6, 1))

	var mantle := CylinderMesh.new()
	mantle.top_radius = 0.1
	mantle.bottom_radius = 0.2
	mantle.height = 0.14
	mantle.radial_segments = 24
	var hood_mat := _nera_mat(c["cloak_top"], c["hood"], -0.07, 0.07, 0.5)
	_part(mantle, hood_mat, Vector3(0, 0.46, 0))

	head = Node3D.new()
	head.position = Vector3(0, 0.6, 0)
	body.add_child(head)
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 24
	sph.rings = 12
	var hood2 := _nera_mat(c["hood"], c["cloak_top"], -0.5, 0.5, 0.55)
	_part(sph, hood2, Vector3(0, 0.0, -0.015), Vector3(0.33, 0.33, 0.34), head)
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.5
	tip.height = 1.0
	tip.radial_segments = 16
	var tip_mi := _part(tip, hood2, Vector3(0, 0.13, -0.1), Vector3(0.2, 0.38, 0.2), head)
	tip_mi.rotation_degrees = Vector3(-38, 0, 0)
	var mask_mat := _nera_mat(c["mask"], c["mask"], -0.5, 0.5, 0.15)
	_part(sph, mask_mat, Vector3(0, -0.012, 0.1), Vector3(0.2, 0.21, 0.12), head)
	var eye := SphereMesh.new()
	eye.radius = 0.5
	eye.height = 1.0
	eye.radial_segments = 10
	eye.rings = 5
	var eye_mat := MatLib.decor(c["eyes"], 2.6)
	_part(eye, eye_mat, Vector3(-0.045, 0.0, 0.158), Vector3(0.042, 0.05, 0.03), head)
	_part(eye, eye_mat, Vector3(0.045, 0.0, 0.158), Vector3(0.042, 0.05, 0.03), head)

	var foot_mat := _nera_mat(c["feet"], c["feet"], -0.5, 0.5, 0.2)
	foot_l = Node3D.new()
	foot_r = Node3D.new()
	body.add_child(foot_l)
	body.add_child(foot_r)
	_part(sph, foot_mat, Vector3.ZERO, Vector3(0.08, 0.05, 0.12), foot_l)
	_part(sph, foot_mat, Vector3.ZERO, Vector3(0.08, 0.05, 0.12), foot_r)

	lumen = Node3D.new()
	lumen.top_level = true
	add_child(lumen)
	var gem := SphereMesh.new()
	gem.radius = 0.05
	gem.height = 0.13
	gem.radial_segments = 4
	gem.rings = 2
	var lm := MeshInstance3D.new()
	lm.mesh = gem
	lm.material_override = MatLib.decor(c["seam"], 3.0)
	lumen.add_child(lm)
	lumen_glow = MatLib.glow_sprite(c["seam"], 0.7, 0.75, true)
	lumen.add_child(lumen_glow)
	_set_shadow_cast(self)


func _set_shadow_cast(n: Node) -> void:
	for ch in n.get_children():
		if ch is GeometryInstance3D and ch != blob and ch.get_parent() != lumen:
			(ch as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_set_shadow_cast(ch)


# ----------------------------------------------------------------------------- control

## Place her feet at `pos` standing on a surface with normal `up`.
func set_pose(pos: Vector3, up: Vector3, instant := false) -> void:
	_pos = pos
	_up_target = up.normalized()
	if instant:
		_up = _up_target
		_apply_basis()
	position = pos


func face(dir: Vector3, instant := false) -> void:
	var d := dir - _up_target * dir.dot(_up_target)
	if d.length_squared() < 1e-5:
		return
	_fwd_target = d.normalized()
	if instant:
		_fwd = _fwd_target
		_apply_basis()


func advance(dist: float) -> void:
	_stride += dist


func set_state(s: int) -> void:
	state = s


func look_at_camera(seconds := 1.6) -> void:
	_look_cam = seconds


func point_lumen(world: Variant) -> void:
	_lumen_target = world


func flash(amount := 1.0) -> void:
	_flash = maxf(_flash, amount)


func set_fade(f: float) -> void:
	for m in _mats:
		m.set_shader_parameter("fade", f)
	visible = f > 0.01


func celebrate() -> void:
	state = State.CELEBRATE
	var tw := create_tween()
	tw.tween_property(self, "_hop", 1.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "_spin", TAU, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, "_hop", 0.0, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): _spin = 0.0)


func interact(target: Vector3) -> void:
	state = State.INTERACT
	point_lumen(target)
	var tw := create_tween()
	tw.tween_property(self, "_lean", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(0.25)
	tw.tween_property(self, "_lean", 0.0, 0.3).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		point_lumen(null)
		if state == State.INTERACT:
			state = State.IDLE)


func fall(depth_dir: Vector3) -> Tween:
	state = State.FALL
	var tw := create_tween()
	tw.tween_property(self, "position", position - _up * 3.5 + depth_dir * 0.3, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_method(set_fade, 1.0, 0.0, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(self, "_spin", PI * 1.5, 1.1)
	return tw


func appear() -> Tween:
	state = State.IDLE
	_spin = 0.0
	flash(1.2)
	var tw := create_tween()
	tw.tween_method(set_fade, 0.0, 1.0, 0.8)
	return tw


# ----------------------------------------------------------------------------- animation

func _apply_basis() -> void:
	var up := _up
	var fwd := (_fwd - up * _fwd.dot(up))
	if fwd.length_squared() < 1e-5:
		fwd = up.cross(Vector3.RIGHT)
	fwd = fwd.normalized()
	var side := up.cross(fwd).normalized()
	basis = Basis(side, up, fwd)


static func _nlerp(a: Vector3, b: Vector3, w: float) -> Vector3:
	var r := a.lerp(b, w)
	if r.length_squared() < 1e-6:
		return b
	return r.normalized()


func _process(delta: float) -> void:
	_t += delta
	# Orientation: rotate the up vector smoothly (gravity changes), then yaw.
	_up = _nlerp(_up, _up_target, 1.0 - exp(-delta * 9.0))
	var ft := _fwd_target
	if _look_cam > 0.0:
		_look_cam -= delta
		var cam := get_viewport().get_camera_3d()
		if cam:
			var to_cam := cam.global_position - global_position
			ft = (to_cam - _up * to_cam.dot(_up)).normalized()
	if _fwd.dot(ft) < -0.98:
		_fwd = (_fwd + _up.cross(_fwd) * 0.2).normalized()
	_fwd = _nlerp(_fwd, ft, 1.0 - exp(-delta * 12.0))
	_apply_basis()
	if _spin != 0.0:
		basis = basis * Basis(Vector3.UP, _spin)

	var walking := state == State.WALK
	var climbing := state == State.CLIMB
	_walk_blend = move_toward(_walk_blend, 1.0 if walking else 0.0, delta * 6.0)
	_climb_blend = move_toward(_climb_blend, 1.0 if climbing else 0.0, delta * 6.0)
	var phase := _stride * TAU / 0.62
	var breathe := sin(_t * 2.1)
	var hop := absf(sin(phase)) * 0.055 * _walk_blend + _hop * 0.32
	body.position = Vector3(0, hop, 0)
	var sq := 1.0 + breathe * 0.022 * (1.0 - _walk_blend) - absf(sin(phase)) * 0.03 * _walk_blend
	body.scale = Vector3(2.0 - sq, sq, 2.0 - sq)
	body.rotation = Vector3(deg_to_rad(7.0 * _walk_blend + 14.0 * _lean - 10.0 * _climb_blend), 0, deg_to_rad(sin(phase) * 3.5 * _walk_blend))
	head.position = Vector3(0, 0.6 + breathe * 0.006, 0.0)
	head.rotation = Vector3(deg_to_rad(-6.0 * _walk_blend + 8.0 * _lean), 0, deg_to_rad(sin(_t * 0.7) * 3.0 * (1.0 - _walk_blend)))
	var fs := sin(phase) * 0.07 * _walk_blend
	var cl := sin(_t * 8.0) * 0.06 * _climb_blend
	foot_l.position = Vector3(-0.085, 0.025 + maxf(0.0, -sin(phase)) * 0.03 * _walk_blend + cl, 0.04 + fs)
	foot_r.position = Vector3(0.085, 0.025 + maxf(0.0, sin(phase)) * 0.03 * _walk_blend - cl, 0.04 - fs)
	blob.scale = Vector3.ONE * (1.0 - hop * 1.6)
	blob.visible = state != State.FALL and state != State.CLIMB and not airborne

	_flash = move_toward(_flash, 0.0, delta * 2.0)
	for m in _mats:
		m.set_shader_parameter("flash", _flash * 0.35)

	# Lumen: hovers at her shoulder, or flies to a point of interest.
	var target: Vector3
	if _lumen_target != null:
		target = _lumen_target
		target += Vector3(0, 0.15 + sin(_t * 3.0) * 0.06, 0)
	else:
		var orbit := Vector3(cos(_t * 0.9) * 0.08, sin(_t * 1.7) * 0.05, sin(_t * 0.9) * 0.08)
		target = global_transform * (_lumen_home + orbit)
		if state == State.CELEBRATE:
			target = global_transform * Vector3(cos(_t * 6.0) * 0.4, 0.6 + _hop * 0.9, sin(_t * 6.0) * 0.4)
	_lumen_pos = _lumen_pos.lerp(target, 1.0 - exp(-delta * (5.0 if _lumen_target == null else 3.0)))
	lumen.global_position = _lumen_pos
	lumen.rotation.y += delta * 2.0
	var pulse := 0.75 + 0.25 * sin(_t * 3.3)
	lumen_glow.material_override.set_shader_parameter("intensity", pulse * (1.4 if _lumen_target != null else 0.75))
