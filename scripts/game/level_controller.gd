class_name LevelController
extends Node3D
## Runtime of one level: owns the WorldState, turns touches into walks and mechanism
## drags, animates mechanisms, fires triggers/plates/bells/echoes and detects the exit.

signal item_collected(id: String, type: String)
signal completed(stats: Dictionary)
signal hint_shown(index: int, text_key: String)
signal tutorial(key: String)
signal interaction_started

const WALK_SPEED := 2.5
const CLIMB_SPEED := 1.5
const STAIR_STEPS := 4        # must match BlockMesher._stair
const STAIR_RISE := 0.16      # fraction of a tread over which a foot lifts onto the next step
const LADDER_GAP := 0.26      # climbing column: distance from the lower tile's centre to the wall
const TAP_SLOP := 14.0
const TAP_TIME := 0.55

var model: LevelModel
var ws: WorldState
var nav: NavGraph
var pal: Dictionary
var view: LevelView
var rig: CameraRig
var nera: Nera
var env: WorldEnv
var level_id := ""
var quality := 2
var sensitivity := 1.0

var node_id := ""                 # node NERA stands on (or last left)
var safe_id := ""                 # respawn point
var _path: Array[String] = []
var _edge_pts: Array = []         # [[pos, up, teleport_before]]
var _edge_seg := 0
var _edge_t := 0.0
var _edge_kind := 0
var _climb_face := Vector3.ZERO   # ladders: NERA faces the wall the ladder hangs on
var _walking := false
var _pending_bell: Dictionary = {}
var _input_locked := 0
var _busy := {}                   # group id -> true while animating
var _echo_time := {}              # group id -> [remaining, duration]
var _done := false
var _falling := false
var _stats := {"steps": 0, "wall_steps": 0, "echo_cross": false, "hints": 0, "taps_nera": 0, "time": 0.0}

# touch state
var _touches := {}                # index -> position
var _press_pos := Vector2.ZERO
var _press_time := 0.0
var _press_index := -1
var _moved := false
var _drag: Dictionary = {}        # active mechanism drag
var _drag_candidate: Dictionary = {}
var _pinch_dist := 0.0
var _pinch_center := Vector2.ZERO
var _tap_marker: MeshInstance3D
var _tap_mat: ShaderMaterial
var _step_acc := 0.0


func setup(level_path: String, snapshot: Dictionary = {}, q := 2) -> void:
	quality = q
	model = LevelModel.load_file(level_path)
	level_id = model.id
	ws = model.initial_state()
	if not snapshot.is_empty() and snapshot.get("level", "") == level_id:
		_restore(snapshot)
	pal = Palettes.get_palette(str(model.data.get("palette", "foundations")))
	var fy := LevelScene.floor_y(model, ws)
	var fog: Array = model.data.get("camera", {}).get("fog", [fy - 1.2, fy - 7.0])
	MatLib.configure(pal, float(fog[0]), float(fog[1]))
	env = WorldEnv.new()
	add_child(env)
	env.setup(pal, quality, LevelScene.compute_bounds(model, ws))
	rig = CameraRig.new()
	add_child(rig)
	rig.apply_palette(pal, model.world != 2)
	rig.set_view(ws.view, true)
	view = LevelView.new()
	add_child(view)
	view.build(model, pal, ws)
	for gid in ws.echoes.keys():
		ws.echoes.erase(gid)
	rig.frame_points(LevelScene.frame_points(model, ws))
	rig.zoom_target = float(model.data.get("camera", {}).get("zoom", 1.0))
	rig.zoom = rig.zoom_target
	rig.intro()
	nav = model.nav(ws)
	nera = Nera.new()
	add_child(nera)
	if node_id == "" or not nav.nodes.has(node_id):
		node_id = model.start_id()
	safe_id = node_id
	var n: NavGraph.NavNode = nav.nodes.get(node_id)
	if n:
		nera.set_pose(view.node_feet(n) + _stair_offset(view.node_feet(n)), view.node_up(n), true)
		nera.face(Vector3(model.data.get("start_facing", [1, 0, 0])[0], 0, model.data.get("start_facing", [1, 0, 0])[2]) if model.data.has("start_facing") else Vector3(1, 0, 0), true)
	_build_tap_marker()
	for it in model.items:
		if ws.collected.has(it["id"]):
			view.item_views[it["id"]].visible = false
	_update_plate_visuals()


func _restore(snap: Dictionary) -> void:
	var w := WorldState.from_dict(snap.get("ws", {}))
	for g in model.groups:
		if not w.groups.has(g.id):
			w.groups[g.id] = g.initial
	w.fragments = 0
	for it in model.items:
		if w.collected.has(it["id"]) and it["type"] == "fragment":
			w.fragments += 1
	ws = w
	node_id = str(snap.get("node", ""))
	_stats["time"] = float(snap.get("time", 0.0))


