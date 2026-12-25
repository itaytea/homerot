class_name FolderPanel
extends Control
## The folder on the Command screen (bottom left), one page:
## - along the top: WEEK, TALKS left, and MEALS now > after this week (red if short).
## - everyone: Summon (a talk, see TalkBox), then their job for the week, a button each.
##   Garden greys out for everyone else once Balance.GARDEN_PLOTS people garden.
## - the rooms: click a bed, then another, to swap who sleeps there.
## Click outside it, or press Esc, to close it.

signal closed
signal summon_requested(r: Resident)

const BOX := Rect2(2, 6, 236, 118)
const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_FAINT := Color(0.14, 0.12, 0.12, 0.5)
const COLOR_SHORT := Color(0.62, 0.16, 0.14)
const COLOR_PICKED := Color(0.86, 0.74, 0.4)
const JOBS_Y := 15                 # The first resident row
const JOB_ROW_STEP := 13
const JOB_BUTTON := Vector2(32, 11)
const SUMMON_X := 60
const SUMMON_W := 34
const JOB_X := 96
const ROOMS_Y := 82                # The first room row
const ROOM_STEP := 12
const SLOT := Vector2(105, 11)   # Lines up with the buttons above
const SLOT_X := 18

var _task_names: Dictionary
var _box: Panel
var _content: Control
var _picked := Vector2i(-1, -1)


func _init(task_names: Dictionary) -> void:
	_task_names = task_names


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP          # A click outside the folder closes it
	gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			close())
	_box = Panel.new()
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_box)
	_box.position = BOX.position
	_box.size = BOX.size
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_content)
	hide()


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _picked.x >= 0:
			_picked = Vector2i(-1, -1)
			_build()
		else:
			close()


func open() -> void:
	_picked = Vector2i(-1, -1)
	_build()
	show()
	_focus_first()


func close() -> void:
	if not visible:
		return
	hide()
	closed.emit()


func refresh() -> void:
	if visible:
		_build()


func _build() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	# WEEK x   TALKS x   MEALS x > y
	var after := GameState.projected_meals()
	_label("WEEK %d" % GameState.day, Vector2(6, 3), 50)
	_label("TALKS %d" % GameState.talks_left, Vector2(62, 3), 50)
	var meals := _label("MEALS %d > %d" % [GameState.meals, after], Vector2(118, 3), BOX.size.x - 124)
	if after < 0:
		meals.add_theme_color_override("font_color", COLOR_SHORT)
	_build_jobs()
	_build_rooms()


# -- Everyone and their job --

func _build_jobs() -> void:
	var i := 0
	for r: Resident in GameState.residents:
		var y := JOBS_Y + i * JOB_ROW_STEP
		var head := ResidentRows.head_icon(r, 12)
		_content.add_child(head)
		head.position = Vector2(6, y)
		_label(r.name, Vector2(20, y + 1), SUMMON_X - 22)
		if r.is_present():
			var talk := _button("Summon", Vector2(SUMMON_X, y), Vector2(SUMMON_W, JOB_BUTTON.y))
			talk.disabled = not GameState.can_talk(r)
			talk.set_meta("job", "%d-summon" % r.id)
			talk.pressed.connect(_on_summon.bind(r))
		if r.is_away:
			_label("Foraging, back in %d" % r.forage_days_left, Vector2(SUMMON_X, y + 1), BOX.size.x - SUMMON_X - 6).add_theme_color_override("font_color", COLOR_FAINT)
		elif r.resting():
			_label("Resting: %d more weeks" % r.rest_days_left(), Vector2(JOB_X, y + 1), BOX.size.x - JOB_X - 6).add_theme_color_override("font_color", COLOR_FAINT)
		else:
			var k := 0
			for task in GameState.available_tasks(r):
				var b := _button(_task_names[task], Vector2(JOB_X + k * (JOB_BUTTON.x + 2), y), JOB_BUTTON)
				b.toggle_mode = true
				b.button_pressed = task == r.task
				b.disabled = task == Resident.Task.GARDENER and not GameState.can_garden(r)   # Both plots taken
				b.set_meta("job", "%d-%d" % [r.id, task])
				b.pressed.connect(_on_task.bind(r, task))
				k += 1
		i += 1


func _on_task(r: Resident, task: Resident.Task) -> void:
	if r.task != task:
		GameState.assign_task(r, task)
	_build()
	_focus_meta("job", "%d-%d" % [r.id, task])


# -- The rooms --

func _build_rooms() -> void:
	for room in Balance.ROOMS:
		var y := ROOMS_Y + room * ROOM_STEP
		_label("%d" % (room + 1), Vector2(8, y + 1), 10)
		for bed in Balance.BEDS_PER_ROOM:
			var who: Resident = GameState.rooms[room][bed]
			var at := Vector2i(room, bed)
			var text := "empty"
			if who != null:
				text = who.name + (" (away)" if who.is_away else "")
			var b := _button(text, Vector2(SLOT_X + bed * (SLOT.x + 4), y), SLOT)
			b.set_meta("bed", at)
			if who == null:
				b.add_theme_color_override("font_color", COLOR_FAINT)
			if at == _picked:
				var st := StyleBoxFlat.new()
				st.bg_color = COLOR_PICKED
				st.set_border_width_all(1)
				st.border_color = Color(0.122, 0.141, 0.161)
				for sname in ["normal", "hover", "focus", "pressed"]:
					b.add_theme_stylebox_override(sname, st)
			b.pressed.connect(_on_bed.bind(at))


func _on_bed(at: Vector2i) -> void:
	if _picked.x < 0:
		_picked = at
	elif _picked == at:
		_picked = Vector2i(-1, -1)
	else:
		var a: Resident = GameState.rooms[_picked.x][_picked.y]
		var b: Resident = GameState.rooms[at.x][at.y]
		var from := _picked
		_picked = Vector2i(-1, -1)
		if a != null or b != null:
			GameState.swap_beds(from, at)
	_build()
	_focus_meta("bed", at)


func _on_summon(r: Resident) -> void:
	close()
	summon_requested.emit(r)


# -- helpers --

func _label(text: String, at: Vector2, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 8)
	l.add_theme_color_override("font_color", COLOR_TEXT)
	_content.add_child(l)                     # Into the (themed) tree first, then size it
	l.position = at
	l.size = Vector2(width, 9)
	return l


func _button(text: String, at: Vector2, size_px: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.clip_text = true
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 8)
	_content.add_child(b)                     # Into the (themed) tree first, then size it
	b.position = at
	b.size = size_px
	return b


func _focus_first() -> void:
	await get_tree().process_frame
	for b in _content.get_children():
		if b is Button and (b.has_meta("job") or b.has_meta("bed")):
			b.grab_focus()
			return


func _focus_meta(key: String, value) -> void:
	if not Cursor.pad_mode:
		return
	await get_tree().process_frame
	for b in _content.get_children():
		if b is Button and b.has_meta(key) and b.get_meta(key) == value:
			b.grab_focus()
			return
