extends Node
## Autoload "Nav": play with a keyboard or a gamepad as well as the mouse.
## - Arrows / WASD / D-pad / left stick move between buttons; Enter / Space / A presses.
##   Esc / B skips the intro. Clicking to advance text is Enter / Space / A too.
## - Every button can take focus. The focused one gets an outline, but only while
##   you're using keys or a pad (mouse players never see it), and the mouse cursor
##   hides until the mouse moves again.
## - Each screen can have focus_default(): Nav calls it when you press a direction
##   and nothing is focused, so you're never stuck.
## - Keys and pad buttons are ignored while Main is fading between screens.
## Give a button the meta "no_focus" to keep it out of keyboard navigation.

const FOCUS_COLOR := Color(0.62, 0.16, 0.14)
const STICK_DEADZONE := 0.5

var using_pad := false
var _focus_box := StyleBoxFlat.new()
var _no_box := StyleBoxEmpty.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_focus_box.bg_color = Color(0.14, 0.12, 0.12, 0.15)
	_focus_box.border_color = FOCUS_COLOR
	_focus_box.set_border_width_all(1)
	_add_extra_keys()
	get_tree().node_added.connect(_on_node_added)
	_hook_existing.call_deferred(get_tree().root)


## WASD and the left stick move around too (the arrows and D-pad already do).
func _add_extra_keys() -> void:
	for pair in [["ui_up", KEY_W, JOY_AXIS_LEFT_Y, -1.0], ["ui_down", KEY_S, JOY_AXIS_LEFT_Y, 1.0],
			["ui_left", KEY_A, JOY_AXIS_LEFT_X, -1.0], ["ui_right", KEY_D, JOY_AXIS_LEFT_X, 1.0]]:
		var key := InputEventKey.new()
		key.physical_keycode = pair[1]
		InputMap.action_add_event(pair[0], key)
		var stick := InputEventJoypadMotion.new()
		stick.axis = pair[2]
		stick.axis_value = pair[3]
		InputMap.action_add_event(pair[0], stick)
	for action in ["ui_up", "ui_down", "ui_left", "ui_right"]:
		InputMap.action_set_deadzone(action, STICK_DEADZONE)


func _on_node_added(node: Node) -> void:
	if node is BaseButton and not node.has_meta("no_focus") and not node.is_in_group("nav_button"):
		node.focus_mode = Control.FOCUS_ALL
		node.add_to_group("nav_button")
		_style(node)


func _hook_existing(node: Node) -> void:
	_on_node_added(node)
	for child in node.get_children():
		_hook_existing(child)


func _style(button: BaseButton) -> void:
	button.add_theme_stylebox_override("focus", _focus_box if using_pad else _no_box)


func _input(event: InputEvent) -> void:
	var pad: bool = event is InputEventKey or event is InputEventJoypadButton \
		or (event is InputEventJoypadMotion and absf(event.axis_value) > STICK_DEADZONE)
	var mouse: bool = event is InputEventMouseButton or (event is InputEventMouseMotion and event.relative.length() > 0.5)
	if pad and not using_pad:
		_set_mode(true)
	elif mouse and using_pad:
		_set_mode(false)
	# No keys while the screen fades between stages
	if pad and _main_fading():
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# A direction with nothing focused: let the screen pick where focus starts
	var dirs := ["ui_up", "ui_down", "ui_left", "ui_right"]
	if not dirs.any(func(a): return event.is_action_pressed(a)):
		return
	if get_viewport().gui_get_focus_owner() != null or Tutorial._busy:
		return
	var screen := _current_screen()
	if screen and screen.has_method("focus_default"):
		screen.focus_default()
		get_viewport().set_input_as_handled()


func _set_mode(pad: bool) -> void:
	using_pad = pad
	Cursor.pad_mode = pad
	for button in get_tree().get_nodes_in_group("nav_button"):
		_style(button)


func _main_fading() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.get("_fading") == true


## The screen being played: the stage inside Main, or the scene itself.
func _current_screen() -> Node:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var holder := scene.get_node_or_null("StageHolder")
	if holder and holder.get_child_count() > 0:
		return holder.get_child(holder.get_child_count() - 1)
	return scene