func snapshot() -> Dictionary:
	var w := ws.copy()
	w.echoes.clear()
	var nid := node_id
	if nid.contains(LevelModel.ECHO_SUFFIX):
		nid = safe_id
	return {"level": level_id, "ws": w.to_dict(), "node": nid, "time": _stats["time"]}


func is_done() -> bool:
	return _done


func lock_input(on: bool) -> void:
	_input_locked += 1 if on else -1
	_input_locked = maxi(_input_locked, 0)
	if on:
		_cancel_touch()


# ============================================================================ input

func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventScreenTouch:
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_drag(event)
	elif event is InputEventMagnifyGesture:
		rig.zoom_by(1.0 / event.factor)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			rig.zoom_by(0.92)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			rig.zoom_by(1.08)


func _on_touch(e: InputEventScreenTouch) -> void:
	if e.pressed:
		_touches[e.index] = e.position
		if _touches.size() == 1:
			_press_index = e.index
			_press_pos = e.position
			_press_time = Time.get_ticks_msec() / 1000.0
			_moved = false
			_drag_candidate = {} if _input_locked > 0 else _find_drag_target(e.position)
		elif _touches.size() == 2:
			_end_drag(true)
			_press_index = -1
			var pts := _touches.values()
			_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
			_pinch_center = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
	else:
		_touches.erase(e.index)
		if e.index == _press_index:
			_press_index = -1
			if not _drag.is_empty():
				_end_drag(false)
			elif not _moved and Time.get_ticks_msec() / 1000.0 - _press_time < TAP_TIME and _input_locked == 0:
				_on_tap(e.position)
			_drag_candidate = {}
		if e.double_tap and _touches.is_empty():
			rig.reset_view()


func _on_drag(e: InputEventScreenDrag) -> void:
	_touches[e.index] = e.position
	if _touches.size() >= 2:
		var pts := _touches.values()
		var d := (pts[0] as Vector2).distance_to(pts[1])
		var c := ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
		if _pinch_dist > 1.0:
			rig.zoom_by(_pinch_dist / maxf(d, 1.0))
		rig.pan_by(c - _pinch_center)
		_pinch_dist = d
		_pinch_center = c
		return
	if e.index != _press_index:
		return
	if not _moved and e.position.distance_to(_press_pos) > TAP_SLOP:
		_moved = true
		if not _drag_candidate.is_empty() and _input_locked == 0:
			_begin_drag(_drag_candidate, _press_pos)
	if not _drag.is_empty():
		_update_drag(e.position)


func _cancel_touch() -> void:
	_end_drag(true)
	_touches.clear()
	_press_index = -1


# ============================================================================ taps

func _on_tap(p: Vector2) -> void:
	var ray := rig.screen_ray(p)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	# NERA herself
	var nera_c := nera.global_position + nera.basis.y * 0.4
	if _ray_sphere(o, d, nera_c, 0.42) >= 0.0 and not _walking:
		_stats["taps_nera"] += 1
		nera.look_at_camera()
		nera.flash(0.6)
		Audio.play_note(_stats["taps_nera"])
		return
	# Bells / echo stones
	var best_bell := {}
	var best_t := INF
	for b in model.bells:
		var bv: Node3D = view.bell_views[b["id"]]
		var c: Vector3 = bv.global_position + bv.global_basis.y * 0.6
		var t := _ray_sphere(o, d, c, 0.55)
		if t >= 0.0 and t < best_t:
			best_t = t
			best_bell = b
	var hit := view.pick_block(o, d, ws)
	if not best_bell.is_empty() and (hit.is_empty() or best_t <= hit["t"] + 0.3):
		_go_to_bell(best_bell)
		return
	var target := _node_from_hit(hit) if not hit.is_empty() else ""
	if target == "":
		target = _nearest_node_on_screen(p, 56.0)
	if target == "":
		_show_marker(hit.get("point", o + d * 60.0), false)
		return
	_walk_to(target)


func _node_from_hit(hit: Dictionary) -> String:
	var gid: String = hit["group"]
	var cell: Vector3i = hit["cell"]
	var nrm: Vector3i = hit["normal"]
	var base_gid := gid.trim_suffix(LevelModel.ECHO_SUFFIX)
	var g: LevelModel.GroupDef = model.group_by_id.get(base_gid)
	if g:
		for b in g.blocks:
			if b.cell == cell and b.kind == LevelModel.BlockKind.STAIR:
				var sid := NavGraph.make_id(gid, cell, b.up)
				if nav.nodes.has(sid):
					return sid
	var direct := NavGraph.make_id(gid, cell + nrm, nrm)
	if nav.nodes.has(direct):
		return direct
	# Side hit: prefer the top of the column, then NERA's current gravity.
	var up_ids := [NavGraph.make_id(gid, cell + Vector3i.UP, Vector3i.UP)]
	var cur: NavGraph.NavNode = nav.nodes.get(node_id)
	if cur:
		up_ids.append(NavGraph.make_id(gid, cell + cur.local_up, cur.local_up))
	for uid in up_ids:
		if nav.nodes.has(uid):
			return uid
	return ""


