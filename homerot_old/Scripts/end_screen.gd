extends Control
## YOU WIN / GAME OVER: just the picture. A click (or Enter) goes back to the
## title screen, through Main's fade.

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_leave()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_leave()


func _leave() -> void:
	var main := get_tree().current_scene
	if main.has_method("go_to_menu"):
		Sfx.click()
		main.go_to_menu()
