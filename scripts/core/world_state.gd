class_name WorldState
extends RefCounted
## Mutable puzzle state of one level: mechanism positions, flags, collected items,
## fired triggers, active echoes and the camera view. Everything the navigation graph
## and the solver need, and nothing about rendering.

var groups: Dictionary = {}     # group id -> stop index
var flags: Dictionary = {}      # flag name -> true
var collected: Dictionary = {}  # item id -> true
var fired: Dictionary = {}      # trigger id -> true
var unlocked: Dictionary = {}   # group id -> true (control unlocked by an action)
var echoes: Dictionary = {}     # group id -> {"stop": int, "ops": int}
var view: int = 0
var fragments: int = 0


func copy() -> WorldState:
	var w := WorldState.new()
	w.groups = groups.duplicate()
	w.flags = flags.duplicate()
	w.collected = collected.duplicate()
	w.fired = fired.duplicate()
	w.unlocked = unlocked.duplicate()
	w.echoes = echoes.duplicate(true)
	w.view = view
	w.fragments = fragments
	return w


## Key of everything that changes the navigation graph.
func nav_key() -> String:
	var parts: PackedStringArray = []
	var gk := groups.keys()
	gk.sort()
	for k in gk:
		parts.append("%s=%d" % [k, groups[k]])
	var fk := flags.keys()
	fk.sort()
	parts.append("F:" + ",".join(PackedStringArray(fk)))
	var ek := echoes.keys()
	ek.sort()
	for k in ek:
		parts.append("E%s=%d" % [k, echoes[k]["stop"]])
	parts.append("m%d" % fragments)
	parts.append("v%d" % view)
	return ";".join(parts)


## Key of the complete state (used by the solver).
func full_key() -> String:
	var parts: PackedStringArray = [nav_key()]
	var ck := collected.keys()
	ck.sort()
	parts.append("C:" + ",".join(PackedStringArray(ck)))
	var tk := fired.keys()
	tk.sort()
	parts.append("T:" + ",".join(PackedStringArray(tk)))
	var uk := unlocked.keys()
	uk.sort()
	parts.append("U:" + ",".join(PackedStringArray(uk)))
	var ek := echoes.keys()
	ek.sort()
	for k in ek:
		parts.append("e%s=%d" % [k, echoes[k]["ops"]])
	return "|".join(parts)


func to_dict() -> Dictionary:
	return {
		"groups": groups.duplicate(),
		"flags": flags.keys(),
		"collected": collected.keys(),
		"fired": fired.keys(),
		"unlocked": unlocked.keys(),
		"view": view,
	}


static func from_dict(d: Dictionary) -> WorldState:
	var w := WorldState.new()
	var g: Dictionary = d.get("groups", {})
	for k in g:
		w.groups[str(k)] = int(g[k])
	for f in d.get("flags", []):
		w.flags[str(f)] = true
	for c in d.get("collected", []):
		w.collected[str(c)] = true
	for t in d.get("fired", []):
		w.fired[str(t)] = true
	for u in d.get("unlocked", []):
		w.unlocked[str(u)] = true
	w.view = int(d.get("view", 0))
	return w