func _nearest_node_on_screen(p: Vector2, radius: float) -> String:
	var best := ""
	var best_d := radius
	for id in nav.nodes:
		var n: NavGraph.NavNode = nav.nodes[id]
		var sp := rig.unproject(view.node_feet(n))
		var dd := sp.distance_to(p)
		if dd < best_d:
			best_d = dd
			best = id
	return best


static func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var cc := oc.dot(oc) - r * r
	var h := b * b - cc
	if h < 0.0:
		return -1.0
	return -b - sqrt(h)


func _walk_to(target: String, bell: Dictionary = {}) -> void:
	if _falling:
		return
	var start := node_id
	if _walking:
		# Re-route from the node NERA is heading to.
		start = _path[0] if not _path.is_empty() else node_id
	var path := nav.find_path(start, target)
	if path.is_empty():
		var n: NavGraph.NavNode = nav.nodes.get(target)
		if n:
			_show_marker(view.node_feet(n), false)
			nera.face(view.node_feet(n) - nera.global_position)
		Audio.play("deny", 0.0, -8.0)
		return
	var tn: NavGraph.NavNode = nav.nodes[target]
	_show_marker(view.node_feet(tn), true)
	_pending_bell = bell
	if _walking:
		# The edge in progress still ends at `start` (path[0]); keep it so the path stays
		# continuous. Dropping it made NERA snap a tile ahead, or error out when the
		# tapped tile was the one she was already heading to.
		_path = path
		return
	path.remove_at(0)
	_path = path
	if _path.is_empty():
		_arrive_final()
		return
	_start_next_edge()


func _go_to_bell(b: Dictionary) -> void:
	var sid := model.bell_stand_id(b)
	if not nav.nodes.has(sid):
		Audio.play("deny", 0.0, -8.0)
		return
	if sid == node_id and not _walking:
		_ring_bell(b)
		return
	_walk_to(sid, b)


# ============================================================================ walking

func _start_next_edge() -> void:
	if _path.is_empty():
		_walking = false
		nera.set_state(Nera.State.IDLE)
		_arrive_final()
		return
	var to_id: String = _path[0]
	var e := nav.edge_between(node_id, to_id)
	if e == null or not _groups_still(node_id, to_id):
		_path.clear()
		_walking = false
		nera.set_state(Nera.State.IDLE)
		return
	var a: NavGraph.NavNode = nav.nodes[node_id]
	var b: NavGraph.NavNode = nav.nodes[to_id]
	var fa := view.node_feet(a)
	var fb := view.node_feet(b)
	var ua := view.node_up(a)
	var ub := view.node_up(b)
	_edge_kind = e.kind
	_edge_pts = []
	match e.kind:
		NavGraph.EdgeKind.WALK:
			var pa := Vector3(e.from_port) * 0.5
			var pb := Vector3(e.to_port) * 0.5
			_edge_pts = [[fa, ua, false], [pa, ua, false]]
			if e.teleports():
				_edge_pts.append([pb, ub, true])
			_edge_pts.append([fb, ub, false])
		NavGraph.EdgeKind.CLIMB:
			# The ladder hangs on the wall of the higher tile, facing the lower one. Climb in a
			# vertical column in front of the rungs, both ways: going down, first step out over
			# the edge, then descend (never through the block).
			var going_up := fb.dot(ua) >= fa.dot(ua)
			var lo := fa if going_up else fb
			var hi := fb if going_up else fa
			var rise := (hi - lo).dot(ua)
			var w := (hi - lo) - ua * rise
			w = w.normalized() if w.length_squared() > 1e-6 else -rig.view_dir()
			var col_lo := lo + w * LADDER_GAP
			var col_hi := col_lo + ua * (rise + 0.04)
			_climb_face = w
			if going_up:
				_edge_pts = [[fa, ua, false], [col_lo, ua, false], [col_hi, ua, false], [fb, ub, false]]
			else:
				_edge_pts = [[fa, ua, false], [col_hi, ua, false], [col_lo, ua, false], [fb, ub, false]]
		NavGraph.EdgeKind.GRAVITY:
			var corner := fa + ub * (fb - fa).dot(ub)
			_edge_pts = [[fa, ua, false], [corner, ua, false], [corner, ub, false], [fb, ub, false]]
	_edge_seg = 0
	_edge_t = 0.0
	_walking = true
	nera.set_state(Nera.State.WALK)
	if e.kind == NavGraph.EdgeKind.GRAVITY:
		Audio.play("gravity", 0.05, -4.0)


func _groups_still(a: String, b: String) -> bool:
	return not _busy.has(nav.nodes[a].group.trim_suffix(LevelModel.ECHO_SUFFIX)) and not _busy.has(nav.nodes[b].group.trim_suffix(LevelModel.ECHO_SUFFIX)) and _drag.is_empty()


