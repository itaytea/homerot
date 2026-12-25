extends Control
## Command stage: the farm as a dollhouse. Give everyone a job for tonight, test or exile
## people, then END DAY.
## - Click a person in the house (or their row in the list, top left) to open their card:
##   a button per job, TEST (costs TEST_COST meals) and EXILE (costs a meal; asks twice).
## - Foragers leave when you press End Day, so you can change your mind until then.
## - The list shows each person's head (orange when tense, red and shaking at breaking
##   point), name, status and tonight's job.
## The house itself (beds, plots, people walking about) is Dollhouse (Scripts/UI/dollhouse.gd).

const HEADING_FONT := preload("res://Ithaca-LVB75.ttf")   # Size 16 text; everything at 8 is Tiny5 (the project font)
const COLOR_WARNING := Color(1.0, 0.62, 0.56)          # Warnings sit on the dark ground
const COLOR_TEXT := Color(0.14, 0.12, 0.12)
const COLOR_FOOD_BAD := Color(0.62, 0.16, 0.14)
const WARNINGS: DialogueResource = preload("res://Dialogue/warnings.dialogue")
const TEXTBOX_TEX := preload("res://Sprites/base_name_textbox.png")

# The list, top left: head | name | status | tonight's job
const LIST_COLS := [37, 36]        # Name (coloured by test result), tonight's job. Tiny5 is too wide for a third column here
const LIST_ICON := 12
const LIST_ROW := 12
const LIST_GAP := 1
const WARNING_LINES := 2           # The warning area at the bottom fits two lines

# Juice
const FADE_TIME := 0.35            # Header and buttons fade in as the day starts
const ROW_POP_DELAY := 0.25        # Then the list rows pop in one after another
const ROW_POP_STAGGER := 0.07
const FOOD_TICK_TIME := 0.06       # Seconds per step when the food projection counts up/down

const TASK_NAMES := {
	Resident.Task.IDLE: "Idle",
	Resident.Task.GUARD: "Guard",
	Resident.Task.GARDENER: "Garden",
	Resident.Task.FORAGER: "Forage",
	Resident.Task.RESEARCHER: "Research",
	Resident.Task.LAB: "Lab",
	Resident.Task.SYNTHESIZER: "Synth",
	Resident.Task.BUILDER: "Build Bed",
	Resident.Task.PLOT_BUILDER: "Build Plot",
}

@onready var _dollhouse: Dollhouse = $Dollhouse
@onready var _list: VBoxContainer = $List
@onready var _day: Label = $Day
@onready var _food: Label = $Food
@onready var _farm: Label = $Farm
@onready var _pressure: Label = $Pressure
@onready var _warning: Label = $Warning
@onready var _log_button: Button = $Log
@onready var _end_day: Button = $EndDay

var _picker: JobPicker
var _log_popup: Control
var _log_view: LogView

var _rebuild_queued := false
var _closing := false              # Set on END DAY: the screen stops updating while it fades out
var _warning_token := 0            # Ignores slow warning lookups that a newer refresh replaced
var _row_of := {}                  # Resident -> their list row
var _food_shown := 0               # The projected food the header shows right now (it ticks to the real value)
var _food_tween: Tween
var _first_build := true


func _ready() -> void:
	_end_day.pressed.connect(_on_end_day)
	_log_button.pressed.connect(_toggle_log)
	_dollhouse.person_clicked.connect(_on_person_clicked)
	_picker = JobPicker.new(TASK_NAMES)
	_picker.closed.connect(_on_picker_closed)
	_picker.exile_confirmed.connect(_on_exile)
	add_child(_picker)
	GameState.residents_changed.connect(_queue_rebuild)
	GameState.meals_changed.connect(_queue_rebuild.unbind(1))
	_build_log()
	_food_shown = GameState.projected_meals()
	_rebuild()
	_fade_in()
	focus_default()
	_show_tips()


# -- The person card (JobPicker) --

func _on_person_clicked(r: Resident, figure: FarmFigure) -> void:
	if _closing:
		return
	Sfx.click()
	_picker.open(r, figure.position + Vector2(figure.size.x / 2.0, 6))


func _on_row_pressed(r: Resident) -> void:
	if _closing:
		return
	var row: Control = _row_of.get(r)
	_picker.open(r, row.global_position + Vector2(row.size.x, row.size.y / 2.0) if row else Vector2(90, 40))


func _on_picker_closed() -> void:
	if Cursor.pad_mode and not _closing:
		focus_default()


## Exile (confirmed in the card): they walk straight out of the house (see Dollhouse).
func _on_exile(r: Resident) -> void:
	if _closing:
		return
	GameState.exile(r)


# -- Event log --

