extends Control
## Admission stage: visitors come to the door one at a time.
## Test (costs TEST_COST meals), Admit (free, if there's room) or Deny.
## Layout follows Sprites/ADMIT SCREEN REFERENCE.png.

const HEADING_FONT := preload("res://Ithaca-LVB75.ttf")   # Size 16 text; everything at 8 is Tiny5 (the project font)
const VISITOR_DIALOGUE: DialogueResource = preload("res://Dialogue/visitors.dialogue")

const COLOR_UNKNOWN := Color(0.35, 0.32, 0.30)
const COLOR_CLEAR := Color(0.18, 0.42, 0.22)
const COLOR_INFECTED := Color(0.62, 0.16, 0.14)
const COLOR_INCONCLUSIVE := Color(0.62, 0.45, 0.10)

@onready var _portrait: Control = $Visitor
@onready var _visitor_name: Label = $InfoBox/VisitorName
@onready var _status: Label = $InfoBox/Status
@onready var _dialogue: Control = $InfoBox/DialogueBox
@onready var _day: Label = $StatsBox/Day
@onready var _stats: Label = $StatsBox/Stats
@onready var _test_button: Button = $InfoBox/Buttons/Test
@onready var _admit_button: Button = $InfoBox/Buttons/Admit
@onready var _deny_button: Button = $InfoBox/Buttons/Deny
@onready var _folder: TextureButton = $Folder
@onready var _roster: Control = $Roster
@onready var _roster_title: Label = $Roster/Title
@onready var _roster_list: VBoxContainer = $Roster/List

# Folder roster: head icon, then NAME | INFECTED? | WHERE (ResidentRows.roster_columns,
# the same rows as the night's "Who goes without?" list)
const LOG_HEIGHT := 54          # The LOG tab's scrolling area

# The folder: hover to peek at the residents; click to pin it open with RESIDENTS / LOG tabs
var _pinned := false
var _tab := "residents"
var _tab_residents: Button
var _tab_log: Button
var _log_view: LogView

var _visitor: Resident
var _busy := false   # True while dialogue plays; buttons are locked
var _admit_text := ""    # The buttons' own labels (raiders swap them for PAY / REFUSE)
var _deny_text := ""
var _button_width := 25.0   # Raiders: Pay and Refuse keep the usual button width, centred
const RAID_BUTTON_PAD := 8.0  # Raiders: room either side of PAY / REFUSE inside the border
var _buttons_ready := false # The buttons only show once the visitor has finished talking


func _ready() -> void:
	_status.set_script(preload("res://Scripts/UI/drip_label.gd"))   # "Infected" drips
	_status.set_process(true)
	_admit_text = _admit_button.text
	_deny_text = _deny_button.text
	var row := _admit_button.get_parent() as HBoxContainer
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_button_width = (row.size.x - 2 * row.get_theme_constant("separation")) / 3.0   # One of the usual three
	_dialogue.choice_look = _test_button               # The player's answers look like the door's buttons
	_test_button.pressed.connect(_on_test)
	_test_button.set_meta("no_click", true)          # Plays the test result instead
	_admit_button.pressed.connect(_on_admit)
	_deny_button.pressed.connect(_on_deny)
	_folder.mouse_entered.connect(_show_roster)
	_folder.mouse_exited.connect(_unpeek)
	_folder.focus_entered.connect(_show_roster)          # Keyboard / gamepad: focus the folder to peek
	_folder.focus_exited.connect(_unpeek)
	_folder.pressed.connect(_toggle_pinned)              # Click (or accept) pins it open
	for b in [_test_button, _admit_button, _deny_button]:
		b.pressed.connect(_close_folder)
	_build_folder_tabs()
	_next_visitor(true)


## Shows the next visitor at the door. The first one arrives with the stage's
## own fade; later ones fade through black (Main.fade_through) so the swap
## happens off-screen. With nobody left, the stage ends (Main fades that too).
func _next_visitor(first := false) -> void:
	if GameState.visitors.is_empty():
		GameState.end_stage()
		return
	var main := get_tree().current_scene
	if first or not main.has_method("fade_through"):
		_show_visitor()
		await Tutorial.tip("door")                     # First time only
	else:
		_busy = true                                    # Lock buttons through the fade
		_refresh()
		await main.fade_through(_arrive)
	await _say("greet")


## The next visitor walks up while the screen is black.
func _arrive() -> void:
	Sfx.play("footstepstowards")
	_show_visitor()


func _show_visitor() -> void:
	_visitor = GameState.visitors[0]
	_buttons_ready = false
	_dialogue.text_label.text = ""                      # Drop the last visitor's line
	_refresh()


