extends Control
## Command stage: a room in the house. Along the bottom: the folder, the middle box, LOG and
## END WEEK.
## - The folder (FolderPanel): HOUSE (who sleeps where; swap beds; summon someone; what
##   whoever slept beside you showed; the known signs) and JOBS (everyone's job for the week).
## - Summon someone (from the folder's HOUSE page) to talk: they appear in front of you and
##   the conversation plays in the middle box (TalkBox). Talks cost one of the week's
##   Balance.TALKS_PER_DAY. Shooting them is one of the choices (TalkBox): what's left of them
##   stays in the room until you summon someone else or the week ends.
## - The middle box, when nobody is there, is empty ("..." on the tab, "..." in the box). The
##   week, masses left, talks, food and warnings are in the folder.
## - Foragers leave when you press END WEEK, so you can change your mind until then.

const HEADING_FONT := preload("res://Ithaca-LVB75.ttf")   # Size 16 text; everything at 8 is Tiny5 (the project font)
const TEXTBOX_TEX := preload("res://Sprites/base_name_textbox.png")
const IDLE_TEXT := "..."           # The tab and the box when nobody's in front of you

# Juice
const FADE_TIME := 0.35            # The bottom bar fades in as the week starts
const FOLDER_HOVER := Color(1.15, 1.15, 1.15)
const GUN_TEX := preload("res://Sprites/gun.png")
const SHOOT_SIZE := Vector2(50, 13)

const TASK_NAMES := {
	Resident.Task.IDLE: "Idle",
	Resident.Task.GUARD: "Guard",
	Resident.Task.GARDENER: "Garden",
	Resident.Task.FORAGER: "Forage",
	Resident.Task.RESEARCHER: "Study",
	Resident.Task.LAB: "Pilgrim",
	Resident.Task.SYNTHESIZER: "Rite",
}

@onready var _box: Panel = $Box
@onready var _tab: Panel = $Tab
@onready var _day: Label = $Tab/Day
@onready var _idle: Label = $Box/Idle
@onready var _dialogue: Control = $Box/Dialogue
@onready var _portrait: Control = $Portrait
@onready var _folder_button: TextureButton = $Folder
@onready var _log_button: Button = $Log
@onready var _end_day: Button = $EndDay

var _folder: FolderPanel
var _talk: TalkBox
var _log_popup: Control
var _log_view: LogView

var _rebuild_queued := false
var _closing := false              # Set on END WEEK: the screen stops updating while it fades out


func _ready() -> void:
	_end_day.pressed.connect(_on_end_day)
	_log_button.pressed.connect(_toggle_log)
	_folder_button.pressed.connect(_open_folder)
	_folder_button.mouse_entered.connect(func(): _folder_button.modulate = FOLDER_HOVER)
	_folder_button.mouse_exited.connect(func(): _folder_button.modulate = Color.WHITE)
	_folder = FolderPanel.new(TASK_NAMES)
	_folder.closed.connect(func(): if Cursor.pad_mode and not _closing and not _talk.is_talking: _folder_button.grab_focus())
	_folder.summon_requested.connect(_on_summon)
	add_child(_folder)
	_talk = TalkBox.new()
	_talk.dialogue = _dialogue
	_talk.portrait = _portrait
	_talk.tab_label = _day
	_talk.hide_while_talking = [_idle]
	_talk.started.connect(_set_bar_enabled.bind(false))
	_talk.finished.connect(_set_bar_enabled.bind(true))
	_build_shot()
	add_child(_talk)
	_dialogue.choice_look = _log_button              # Answers look like the screen's own buttons
	GameState.residents_changed.connect(_queue_rebuild)
	GameState.meals_changed.connect(_queue_rebuild.unbind(1))
	_build_log()
	_rebuild()
	_fade_in()
	focus_default()
	_show_tips()


# -- The folder, and summoning someone --

func _open_folder() -> void:
	if _closing or _talk.is_talking:
		return
	Sfx.click()
	_log_popup.hide()
	_folder.open()


## Summoned from the folder: they come in, and you talk (TalkBox).
func _on_summon(r: Resident) -> void:
	if _closing or not GameState.can_talk(r):
		return
	if await _talk.talk(r) == "shot":
		GameState.shoot(r)
	_queue_rebuild()
	if Cursor.pad_mode:
		focus_default()


## The "Shoot" prompt (middle of the screen), the gun in front of it and of everything else
## (clicks go through it to the prompt), and the white flash over all of it. All hidden until
## you choose to shoot.
func _build_shot() -> void:
	var prompt := Button.new()
	prompt.text = "Shoot"
	prompt.focus_mode = Control.FOCUS_ALL
	add_child(prompt)
	prompt.position = ((Vector2(240, 135) - SHOOT_SIZE) / 2.0).round()
	prompt.size = SHOOT_SIZE
	prompt.hide()
	var gun := TextureRect.new()
	gun.texture = GUN_TEX
	gun.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gun)
	gun.position = Vector2.ZERO
	gun.size = Vector2(240, 135)
	gun.hide()
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0)
	flash.mouse_filter = Control.MOUSE_FILTER_STOP     # Nothing to click while it's white
	add_child(flash)
	flash.position = Vector2.ZERO
	flash.size = Vector2(240, 135)
	flash.hide()
	_talk.gun = gun
	_talk.shoot_prompt = prompt
	_talk.flash = flash


## While someone's in front of you, the folder, LOG and END WEEK wait.
func _set_bar_enabled(on: bool) -> void:
	_folder_button.disabled = not on
	_log_button.disabled = not on
	_end_day.disabled = not on
	if on:
		_refresh_header()


# -- Event log --

## The LOG button (bottom right, above END WEEK) opens the week-by-week log.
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
		_folder.close()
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


## Keyboard / gamepad: start on the folder.
func focus_default() -> void:
	if _closing:
		return
	_folder_button.grab_focus()


## First-time tutorial tips, once the screen has faded in.
func _show_tips() -> void:
	await get_tree().create_timer(FADE_TIME + 0.3).timeout
	if _closing or not is_inside_tree():
		return
	await Tutorial.tip("command")
	if GameState.present_residents().any(func(r): return r.known_status == Resident.Status.POSITIVE):
		await Tutorial.tip("infected")
	if GameState.research >= 100.0:
		await Tutorial.tip("synth")


## Start of the week: the bottom bar fades in.
func _fade_in() -> void:
	var fading: Array[Control] = [_box, _tab, _folder_button, _log_button, _end_day]
	for c in fading:
		c.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_callback(Sfx.play.bind("command"))
	for c in fading:
		tween.tween_property(c, "modulate:a", 1.0, FADE_TIME)


## Rebuild after the current click finishes, never in the middle of a button's own signal.
func _queue_rebuild() -> void:
	if not _rebuild_queued and not _closing:
		_rebuild_queued = true
		_rebuild.call_deferred()


## END WEEK works out the night straight away. Freeze this screen first, so it doesn't
## redraw with tomorrow's numbers while it fades out.
func _on_end_day() -> void:
	if _talk.is_talking:
		return
	_closing = true
	_folder.close()
	get_viewport().gui_release_focus()
	GameState.end_stage()


func _rebuild() -> void:
	_rebuild_queued = false
	if _closing:
		return
	_folder.refresh()
	_refresh_header()


## Nobody in front of you: an empty box, "..." on the tab and "..." in the box.
func _refresh_header() -> void:
	if not _talk.is_talking:
		_day.text = IDLE_TEXT
		_tab.size.x = _day.get_minimum_size().x + 7
