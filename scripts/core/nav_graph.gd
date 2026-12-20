class_name NavGraph
extends RefCounted
## Walkable-surface graph for one world state and camera view.
##
## A node is a place NERA can stand: the air cell above a walkable face (any face
## orientation, so walls and ceilings work under altered gravity) or a stair.
## Every node exposes "ports" — the midpoints of the edges NERA can leave through.
## Two ports connect when they face each other and project to the SAME screen point,
## regardless of their true 3D distance: perspective stitching falls out of this rule.

enum Kind { FLAT, STAIR }
enum EdgeKind { WALK, CLIMB, GRAVITY }


class NavNode:
	var id: String
	var group: String
	var local_cell: Vector3i
	var local_up: Vector3i
	var cell: Vector3i
	var up: Vector3i
	var kind: int = Kind.FLAT
	var dir: Vector3i = Vector3i.ZERO
	var local_dir: Vector3i = Vector3i.ZERO  # stairs: rising direction in the group's frame
	var feet2: Vector3i
	var ports: Dictionary = {}  # Vector3i leaving direction -> Vector3i doubled point

	func feet() -> Vector3:
		return Vector3(feet2) * 0.5

	## Feet position in the group's local (home pose) frame.
	func local_feet() -> Vector3:
		if kind == Kind.STAIR:
			return Vector3(local_cell)
		return Vector3(local_cell) - Vector3(local_up) * 0.5


class Edge:
	var to: String
	var kind: int = EdgeKind.WALK
	var from_port: Vector3i  # doubled
	var to_port: Vector3i    # doubled

	func teleports() -> bool:
		return from_port != to_port


var nodes: Dictionary = {}     # id -> NavNode
var edges: Dictionary = {}     # id -> Array[Edge]
var terminal: Dictionary = {}  # plate node ids: may be entered, never passed through
var view: Vector3i = Vector3i(1, 1, 1)
var occ: Dictionary = {}
var by_cell: Dictionary = {}   # "x,y,z|up" (world) -> id
var rejected_seams: Array = []  # [a, b] screen-only joints dropped as not visible (audits)
var _bmin := Vector3i.ZERO     # occupancy bounds (for visibility rays)
var _bmax := Vector3i.ZERO


static func make_id(group: String, local_cell: Vector3i, local_up: Vector3i) -> String:
	return "%s|%d,%d,%d|%d,%d,%d" % [group, local_cell.x, local_cell.y, local_cell.z, local_up.x, local_up.y, local_up.z]


static func build(model: LevelModel, ws: WorldState) -> NavGraph:
	var g := NavGraph.new()
	g.view = Iso.view_dir(ws.view)
	g.occ = model.build_occupancy(ws)
	g._compute_bounds()
	g._build_nodes()
	g._build_walk_edges()
	g._build_links(model)
	for p in model.plates:
		var pid := model.node_id_of(p)
		if g.nodes.has(pid):
			g.terminal[pid] = true
	return g


func _build_nodes() -> void:
	for cell in occ:
		var o: LevelModel.Occ = occ[cell]
		if o.solid_only or o.block == null:
			continue
		var b := o.block
		if b.kind == LevelModel.BlockKind.STAIR:
			var n := NavNode.new()
			n.group = o.group
			n.local_cell = b.cell
			n.local_up = b.up
			n.cell = cell
			n.up = o.gdef.dir_at(b.up, o.stop)
			n.kind = Kind.STAIR
			n.dir = o.gdef.dir_at(b.dir, o.stop)
			n.local_dir = b.dir
			n.feet2 = cell * 2
			n.ports[-n.dir] = cell * 2 - n.dir - n.up
			n.ports[n.dir] = cell * 2 + n.dir + n.up
			_add_node(n)
			continue
		if not b.walk:
			continue
		for lf in b.faces:
			var up := o.gdef.dir_at(lf, o.stop)
			var stand: Vector3i = cell + up
			if occ.has(stand):
				continue
			var n := NavNode.new()
			n.group = o.group
			n.local_cell = b.cell + lf
			n.local_up = lf
			n.cell = stand
			n.up = up
			n.feet2 = stand * 2 - up
			for t in Iso.tangents(up):
				n.ports[t] = n.feet2 + t
			_add_node(n)


