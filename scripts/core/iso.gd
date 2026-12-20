class_name Iso
extends RefCounted
## Isometric projection math shared by the puzzle model, the renderer and the camera.
##
## The camera is orthographic and always looks along -VIEW where VIEW = (±1, 1, ±1).
## Two points P and P + k*VIEW land on the same pixel, which is the whole trick behind
## the impossible architecture: walkways that *look* joined are joined.
##
## Positions that matter for navigation (feet, tile edges) live on a half-unit lattice,
## so the model works in "doubled" integer coordinates (Q = 2 * P) to stay exact.

## Camera view directions (from target towards the camera), one per 90° camera yaw step.
const VIEWS: Array[Vector3i] = [
	Vector3i(1, 1, 1),
	Vector3i(1, 1, -1),
	Vector3i(-1, 1, -1),
	Vector3i(-1, 1, 1),
]

const DIRS: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

const DIR_NAMES := {
	"+x": Vector3i(1, 0, 0), "-x": Vector3i(-1, 0, 0),
	"+y": Vector3i(0, 1, 0), "-y": Vector3i(0, -1, 0),
	"+z": Vector3i(0, 0, 1), "-z": Vector3i(0, 0, -1),
}


static func view_dir(view_index: int) -> Vector3i:
	return VIEWS[posmod(view_index, 4)]


## Screen key of a doubled point: identical keys <=> identical screen position.
static func key(q: Vector3i, view: Vector3i) -> Vector2i:
	return Vector2i(q.x - q.y * view.x, q.z - q.y * view.z)


## Larger depth = closer to the camera.
static func depth(q: Vector3i, view: Vector3i) -> int:
	return q.x * view.x + q.y * view.y + q.z * view.z


static func parse_dir(v) -> Vector3i:
	if v is String:
		return DIR_NAMES.get(v, Vector3i(0, 1, 0))
	if v is Array and v.size() == 3:
		return Vector3i(int(v[0]), int(v[1]), int(v[2]))
	return Vector3i(0, 1, 0)


static func dir_name(d: Vector3i) -> String:
	for k in DIR_NAMES:
		if DIR_NAMES[k] == d:
			return k
	return "%d,%d,%d" % [d.x, d.y, d.z]


static func vec3i(a) -> Vector3i:
	return Vector3i(int(a[0]), int(a[1]), int(a[2]))


static func vec3(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


## The four unit directions perpendicular to `up`.
static func tangents(up: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for d in DIRS:
		if d.x * up.x + d.y * up.y + d.z * up.z == 0:
			out.append(d)
	return out


## Rotate an integer vector by `quarters` * 90° around a principal axis (0=x, 1=y, 2=z),
## using the same handedness as Godot's Basis(axis, angle).
static func rot_q(v: Vector3i, axis: int, quarters: int) -> Vector3i:
	var r := v
	for i in posmod(quarters, 4):
		match axis:
			0: r = Vector3i(r.x, -r.z, r.y)
			1: r = Vector3i(r.z, r.y, -r.x)
			_: r = Vector3i(-r.y, r.x, r.z)
	return r


static func axis_index(a: Vector3i) -> int:
	if a.x != 0:
		return 0
	if a.y != 0:
		return 1
	return 2


static func axis_vector(axis: int) -> Vector3:
	match axis:
		0: return Vector3.RIGHT
		1: return Vector3.UP
	return Vector3.BACK


static func cell_key(c: Vector3i) -> String:
	return "%d,%d,%d" % [c.x, c.y, c.z]