func _process_walk(delta: float) -> void:
	if not _walking:
		return
	var remaining := delta
	while remaining > 0.0 and _walking:
		var p0: Array = _edge_pts[_edge_seg]
		var p1: Array = _edge_pts[_edge_seg + 1]
		var from: Vector3 = p0[0]
		var to: Vector3 = p1[0]
		if p1[2]:
			# Seam between two tiles that only meet on screen: jump to the twin point.
			_edge_seg += 1
			if _edge_seg >= _edge_pts.size() - 1:
				_finish_edge()
			continue
		var seg_len := maxf(from.distance_to(to), 0.0001)
		var climbing := _edge_kind == NavGraph.EdgeKind.CLIMB and _edge_seg == 1
		var speed := (CLIMB_SPEED if climbing else WALK_SPEED)
		nera.set_state(Nera.State.CLIMB if climbing else Nera.State.WALK)
		var step := speed * remaining
		var left := seg_len * (1.0 - _edge_t)
		var up: Vector3 = p0[1] if _edge_t < 0.5 or _edge_kind != NavGraph.EdgeKind.GRAVITY else p1[1]
		if _edge_kind == NavGraph.EdgeKind.GRAVITY and _edge_seg == 1:
			up = p1[1]
		if step >= left:
			remaining -= left / speed
			_edge_t = 0.0
			nera.set_pose(to + _stair_offset(to), up)
			nera.advance(left)
			_footstep(left)
			_edge_seg += 1
			if _edge_seg >= _edge_pts.size() - 1:
				_finish_edge()
		else:
			_edge_t += step / seg_len
			remaining = 0.0
			var pos := from.lerp(to, _edge_t)
			nera.set_pose(pos + _stair_offset(pos), up)
			nera.advance(step)
			_footstep(step)
			nera.face(_climb_face if climbing else to - from)


## Stairs are drawn as STAIR_STEPS steps, but the path runs along their diagonal. Lift the
## feet onto the step surface so they never sink into a step: each riser is climbed over
## the last STAIR_RISE of the tread below it (position based, so it works both ways and
## while standing still). Returns the offset to add to the path position.
func _stair_offset(p: Vector3) -> Vector3:
	var ids: Array[String] = [node_id]
	if _walking and not _path.is_empty():
		ids.append(_path[0])
	var best := Vector3.ZERO
	for id in ids:
		var n: NavGraph.NavNode = nav.nodes.get(id)
		if n == null or n.kind != NavGraph.Kind.STAIR:
			continue
		var xf := view.group_transform(n.group)
		var d := (xf.basis * Vector3(n.local_dir)).normalized()
		var u := (xf.basis * Vector3(n.local_up)).normalized()
		var rel := p - xf * n.local_feet()
		var s := rel.dot(d) + 0.5          # 0 = bottom edge, 1 = top edge
		var h := rel.dot(u)                # height above the stair's centre
		if absf(rel.dot(d.cross(u))) > 0.55 or s < -0.4 or s > 1.4 or absf(h) > 0.75:
			continue
		var surf := -0.5
		for j in STAIR_STEPS:
			var sj := float(j) / STAIR_STEPS
			surf += smoothstep(sj - STAIR_RISE, sj, s) / STAIR_STEPS
		var lift := clampf(surf - h, 0.0, 0.3)
		if lift > best.length():
			best = u * lift
	return best


func _footstep(dist: float) -> void:
	_step_acc += dist
	if _step_acc >= 0.31:
		_step_acc = 0.0
		Audio.play("step", 0.12, -10.0 if model.world != 3 else -12.0)


func _finish_edge() -> void:
	var to_id: String = _path.pop_front()
	node_id = to_id
	var n: NavGraph.NavNode = nav.nodes.get(to_id)
	if n == null:
		# The tile vanished while she was walking onto it.
		_walking = false
		_path.clear()
		_fall()
		return
	_stats["steps"] += 1
	if n and n.up != Vector3i.UP:
		_stats["wall_steps"] += 1
	if n and not n.group.ends_with(LevelModel.ECHO_SUFFIX):
		safe_id = to_id
	elif n:
		_stats["echo_cross"] = true
	_on_enter_node(to_id, _path.is_empty())
	if _done or _falling:
		_walking = false
		return
	if _path.is_empty():
		_walking = false
		nera.set_state(Nera.State.IDLE)
		_arrive_final()
	else:
		_start_next_edge()


func _on_enter_node(id: String, final: bool) -> void:
	var got := model.collect_at(ws, id)
	for item_id in got:
		_on_item(item_id)
	for t in model.triggers:
		if t["once"] and ws.fired.has(t["id"]):
			continue
		if model.trigger_nodes(t).has(id):
			ws.fired[t["id"]] = true
			_apply(t["actions"], "living")
	if final:
		var plates := model.plate_nodes()
		if plates.has(id):
			var p: Dictionary = plates[id]
			if not (p["once"] and ws.fired.has(p["id"])):
				ws.fired[p["id"]] = true
				Audio.play("plate", 0.04, -3.0)
				_press_plate_visual(p["id"])
				_apply(p["actions"], "plate")
	if id == model.goal_id():
		_complete()


