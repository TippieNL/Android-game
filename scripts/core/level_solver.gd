class_name LevelSolver
extends RefCounted
## Exhaustive breadth-first solver over puzzle states.
##
## A state is (WorldState, the connected region NERA stands in). Walking inside a region
## is free; every mechanism use (drag a structure to a stop, press a plate, ring a bell,
## record an echo, turn the camera) costs one "op". The solver proves a level can be
## finished, reports the minimum number of ops, which collectibles are reachable and
## how many reachable states can no longer reach the exit (soft-locks).

var model: LevelModel
var max_states := 40000
var collect_states := false  # audit tools: return every explored [WorldState, node]
var _comp_cache := {}


func _init(m: LevelModel) -> void:
	model = m


func solve() -> Dictionary:
	var result := {
		"solvable": false, "min_ops": -1, "plan": [], "explored": 0,
		"items": {}, "dead_ends": 0, "truncated": false,
	}
	var ws0 := model.initial_state()
	var n0 := model.start_id()
	if not model.nav(ws0).nodes.has(n0):
		result["error"] = "start node %s does not exist" % n0
		return result
	var goal := model.goal_id()
	var visited := {}   # key -> {parent, op, ops}
	var children := {}  # key -> Array of child keys
	var solved_keys := {}
	var queue: Array = []
	var first := _close(ws0, n0)
	var k0 := _key(first[0], first[1])
	visited[k0] = {"parent": "", "op": "start", "ops": 0}
	queue.append([first[0], first[1], 0, k0])
	var head := 0
	while head < queue.size():
		if visited.size() > max_states:
			result["truncated"] = true
			break
		var entry: Array = queue[head]
		head += 1
		var ws: WorldState = entry[0]
		var node: String = entry[1]
		var ops: int = entry[2]
		var key: String = entry[3]
		if collect_states:
			if not result.has("states"):
				result["states"] = []
			result["states"].append([ws, node])
		var nav := model.nav(ws)
		var r := nav.reach(node)
		for it in model.items:
			if ws.collected.has(it["id"]):
				result["items"][it["id"]] = true
		if r.has(goal):
			solved_keys[key] = true
			if not result["solvable"]:
				result["solvable"] = true
				result["min_ops"] = ops
				result["plan"] = _plan(visited, key)
			continue
		children[key] = []
		for nxt in _successors(ws, node, r, nav):
			var cws: WorldState = nxt[0]
			var closed := _close(cws, nxt[1])
			var ck := _key(closed[0], closed[1])
			children[key].append(ck)
			if visited.has(ck):
				continue
			visited[ck] = {"parent": key, "op": nxt[2], "ops": ops + 1}
			queue.append([closed[0], closed[1], ops + 1, ck])
	result["explored"] = visited.size()
	result["dead_ends"] = _count_dead_ends(visited, children, solved_keys)
	return result


## Greedy closure: collect every reachable item and fire every reachable trigger.
func _close(ws: WorldState, node: String) -> Array:
	var w := ws.copy()
	var guard := 0
	while guard < 32:
		guard += 1
		var nav := model.nav(w)
		if not nav.nodes.has(node):
			break
		var r := nav.reach(node)
		var changed := false
		for it in model.items:
			if not w.collected.has(it["id"]) and r.has(model.item_node(it)):
				w.collected[it["id"]] = true
				if it["type"] == "fragment":
					w.fragments += 1
				changed = true
		for t in model.triggers:
			if w.fired.has(t["id"]):
				continue
			for tid in model.trigger_nodes(t):
				if r.has(tid):
					model.apply_actions(w, t["actions"], node)
					w.fired[t["id"]] = true
					changed = true
					break
		if not changed:
			break
	return [w, node]


