extends Control
## Night report: plays each of tonight's events (GameState.events) as dialogue,
## one after another, then moves on (next day, or game over).
## Each event's "type" is a cue in Dialogue/report.dialogue.
## If there isn't enough food, the report pauses and asks who goes without
## (the Ration panel), then plays the rest of the night.

const REPORT_DIALOGUE: DialogueResource = preload("res://Dialogue/report.dialogue")
## Tutorial tips that follow a night event the first time it happens (Dialogue/tutorial.dialogue)
const TIP_AFTER := {
	"no_guard": "no_guard",
	"infected": "infected",
	"research_breakthrough": "synth",
	"research_ready": "synth",
	"lab_returned": "synth",
}
const TASK_NAMES: Dictionary = preload("res://Scripts/command.gd").TASK_NAMES

# Ration rows: the same rows as the folder at the door (ResidentRows.roster_columns),
# with TONIGHT as the third column. Picked people turn red.
const COLOR_CHOSEN := Color(0.62, 0.16, 0.14)
const RATION_MAX_ROWS := 6          # More people than this scroll
const HIGHLIGHT := Color(0.14, 0.12, 0.12, 0.14)   # Faint box under the row the mouse is on

@onready var _title: Label = $Box/Title
@onready var _dialogue: Control = $Box/DialogueBox
@onready var _box: Control = $Box
@onready var _ration: Control = $Ration
@onready var _ration_title: Label = $Ration/Title
@onready var _ration_list: VBoxContainer = $Ration/List
@onready var _ration_confirm: Button = $Ration/Confirm

var _unfed: Array = []
var _ration_scroll := ScrollContainer.new()
signal _ration_chosen