func _arrive_final() -> void:
	if not _pending_bell.is_empty():
		var b := _pending_bell
		_pending_bell = {}
		if node_id == model.bell_stand_id(b):
			_ring_bell(b)


func _ring_bell(b: Dictionary) -> void:
	var bv: Node3D = view.bell_views[b["id"]]
	var c: Vector3 = bv.global_position + bv.global_basis.y * 0.65
	nera.face(c - nera.global_position)
	nera.interact(c)
	interaction_started.emit()
	var style: String = b["style"]
	Audio.play("echo_record" if style == "echo" else ("gravity" if style == "gravity" else "bell"), 0.03, -2.0)
	var halo: MeshInstance3D = bv.get_node_or_null("Halo")
	if halo:
		var m: ShaderMaterial = halo.material_override
		var tw := create_tween()
		tw.tween_method(func(v): m.set_shader_parameter("intensity", v), 2.2, 0.45, 1.2)
	_input_locked += 1
	get_tree().create_timer(0.38).timeout.connect(func():
		_input_locked = maxi(_input_locked - 1, 0)
		_apply(b["actions"], style))


# ============================================================================ actions

func _apply(actions: Array, source: String) -> void:
	var before := ws.copy()
	var echo_groups := []
	for a in actions:
		if a is Dictionary and a.get("do", "") == "echo":
			echo_groups.append(str(a.get("group", "")))
	var moved := model.apply_actions(ws, actions, node_id)
	for gid in echo_groups:
		if ws.echoes.has(gid):
			var dur := float(_echo_duration(gid))
			_echo_time[gid] = [dur, dur]
			view.show_echo(gid, int(ws.echoes[gid]["stop"]))
	for gid in moved:
		var g: LevelModel.GroupDef = model.group_by_id[gid]
		var from_v := g.value_of(model.group_stop(before, gid))
		var to_v := g.value_of(model.group_stop(ws, gid))
		_animate_group(gid, from_v, to_v, source)
	if before.flags.hash() != ws.flags.hash():
		Audio.play("reveal", 0.0, -2.0)
	_state_changed()


func _echo_duration(gid: String) -> float:
	for b in model.bells:
		for a in b["actions"]:
			if a is Dictionary and a.get("do", "") == "echo" and str(a.get("group", "")) == gid:
				return float(b["raw"].get("duration", 14.0))
	return 14.0


func _animate_group(gid: String, from_v: float, to_v: float, source: String) -> void:
	var g: LevelModel.GroupDef = model.group_by_id[gid]
	if g.wraps:
		var dd := fposmod(to_v - from_v + 2.0, 4.0) - 2.0
		to_v = from_v + dd
	var dist := absf(to_v - from_v)
	var dur := 0.55 + 0.28 * dist
	if source == "living":
		dur = 1.2 + 0.15 * dist
	_busy[gid] = true
	var tw := create_tween()
	var trans := Tween.TRANS_BACK if source != "living" else Tween.TRANS_ELASTIC
	if source == "living" and dist > 3.0:
		trans = Tween.TRANS_QUART
	tw.tween_method(func(v): _set_group_value(gid, v), from_v, to_v, dur).set_trans(trans).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		_set_group_value(gid, g.value_of(model.group_stop(ws, gid)))
		_busy.erase(gid)
		rig.punch(0.012)
		Audio.play("thunk", 0.05, -6.0)
		_state_changed())
	Audio.play("living" if source == "living" else ("gravity_move" if source == "gravity" else "rumble"), 0.05, -4.0)


func _set_group_value(gid: String, v: float) -> void:
	view.set_group_value(gid, v)


func _state_changed() -> void:
	nav = model.nav(ws)
	view.refresh_tiers(ws)
	_update_plate_visuals()
	if _walking and not _path.is_empty():
		# Drop the rest of the route if it no longer exists.
		# The edge in progress always runs to its end (_path[0]); _finish_edge drops NERA if
		# that tile no longer exists. Emptying the path mid-edge used to crash the walk.
		var prev := node_id
		for nid in _path:
			if nav.edge_between(prev, nid) == null:
				_path = [_path[0]] as Array[String]
				break
			prev = nid
	if not nav.nodes.has(node_id) and not _walking and _busy.is_empty():
		_fall()


# ============================================================================ mechanism drags

