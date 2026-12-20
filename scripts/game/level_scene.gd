class_name LevelScene
extends RefCounted
## Helpers shared by the game and the offline renderer: level bounds and framing.


static func compute_bounds(m: LevelModel, ws: WorldState) -> AABB:
	var occ := m.build_occupancy(ws)
	var first := true
	var box := AABB()
	for c in occ:
		var p := Vector3(c)
		if first:
			box = AABB(p, Vector3.ZERO)
			first = false
		else:
			box = box.expand(p)
	return box.grow(0.5)


## Lowest standing height, used to place the fog plane under the playable area.
static func floor_y(m: LevelModel, ws: WorldState) -> float:
	var cam: Dictionary = m.data.get("camera", {})
	if cam.has("floor"):
		return float(cam["floor"])
	var nav := m.nav(ws)
	var lo := INF
	for id in nav.nodes:
		var n: NavGraph.NavNode = nav.nodes[id]
		var g: LevelModel.GroupDef = m.group_by_id.get(n.group)
		if g == null or g.control == "none" and g.type != LevelModel.GroupType.STATIC:
			continue
		lo = minf(lo, n.feet().y)
	return lo if lo < INF else 0.0


## Points the camera must keep in frame: everything at or above the walkable area,
## for every stop of every moving structure.
static func frame_points(m: LevelModel, ws: WorldState) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var cutoff := floor_y(m, ws) - 1.6
	for g in m.groups:
		var stops: Array = range(g.stops.size()) if g.control != "none" else [m.group_stop(ws, g.id)]
		if g.control == "none" and g.stops.size() > 1:
			stops = [g.stops.size() - 1]
		for s in stops:
			for b in g.blocks:
				var c := Vector3(g.cell_at(b.cell, s))
				if c.y < cutoff:
					continue
				pts.append(c + Vector3(0.5, 0.5, 0.5))
				pts.append(c - Vector3(0.5, 0.5, 0.5))
	var gl := m.goal
	var gg: LevelModel.GroupDef = m.group_by_id.get(gl["group"])
	if gg:
		pts.append(Vector3(gg.cell_at(gl["at"], m.group_stop(ws, gg.id))) + Vector3(0, 2.2, 0))
	for d in m.data.get("decor", []):
		if not d.get("far", false) and d.has("at"):
			var dp := Iso.vec3(d["at"])
			if dp.y >= cutoff:
				pts.append(dp + Vector3(0, 0.9, 0))
	for d in m.data.get("frame_extra", []):
		pts.append(Iso.vec3(d))
	return pts