## The LOG button (bottom right, beside END DAY) opens the night-by-night log.
func _build_log() -> void:
	_log_popup = Control.new()                        # Full screen: a click outside the box closes it
	_log_popup.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_log_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	_log_popup.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_close_log())
	var box := NinePatchRect.new()
	box.texture = TEXTBOX_TEX
	box.patch_margin_left = 6
	box.patch_margin_top = 6
	box.patch_margin_right = 6
	box.patch_margin_bottom = 6
	box.position = Vector2(24, 8)
	box.size = Vector2(192, 119)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var title := Label.new()
	title.text = "LOG"
	title.position = Vector2(8, 3)
	title.size = Vector2(176, 13)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_font_override("font", HEADING_FONT)        # Big text keeps Ithaca (pixel-perfect at 16)
	title.add_theme_color_override("font_color", LogView.COLOR_TEXT)
	box.add_child(title)
	_log_view = LogView.new()
	_log_view.position = Vector2(8, 18)
	_log_view.size = Vector2(178, 95)
	box.add_child(_log_view)
	_log_popup.add_child(box)
	add_child(_log_popup)
	_log_popup.hide()


func _toggle_log() -> void:
	if _log_popup.visible:
		_close_log()
	else:
		_picker.close()
		_log_popup.show()
		_log_view.refresh()


func _close_log() -> void:
	_log_popup.hide()
	if Cursor.pad_mode:
		_log_button.grab_focus()


func _input(event: InputEvent) -> void:
	if _log_popup == null or not _log_popup.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_close_log()
	elif event.is_action_pressed("ui_up"):
		_log_view.scroll_by(-1)
	elif event.is_action_pressed("ui_down"):
		_log_view.scroll_by(1)
	elif event.is_action_pressed("ui_accept"):
		_close_log()
	else:
		return
	get_viewport().set_input_as_handled()


## Keyboard / gamepad: start on the first person in the list, or END DAY.
func focus_default() -> void:
	if _closing:
		return
	for row in _list.get_children():
		if row is Button and not row.disabled:
			row.grab_focus()
			return
	_end_day.grab_focus()


## First-time tutorial tips, once the screen has faded in.
func _show_tips() -> void:
	await get_tree().create_timer(ROW_POP_DELAY + FADE_TIME + 0.3).timeout
	if _closing or not is_inside_tree():
		return
	await Tutorial.tip("command")
	if GameState.present_residents().any(func(r): return r.known_status == Resident.Status.POSITIVE):
		await Tutorial.tip("infected")
	if GameState.materials >= 5:
		await Tutorial.tip("beds")
	if GameState.research >= 100.0 and not GameState.has_chemicals:
		await Tutorial.tip("lab")
	if GameState.has_chemicals:
		await Tutorial.tip("synth")


## Start of the day: the header and buttons fade in, then the list rows pop in one by one.
func _fade_in() -> void:
	var fading: Array[Control] = [_day, _food, _farm, _pressure, _warning, _log_button, _end_day]
	for c in fading:
		c.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_callback(Sfx.play.bind("command"))
	for c in fading:
		tween.tween_property(c, "modulate:a", 1.0, FADE_TIME)
	var i := 0
	for row in _list.get_children():
		row.modulate.a = 0.0
		var t := create_tween()
		t.tween_interval(ROW_POP_DELAY + i * ROW_POP_STAGGER)
		t.tween_property(row, "modulate:a", 1.0, 0.12)
		i += 1


## Rebuild after the current click finishes, never in the middle of a button's own signal.
func _queue_rebuild() -> void:
	if not _rebuild_queued and not _closing:
		_rebuild_queued = true
		_rebuild.call_deferred()


## END DAY works out the night straight away. Freeze this screen first, so it doesn't
## redraw with tomorrow's numbers while it fades out.
func _on_end_day() -> void:
	_closing = true
	_picker.close()
	_dollhouse.freeze()          # The house keeps today's look while it fades (no peeking at tonight)
	get_viewport().gui_release_focus()
	GameState.end_stage()


func _rebuild() -> void:
	_rebuild_queued = false
	if _closing:
		return
	var focused := get_viewport().gui_get_focus_owner()
	var focused_r: Resident = focused.get_meta("resident") if focused and focused.has_meta("resident") else null
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_row_of.clear()
	for r in GameState.residents:
		var row := _make_row(r)
		_row_of[r] = row
		_list.add_child(row)
	if focused_r and _row_of.has(focused_r) and not _picker.visible:
		_row_of[focused_r].grab_focus()
	_dollhouse.sync(_first_build)
	_first_build = false
	_picker.refresh()
	_refresh_header()
	_refresh_warning()