func _find_drag_target(p: Vector2) -> Dictionary:
	var ray := rig.screen_ray(p)
	var hit := view.pick_block(ray[0], ray[1], ws)
	var gid := ""
	if not hit.is_empty():
		gid = str(hit["group"])
	# Handles are generous touch targets.
	var best_t := INF if hit.is_empty() else float(hit["t"])
	for g in model.groups:
		if g.raw.get("handle", null) == null or not model.is_group_controllable(ws, g.id):
			continue
		var h: Dictionary = g.raw["handle"]
		var at := Iso.vec3(h.get("at", [g.pivot2.x * 0.5, g.pivot2.y * 0.5, g.pivot2.z * 0.5]))
		var wp: Vector3 = view.group_transform(g.id) * at
		var sp := rig.unproject(wp)
		if sp.distance_to(p) < 70.0:
			var t := (wp - (ray[0] as Vector3)).dot(ray[1])
			if t < best_t + 2.0:
				gid = g.id
				best_t = t
	if gid == "" or gid.ends_with(LevelModel.ECHO_SUFFIX):
		return {}
	if not model.is_group_controllable(ws, gid) or _busy.has(gid):
		return {}
	return {"group": gid}


func _begin_drag(cand: Dictionary, p: Vector2) -> void:
	var gid: String = cand["group"]
	var g: LevelModel.GroupDef = model.group_by_id[gid]
	var gv: LevelView.GroupView = view.group_views[gid]
	_drag = {"group": gid, "start_value": gv.value, "locked": false, "last_click": gv.value}
	# Riding rules: NERA may ride a structure only if her up axis survives the motion.
	var n: NavGraph.NavNode = nav.nodes.get(node_id)
	if n and n.group == gid and g.type == LevelModel.GroupType.ROTATOR and Iso.axis_index(n.up) != g.axis:
		_drag["locked"] = true
	if n and n.group == gid and g.type == LevelModel.GroupType.ROTATOR and absf(Vector3(n.up)[g.axis]) < 0.5:
		_drag["locked"] = true
	if _walking:
		# Stop at the next tile.
		_path = [_path[0]] if not _path.is_empty() else []
	if g.type == LevelModel.GroupType.ROTATOR:
		var piv := Vector3(g.pivot2) * 0.5
		var ax := Iso.axis_vector(g.axis)
		_drag["pivot"] = piv
		_drag["axis"] = ax
		_drag["e1"] = LevelView.basis_y_to(ax).x
		_drag["e2"] = ax.cross(_drag["e1"])
		_drag["a0"] = _plane_angle(p)
	else:
		var h: Dictionary = g.raw.get("handle", {})
		var at := Iso.vec3(h.get("at", [0, 0, 0]))
		_drag["origin"] = at
		_drag["dir"] = Vector3(g.slide).normalized()
		_drag["t0"] = _line_param(p)
	Audio.play("grab", 0.05, -8.0)
	interaction_started.emit()


func _plane_angle(p: Vector2) -> float:
	var ray := rig.screen_ray(p)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var ax: Vector3 = _drag["axis"]
	var piv: Vector3 = _drag["pivot"]
	var denom := d.dot(ax)
	if absf(denom) < 1e-4:
		return 0.0
	var t := (piv - o).dot(ax) / denom
	var hit := o + d * t - piv
	return atan2(hit.dot(_drag["e2"]), hit.dot(_drag["e1"]))


func _line_param(p: Vector2) -> float:
	var ray := rig.screen_ray(p)
	var o: Vector3 = ray[0]
	var d: Vector3 = ray[1]
	var a: Vector3 = _drag["dir"]
	var w0: Vector3 = o - (_drag["origin"] as Vector3)
	var b := d.dot(a)
	var den := 1.0 - b * b
	if den < 1e-4:
		return 0.0
	return (w0.dot(a) - b * w0.dot(d)) / den


func _update_drag(p: Vector2) -> void:
	var gid: String = _drag["group"]
	var g: LevelModel.GroupDef = model.group_by_id[gid]
	var raw_v: float
	if g.type == LevelModel.GroupType.ROTATOR:
		var a := _plane_angle(p)
		var da := angle_difference(_drag["a0"], a)
		_drag["a0"] = a
		_drag["acc"] = float(_drag.get("acc", 0.0)) + da
		raw_v = float(_drag["start_value"]) + float(_drag["acc"]) / (PI * 0.5) * sensitivity
	else:
		raw_v = float(_drag["start_value"]) + (_line_param(p) - float(_drag["t0"])) * sensitivity
	if _drag["locked"]:
		# Strain: the structure resists while NERA stands on it.
		raw_v = float(_drag["start_value"]) + clampf(raw_v - float(_drag["start_value"]), -0.08, 0.08)
	elif not g.wraps:
		var lo := g.min_value()
		var hi := g.max_value()
		if raw_v < lo:
			raw_v = lo - (1.0 - exp(-(lo - raw_v))) * 0.25
		elif raw_v > hi:
			raw_v = hi + (1.0 - exp(-(raw_v - hi))) * 0.25
	_set_group_value(gid, raw_v)
	# Soft detent clicks while passing stops.
	var nearest := g.value_of(g.nearest_stop(raw_v))
	if absf(raw_v - nearest) < 0.08 and absf(float(_drag["last_click"]) - nearest) > 0.5:
		_drag["last_click"] = nearest
		Audio.play("tick", 0.08, -12.0)
		if Settings.haptics:
			Input.vibrate_handheld(12)


