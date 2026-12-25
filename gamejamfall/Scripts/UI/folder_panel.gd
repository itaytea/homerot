class_name FolderPanel
extends Control
## The folder on the Command screen (bottom left). Two pages:
## - HOUSE: who sleeps in which room. Click a bed, then another, to swap who sleeps there.
##   With one person picked you can SUMMON them instead (a talk, see TalkBox). Below: what
##   whoever slept beside you showed last mass (the only signs you see yourself), and the
##   signs known so far (the premonition names one; study finds the others).
## - JOBS: everyone's job for the week, a button each; food after this week, and warnings.
## Along the top, beside the page tabs: the week (out of twenty) and talks left.
## Click outside it, or press Esc, to close it.

signal closed
signal summon_requested(r: Resident)

const BOX := Rect2(16, 5, 208, 125)
const SLOT := Vector2(78, 11)
const SLOT_X := 18
const ROW_Y := 19
const ROW_STEP := 13
const JOB_ROW_STEP := 14
const JOB_BUTTON := Vector2(33, 11)
const JOB_X := 66
const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_FAINT := Color(0.14, 0.12, 0.12, 0.5)
const COLOR_SIGN := Color(0.62, 0.16, 0.14)
const COLOR_PICKED := Color(0.86, 0.74, 0.4)
const WARNINGS: DialogueResource = preload("res://Dialogue/warnings.dialogue")

var page := "house"
var _task_names: Dictionary
var _box: Panel
var _content: Control
var _picked := Vector2i(-1, -1)
var _warning_token := 0            # Ignores slow warning lookups that a newer build replaced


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
	page = "house"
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
	for p in [["HOUSE", "house"], ["JOBS", "jobs"]]:
		var b := _button(p[0], Vector2(5 + (0 if p[1] == "house" else 44), 4), Vector2(42, 11))
		b.toggle_mode = true
		b.button_pressed = page == p[1]
		b.set_meta("tab", p[1])
		b.pressed.connect(_show_page.bind(p[1]))
	var head := _label("WEEK %d/%d   TALKS %d" % [GameState.day, Balance.WAVE_DAY, GameState.talks_left], Vector2(94, 5), BOX.size.x - 100)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if page == "house":
		_build_house()
	else:
		_build_jobs()


func _show_page(which: String) -> void:
	page = which
	_picked = Vector2i(-1, -1)
	_build()


# -- HOUSE --

func _build_house() -> void:
	for room in Balance.ROOMS:
		var y := ROW_Y + room * ROW_STEP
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
				for s in ["normal", "hover", "focus", "pressed"]:
					b.add_theme_stylebox_override(s, st)
			b.pressed.connect(_on_bed.bind(at))
	var y := ROW_Y + Balance.ROOMS * ROW_STEP + 1
	var picked: Resident = GameState.rooms[_picked.x][_picked.y] if _picked.x >= 0 else null
	if picked != null and not picked.is_player and picked.is_present():
		_label("Another bed to swap, or", Vector2(8, y + 1), 96).add_theme_color_override("font_color", COLOR_FAINT)
		var s := _button("SUMMON" if GameState.can_talk(picked) else "NO TALKS LEFT", Vector2(118, y), Vector2(82, 11))
		s.disabled = not GameState.can_talk(picked)
		s.pressed.connect(_on_summon.bind(picked))
	elif _picked.x >= 0:
		_label("Pick another bed to swap.", Vector2(8, y + 1), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_FAINT)
	else:
		_label("Pick a bed to swap who sleeps there, or summon them.", Vector2(8, y + 1), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_FAINT)
	# What whoever slept beside you showed (the night report's signs, the only ones you see)
	y += 14
	var mate := GameState.roommate_of(GameState.player)
	var beside := "Nobody sleeps beside you."
	if mate != null and not mate.slept_beside_player:
		beside = "Nothing seen on %s yet." % mate.name   # Moved in today, or the first week
	elif mate != null:
		var seen: Array = mate.shown_tonight.map(func(x): return Rot.SYMPTOM_PHRASES[x])
		beside = "%s, last mass: %s" % [mate.name, ", ".join(seen) if not seen.is_empty() else "nothing"]
	_label(beside, Vector2(8, y), BOX.size.x - 16)
	# The signs known so far
	y += 12
	_label("KNOWN SIGNS", Vector2(8, y), BOX.size.x - 16)
	for i in Rot.confirmed.size():
		var phrase: String = Rot.SYMPTOM_PHRASES[Rot.confirmed[i]]
		_label(phrase.substr(0, 1).to_upper() + phrase.substr(1), Vector2(8, y + 9 + i * 9), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_SIGN)
	if Rot.confirmed.size() < Rot.strain.size():
		_label("Study may reveal more.", Vector2(8, y + 9 + Rot.confirmed.size() * 9), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_FAINT)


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


