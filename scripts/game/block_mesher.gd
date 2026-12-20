class_name BlockMesher
extends RefCounted
## Builds one merged ArrayMesh per structure from its blocks.
##
## * hidden faces between neighbouring cubes are culled
## * per-vertex ambient occlusion is baked into COLOR.a (classic voxel AO)
## * UV holds face-local coordinates for the shader's bevel and tile inlay
## * UV2.x flags walkable tops (tile inlay), UV2.y is emission strength

const AO_CURVE := [0.52, 0.7, 0.86, 1.0]

var _verts := PackedVector3Array()
var _norms := PackedVector3Array()
var _cols := PackedColorArray()
var _uvs := PackedVector2Array()
var _uv2s := PackedVector2Array()
var _idx := PackedInt32Array()


## blocks: Array[LevelModel.BlockDef]; solid: Dictionary local cell -> material name of
## cells that count as occluders (culling + AO). Returns null when nothing to draw.
static func build(blocks: Array, solid: Dictionary, pal: Dictionary) -> ArrayMesh:
	var m := BlockMesher.new()
	for b in blocks:
		if b.kind == LevelModel.BlockKind.STAIR:
			m._stair(b, pal)
		else:
			m._cube(b, solid, pal)
	return m._commit()


func _commit() -> ArrayMesh:
	if _verts.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2s
	arrays[Mesh.ARRAY_INDEX] = _idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _tangent_pair(n: Vector3i) -> Array[Vector3i]:
	var u: Vector3i
	if n.x != 0:
		u = Vector3i(0, 0, 1)
	elif n.y != 0:
		u = Vector3i(1, 0, 0)
	else:
		u = Vector3i(0, 1, 0)
	# v = n x u so that u x v = n
	var v := Vector3i(n.y * u.z - n.z * u.y, n.z * u.x - n.x * u.z, n.x * u.y - n.y * u.x)
	return [u, v]


func _cube(b: LevelModel.BlockDef, solid: Dictionary, pal: Dictionary) -> void:
	var c := b.cell
	var base := Palettes.material_color(pal, b.mat).srgb_to_linear()
	var emis := 1.0 if Palettes.is_emissive(b.mat) else 0.0
	for n in Iso.DIRS:
		if solid.has(c + n):
			continue
		var tp := _tangent_pair(n)
		var u: Vector3i = tp[0]
		var v: Vector3i = tp[1]
		var walk_face := b.walk and b.inset and b.faces.has(n)
		# Edge mask: hide the bevel where the surface continues into a coplanar
		# neighbour of the same material, so walls read as monolithic slabs.
		var mask := 0
		var sides := [-u, u, -v, v]
		for i in 4:
			var t: Vector3i = sides[i]
			var nb: Variant = solid.get(c + t)
			if nb != null and nb == b.mat and not solid.has(c + t + n):
				mask |= 1 << i
		var code := float((1 if walk_face else 0) + mask * 2)
		var corners := [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)]
		var aos: Array[float] = []
		var start := _verts.size()
		for k in 4:
			var su: int = corners[k].x
			var sv: int = corners[k].y
			var s1 := solid.has(c + n + u * su)
			var s2 := solid.has(c + n + v * sv)
			var cc := solid.has(c + n + u * su + v * sv)
			var level := 0 if (s1 and s2) else 3 - (int(s1) + int(s2) + int(cc))
			var ao: float = AO_CURVE[level]
			aos.append(ao)
			var p := Vector3(c) + Vector3(n) * 0.5 + Vector3(u) * (0.5 * su) + Vector3(v) * (0.5 * sv)
			_verts.append(p)
			_norms.append(Vector3(n))
			_cols.append(Color(base.r, base.g, base.b, ao))
			_uvs.append(Vector2((su + 1) * 0.5, (sv + 1) * 0.5))
			_uv2s.append(Vector2(code, emis))
		# Clockwise front faces; flip the diagonal to keep AO gradients smooth.
		if aos[0] + aos[2] >= aos[1] + aos[3]:
			_idx.append_array([start, start + 2, start + 1, start, start + 3, start + 2])
		else:
			_idx.append_array([start, start + 3, start + 1, start + 1, start + 3, start + 2])


func _stair(b: LevelModel.BlockDef, pal: Dictionary) -> void:
	var base := Palettes.material_color(pal, b.mat).srgb_to_linear()
	var x_axis := Vector3(b.dir)
	var y_axis := Vector3(b.up)
	var z_axis := x_axis.cross(y_axis)
	var basis := Basis(x_axis, y_axis, z_axis)
	var center := Vector3(b.cell)
	const STEPS := 4
	for i in STEPS:
		var x0 := -0.5 + float(i) / STEPS
		var y0 := -0.5 + float(i) / STEPS
		var y1 := -0.5 + float(i + 1) / STEPS
		var lo := Vector3(x0, -0.5 if i == 0 else y0, -0.5)
		var hi := Vector3(0.5, y1, 0.5)
		_box(lo, hi, basis, center, base, i == 0)


## Axis-aligned box in canonical stair space, transformed into place.
func _box(lo: Vector3, hi: Vector3, basis: Basis, center: Vector3, col: Color, with_bottom: bool) -> void:
	var faces := [
		[Vector3.UP, hi.y], [Vector3.LEFT, lo.x], [Vector3.RIGHT, hi.x],
		[Vector3.BACK, hi.z], [Vector3.FORWARD, lo.z],
	]
	if with_bottom:
		faces.append([Vector3.DOWN, lo.y])
	for f in faces:
		var n: Vector3 = f[0]
		var ni := Vector3i(n)
		var tp := _tangent_pair(ni)
		var u := Vector3(tp[0])
		var v := Vector3(tp[1])
		var start := _verts.size()
		var ext := (hi - lo) * 0.5
		var mid := (hi + lo) * 0.5
		var fc := mid + n * absf(n.dot(ext))
		var eu := absf(u.dot(ext))
		var ev := absf(v.dot(ext))
		var shade := 0.92 if n == Vector3.LEFT else 1.0
		for k in 4:
			var su := -1.0 if k == 0 or k == 3 else 1.0
			var sv := -1.0 if k < 2 else 1.0
			var p := fc + u * (eu * su) + v * (ev * sv)
			_verts.append(center + basis * p)
			_norms.append((basis * n).normalized())
			_cols.append(Color(col.r * shade, col.g * shade, col.b * shade, 1.0))
			_uvs.append(Vector2((su + 1.0) * 0.5, (sv + 1.0) * 0.5))
			_uv2s.append(Vector2(0.0, 0.0))
		_idx.append_array([start, start + 2, start + 1, start, start + 3, start + 2])