func _end_drag(cancel: bool) -> void:
	if _drag.is_empty():
		return
	var gid: String = _drag["group"]
	var g: LevelModel.GroupDef = model.group_by_id[gid]
	var gv: LevelView.GroupView = view.group_views[gid]
	var cur := gv.value
	var old_stop := model.group_stop(ws, gid)
	var target := old_stop
	if not cancel and not _drag["locked"]:
		# Nearest permitted stop.
		var order := range(g.stops.size())
		order.sort_custom(func(a, b): return absf(g._wrapped_delta(cur, g.value_of(a))) < absf(g._wrapped_delta(cur, g.value_of(b))))
		for s in order:
			if model.move_allowed(ws, gid, s, node_id):
				target = s
				break
	_drag = {}
	var to_v := g.value_of(target)
	if g.wraps:
		to_v = cur + g._wrapped_delta(to_v, cur)
	_busy[gid] = true
	var tw := create_tween()
	tw.tween_method(func(v): _set_group_value(gid, v), cur, to_v, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		_set_group_value(gid, g.value_of(target))
		_busy.erase(gid)
		if target != old_stop:
			ws.groups[gid] = target
			_tick_echo_ops()
			Audio.play("snap", 0.05, -3.0)
			if Settings.haptics:
				Input.vibrate_handheld(25)
			rig.punch(0.02)
		_state_changed())


func _tick_echo_ops() -> void:
	pass  # Runtime echoes are timed; the solver models them by operation count.


func rotate_camera(dir: int) -> bool:
	if not bool(model.data.get("camera", {}).get("rotatable", false)):
		return false
	if _walking or not _busy.is_empty() or not _drag.is_empty() or rig.is_rotating():
		return false
	ws.view = posmod(ws.view + dir, 4)
	rig.set_view(ws.view)
	_input_locked += 1
	Audio.play("camera", 0.0, -6.0)
	await rig.rotation_finished
	_input_locked = maxi(_input_locked - 1, 0)
	_state_changed()
	return true


# ============================================================================ frame

func _process(delta: float) -> void:
	if not _done:
		_stats["time"] += delta
	_process_walk(delta)
	# Riding: follow a moving structure.
	if not _walking and not _falling:
		var n: NavGraph.NavNode = nav.nodes.get(node_id)
		if n == null:
			var old_nav := model.nav(ws)
			n = old_nav.nodes.get(node_id)
		if n:
			var f := view.node_feet(n)
			nera.set_pose(f + _stair_offset(f), view.node_up(n))
	# No ground shadow anywhere along a ladder (she hangs in the air beside the wall).
	nera.airborne = _walking and _edge_kind == NavGraph.EdgeKind.CLIMB
	_process_echoes(delta)
	_ambient_feedback(delta)


func _process_echoes(delta: float) -> void:
	for gid in _echo_time.keys():
		var e: Array = _echo_time[gid]
		e[0] -= delta
		view.set_echo_life(gid, e[0] / e[1])
		if e[0] <= 0.0:
			_echo_time.erase(gid)
			ws.echoes.erase(gid)
			view.hide_echo(gid)
			Audio.play("echo_fade", 0.0, -4.0)
			var on_echo := node_id.begins_with(gid + LevelModel.ECHO_SUFFIX)
			var heading_to_echo := false
			for nid in _path:
				if nid.begins_with(gid + LevelModel.ECHO_SUFFIX):
					heading_to_echo = true
			nav = model.nav(ws)
			if on_echo or (_walking and heading_to_echo):
				_path.clear()
				_walking = false
				_fall()
			else:
				_state_changed()