func _add_node(n: NavNode) -> void:
	n.id = make_id(n.group, n.local_cell, n.local_up)
	nodes[n.id] = n
	edges[n.id] = []
	by_cell["%s|%s" % [Iso.cell_key(n.cell), Iso.cell_key(n.up)]] = n.id


func _pkey(up: Vector3i, d: Vector3i, k: Vector2i) -> String:
	return "%d,%d,%d|%d,%d,%d|%d,%d" % [up.x, up.y, up.z, d.x, d.y, d.z, k.x, k.y]


func _build_walk_edges() -> void:
	var portmap := {}
	for id in nodes:
		var n: NavNode = nodes[id]
		for d in n.ports:
			var pk := _pkey(n.up, d, Iso.key(n.ports[d], view))
			if not portmap.has(pk):
				portmap[pk] = []
			portmap[pk].append(id)
	for id in nodes:
		var a: NavNode = nodes[id]
		for d in a.ports:
			var p: Vector3i = a.ports[d]
			var bid := _front_most(portmap, a.up, -d, Iso.key(p, view))
			if bid == "" or bid == id:
				continue
			var b: NavNode = nodes[bid]
			var q: Vector3i = b.ports[-d]
			# Mutual: a must be the front-most partner of b as well.
			if _front_most(portmap, b.up, d, Iso.key(q, view)) != id:
				continue
			if _blocked(a, d, q, p) or _blocked(b, -d, p, q):
				continue
			# Perspective seam: both surfaces must actually be visible where they meet on
			# screen, otherwise the "connection" crosses a visible wall or step.
			if p != q and (not _seam_visible(a, d, p) or not _seam_visible(b, -d, q)):
				rejected_seams.append([id, bid])
				continue
			var e := Edge.new()
			e.to = bid
			e.kind = EdgeKind.WALK
			e.from_port = p
			e.to_port = q
			edges[id].append(e)


func _front_most(portmap: Dictionary, up: Vector3i, d: Vector3i, k: Vector2i) -> String:
	var lst = portmap.get(_pkey(up, d, k))
	if lst == null:
		return ""
	var best := ""
	var best_depth: int = -(1 << 30)
	for nid in lst:
		var n: NavNode = nodes[nid]
		var dep := Iso.depth(n.ports[d], view)
		if dep > best_depth:
			best_depth = dep
			best = nid
	return best


## A flat node cannot walk "into" a solid cell in front of it unless the partner tile
## is drawn in front of that wall (then the eye sees a continuous path).
func _blocked(a: NavNode, d: Vector3i, partner_port: Vector3i, own_port: Vector3i) -> bool:
	if a.kind != Kind.FLAT or partner_port == own_port:
		return false
	if not occ.has(a.cell + d):
		return false
	return Iso.depth(partner_port, view) <= Iso.depth(own_port, view)


func _compute_bounds() -> void:
	var first := true
	for c in occ:
		if first:
			_bmin = c
			_bmax = c
			first = false
		else:
			_bmin = Vector3i(mini(_bmin.x, c.x), mini(_bmin.y, c.y), mini(_bmin.z, c.z))
			_bmax = Vector3i(maxi(_bmax.x, c.x), maxi(_bmax.y, c.y), maxi(_bmax.z, c.z))


## Is node `n`'s walking surface visible to the camera along its edge `d` (port in
## doubled coords)? Samples three points just inside the surface along that edge and casts
## rays towards the camera through the occupancy grid. Any solid in the way (including
## the side face of the partner tile) means the joint does not read as a continuous path.
func _seam_visible(n: NavNode, d: Vector3i, port2: Vector3i) -> bool:
	var port := Vector3(port2) * 0.5
	var up := Vector3(n.up)
	var along := Vector3(d).cross(up)
	var inward := n.feet() - port
	var own := {n.cell - n.up: true} if n.kind == Kind.FLAT else {n.cell: true}
	for k in [-0.34, 0.0, 0.34]:
		var pt := port + inward * 0.25 + along * float(k) + up * 0.04
		if _ray_blocked(pt, own):
			return false
	return true