# -- JOBS --

func _build_jobs() -> void:
	var i := 0
	for r: Resident in GameState.residents:
		var y := ROW_Y + i * JOB_ROW_STEP
		var head := ResidentRows.head_icon(r, 12)
		_content.add_child(head)
		head.position = Vector2(6, y)
		_label(r.name, Vector2(20, y + 1), JOB_X - 22)
		if r.is_away:
			_label("Foraging, back in %d" % r.forage_days_left, Vector2(JOB_X, y + 1), BOX.size.x - JOB_X - 6).add_theme_color_override("font_color", COLOR_FAINT)
		elif r.resting():
			_label("Resting: %d more weeks" % r.rest_days_left(), Vector2(JOB_X, y + 1), BOX.size.x - JOB_X - 6).add_theme_color_override("font_color", COLOR_FAINT)
		else:
			var k := 0
			for task in GameState.available_tasks(r):
				var b := _button(_task_names[task], Vector2(JOB_X + k * (JOB_BUTTON.x + 2), y), JOB_BUTTON)
				b.toggle_mode = true
				b.button_pressed = task == r.task
				b.set_meta("job", "%d-%d" % [r.id, task])
				b.pressed.connect(_on_task.bind(r, task))
				k += 1
		i += 1
	var y := ROW_Y + maxi(i, 1) * JOB_ROW_STEP + 2
	var food := GameState.projected_meals()
	var l := _label("FOOD %d now, %d after this week" % [GameState.meals, food], Vector2(8, y), BOX.size.x - 16)
	if food < 0:
		l.add_theme_color_override("font_color", COLOR_SIGN)
	_show_warnings(Vector2(8, y + 10))


## Warning text lives in Dialogue/warnings.dialogue so it can be edited without code.
func _show_warnings(at: Vector2) -> void:
	_warning_token += 1
	var token := _warning_token
	var gardeners: int = GameState.residents.filter(
		func(r): return r.is_present() and r.task == Resident.Task.GARDENER).size()
	var cues: Array[String] = []
	var ult: Dictionary = Social.ultimatum
	if not ult.is_empty() and ult.target in GameState.residents:
		cues.append("ultimatum")                   # Most urgent: people will leave tonight
	if GameState.projected_meals() < 0:
		cues.append("not_enough_food")
	if gardeners > Balance.GARDEN_PLOTS:
		cues.append("too_many_gardeners")
	var values := {
		"food": GameState.meals,
		"projected": GameState.projected_meals(),
		"gardeners": gardeners,
		"plots": Balance.GARDEN_PLOTS,
		"ultimatum_by": Social._and_list(ult.by.map(func(o): return o.name)) if not ult.is_empty() else "",
		"ultimatum_target": ult.target.name if not ult.is_empty() else "",
	}
	for i in cues.size():
		var line: DialogueLine = await DialogueManager.get_next_dialogue_line(WARNINGS, cues[i], [values])
		if token != _warning_token or not is_inside_tree() or page != "jobs":
			return
		if line:
			_label(line.text, at + Vector2(0, i * 9), BOX.size.x - 16).add_theme_color_override("font_color", COLOR_SIGN)


func _on_task(r: Resident, task: Resident.Task) -> void:
	if r.task != task:
		GameState.assign_task(r, task)
	_build()
	_focus_meta("job", "%d-%d" % [r.id, task])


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
		if b is Button and b.has_meta("bed"):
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
