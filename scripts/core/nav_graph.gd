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


static func make_id(group: String, local_cell: Vector3i, local_up: Vector3i) -> String:
	return "%s|%d,%d,%d|%d,%d,%d" % [group, local_cell.x, local_cell.y, local_cell.z, local_up.x, local_up.y, local_up.z]


static func build(model: LevelModel, ws: WorldState) -> NavGraph:
	var g := NavGraph.new()
	g.view = Iso.view_dir(ws.view)
	g.occ = model.build_occupancy(ws)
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
