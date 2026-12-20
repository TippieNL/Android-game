class_name CameraRig
extends Node3D
## Orthographic isometric camera.
##
## * frames the level's projected bounds for any aspect ratio (portrait or landscape)
## * smooth 90° yaw steps (the puzzle graph is rebuilt for the new view by the controller)
## * pinch / wheel zoom with clamping, two-finger pan, gentle idle drift
## * small "punch" feedback on heavy mechanisms and an eased intro move

signal rotation_finished

const DIST := 60.0

var cam: Camera3D
var sky: MeshInstance3D
var sky_mat: ShaderMaterial
var view_index := 0
var center := Vector3.ZERO
var base_size := 12.0
var zoom := 1.0
var zoom_target := 1.0
var pan := Vector2.ZERO
var pan_target := Vector2.ZERO
var drift_amount := 1.0
var _yaw := deg_to_rad(45.0)
var _yaw_target := deg_to_rad(45.0)
var _rotating := false
var _punch := 0.0
var _t := 0.0
var _intro := 0.0
var _bounds_pts: Array[Vector3] = []
var fit_margin := 1.22


func _ready() -> void:
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.5
	cam.far = 140.0
	cam.current = true
	add_child(cam)
	sky = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	sky.mesh = q
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = MatLib.SKY
	sky_mat.render_priority = -100
	sky.material_override = sky_mat
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sky.position = Vector3(0, 0, -(cam.far - 4.0))
	cam.add_child(sky)
	get_viewport().size_changed.connect(_refit)


func apply_palette(pal: Dictionary, night := true) -> void:
	sky_mat.set_shader_parameter("sky_top", pal["sky_top"])
	sky_mat.set_shader_parameter("sky_mid", pal["sky_mid"])
	sky_mat.set_shader_parameter("sky_bottom", pal["sky_bottom"])
	sky_mat.set_shader_parameter("glow_color", pal["glow"])
	sky_mat.set_shader_parameter("stars", 0.7 if night else 0.25)


func set_view(i: int, instant := false) -> void:
	view_index = posmod(i, 4)
	var target := deg_to_rad(45.0 + 90.0 * i)
	_yaw_target = target
	if instant:
		_yaw = target
		_refit()
	else:
		_rotating = true


func is_rotating() -> bool:
	return _rotating


## Points (world) that must stay in frame.
func frame_points(pts: Array[Vector3], instant := true) -> void:
	_bounds_pts = pts
	_refit()
	if instant:
		_apply()


func intro() -> void:
	_intro = 1.0


func punch(amount := 0.03) -> void:
	_punch = maxf(_punch, amount)


func view_dir() -> Vector3:
	return Vector3(sin(_yaw) * sqrt(2.0), 1.0, cos(_yaw) * sqrt(2.0)).normalized()


func _cam_basis() -> Basis:
	var fwd := -view_dir()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	return Basis(right, up, -fwd)


func _refit() -> void:
	if _bounds_pts.is_empty() or cam == null:
		return
	var b := Basis(Vector3(1, 0, 0), Vector3.UP, Vector3(0, 0, 1))
	var yaw_saved := _yaw
	_yaw = _yaw_target
	b = _cam_basis()
	_yaw = yaw_saved
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in _bounds_pts:
		var s := Vector2(p.dot(b.x), p.dot(b.y))
		lo = lo.min(s)
		hi = hi.max(s)
	var ext := hi - lo
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	base_size = maxf(ext.y, ext.x / aspect) * fit_margin + 1.0
	var mid := (lo + hi) * 0.5
	center = b.x * mid.x + b.y * mid.y


func _process(delta: float) -> void:
	_t += delta
	if _rotating:
		_yaw = lerp_angle(_yaw, _yaw_target, 1.0 - exp(-delta * 6.0))
		if absf(angle_difference(_yaw, _yaw_target)) < 0.002:
			_yaw = _yaw_target
			_rotating = false
			_refit()
			rotation_finished.emit()
	zoom = lerpf(zoom, zoom_target, 1.0 - exp(-delta * 8.0))
	pan = pan.lerp(pan_target, 1.0 - exp(-delta * 8.0))
	_punch = move_toward(_punch, 0.0, delta * 0.12)
	_intro = move_toward(_intro, 0.0, delta * 0.4)
	_apply()


func _apply() -> void:
	var b := _cam_basis()
	var ease_i := _intro * _intro * (3.0 - 2.0 * _intro)
	var drift := Vector2(sin(_t * 0.13), cos(_t * 0.11)) * 0.12 * drift_amount
	var off := b.x * (pan.x + drift.x) + b.y * (pan.y + drift.y + ease_i * 1.5)
	var size := base_size * zoom * (1.0 - _punch) * (1.0 + ease_i * 0.35)
	cam.size = size
	var c := center + off
	cam.global_transform = Transform3D(b, c + view_dir() * DIST)
	var vp := get_viewport().get_visible_rect().size
	var aspect := vp.x / maxf(vp.y, 1.0)
	var far_scale := 1.08
	sky.scale = Vector3(size * aspect * far_scale, size * far_scale, 1.0)


func zoom_by(factor: float) -> void:
	zoom_target = clampf(zoom_target * factor, 0.55, 1.35)


func pan_by(screen_delta: Vector2) -> void:
	var vp := get_viewport().get_visible_rect().size
	var units := cam.size / maxf(vp.y, 1.0)
	pan_target += Vector2(-screen_delta.x, screen_delta.y) * units
	var lim := base_size * 0.35
	pan_target = pan_target.clamp(Vector2(-lim, -lim), Vector2(lim, lim))


func reset_view() -> void:
	zoom_target = 1.0
	pan_target = Vector2.ZERO


## Screen position -> world ray (origin, direction).
func screen_ray(p: Vector2) -> Array:
	return [cam.project_ray_origin(p), cam.project_ray_normal(p)]


func unproject(world: Vector3) -> Vector2:
	return cam.unproject_position(world)
