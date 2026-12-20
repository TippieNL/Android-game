class_name LevelView
extends Node3D
## Visual representation of a LevelModel. Owns no puzzle logic: the controller pushes
## mechanism values into it and asks it for ray picks.

var model: LevelModel
var pal: Dictionary
var group_views := {}     # id -> GroupView
var echo_views := {}      # id -> Node3D (afterimage)
var item_views := {}      # item id -> Node3D
var plate_views := {}     # plate id -> Node3D
var bell_views := {}      # bell id -> Node3D
var gate: Node3D
var _spinners: Array = [] # [node, axis(Vector3), deg_per_sec, bob_amp, base_y, phase]
var _time := 0.0
var _mesh_cache := {}


class GroupView extends Node3D:
	var def: LevelModel.GroupDef
	var value := 0.0
	var tiers := {}          # tier key -> {"mesh": MeshInstance3D, "blocks": Array, "mat": ShaderMaterial}
	var always: MeshInstance3D
	var hint_meshes := {}    # tier key -> MeshInstance3D (faint ghost)

	func set_value(v: float) -> void:
		value = v
		transform = def.transform_for(v)


func build(m: LevelModel, palette: Dictionary, ws: WorldState) -> void:
	model = m
	pal = palette
	var groups_root := Node3D.new()
	groups_root.name = "Groups"
	add_child(groups_root)
	for g in m.groups:
		var gv := _build_group(g, ws)
		groups_root.add_child(gv)
		group_views[g.id] = gv
	_build_decor()
	_build_items(ws)
	_build_plates()
	_build_bells()
	_build_links()
	_build_gate()
	refresh_tiers(ws, true)


# ----------------------------------------------------------------------------- groups

static func tier_key(b: LevelModel.BlockDef) -> String:
	if b.memory == 0 and b.requires == "" and b.until == "":
		return ""
	return "m%d|r%s|u%s" % [b.memory, b.requires, b.until]


func _build_group(g: LevelModel.GroupDef, ws: WorldState) -> GroupView:
	var gv := GroupView.new()
	gv.name = "G_" + g.id
	gv.def = g
	var by_tier := {}
	for b in g.blocks:
		var k := tier_key(b)
		if not by_tier.has(k):
			by_tier[k] = []
		by_tier[k].append(b)
	var always_solid := {}
	for b in by_tier.get("", []):
		if b.kind == LevelModel.BlockKind.CUBE:
			always_solid[b.cell] = b.mat
	var cast := bool(g.raw.get("cast_shadow", true))
	for k in by_tier:
		var solid := always_solid.duplicate()
		if k != "":
			for b in by_tier[k]:
				if b.kind == LevelModel.BlockKind.CUBE:
					solid[b.cell] = b.mat
		var mesh := BlockMesher.build(by_tier[k], solid, pal)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if k == "":
			mi.material_override = MatLib.arch()
			gv.always = mi
		else:
			var mat := MatLib.arch(true)
			mi.material_override = mat
			gv.tiers[k] = {"mesh": mi, "blocks": by_tier[k], "mat": mat, "shown": true}
			# Faint afterimage hinting at architecture that is not remembered yet.
			var hint := MeshInstance3D.new()
			hint.mesh = mesh
			hint.material_override = MatLib.ghost(pal["glow"], 0.07)
			hint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			gv.add_child(hint)
			gv.hint_meshes[k] = hint
		gv.add_child(mi)
	_build_handle(gv, g)
	gv.set_value(g.value_of(model.group_stop(ws, g.id)))
	return gv


