class_name JobPicker
extends Control
## The little card that opens when you click a person on the Command screen:
## their name and status, a button per job they can do tonight, then TALK (ask what they saw, how you seem, or tell them to leave: TalkBox). No tests in the cult.
## Picking a job closes it. Click outside it, or press Esc, to close it without changing anything.

signal closed
signal talk_requested(r: Resident)

const TEXTBOX_TEX := preload("res://Sprites/base_name_textbox.png")
const DRIP_LABEL := preload("res://Scripts/UI/drip_label.gd")
const BUTTON_SIZE := Vector2(38, 11)
const PAD := 6
const GAP := 2

var resident: Resident
var _box: NinePatchRect
var _anchor := Vector2.ZERO
var _task_names: Dictionary


func _init(task_names: Dictionary) -> void:
	_task_names = task_names


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP          # A click outside the card closes it
	gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			close())
	hide()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


## Show the card for `r`, beside the point `anchor` (their head, or their row in the list).
func open(r: Resident, anchor: Vector2) -> void:
	resident = r
	_anchor = anchor
	_build()
	show()
	_focus_current()


func close() -> void:
	if not visible:
		return
	hide()
	resident = null
	closed.emit()


## Rebuild in place (after a test, or when the farm changes while it's open).
func refresh() -> void:
	if visible and resident:
		if not resident.is_player and not resident in GameState.residents:
			close()
			return
		_build()
		_focus_current()


func _build() -> void:
	if _box:
		_box.queue_free()
	var r := resident
	_box = NinePatchRect.new()
	_box.texture = TEXTBOX_TEX
	for side in ["left", "top", "right", "bottom"]:
		_box.set("patch_margin_" + side, 6)
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)

	var col := VBoxContainer.new()
	col.position = Vector2(PAD, PAD - 2)
	col.add_theme_constant_override("separation", GAP)
	_box.add_child(col)

	# Name, then status
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 4)
	var name_label := Label.new()
	name_label.text = r.name
	name_label.add_theme_font_size_override("font_size", 8)
	title.add_child(name_label)
	var status := Label.new()
	status.set_script(DRIP_LABEL)
	status.text = "" if r.known_status == Resident.Status.UNKNOWN else r.status_text()   # Only a cracked bell tells you
	status.add_theme_font_size_override("font_size", 8)
	status.add_theme_color_override("font_color", ResidentRows.status_color(r))
	title.add_child(status)
	col.add_child(title)

	# You: nothing to do but wonder (only others can tell you how you seem)
	if r.is_player:
		col.add_child(_note("Only others can tell you."))
		_place(col)
		return

	# Jobs: two columns
	if r.is_away:
		col.add_child(_note("Foraging, back in %d" % r.forage_days_left))
	elif r.resting():
		col.add_child(_note("Resting: %d more weeks" % r.rest_days_left()))
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", GAP)
		grid.add_theme_constant_override("v_separation", GAP)
		for task in GameState.available_tasks(r):
			var b := _button(_task_names[task])
			b.toggle_mode = true
			b.button_pressed = task == r.task
			b.set_meta("current", task == r.task)
			b.pressed.connect(_on_task.bind(task))
			grid.add_child(b)
		col.add_child(grid)

	# Talk
	var actions := GridContainer.new()
	actions.columns = 2
	actions.add_theme_constant_override("h_separation", GAP)
	actions.add_theme_constant_override("v_separation", GAP)
	var talk := _button("TALK")
	talk.disabled = not GameState.can_talk(r)
	talk.pressed.connect(_on_talk)
	actions.add_child(talk)
	col.add_child(actions)
	_place(col)


## Size the card to fit, then put it beside the anchor (inside the screen).
func _place(col: VBoxContainer) -> void:
	col.reset_size()
	var inner := col.get_combined_minimum_size()
	_box.size = Vector2(maxf(inner.x, BUTTON_SIZE.x * 2 + GAP) + PAD * 2, inner.y + PAD * 2 - 2)
	var screen := get_viewport_rect().size
	var x := _anchor.x + 8
	if x + _box.size.x > screen.x - 2:
		x = _anchor.x - 8 - _box.size.x
	var y := _anchor.y - _box.size.y / 2.0
	_box.position = Vector2(clampf(x, 2, screen.x - 2 - _box.size.x), clampf(y, 2, screen.y - 2 - _box.size.y)).round()


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = BUTTON_SIZE
	b.add_theme_font_size_override("font_size", 8)
	b.focus_mode = Control.FOCUS_ALL
	return b


func _note(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 8)
	l.custom_minimum_size.x = BUTTON_SIZE.x * 2 + GAP
	return l


## Keyboard / gamepad: start on their current job (or the first button).
func _focus_current() -> void:
	await get_tree().process_frame
	if not visible or _box == null:
		return
	var first: Button = null
	for b in _box.find_children("*", "Button", true, false):
		if b.disabled:
			continue
		if first == null:
			first = b
		if b.get_meta("current", false):
			b.grab_focus()
			return
	if first:
		first.grab_focus()


func _on_task(task: Resident.Task) -> void:
	var r := resident
	close()
	if r.task != task:
		GameState.assign_task(r, task)


func _on_talk() -> void:
	var r := resident
	close()
	talk_requested.emit(r)