## One row of the list: head, name (coloured by test result), tonight's job. Click it to open their card.
func _make_row(r: Resident) -> Button:
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, LIST_ROW)
	row.set_meta("resident", r)
	for st in ["normal", "disabled"]:
		row.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.45)
	for st in ["hover", "pressed", "focus"]:
		row.add_theme_stylebox_override(st, hover)
	row.pressed.connect(_on_row_pressed.bind(r))
	row.mouse_entered.connect(_highlight.bind(r, true))
	row.mouse_exited.connect(_highlight.bind(r, false))
	row.focus_entered.connect(func(): if Cursor.pad_mode: _highlight(r, true))   # Keys / gamepad: show who it is
	row.focus_exited.connect(_highlight.bind(r, false))

	var cols := HBoxContainer.new()
	cols.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cols.add_theme_constant_override("separation", LIST_GAP)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cols.add_child(ResidentRows.head_icon(r, LIST_ICON))
	var texts := [r.name, _job_text(r)]
	for i in texts.size():
		var l := Label.new()
		l.text = texts[i]
		l.custom_minimum_size.x = LIST_COLS[i]
		l.clip_text = true
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", 8)
		l.add_theme_color_override("font_color", ResidentRows.status_color(r) if i == 0 else COLOR_TEXT)   # Name in the test result's colour
		cols.add_child(l)
	row.add_child(cols)
	return row



func _job_text(r: Resident) -> String:
	if r.is_away:
		return ("Lab %d" if r.task == Resident.Task.LAB else "Away %d") % r.forage_days_left
	if r.resting():                              # Collapsed last night, or hurt on the road
		return "Hurt %d" % r.rest_days_left() if r.hurt else "Resting"
	return TASK_NAMES[r.task]


func _highlight(r: Resident, on: bool) -> void:
	var f := _dollhouse.figure_of(r)
	if f:
		f.set_highlight(on)


func _refresh_header() -> void:
	_day.text = "DAY %d" % GameState.day
	_tick_food(GameState.projected_meals())
	_farm.text = "MATS %d   BEDS %d/%d" % [GameState.materials, GameState.residents.size(), GameState.max_residents]
	_pressure.text = Pressures.header_text(GameState.day)   # Prototype: WINTER / SOIL / BLIGHT


## The projected food counts up or down to its new value, one step at a time.
## Going negative flashes it red (and it stays red while it's negative).
func _tick_food(target: int) -> void:
	if _food_tween and _food_tween.is_valid():
		_food_tween.kill()
	var went_negative := target < 0 and _food_shown >= 0
	_food_tween = create_tween()
	var steps := absi(target - _food_shown)
	if steps > 0:
		_food_tween.tween_method(_show_food, float(_food_shown), float(target), FOOD_TICK_TIME * steps)
	else:
		_show_food(target)
	if went_negative:
		for k in 3:
			_food_tween.tween_callback(_set_food_color.bind(COLOR_FOOD_BAD))
			_food_tween.tween_interval(0.08)
			_food_tween.tween_callback(_set_food_color.bind(COLOR_TEXT))
			_food_tween.tween_interval(0.08)
	_food_tween.tween_callback(_set_food_color.bind(COLOR_FOOD_BAD if target < 0 else COLOR_TEXT))


func _show_food(value: float) -> void:
	_food_shown = roundi(value)
	_food.text = "FOOD %d > %d" % [GameState.meals, _food_shown]


func _set_food_color(c: Color) -> void:
	_food.add_theme_color_override("font_color", c)


## Warning text lives in Dialogue/warnings.dialogue so it can be edited without code.
func _refresh_warning() -> void:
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
	if not GameState.has_guard():
		cues.append("no_guard")
	if gardeners > Pressures.plot_count():
		cues.append("too_many_gardeners")
	var values := {
		"food": GameState.meals,
		"projected": GameState.projected_meals(),
		"gardeners": gardeners,
		"plots": Pressures.plot_count(),
		"ultimatum_by": Social._and_list(ult.by.map(func(o): return o.name)) if not ult.is_empty() else "",
		"ultimatum_target": ult.target.name if not ult.is_empty() else "",
	}
	var lines: Array[String] = []
	for cue in cues.slice(0, 2):
		var line: DialogueLine = await DialogueManager.get_next_dialogue_line(WARNINGS, cue, [values])
		if token != _warning_token or not is_inside_tree():
			return
		if line:
			lines.append(line.text)
	# The warning area is two lines tall and stops short of the LOG button. Long warnings wrap;
	# if the first one already takes both lines, the second waits.
	_warning.text = "\n".join(PackedStringArray(lines))
	if lines.size() > 1 and _warning.get_line_count() > WARNING_LINES:
		_warning.text = lines[0]