## Plays this visitor's cue, e.g. "v0_greet", with the visitor passed in
## so the dialogue can use {{name}}.
func _say(kind: String) -> void:
	_busy = true
	_buttons_ready = false
	get_viewport().gui_release_focus()               # Enter / A goes to the text while they talk
	_refresh()
	_dialogue.voice = Sfx.VOICES_BY_TONE[_visitor.voice]   # Their own tone of voice
	var cue := kind if kind == "refused" else "v%d_%s" % [_visitor.dialogue_id, kind]   # Refusals share one pool
	if _visitor.is_raider:
		cue = "raid_" + kind                         # raid_greet, raid_paid, raid_refused
	await _dialogue.play(VISITOR_DIALOGUE, cue, [_visitor])
	_busy = false
	_buttons_ready = true
	_refresh()
	_show_buttons()
	focus_default()


## Once they've finished talking, the buttons just appear (no animation).
func _show_buttons() -> void:
	for b: Button in [_test_button, _admit_button, _deny_button]:
		b.modulate.a = 1.0


## Keyboard / gamepad: start on the first button you can press.
func focus_default() -> void:
	if _busy:
		return
	for b in [_test_button, _admit_button, _deny_button]:
		if not b.disabled:
			b.grab_focus()
			return


func _on_test() -> void:
	if GameState.test_visitor(_visitor):
		Sfx.play_test_result(_visitor)
		await _say("refused" if _visitor.refused_today() else "tested")


func _on_admit() -> void:
	if _visitor.is_raider:
		if GameState.pay_raiders(_visitor):
			await _say("paid")
			Sfx.play("footstepsaway")
			_next_visitor()
		return
	if GameState.admit_visitor(_visitor):
		_next_visitor()


func _on_deny() -> void:
	if _visitor.is_raider:
		await _say("refused")
		Sfx.play("footstepsaway")
		GameState.refuse_raiders(_visitor)
		_next_visitor()
		return
	await _say("rejected")
	Sfx.play("footstepsaway")                           # They walk off as the screen fades
	GameState.turn_away(_visitor)
	_next_visitor()


func _refresh() -> void:
	var waiting: int = GameState.visitors.size() - 1
	_day.text = "Day %d" % GameState.day
	_stats.text = "Meals: %d\nMats: %d\nBeds: %d/%d%s" % [
		GameState.meals, GameState.materials, GameState.residents.size(), GameState.max_residents,
		"\n+%d waiting" % waiting if waiting > 0 else ""]   # Visitors still in line after this one

	_portrait.show_resident(_visitor)
	_portrait.distortion = GameState.dread()          # New faces look less right late on
	_visitor_name.text = _visitor.name
	_status.text = _visitor.status_text()
	match _visitor.known_status:
		Resident.Status.POSITIVE: _status.add_theme_color_override("font_color", COLOR_INFECTED)
		Resident.Status.NEGATIVE: _status.add_theme_color_override("font_color", COLOR_CLEAR)
		Resident.Status.INCONCLUSIVE: _status.add_theme_color_override("font_color", COLOR_INCONCLUSIVE)
		_: _status.add_theme_color_override("font_color", COLOR_UNKNOWN)

	_test_button.disabled = _busy or not GameState.can_test(_visitor)
	_admit_button.disabled = _busy or GameState.is_farm_full()
	_deny_button.disabled = _busy
	_admit_button.text = _admit_text
	_deny_button.text = _deny_text
	var raid := _visitor.is_raider
	_test_button.visible = not raid
	for b: Button in [_admit_button, _deny_button]:
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if raid else Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.x = _button_width if raid else 25.0
	if raid:                                        # Raiders: pay what they ask, or refuse
		_test_button.disabled = true
		_status.text = "Armed"
		_status.add_theme_color_override("font_color", COLOR_INFECTED)
		_admit_button.text = "PAY %d" % _visitor.raid_demand
		_admit_button.disabled = _busy or GameState.meals < _visitor.raid_demand
		_deny_button.text = "REFUSE"
		var w := _button_width                      # Both the same width: the usual, or wider if a label needs it
		for b: Button in [_admit_button, _deny_button]:
			var font := b.get_theme_font("font")
			w = maxf(w, font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x + RAID_BUTTON_PAD)
		for b: Button in [_admit_button, _deny_button]:
			b.custom_minimum_size.x = w
	# Hidden (and locked) until the visitor has finished talking; _show_buttons brings them in.
	# While hidden they let clicks through, so a click anywhere on the box moves the text on.
	for btn: Button in [_test_button, _admit_button, _deny_button]:
		btn.mouse_filter = Control.MOUSE_FILTER_STOP if _buttons_ready else Control.MOUSE_FILTER_IGNORE
		if not _buttons_ready:
			btn.disabled = true
			btn.modulate.a = 0.0