func _ready() -> void:
	_title.text = "MASS %d" % GameState.day
	_ration.hide()
	_ration_confirm.pressed.connect(_on_ration_confirm)
	# The list scrolls if there are more people than fit
	_ration_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_ration_scroll.follow_focus = true
	_ration_scroll.position = _ration_list.position
	_ration_scroll.size.x = _ration_list.size.x
	var bar := _ration_scroll.get_v_scroll_bar()      # The same thin scrollbar as the log
	bar.custom_minimum_size.x = 3
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(ResidentRows.COLOR_TEXT, 0.55)
	for st in ["scroll", "scroll_focus"]:
		bar.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	for st in ["grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(st, grab)
	_ration.add_child(_ration_scroll)
	_ration_list.reparent(_ration_scroll, false)
	_ration_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ration_list.add_theme_constant_override("separation", ResidentRows.ROSTER_GAP)
	_play_report()


func _play_report() -> void:
	var i := 0
	while true:
		while i < GameState.events.size():
			var type: String = GameState.events[i].type
			await _dialogue.play(REPORT_DIALOGUE, type, [GameState.events[i]])
			_log_event(_dialogue.shown_lines)               # The log keeps what was actually shown
			if TIP_AFTER.has(type):
				await Tutorial.tip(TIP_AFTER[type])        # First time only
			i += 1
		if not GameState.awaiting_ration:
			break
		await _choose_unfed()   # Adds the rest of the night's events, then keep playing
	GameState.end_stage()


## One log entry per event: its lines joined into sentences.
func _log_event(lines: Array[String]) -> void:
	var parts: Array[String] = []
	for text in lines:
		var t := text.strip_edges()
		if t == "": continue
		if not t[-1] in [".", "!", "?", "\"", "'", ")"]:
			t += "."
		parts.append(t)
	if not parts.is_empty():
		GameState.log_line(" ".join(parts))


func _choose_unfed() -> void:
	_unfed.clear()
	for child in _ration_list.get_children():
		_ration_list.remove_child(child)
		child.queue_free()
	for r in [GameState.player] + GameState.present_residents():   # You can go without too
		_ration_list.add_child(_ration_row(r))
	_fit_ration(_ration_list.get_child_count())
	_refresh_ration()
	_box.hide()
	_ration.show()
	focus_default()                                    # Keyboard / gamepad start on the first name
	await _ration_chosen
	get_viewport().gui_release_focus()
	_ration.hide()
	_box.show()
	GameState.resolve_ration(_unfed.duplicate())


## Keyboard / gamepad: the first name in the ration list (only while it's open).
func focus_default() -> void:
	if _ration.visible and _ration_list.get_child_count() > 0:
		_ration_list.get_child(0).grab_focus()


## The window grows to fit the list (up to RATION_MAX_ROWS rows, then it scrolls), with
## CONFIRM under it, and stays centred on the screen.
func _fit_ration(rows: int) -> void:
	var shown := clampi(rows, 1, RATION_MAX_ROWS)
	var list_h := shown * (ResidentRows.ROSTER_ROW + ResidentRows.ROSTER_GAP) - ResidentRows.ROSTER_GAP
	_ration_scroll.size.y = list_h
	_ration_confirm.position.y = _ration_scroll.position.y + list_h + 2
	_ration.size.y = _ration_confirm.position.y + _ration_confirm.size.y + 4
	_ration.position.y = roundi((get_viewport_rect().size.y - _ration.size.y) / 2.0)


## One toggle button per person (you first): head, name, how hungry they are (out of
## Balance.HUNGER_DEATH; three and they starve), and what they did this week.
func _ration_row(r: Resident) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.custom_minimum_size.y = ResidentRows.ROSTER_ROW
	var plain := StyleBoxEmpty.new()                   # No box, like the folder...
	var lit := StyleBoxFlat.new()                      # ...just a faint one under the mouse (Nav outlines keyboard focus)
	lit.bg_color = HIGHLIGHT
	for s in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(s, plain)
	for s in ["hover", "hover_pressed"]:
		b.add_theme_stylebox_override(s, lit)
	b.add_child(ResidentRows.columns_with_head(r, [r.name, "Hungry %d/%d" % [r.hunger, Balance.HUNGER_DEATH], _tonight_text(r)]))
	_color_row(b, r)
	b.toggled.connect(_on_ration_toggled.bind(r, b))
	return b


## Tonight's task. Anyone who came home from a trip tonight is shown as just back
## (return_home() already set them to Idle).
func _tonight_text(r: Resident) -> String:
	if r.is_player:
		return ""
	for e in GameState.events:
		if e.get("name", "") == r.name:
			if e.type == "forager_returned": return "Back from road"
			if e.type == "forager_hurt": return "Back, hurt"
			if e.type == "lab_returned": return "Back from lab"
	return TASK_NAMES.get(r.task, "Idle")


## Chosen rows turn red; the hunger column is red too once one more week without would kill them.
func _color_row(b: Button, r: Resident) -> void:
	var cols := b.get_child(0)
	var labels := cols.get_children().filter(func(n): return n is Label)
	for i in labels.size():
		var c := ResidentRows.COLOR_TEXT
		if r in _unfed or (i == 1 and r.hunger >= Balance.HUNGER_DEATH - 1):
			c = COLOR_CHOSEN
		labels[i].add_theme_color_override("font_color", c)


func _on_ration_toggled(on: bool, r: Resident, b: Button) -> void:
	if on and not r in _unfed:
		_unfed.append(r)
	elif not on:
		_unfed.erase(r)
	_color_row(b, r)
	_refresh_ration()


## The button shows how many are picked (e.g. 0/2) until it's exactly enough,
## then turns into CONFIRM.
func _refresh_ration() -> void:
	_ration_title.text = "WHO GOES WITHOUT?"
	var enough := _unfed.size() == GameState.ration_short
	_ration_confirm.disabled = not enough
	_ration_confirm.text = "CONFIRM" if enough else "%d/%d" % [_unfed.size(), GameState.ration_short]


func _on_ration_confirm() -> void:
	if _unfed.size() == GameState.ration_short:
		_ration_chosen.emit()
