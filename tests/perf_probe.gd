extends SceneTree
## Per-level render cost probe (draw calls, primitives, objects) for mobile budgeting.
##   xvfb-run -a godot --rendering-driver opengl3 -s tests/perf_probe.gd
func _init() -> void:
	await process_frame
	var idx = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels/index.json"))
	for w in idx["worlds"]:
		for id in w["levels"]:
			root.get_node("Router").params = {"level": str(id), "snapshot": false}
			change_scene_to_file("res://scenes/game.tscn")
			for i in 90:
				await process_frame
			await RenderingServer.frame_post_draw
			var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			var pr := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			var ob := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
			var vm := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			print("%-6s draw calls %4d  primitives %7d  objects %4d  vram %5.1f MB" % [id, dc, pr, ob, vm / 1048576.0])
	quit()