## Show/hide memory and flag-dependent architecture. `instant` skips the dissolve.
func refresh_tiers(ws: WorldState, instant := false) -> Array:
	var appeared := []
	for gid in group_views:
		var gv: GroupView = group_views[gid]
		for k in gv.tiers:
			var t: Dictionary = gv.tiers[k]
			var b: LevelModel.BlockDef = t["blocks"][0]
			var show := model.block_exists(b, ws)
			var is_memory := b.memory > 0 and b.requires == "" and b.until == ""
			if gv.hint_meshes.has(k):
				gv.hint_meshes[k].visible = not show and is_memory
			if show == t["shown"]:
				continue
			t["shown"] = show
			var mat: ShaderMaterial = t["mat"]
			var mi: MeshInstance3D = t["mesh"]
			if instant:
				mi.visible = show
				mat.set_shader_parameter("dissolve", 1.0)
				continue
			appeared.append({"group": gid, "show": show})
			mi.visible = true
			var tw := create_tween()
			if show:
				mat.set_shader_parameter("dissolve", 0.0)
				tw.tween_method(func(v): mat.set_shader_parameter("dissolve", v), 0.0, 1.0, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			else:
				tw.tween_method(func(v): mat.set_shader_parameter("dissolve", v), 1.0, 0.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
				tw.tween_callback(func(): mi.visible = false)
	return appeared


func set_group_value(gid: String, v: float) -> void:
	var gv: GroupView = group_views.get(gid)
	if gv:
		gv.set_value(v)


func group_transform(gid: String) -> Transform3D:
	if gid.ends_with(LevelModel.ECHO_SUFFIX):
		var ev: Node3D = echo_views.get(gid.trim_suffix(LevelModel.ECHO_SUFFIX))
		return ev.transform if ev else Transform3D.IDENTITY
	var gv: GroupView = group_views.get(gid)
	return gv.transform if gv else Transform3D.IDENTITY


# ----------------------------------------------------------------------------- echoes

func show_echo(gid: String, stop: int) -> void:
	hide_echo(gid, true)
	var gv: GroupView = group_views.get(gid)
	if gv == null:
		return
	var ev := Node3D.new()
	ev.name = "Echo_" + gid
	ev.transform = gv.def.transform_for(gv.def.value_of(stop))
	var mat := MatLib.ghost(Color(0.55, 0.95, 0.9), 0.75)
	for c in gv.get_children():
		if c is MeshInstance3D and c.mesh is ArrayMesh and c.visible and not gv.hint_meshes.values().has(c):
			var mi := MeshInstance3D.new()
			mi.mesh = c.mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ev.add_child(mi)
	ev.set_meta("mat", mat)
	add_child(ev)
	echo_views[gid] = ev


func set_echo_life(gid: String, life: float) -> void:
	var ev: Node3D = echo_views.get(gid)
	if ev == null:
		return
	var mat: ShaderMaterial = ev.get_meta("mat")
	mat.set_shader_parameter("alpha", 0.25 + 0.5 * clampf(life, 0.0, 1.0))
	mat.set_shader_parameter("flicker", 0.6 if life < 0.25 else 0.0)


func hide_echo(gid: String, instant := false) -> void:
	var ev: Node3D = echo_views.get(gid)
	if ev == null:
		return
	echo_views.erase(gid)
	if instant:
		ev.queue_free()
		return
	var mat: ShaderMaterial = ev.get_meta("mat")
	var tw := create_tween()
	tw.tween_method(func(v): mat.set_shader_parameter("alpha", v), 0.4, 0.0, 0.6)
	tw.tween_callback(ev.queue_free)


# ----------------------------------------------------------------------------- primitives

func _mesh(kind: String, a := 0.5, b := 1.0, c := 0.0) -> Mesh:
	var k := "%s_%.3f_%.3f_%.3f" % [kind, a, b, c]
	if _mesh_cache.has(k):
		return _mesh_cache[k]
	var m: Mesh
	match kind:
		"cyl":
			var cm := CylinderMesh.new()
			cm.top_radius = a
			cm.bottom_radius = b
			cm.height = 1.0
			cm.radial_segments = 28
			cm.rings = 1
			m = cm
		"sphere":
			var sm := SphereMesh.new()
			sm.radius = 0.5
			sm.height = 1.0
			sm.radial_segments = 28
			sm.rings = 14
			m = sm
		"gem":
			var gm := SphereMesh.new()
			gm.radius = a
			gm.height = b
			gm.radial_segments = 4
			gm.rings = 2
			m = gm
		"torus":
			var tm := TorusMesh.new()
			tm.inner_radius = a
			tm.outer_radius = b
			tm.rings = 40
			tm.ring_segments = 10
			m = tm
		"box":
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE
			m = bm
		"prism":
			var pm := PrismMesh.new()
			pm.size = Vector3.ONE
			m = pm
	_mesh_cache[k] = m
	return m


func _mi(mesh: Mesh, mat: Material, pos := Vector3.ZERO, scl := Vector3.ONE, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Orient a node so its local +Y points along `axis`.
static func basis_y_to(axis: Vector3) -> Basis:
	var y := axis.normalized()
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


func _spin(n: Node3D, axis: Vector3, deg: float, bob := 0.0) -> void:
	_spinners.append([n, axis.normalized(), deg, bob, n.position.y, randf() * TAU])


func _process(delta: float) -> void:
	_time += delta
	for s in _spinners:
		var n: Node3D = s[0]
		if not is_instance_valid(n):
			continue
		if s[2] != 0.0:
			n.rotate(s[1], deg_to_rad(s[2]) * delta)
		if s[3] != 0.0:
			n.position.y = s[4] + sin(_time * 1.6 + s[5]) * s[3]


# ----------------------------------------------------------------------------- decor

func _parent_for(gid: String) -> Node3D:
	return group_views.get(gid, self)


func _build_decor() -> void:
	for d in model.data.get("decor", []):
		var n := make_decor(d)
		if n:
			_parent_for(str(d.get("group", ""))).add_child(n)


func make_decor(d: Dictionary) -> Node3D:
	var t := str(d.get("type", "box"))
	var pos := Iso.vec3(d.get("at", [0, 0, 0]))
	var size: Vector3 = Iso.vec3(d.get("size", [1, 1, 1])) if d.has("size") else Vector3.ONE
	var matname := str(d.get("mat", "stone"))
	var emis := float(d.get("glow", 0.0))
	var mat: ShaderMaterial
	if d.get("far", false):
		mat = MatLib.decor(Palettes.material_color(pal, matname), 0.0, float(d.get("haze", 0.86)))
	else:
		mat = MatLib.decor_named(matname, emis)
	var shadow := bool(d.get("shadow", not d.get("far", false)))
	var root := Node3D.new()
	root.position = pos
	if d.has("rot"):
		root.rotation_degrees = Iso.vec3(d["rot"])
	match t:
		"pillar":
			root.add_child(_mi(_mesh("cyl", 0.5, 0.5), mat, Vector3.ZERO, size, shadow))
		"spire":
			root.add_child(_mi(_mesh("cyl", 0.0, 0.5), mat, Vector3.ZERO, size, shadow))
		"cone":
			root.add_child(_mi(_mesh("cyl", float(d.get("top", 0.15)), 0.5), mat, Vector3.ZERO, size, shadow))
		"sphere":
			root.add_child(_mi(_mesh("sphere"), mat, Vector3.ZERO, size, shadow))
		"box":
			root.add_child(_mi(_mesh("box"), mat, Vector3.ZERO, size, shadow))
		"prism":
			root.add_child(_mi(_mesh("prism"), mat, Vector3.ZERO, size, shadow))
		"ring":
			var r := float(d.get("radius", 1.0))
			var w := float(d.get("width", 0.12))
			root.add_child(_mi(_mesh("torus", r - w, r), mat, Vector3.ZERO, Vector3.ONE, shadow))
		"orb":
			var c: Color = Palettes.material_color(pal, matname)
			root.add_child(_mi(_mesh("sphere"), MatLib.decor(c, 2.2), Vector3.ZERO, size, false))
			root.add_child(MatLib.glow_sprite(c, size.x * 3.0, 0.7))
		"lantern":
			var c2: Color = pal["glow"]
			root.add_child(_mi(_mesh("cyl", 0.06, 0.06), MatLib.decor_named("deep"), Vector3(0, -0.25, 0), Vector3(1, 0.5, 1), shadow))
			root.add_child(_mi(_mesh("gem", 0.12, 0.3), MatLib.decor(c2, 2.4), Vector3(0, 0.08, 0), Vector3.ONE, false))
			root.add_child(MatLib.glow_sprite(c2, 1.1, 0.8))
		"tree":
			_tree(root, d, shadow)
		"arch":
			_arch(root, size, mat, shadow)
		"obelisk":
			root.add_child(_mi(_mesh("box"), mat, Vector3(0, size.y * 0.5, 0), Vector3(size.x, size.y, size.z), shadow))
			root.add_child(_mi(_mesh("cyl", 0.0, 0.5), mat, Vector3(0, size.y + size.x * 0.4, 0), Vector3(size.x * 1.42, size.x * 0.8, size.z * 1.42), shadow))
		_:
			root.add_child(_mi(_mesh("box"), mat, Vector3.ZERO, size, shadow))
	if d.has("spin"):
		var sp = d["spin"]
		_spin(root, Iso.vec3(sp[0]) if sp[0] is Array else Vector3(Iso.parse_dir(sp[0])), float(sp[1]), float(d.get("bob", 0.0)))
	elif d.has("bob"):
		_spin(root, Vector3.UP, 0.0, float(d["bob"]))
	return root


func _tree(root: Node3D, d: Dictionary, shadow: bool) -> void:
	var h := float(d.get("height", 1.2))
	var r := float(d.get("radius", 0.55))
	var trunk := MatLib.decor_named("deep")
	var leaf := MatLib.decor_named(str(d.get("leaf", "leaf")))
	var bloom := MatLib.decor_named("accent", 0.4)
	root.add_child(_mi(_mesh("cyl", 0.05, 0.09), trunk, Vector3(0, h * 0.5 - 0.5, 0), Vector3(1, h, 1), shadow))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(d.get("at")))
	var tops := [Vector3(0, h - 0.35, 0), Vector3(r * 0.45, h - 0.55, r * 0.2), Vector3(-r * 0.35, h - 0.6, -r * 0.3)]
	for i in tops.size():
		var s := r * (1.25 if i == 0 else 0.85) * 2.0
		root.add_child(_mi(_mesh("sphere"), leaf, tops[i], Vector3(s, s * 0.82, s), shadow))
	if d.get("blossoms", true):
		for i in 7:
			var a := rng.randf() * TAU
			var y := h - 0.4 + rng.randf_range(-0.3, 0.3)
			var p := Vector3(cos(a) * r * 1.05, y, sin(a) * r * 1.05)
			root.add_child(_mi(_mesh("sphere"), bloom, p, Vector3.ONE * 0.11, false))


func _arch(root: Node3D, size: Vector3, mat: Material, shadow: bool) -> void:
	var w := size.x
	var h := size.y
	var dpt := size.z
	var post := 0.22
	root.add_child(_mi(_mesh("box"), mat, Vector3(-w * 0.5 + post * 0.5, h * 0.5, 0), Vector3(post, h, dpt), shadow))
	root.add_child(_mi(_mesh("box"), mat, Vector3(w * 0.5 - post * 0.5, h * 0.5, 0), Vector3(post, h, dpt), shadow))
	root.add_child(_mi(_mesh("box"), mat, Vector3(0, h + 0.1, 0), Vector3(w + 0.1, 0.2, dpt * 1.1), shadow))


# ----------------------------------------------------------------------------- mechanisms

func _build_handle(gv: GroupView, g: LevelModel.GroupDef) -> void:
	if g.type == LevelModel.GroupType.STATIC or g.raw.get("handle", null) == null:
		return
	var h: Dictionary = g.raw["handle"]
	var at := Iso.vec3(h.get("at", [g.pivot2.x * 0.5, g.pivot2.y * 0.5, g.pivot2.z * 0.5]))
	var gold := MatLib.decor_named("glow", 1.2)
	var trim := MatLib.decor_named("trim")
	if g.type == LevelModel.GroupType.ROTATOR:
		var r := float(h.get("radius", 0.62))
		var ring := Node3D.new()
		ring.position = at
		ring.basis = basis_y_to(Iso.axis_vector(g.axis))
		ring.add_child(_mi(_mesh("torus", r - 0.07, r), trim))
		ring.add_child(_mi(_mesh("cyl", 0.16, 0.16), MatLib.decor_named("deep"), Vector3.ZERO, Vector3(1, 0.24, 1)))
		ring.add_child(_mi(_mesh("cyl", 0.07, 0.07), gold, Vector3.ZERO, Vector3(1, 0.36, 1), false))
		for i in 4:
			var a := TAU * i / 4.0
			ring.add_child(_mi(_mesh("sphere"), gold, Vector3(cos(a) * r, 0, sin(a) * r), Vector3.ONE * 0.16, false))
		gv.add_child(ring)
	else:
		var knob := Node3D.new()
		knob.position = at
		knob.add_child(_mi(_mesh("sphere"), gold, Vector3.ZERO, Vector3.ONE * 0.3, false))
		knob.add_child(_mi(_mesh("torus", 0.2, 0.26), trim, Vector3.ZERO, Vector3.ONE, false))
		knob.add_child(MatLib.glow_sprite(pal["glow"], 0.9, 0.5))
		gv.add_child(knob)
		# Static rail with notches at every stop.
		var dirv := Vector3(g.slide)
		var lo := float(g.stops.min())
		var hi := float(g.stops.max())
		var rail := Node3D.new()
		rail.position = at + dirv * (lo + hi) * 0.5
		rail.basis = basis_y_to(dirv)
		rail.add_child(_mi(_mesh("cyl", 0.035, 0.035), MatLib.decor_named("deep"), Vector3.ZERO, Vector3(1, hi - lo + 0.4, 1), false))
		add_child(rail)
		for s in g.stops:
			var notch := _mi(_mesh("sphere"), trim, at + dirv * float(s), Vector3.ONE * 0.12, false)
			add_child(notch)


func _node_world(gid: String, cell: Vector3i, up: Vector3i) -> Vector3:
	# Local feet position of a stand cell (home pose of its group).
	return Vector3(cell) - Vector3(up) * 0.5


func _build_items(ws: WorldState) -> void:
	for it in model.items:
		var root := Node3D.new()
		var up := Vector3(it["up"])
		root.position = _node_world(it["group"], it["at"], it["up"]) + up * 0.55
		root.basis = basis_y_to(up)
		var holder := Node3D.new()
		root.add_child(holder)
		if it["type"] == "fragment":
			var c: Color = pal["glow"]
			holder.add_child(_mi(_mesh("gem", 0.15, 0.4), MatLib.decor(c, 2.6), Vector3.ZERO, Vector3.ONE, false))
			holder.add_child(_mi(_mesh("torus", 0.24, 0.27), MatLib.decor(c, 1.2), Vector3.ZERO, Vector3.ONE, false))
			root.add_child(MatLib.glow_sprite(c, 1.3, 0.75))
			_spin(holder, Vector3.UP, 55.0, 0.08)
		else:
			var c2 := Color("bff3ea")
			holder.add_child(_mi(_mesh("torus", 0.13, 0.17), MatLib.decor(c2, 2.0), Vector3.ZERO, Vector3.ONE, false))
			holder.add_child(_mi(_mesh("gem", 0.07, 0.2), MatLib.decor(c2, 2.4), Vector3.ZERO, Vector3.ONE, false))
			holder.rotation_degrees = Vector3(90, 0, 0)
			root.add_child(MatLib.glow_sprite(c2, 0.8, 0.6))
			_spin(holder, Vector3.FORWARD, 70.0, 0.05)
		_parent_for(it["group"]).add_child(root)
		item_views[it["id"]] = root
		root.visible = not ws.collected.has(it["id"])


func _build_plates() -> void:
	for p in model.plates:
		var root := Node3D.new()
		var up := Vector3(p["up"])
		root.position = _node_world(p["group"], p["at"], p["up"]) + up * 0.02
		root.basis = basis_y_to(up)
		root.add_child(_mi(_mesh("cyl", 0.36, 0.38), MatLib.decor_named("deep"), Vector3(0, 0.02, 0), Vector3(1, 0.05, 1), false))
		var top := _mi(_mesh("cyl", 0.26, 0.28), MatLib.decor_named("trim", 0.5), Vector3(0, 0.05, 0), Vector3(1, 0.04, 1), false)
		top.name = "Top"
		root.add_child(top)
		var halo := MatLib.glow_sprite(pal["glow"], 1.0, 0.0, true)
		halo.name = "Halo"
		halo.position = Vector3(0, 0.1, 0)
		root.add_child(halo)
		_parent_for(p["group"]).add_child(root)
		plate_views[p["id"]] = root


func _build_bells() -> void:
	for b in model.bells:
		var root := Node3D.new()
		var up := Vector3(b["up"])
		root.position = _node_world(b["group"], b["at"], b["up"])
		root.basis = basis_y_to(up)
		var style: String = b["style"]
		var stone := MatLib.decor_named("stone")
		var deep := MatLib.decor_named("deep")
		match style:
			"echo":
				var c := Color("7ff0dc")
				root.add_child(_mi(_mesh("cyl", 0.3, 0.36), deep, Vector3(0, 0.08, 0), Vector3(1, 0.16, 1)))
				var crystal := _mi(_mesh("gem", 0.2, 0.9), MatLib.decor(c, 1.8), Vector3(0, 0.62, 0), Vector3.ONE, false)
				crystal.name = "Core"
				root.add_child(crystal)
				var halo := MatLib.glow_sprite(c, 1.6, 0.55, true)
				halo.name = "Halo"
				halo.position = Vector3(0, 0.62, 0)
				root.add_child(halo)
				_spin(crystal, Vector3.UP, 25.0, 0.04)
			"gravity":
				var c3: Color = pal["glow"]
				root.add_child(_mi(_mesh("cyl", 0.3, 0.36), deep, Vector3(0, 0.08, 0), Vector3(1, 0.16, 1)))
				var core := Node3D.new()
				core.name = "Core"
				core.position = Vector3(0, 0.65, 0)
				core.add_child(_mi(_mesh("gem", 0.18, 0.4), MatLib.decor(c3, 2.4), Vector3.ZERO, Vector3.ONE, false))
				var r1 := _mi(_mesh("torus", 0.3, 0.34), MatLib.decor_named("trim"), Vector3.ZERO, Vector3.ONE, false)
				core.add_child(r1)
				var r2 := _mi(_mesh("torus", 0.38, 0.42), MatLib.decor_named("trim"), Vector3.ZERO, Vector3.ONE, false)
				r2.rotation_degrees = Vector3(90, 0, 0)
				core.add_child(r2)
				_spin(r1, Vector3.RIGHT, 70.0)
				_spin(r2, Vector3.UP, -50.0)
				root.add_child(core)
				var halo2 := MatLib.glow_sprite(c3, 1.5, 0.5, true)
				halo2.name = "Halo"
				halo2.position = Vector3(0, 0.65, 0)
				root.add_child(halo2)
			_:
				root.add_child(_mi(_mesh("box"), stone, Vector3(0, 0.07, 0), Vector3(0.5, 0.14, 0.5)))
				root.add_child(_mi(_mesh("box"), stone, Vector3(0, 0.55, 0), Vector3(0.22, 0.9, 0.22)))
				root.add_child(_mi(_mesh("cyl", 0.0, 0.5), stone, Vector3(0, 1.08, 0), Vector3(0.31, 0.18, 0.31)))
				var ring := _mi(_mesh("torus", 0.2, 0.25), MatLib.decor_named("glow", 1.4), Vector3(0, 0.82, 0), Vector3.ONE, false)
				ring.name = "Core"
				root.add_child(ring)
				var halo3 := MatLib.glow_sprite(pal["glow"], 1.2, 0.35, true)
				halo3.name = "Halo"
				halo3.position = Vector3(0, 0.82, 0)
				root.add_child(halo3)
		_parent_for(b["group"]).add_child(root)
		bell_views[b["id"]] = root


func _build_links() -> void:
	for l in model.links:
		var a: Dictionary = l["from"]
		var b: Dictionary = l["to"]
		if l["type"] == "ladder":
			_ladder(a, b)
		else:
			_gravity_marker(a, b)


func _ladder(a: Dictionary, b: Dictionary) -> void:
	var bottom: Vector3i = a["at"]
	var top: Vector3i = b["at"]
	var diff := top - bottom
	var w := Vector3i(signi(diff.x), 0, signi(diff.z))
	var h := diff.y
	var root := Node3D.new()
	var deep := MatLib.decor_named("trim")
	var side := Vector3(w).cross(Vector3.UP).normalized()
	var face := Vector3(bottom) + Vector3(w) * 0.46
	var y0 := float(bottom.y) - 0.5
	var y1 := float(top.y) - 0.5
	for s in [-1.0, 1.0]:
		root.add_child(_mi(_mesh("box"), deep, face + side * 0.26 * s + Vector3(0, (y0 + y1) * 0.5 - face.y, 0), Vector3(0.06, y1 - y0, 0.06) if absf(side.x) < 0.5 else Vector3(0.06, y1 - y0, 0.06)))
	var steps := int(h * 4)
	for i in range(1, steps):
		var y := y0 + float(i) / 4.0
		var rung := _mi(_mesh("box"), deep, Vector3(face.x, y, face.z), Vector3.ONE)
		rung.scale = Vector3(0.5, 0.05, 0.05) if absf(side.x) > 0.5 else Vector3(0.05, 0.05, 0.5)
		root.add_child(rung)
	_parent_for(a["group"]).add_child(root)


func _gravity_marker(a: Dictionary, b: Dictionary) -> void:
	var fa := _node_world(a["group"], a["at"], a["up"])
	var fb := _node_world(b["group"], b["at"], b["up"])
	var ua := Vector3(a["up"])
	var ub := Vector3(b["up"])
	var corner := fa + ub * (fb - fa).dot(ub)
	var root := Node3D.new()
	root.position = corner + (ua + ub).normalized() * 0.08
	root.basis = basis_y_to(ua + ub)
	var c: Color = pal["glow"]
	var r1 := _mi(_mesh("torus", 0.34, 0.38), MatLib.decor(c, 1.6), Vector3.ZERO, Vector3.ONE, false)
	root.add_child(r1)
	var r2 := _mi(_mesh("torus", 0.2, 0.23), MatLib.decor_named("trim", 0.8), Vector3.ZERO, Vector3.ONE, false)
	root.add_child(r2)
	root.add_child(MatLib.glow_sprite(c, 1.4, 0.45))
	_spin(r1, Vector3.UP, 40.0)
	_spin(r2, Vector3.UP, -80.0)
	_parent_for(a["group"]).add_child(root)


func _build_gate() -> void:
	var g := model.goal
	var up := Vector3(g["up"])
	var facing: Vector3i = Iso.parse_dir(model.data.get("goal", {}).get("facing", "+x"))
	gate = Node3D.new()
	gate.name = "Gate"
	gate.position = _node_world(g["group"], g["at"], g["up"])
	var side := Vector3(facing).cross(up).normalized()
	gate.basis = Basis(side, up, Vector3(facing))
	var stone := MatLib.decor_named("stone")
	var gold: Color = pal["glow"]
	for s in [-1.0, 1.0]:
		gate.add_child(_mi(_mesh("box"), stone, Vector3(0.43 * s, 0.75, 0), Vector3(0.14, 1.5, 0.24)))
		gate.add_child(_mi(_mesh("cyl", 0.0, 0.5), stone, Vector3(0.43 * s, 1.6, 0), Vector3(0.2, 0.2, 0.3)))
	gate.add_child(_mi(_mesh("box"), stone, Vector3(0, 1.52, 0), Vector3(1.04, 0.12, 0.3)))
	var curtain := MeshInstance3D.new()
	curtain.mesh = MatLib.quad()
	var cm := MatLib.glow(gold, 0.7, true)
	cm.set_shader_parameter("billboard", false)
	cm.set_shader_parameter("falloff", 1.2)
	curtain.material_override = cm
	curtain.position = Vector3(0, 0.75, 0)
	curtain.scale = Vector3(0.72, 1.45, 1)
	curtain.name = "Curtain"
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate.add_child(curtain)
	var ring := Node3D.new()
	ring.name = "Ring"
	ring.position = Vector3(0, 2.05, 0)
	ring.add_child(_mi(_mesh("torus", 0.22, 0.27), MatLib.decor(gold, 2.0), Vector3.ZERO, Vector3.ONE, false))
	ring.add_child(_mi(_mesh("gem", 0.08, 0.2), MatLib.decor(gold, 2.6), Vector3.ZERO, Vector3.ONE, false))
	ring.add_child(MatLib.glow_sprite(gold, 1.4, 0.6))
	gate.add_child(ring)
	_spin(ring, Vector3.UP, 35.0, 0.06)
	_parent_for(g["group"]).add_child(gate)


# ----------------------------------------------------------------------------- picking

## Ray-pick the nearest solid cell. Returns {} or {group, cell (local), normal (local), point}.
func pick_block(origin: Vector3, dir: Vector3, ws: WorldState) -> Dictionary:
	var best := {}
	var best_t := INF
	var sources := []
	for gid in group_views:
		sources.append([gid, model.group_by_id[gid], group_views[gid].transform])
	for gid in echo_views:
		sources.append([gid + LevelModel.ECHO_SUFFIX, model.group_by_id[gid], echo_views[gid].transform])
	for s in sources:
		var tr: Transform3D = s[2]
		var inv := tr.affine_inverse()
		var o: Vector3 = inv * origin
		var dl: Vector3 = (inv.basis * dir).normalized()
		var g: LevelModel.GroupDef = s[1]
		for b in g.blocks:
			if not model.block_exists(b, ws):
				continue
			var hit := _ray_box(o, dl, Vector3(b.cell) - Vector3.ONE * 0.5, Vector3(b.cell) + Vector3.ONE * 0.5)
			if hit.is_empty():
				continue
			var p: Vector3 = tr * (o + dl * hit["t"])
			var tw := (p - origin).dot(dir)
			if tw < best_t:
				best_t = tw
				best = {"group": s[0], "cell": b.cell, "normal": hit["n"], "point": p, "t": tw}
	return best


static func _ray_box(o: Vector3, d: Vector3, lo: Vector3, hi: Vector3) -> Dictionary:
	var tmin := -INF
	var tmax := INF
	var n := Vector3i.ZERO
	for i in 3:
		if absf(d[i]) < 1e-8:
			if o[i] < lo[i] or o[i] > hi[i]:
				return {}
			continue
		var t1 := (lo[i] - o[i]) / d[i]
		var t2 := (hi[i] - o[i]) / d[i]
		var sgn := -1
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
			sgn = 1
		if t1 > tmin:
			tmin = t1
			n = Vector3i.ZERO
			n[i] = sgn
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return {}
	if tmax < 0.0:
		return {}
	return {"t": tmin, "n": n}


## World position of a nav node, following its (possibly moving) group.
func node_feet(n: NavGraph.NavNode) -> Vector3:
	return group_transform(n.group) * n.local_feet()


func node_up(n: NavGraph.NavNode) -> Vector3:
	return (group_transform(n.group).basis * Vector3(n.local_up)).normalized()
