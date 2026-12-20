extends Node
## Scene flow with soft fades, Android back-button routing and app lifecycle.
## The active screen may implement on_back() and on_app_pause().

const MENU := "res://scenes/main_menu.tscn"
const GAME := "res://scenes/game.tscn"

var params: Dictionary = {}
var _fade: ColorRect
var _layer: CanvasLayer
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.color = Color("0a0e1e")
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.modulate.a = 0.0
	_layer.add_child(_fade)
	get_window().size_changed.connect(_fit_orientation)
	_fit_orientation()


## Keep the UI at a constant physical size in both orientations: the logical
## canvas is 1280x720 in landscape and 720x1280 in portrait (aspect "expand").
func _fit_orientation() -> void:
	var w := get_window()
	var want := Vector2i(1280, 720) if w.size.x >= w.size.y else Vector2i(720, 1280)
	if w.content_scale_size != want:
		w.content_scale_size = want


func goto(scene: String, p: Dictionary = {}, fade := 0.45) -> void:
	if _busy:
		return
	_busy = true
	params = p
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 1.0, fade).set_trans(Tween.TRANS_SINE)
	await tw.finished
	get_tree().paused = false
	get_tree().change_scene_to_file(scene)
	await get_tree().process_frame
	await get_tree().process_frame
	var tw2 := create_tween()
	tw2.tween_property(_fade, "modulate:a", 0.0, fade * 1.4).set_trans(Tween.TRANS_SINE)
	await tw2.finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_busy = false


func to_menu(p: Dictionary = {}) -> void:
	goto(MENU, p)


func to_level(level_id: String, use_snapshot := false) -> void:
	goto(GAME, {"level": level_id, "snapshot": use_snapshot})


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST, NOTIFICATION_WM_CLOSE_REQUEST:
			var cur := get_tree().current_scene
			if what == NOTIFICATION_WM_CLOSE_REQUEST:
				if cur and cur.has_method("on_app_pause"):
					cur.on_app_pause()
				get_tree().quit()
				return
			if cur and cur.has_method("on_back"):
				cur.on_back()
			else:
				get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			var cur2 := get_tree().current_scene
			if cur2 and cur2.has_method("on_app_pause"):
				cur2.on_app_pause()
			Settings.save_settings()
