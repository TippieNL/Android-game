extends SceneTree
## Renders a level to PNG for visual review.
## godot --rendering-driver opengl3 -s tests/render_level.gd -- <level.json> <out.png> [view] [quality] [stops...]
## Run under xvfb-run on a headless machine.

func _init() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var path: String = args[0]
	var out: String = args[1]
	var view := int(args[2]) if args.size() > 2 else -1
	var quality := int(args[3]) if args.size() > 3 else 2
	var m := LevelModel.load_file(path)
	var ws := m.initial_state()
	if view >= 0:
		ws.view = view
	for i in range(4, args.size()):
		var kv: PackedStringArray = args[i].split("=")
		if kv.size() == 2:
			if kv[0] == "frag":
				ws.fragments = int(kv[1])
			elif kv[0] == "flag":
				ws.flags[kv[1]] = true
			else:
				ws.groups[kv[0]] = int(kv[1])
	var pal := Palettes.get_palette(str(m.data.get("palette", "foundations")))
	var stage := Node3D.new()
	root.add_child(stage)
	var bounds := LevelScene.compute_bounds(m, ws)
	var fy := LevelScene.floor_y(m, ws)
	MatLib.configure(pal, fy - 1.2, fy - 7.0)
	var env := WorldEnv.new()
	stage.add_child(env)
	env.setup(pal, quality, bounds)
	var rig := CameraRig.new()
	stage.add_child(rig)
	rig.apply_palette(pal, m.world != 2)
	rig.set_view(ws.view, true)
	var view_node := LevelView.new()
	stage.add_child(view_node)
	view_node.build(m, pal, ws)
	rig.frame_points(LevelScene.frame_points(m, ws))
	var nera := Nera.new()
	stage.add_child(nera)
	var nav := m.nav(ws)
	var sn: NavGraph.NavNode = nav.nodes.get(m.start_id())
	if sn:
		nera.set_pose(view_node.node_feet(sn), view_node.node_up(sn), true)
		nera.face(Vector3(1, 0, 0), true)
	for i in 30:
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " nodes=", nav.nodes.size())
	quit()