func _successors(ws: WorldState, node: String, r: Dictionary, nav: NavGraph) -> Array:
	var out := []
	var standing: Array[String] = []
	for nid in r:
		if nav.terminal.has(nid) and nid != node:
			continue
		standing.append(nid)
	# Drag a structure to another stop.
	for g in model.groups:
		if not model.is_group_controllable(ws, g.id):
			continue
		var cur := model.group_stop(ws, g.id)
		for s in g.stops.size():
			if s == cur:
				continue
			var seen := {}
			for nid in standing:
				if not model.move_allowed(ws, g.id, s, nid):
					continue
				var nws := ws.copy()
				nws.groups[g.id] = s
				var pos := _tick_echoes(nws, nid, r)
				if pos == "":
					continue
				var ck := _key(nws, pos)
				if seen.has(ck):
					continue
				seen[ck] = true
				out.append([nws, pos, {"kind": "drag", "group": g.id, "stop": s, "stand": nid}])
	# Pressure plates.
	for p in model.plates:
		var pid := model.node_id_of(p)
		if not r.has(pid) or pid == node:
			continue
		if p["once"] and ws.fired.has(p["id"]):
			continue
		var nws := ws.copy()
		model.apply_actions(nws, p["actions"], pid)
		nws.fired[p["id"]] = true
		var pos := _tick_echoes(nws, pid, r)
		if pos != "":
			out.append([nws, pos, {"kind": "press", "id": p["id"], "stand": pid}])
	# Bells / echo stones / gravity bells.
	for b in model.bells:
		var sid := model.bell_stand_id(b)
		if not r.has(sid):
			continue
		var nws := ws.copy()
		var had_echo := nws.echoes.duplicate(true)
		model.apply_actions(nws, b["actions"], sid)
		var pos := sid
		# A freshly recorded echo does not tick on its own op.
		for k in had_echo:
			if nws.echoes.has(k):
				pos = _tick_one(nws, k, pos, r)
		if pos != "":
			out.append([nws, pos, {"kind": "ring", "id": b["id"], "stand": sid}])
	# Camera rotation.
	if bool(model.data.get("camera", {}).get("rotatable", false)):
		for dv in [1, -1]:
			var seen := {}
			for nid in standing:
				var nws := ws.copy()
				nws.view = posmod(ws.view + dv, 4)
				if not model.nav(nws).nodes.has(nid):
					continue
				var ck := _key(nws, nid)
				if seen.has(ck):
					continue
				seen[ck] = true
				out.append([nws, nid, {"kind": "camera", "dir": dv, "stand": nid}])
	return out


func _tick_echoes(ws: WorldState, pos: String, r: Dictionary) -> String:
	for k in ws.echoes.keys():
		pos = _tick_one(ws, k, pos, r)
		if pos == "":
			return ""
	return pos


func _tick_one(ws: WorldState, k: String, pos: String, r: Dictionary) -> String:
	ws.echoes[k]["ops"] = int(ws.echoes[k]["ops"]) - 1
	if int(ws.echoes[k]["ops"]) > 0:
		return pos
	ws.echoes.erase(k)
	var nav := model.nav(ws)
	if nav.nodes.has(pos):
		return pos
	# NERA was on the fading echo: she may have stepped off it in time.
	for nid in r:
		if nav.nodes.has(nid) and not nav.terminal.has(nid):
			return nid
	return ""


func _key(ws: WorldState, node: String) -> String:
	return ws.full_key() + "@" + _canon(ws, node)


## Canonical representative of the region containing `node`.
func _canon(ws: WorldState, node: String) -> String:
	var nk := ws.nav_key()
	var comp: Dictionary = _comp_cache.get(nk, {})
	if comp.is_empty():
		var nav := model.nav(ws)
		for nid in nav.nodes:
			if comp.has(nid):
				continue
			if nav.terminal.has(nid):
				comp[nid] = nid
				continue
			var members: Array[String] = []
			var q: Array[String] = [nid]
			var seen := {nid: true}
			var head := 0
			var best: String = nid
			while head < q.size():
				var c: String = q[head]
				head += 1
				members.append(c)
				if c < best:
					best = c
				for e in nav.edges[c]:
					if seen.has(e.to) or nav.terminal.has(e.to):
						continue
					seen[e.to] = true
					q.append(e.to)
			for m in members:
				comp[m] = best
		comp["__built"] = "1"
		_comp_cache[nk] = comp
	return str(comp.get(node, node))


func _plan(visited: Dictionary, key: String) -> Array:
	var out := []
	var k := key
	while k != "":
		var v: Dictionary = visited[k]
		if not (v["op"] is String):
			out.push_front(v["op"])
		k = v["parent"]
	return out


func _count_dead_ends(visited: Dictionary, children: Dictionary, solved: Dictionary) -> int:
	var good := solved.duplicate()
	var changed := true
	while changed:
		changed = false
		for k in children:
			if good.has(k):
				continue
			for c in children[k]:
				if good.has(c):
					good[k] = true
					changed = true
					break
	var dead := 0
	for k in visited:
		if not good.has(k) and children.has(k):
			dead += 1
	return dead