## 3D DDA through the unit cells (cell c spans c +- 0.5) from `p` towards the camera.
func _ray_blocked(p: Vector3, skip: Dictionary) -> bool:
	var dir := Vector3(view).normalized()
	var step := Vector3i(signi(view.x), signi(view.y), signi(view.z))
	var cell := Vector3i(floori(p.x + 0.5), floori(p.y + 0.5), floori(p.z + 0.5))
	var t_next := Vector3.ZERO
	var t_delta := Vector3.ZERO
	for i in 3:
		t_next[i] = (float(cell[i]) + 0.5 * step[i] - p[i]) / dir[i]
		t_delta[i] = absf(1.0 / dir[i])
	var t_prev := 0.0
	for _guard in 512:
		var axis := 0
		if t_next[1] < t_next[axis]:
			axis = 1
		if t_next[2] < t_next[axis]:
			axis = 2
		var t_exit: float = t_next[axis]
		if occ.has(cell) and not skip.has(cell) and _cell_blocks(cell, p, dir, t_prev, t_exit):
			return true
		t_prev = t_exit
		cell[axis] += step[axis]
		t_next[axis] += t_delta[axis]
		if (step.x > 0 and cell.x > _bmax.x) or (step.x < 0 and cell.x < _bmin.x) \
				or (step.y > 0 and cell.y > _bmax.y) or (step.y < 0 and cell.y < _bmin.y) \
				or (step.z > 0 and cell.z > _bmax.z) or (step.z < 0 and cell.z < _bmin.z):
			return false
	return false


## Full blocks occlude; stairs occlude only below their steps; bells (small props) do not.
func _cell_blocks(cell: Vector3i, p: Vector3, dir: Vector3, t0: float, t1: float) -> bool:
	var o: LevelModel.Occ = occ[cell]
	if o.block == null:
		return false
	if o.block.kind != LevelModel.BlockKind.STAIR:
		return true
	var sd := Vector3(o.gdef.dir_at(o.block.dir, o.stop))
	var su := Vector3(o.gdef.dir_at(o.block.up, o.stop))
	for i in 5:
		var q := p + dir * lerpf(t0, t1, (float(i) + 0.5) / 5.0) - Vector3(cell)
		var s := q.dot(sd) + 0.5
		var tread := -0.5 + float(clampi(floori(s * 4.0) + 1, 1, 4)) / 4.0
		if q.dot(su) < tread:
			return true
	return false


func _build_links(model: LevelModel) -> void:
	for l in model.links:
		var aid := model.node_id_of(l["from"])
		var bid := model.node_id_of(l["to"])
		if not nodes.has(aid) or not nodes.has(bid):
			continue
		var kind := EdgeKind.CLIMB if l["type"] == "ladder" else EdgeKind.GRAVITY
		for pair in [[aid, bid], [bid, aid]]:
			var e := Edge.new()
			e.to = pair[1]
			e.kind = kind
			e.from_port = nodes[pair[0]].feet2
			e.to_port = nodes[pair[1]].feet2
			edges[pair[0]].append(e)


func edge_between(a: String, b: String) -> Edge:
	for e in edges.get(a, []):
		if e.to == b:
			return e
	return null


## Breadth-first path. Terminal nodes (pressure plates) are only entered as destination.
func find_path(from: String, to: String) -> Array[String]:
	var out: Array[String] = []
	if not nodes.has(from) or not nodes.has(to):
		return out
	if from == to:
		out.append(from)
		return out
	var prev := {from: ""}
	var queue: Array[String] = [from]
	var head := 0
	while head < queue.size():
		var cur: String = queue[head]
		head += 1
		if cur != from and terminal.has(cur):
			continue
		for e in edges[cur]:
			if prev.has(e.to):
				continue
			prev[e.to] = cur
			if e.to == to:
				var c := to
				while c != "":
					out.push_front(c)
					c = prev[c]
				return out
			queue.append(e.to)
	return out


## All nodes reachable from `from` (terminal nodes included, not expanded).
func reach(from: String) -> Dictionary:
	var seen := {}
	if not nodes.has(from):
		return seen
	seen[from] = true
	var queue: Array[String] = [from]
	var head := 0
	while head < queue.size():
		var cur: String = queue[head]
		head += 1
		if cur != from and terminal.has(cur):
			continue
		for e in edges[cur]:
			if not seen.has(e.to):
				seen[e.to] = true
				queue.append(e.to)
	return seen


func node_at(cell: Vector3i, up: Vector3i) -> String:
	return by_cell.get("%s|%s" % [Iso.cell_key(cell), Iso.cell_key(up)], "")
