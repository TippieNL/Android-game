extends SceneTree
## Screenshot a scene for visual review.
##   godot -s tests/shot_scene.gd -- <scene> <out.png> [seconds] [level|-] [w h] [method[:arg]]
## The optional method is called on the scene root halfway through the wait
## (e.g. _open_settings, _pause, _open_levels) so overlays can be captured.
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	await process_frame
	var r = root.get_node("Router")
	if a.size() > 3 and a[3] != "-":
		r.params = {"level": a[3], "snapshot": false}
	if a.size() > 5 and a[4] != "-":
		root.size = Vector2i(int(a[4]), int(a[5]))
		DisplayServer.window_set_size(Vector2i(int(a[4]), int(a[5])))
	change_scene_to_file(a[0])
	var t := float(a[2]) if a.size() > 2 else 2.0
	var call := a[6] if a.size() > 6 else ""
	var el := 0.0
	while el < t:
		await process_frame
		el += 1.0 / 60.0
		if call != "" and el >= t * 0.5:
			var parts := call.split(":")
			var scene := current_scene
			if parts.size() > 1:
				scene.call(parts[0], parts[1])
			else:
				scene.call(parts[0])
			call = ""
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(a[1])
	print("saved ", a[1])
	quit()