func _ambient_feedback(_delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if view.gate:
		var ring: Node3D = view.gate.get_node_or_null("Ring")
		var dist := nera.global_position.distance_to(view.gate.global_position)
		if ring:
			ring.rotate_y(_delta * (0.6 + 3.0 * clampf(1.0 - dist / 5.0, 0.0, 1.0)))
	for b in model.bells:
		var bv: Node3D = view.bell_views[b["id"]]
		var halo: MeshInstance3D = bv.get_node_or_null("Halo")
		if halo == null:
			continue
		var dist2 := nera.global_position.distance_to(bv.global_position)
		var near := clampf(1.0 - dist2 / 3.0, 0.0, 1.0)
		var m: ShaderMaterial = halo.material_override
		var cur := float(m.get_shader_parameter("intensity"))
		var want := 0.35 + 0.5 * near + 0.1 * sin(t * 2.0)
		m.set_shader_parameter("intensity", lerpf(cur, want, 0.05))


# ============================================================================ items, plates

func _on_item(item_id: String) -> void:
	var it: Dictionary = {}
	for i in model.items:
		if i["id"] == item_id:
			it = i
	var iv: Node3D = view.item_views.get(item_id)
	if iv:
		var tw := create_tween()
		tw.tween_property(iv, "scale", Vector3.ONE * 1.8, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(iv, "scale", Vector3.ZERO, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func(): iv.visible = false)
	nera.flash(1.0)
	Audio.play("fragment" if it.get("type", "") == "fragment" else "glyph", 0.0, -1.0)
	item_collected.emit(item_id, it.get("type", "fragment"))
	view.refresh_tiers(ws)
	nav = model.nav(ws)


func _press_plate_visual(pid: String) -> void:
	var pv: Node3D = view.plate_views.get(pid)
	if pv == null:
		return
	var top: Node3D = pv.get_node("Top")
	var tw := create_tween()
	tw.tween_property(top, "position:y", 0.015, 0.12)
	tw.tween_property(top, "position:y", 0.05, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _update_plate_visuals() -> void:
	for p in model.plates:
		var pv: Node3D = view.plate_views.get(p["id"])
		if pv == null:
			continue
		var halo: MeshInstance3D = pv.get_node("Halo")
		var on := ws.fired.has(p["id"])
		var m: ShaderMaterial = halo.material_override
		m.set_shader_parameter("intensity", 0.75 if on else 0.18)


func _build_tap_marker() -> void:
	_tap_marker = MeshInstance3D.new()
	_tap_marker.mesh = MatLib.quad()
	_tap_mat = MatLib.glow(pal["glow"], 0.0, true)
	_tap_mat.set_shader_parameter("ring", 1.0)
	_tap_mat.set_shader_parameter("falloff", 6.0)
	_tap_marker.material_override = _tap_mat
	_tap_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tap_marker)


func _show_marker(pos: Vector3, ok: bool) -> void:
	_tap_marker.global_position = pos + Vector3(0, 0.05, 0)
	_tap_mat.set_shader_parameter("color", pal["glow"] if ok else Color(0.85, 0.85, 0.95, 0.6))
	var tw := create_tween()
	tw.tween_method(func(v):
		_tap_mat.set_shader_parameter("ring_radius", 0.2 + v * 0.6)
		_tap_mat.set_shader_parameter("intensity", (1.0 - v) * 1.2)
		_tap_marker.scale = Vector3.ONE * 0.9, 0.0, 1.0, 0.55)
	if ok:
		Audio.play("tap", 0.06, -14.0)


# ============================================================================ falling, hints, completion

func _fall() -> void:
	if _falling or _done:
		return
	_falling = true
	_walking = false
	_path.clear()
	_input_locked += 1
	Audio.play("fall", 0.0, -2.0)
	var tw := nera.fall(rig.view_dir() * -1.0)
	await tw.finished
	await get_tree().create_timer(0.35).timeout
	nav = model.nav(ws)
	if not nav.nodes.has(safe_id):
		safe_id = model.start_id()
	node_id = safe_id
	var n: NavGraph.NavNode = nav.nodes.get(node_id)
	if n:
		nera.set_pose(view.node_feet(n) + _stair_offset(view.node_feet(n)), view.node_up(n), true)
	Audio.play("appear", 0.0, -4.0)
	await nera.appear().finished
	_falling = false
	_input_locked = maxi(_input_locked - 1, 0)


func show_hint(index: int) -> void:
	var hints: Array = model.data.get("hints", [])
	if hints.is_empty():
		return
	var i := clampi(index, 0, hints.size() - 1)
	_stats["hints"] += 1
	var targets: Array = model.data.get("hint_targets", [])
	if i < targets.size():
		var tp := Iso.vec3(targets[i])
		nera.point_lumen(tp)
		get_tree().create_timer(4.5).timeout.connect(func(): nera.point_lumen(null))
	Audio.play("hint", 0.0, -6.0)
	hint_shown.emit(i, str(hints[i]))


func _complete() -> void:
	if _done:
		return
	_done = true
	_path.clear()
	_walking = false
	_input_locked += 1
	var gate := view.gate
	if gate:
		var fwd := gate.global_basis.z
		var tw := create_tween()
		tw.tween_property(nera, "position", nera.position + fwd * 0.35, 0.5)
		nera.face(fwd)
	Audio.play("complete", 0.0, 0.0)
	await get_tree().create_timer(0.5).timeout
	nera.celebrate()
	if gate:
		var curtain: MeshInstance3D = gate.get_node_or_null("Curtain")
		if curtain:
			var m: ShaderMaterial = curtain.material_override
			var tw2 := create_tween()
			tw2.tween_method(func(v): m.set_shader_parameter("intensity", v), 0.7, 3.0, 0.8)
	rig.zoom_target = rig.zoom_target * 1.12
	await get_tree().create_timer(1.6).timeout
	var stats := _stats.duplicate()
	stats["fragments"] = 0
	stats["glyph"] = false
	for it in model.items:
		if ws.collected.has(it["id"]):
			if it["type"] == "fragment":
				stats["fragments"] += 1
			else:
				stats["glyph"] = true
	stats["fragments_total"] = model.fragment_total()
	stats["has_glyph"] = model.has_glyph()
	completed.emit(stats)


func stats() -> Dictionary:
	return _stats