# -- The folder: hover to see who's on the farm; click to pin it open, with a LOG tab --

func _build_folder_tabs() -> void:
	_roster_title.hide()
	var tabs := HBoxContainer.new()
	tabs.position = Vector2(8, 2)
	tabs.size = Vector2(166, 14)
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 12)
	_tab_residents = _tab_button("residents")
	_tab_log = _tab_button("log")
	tabs.add_child(_tab_residents)
	tabs.add_child(_tab_log)
	_roster.add_child(tabs)
	_log_view = LogView.new()
	_log_view.position = Vector2(8, 18)
	_log_view.size = Vector2(166, LOG_HEIGHT)
	_log_view.hide()
	_roster.add_child(_log_view)


func _tab_button(tab: String) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE                   # Keys switch tabs with left / right
	b.add_theme_font_size_override("font_size", 16)
	b.add_theme_font_override("font", HEADING_FONT)        # Big text keeps Ithaca (pixel-perfect at 16)
	for s in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	b.pressed.connect(func():
		_tab = tab
		_show_roster())
	return b


func _toggle_pinned() -> void:
	_pinned = not _pinned
	if _pinned:
		_show_roster()
	else:
		_close_folder()


func _close_folder() -> void:
	_pinned = false
	_tab = "residents"
	_hide_roster()


## The mouse or focus left the folder: a peek closes, a pinned folder stays open.
func _unpeek() -> void:
	if not _pinned:
		_hide_roster()


func _input(event: InputEvent) -> void:
	if not _pinned:
		return
	if event.is_action_pressed("ui_cancel"):
		_close_folder()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"):
		_tab = "log" if _tab == "residents" else "residents"
		_show_roster()
	elif event.is_action_pressed("ui_up") and _tab == "log":
		_log_view.scroll_by(-1)
	elif event.is_action_pressed("ui_down") and _tab == "log":
		_log_view.scroll_by(1)
	else:
		return
	get_viewport().set_input_as_handled()


func _show_roster() -> void:
	# Tabs: the open one dark, the other faded (only clickable while pinned)
	_tab_residents.text = "RESIDENTS %d/%d" % [GameState.residents.size(), GameState.max_residents]
	_tab_log.text = "LOG"
	for pair in [[_tab_residents, "residents"], [_tab_log, "log"]]:
		var c := ResidentRows.COLOR_TEXT if _tab == pair[1] else ResidentRows.COLOR_UNKNOWN
		for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			pair[0].add_theme_color_override(s, c)
		pair[0].mouse_filter = Control.MOUSE_FILTER_STOP if _pinned else Control.MOUSE_FILTER_IGNORE
	_folder.position.y = 83                    # Folder lifts a pixel while open
	if _tab == "log":
		_roster_list.hide()
		_log_view.show()
		_log_view.refresh()
		_roster.size.y = 18 + LOG_HEIGHT + 6
		_roster.show()
		return
	_log_view.hide()
	_roster_list.show()
	for child in _roster_list.get_children():
		_roster_list.remove_child(child)
		child.queue_free()
	for r: Resident in GameState.residents:
		var row := Panel.new()
		row.custom_minimum_size.y = ResidentRows.ROSTER_ROW
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_stylebox_override("panel", StyleBoxEmpty.new())   # No box around each name
		row.add_child(ResidentRows.roster_columns(r, _whereabouts(r)))
		_roster_list.add_child(row)
	if GameState.residents.is_empty():
		var l := Label.new()
		l.text = "No one lives here."
		l.add_theme_font_size_override("font_size", ResidentRows.FONT_SIZE)
		l.add_theme_color_override("font_color", ResidentRows.COLOR_TEXT)
		_roster_list.add_child(l)
	# Grow the window to fit the list
	var rows := maxi(GameState.residents.size(), 1)
	_roster.size.y = 18 + rows * (ResidentRows.ROSTER_ROW + ResidentRows.ROSTER_GAP) + 6
	_folder.position.y = 83                    # Folder lifts a pixel while open
	_roster.show()


func _hide_roster() -> void:
	_folder.position.y = 84
	_roster.hide()


## Where a resident is right now: out on a trip (and how many nights until
## they're due back), synthesizing the cure, or home.
func _whereabouts(r: Resident) -> String:
	if r.is_away:
		var place := "At the lab" if r.task == Resident.Task.LAB else "On the road"
		return "%s (%dd)" % [place, r.forage_days_left]
	if r.task == Resident.Task.SYNTHESIZER:
		return "Synthesizing"
	return "Home"
