extends Control
## Plays Dialogue Manager cues line by line into whatever labels you point it at.
## Text scrolls in letter by letter. Click anywhere (or press Enter/Space):
##   - while text is scrolling: show the whole line at once
##   - once the line is fully shown: go to the next line
## Usage:
##     await $DialogueBox.play(resource, "cue_name", [some_object])
## Reusable: the night report can use this same script with its own labels.
## Sound: text scrolls with a blip every few letters (`voice`: a sound name in Sfx,
## "click" unless a speaker sets their own), with a slight pitch wobble.
## Moving on to the next line, or closing the box, clicks.
## Player choices (Dialogue Manager responses, "- answer" lines): once the line before them
## has finished scrolling, the answers appear (all at once) as a column of buttons under the
## text, as wide as the text. Picking one plays its reply lines, then the cue goes on.
## A line too long for the box is split between words into pages that each fit; a click
## turns the page, like moving on to a new line.

signal _advanced
signal _typed                            # The current line has finished scrolling
signal _chosen(response: DialogueResponse)

@export var text_label: RichTextLabel
@export var name_label: Label            ## Optional: leave empty if the speaker's name is shown elsewhere
@export var hide_when_idle := false      ## Hide this node between conversations
@export var characters_per_second := 40.0
@export var comma_pause := 0.15         ## Seconds of pause after , ; :
@export var stop_pause := 0.4           ## Seconds of pause after . ? ! (a run like "..." pauses once)
@export var wave := true                 ## Letters gently bob up and down (WaveTextEffect)
@export var voice := "click"             ## Blip sound while typing (a name in Sfx.SOUNDS)
@export var page_long_lines := true      ## A line too long for the box is split into pages (click for the next)

const BLIP_EVERY := 2                    # A blip every this many letters
const STOPS := ".?!…"                    # Long pause after these...
const COMMAS := ",;:"                    # ...short pause after these...
const CLOSERS := "\"'”’)*"              # ...and a closing quote/bracket after them still counts
const BLIP_PITCH_JITTER := 0.08
const PAGE_STOP_AFTER := 0.4             # A long line's page ends at a full stop if one comes after this much of it
const CHOICE_HEIGHT := 11                # Each answer button (game pixels)
const CHOICE_GAP := 2
const CHOICE_TOP_GAP := 2                # Between the text and the first answer
const CHOICE_TEXT_COLOR := Color(0.14, 0.12, 0.12)
const BLIP_VOLUME_DB := {"click": -14.0}  # Per-sound blip volume (default VOICE_VOLUME_DB)
const VOICE_VOLUME_DB := 2.0             # Visitors' speech blips

## Every "infected" in a line turns red and drips (BleedTextEffect), game-wide.
const INFECTED_COLOR := Color(0.62, 0.16, 0.14)
static var _infected_regex := RegEx.create_from_string("(?i)\\b(infected|possessed)\\b")

var is_playing := false
var is_typing := false
var _shown := 0.0   # Characters revealed so far (fractional, so speed is frame-rate independent)
var _pause := 0.0   # Seconds left of a punctuation pause
var _plain := ""    # The line as shown, without tags (to look at the punctuation)
var _blip := AudioStreamPlayer.new()   # One player, restarted per blip, so blips never pile up
var _letters_since_blip := 0
var _choosing := false                   # Answers are up: clicks go to them, not to the text
var choice_look: Button = null           # Answer buttons copy this button's look (the screen's own buttons)
## Where the answers go, in screen pixels: a column this wide, its bottom on this rect's bottom.
## Empty (the default): under the text, as wide as the text.
var choices_global := Rect2()
var _choices: VBoxContainer


func _ready() -> void:
	text_label.bbcode_enabled = true
	text_label.install_effect(WaveTextEffect.new())
	text_label.install_effect(BleedTextEffect.new())
	add_child(_blip)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", CHOICE_GAP)
	_choices.alignment = BoxContainer.ALIGNMENT_CENTER
	_choices.position = Vector2(0, size.y + CHOICE_TOP_GAP)
	_choices.size = Vector2(size.x, 0)
	add_child(_choices)
	var panel := get_parent() as Control
	if panel:
		panel.gui_input.connect(_on_panel_input.bind(panel))   # The whole box it sits in takes clicks too
	if hide_when_idle:
		hide()


## The lines shown by the last play() call, as plain text (for the event log).
var shown_lines: Array[String] = []


func play(resource: DialogueResource, cue: String, extra_game_states: Array = []) -> void:
	is_playing = true
	shown_lines.clear()
	show()
	var line: DialogueLine = await DialogueManager.get_next_dialogue_line(resource, cue, extra_game_states)
	while line != null:
		if name_label:
			name_label.text = line.character
		shown_lines.append(("%s: %s" % [line.character, line.text]) if line.character != "" else line.text)
		var pages := _pages(line.text)
		for p in pages.size() - 1:             # Every page but the last: type it, wait for a click
			_start_typing(pages[p])
			await _advanced
		_start_typing(pages[-1])
		var answers := line.responses.filter(func(r: DialogueResponse) -> bool: return r.is_allowed)
		if answers.is_empty():
			await _advanced
			line = await DialogueManager.get_next_dialogue_line(resource, line.next_id, extra_game_states)
			continue
		if is_typing:
			await _typed                       # The answers wait for the line to finish
		var picked: DialogueResponse = await _ask(answers)
		shown_lines.append("> " + picked.text)
		line = await DialogueManager.get_next_dialogue_line(resource, picked.next_id, extra_game_states)
	is_playing = false
	if hide_when_idle:
		hide()


## Skip the scrolling if it's still going, otherwise move to the next line.
## Called by clicks and Enter/Space; other scripts can call it too.
func advance() -> void:
	if not is_playing or _choosing:
		return
	if is_typing:
		_finish_typing()
	else:
		Sfx.click()                       # Next line, or closing the box
		_advanced.emit()


## The line with its tags: [ shown as-is, "infected" red and dripping, letters bobbing.
func _format(text: String) -> String:
	text = text.replace("[", "[lb]")       # Show any [ in the line as-is, not as a tag
	text = _infected_regex.sub(text, "[color=#%s][bleed]$0[/bleed][/color]" % INFECTED_COLOR.to_html(false), true)
	return "[bob]%s[/bob]" % text if wave else text


## The line split between words into pages that each fit the box (usually just one).
## A page ends at a full stop when there's one past its first ~half.
func _pages(text: String) -> Array[String]:
	var pages: Array[String] = [text]
	if not page_long_lines or text_label.fit_content or text_label.size.y < 1.0 or _fits(text):
		return pages
	pages.clear()
	var page := ""
	for word in text.split(" ", false):
		var longer := word if page == "" else page + " " + word
		if page != "" and not _fits(longer):
			var cut := _last_stop(page)
			if cut > page.length() * PAGE_STOP_AFTER:
				pages.append(page.substr(0, cut))
				page = page.substr(cut).strip_edges() + " " + word
			else:
				pages.append(page)
				page = word
		else:
			page = longer
	pages.append(page)
	return pages


## Where the last sentence in `page` ends (just after its . ? ! …), or -1.
func _last_stop(page: String) -> int:
	for i in range(page.length() - 2, 0, -1):
		if page[i + 1] == " " and STOPS.contains(page[i]):
			return i + 1
	return -1


func _fits(text: String) -> bool:
	text_label.text = _format(text)
	return text_label.get_content_height() <= text_label.size.y


func _start_typing(text: String) -> void:
	text_label.text = _format(text)
	text_label.visible_characters = 0
	_plain = text_label.get_parsed_text()
	_shown = 0.0
	_pause = 0.0
	_letters_since_blip = BLIP_EVERY      # First letter blips straight away
	is_typing = true


func _finish_typing() -> void:
	text_label.visible_characters = -1   # -1 = show everything
	is_typing = false
	_typed.emit()


## The player's answers, one button each, shown all at once. Returns the one picked.
func _ask(answers: Array) -> DialogueResponse:
	_choosing = true
	for c in _choices.get_children():
		c.queue_free()
	var buttons: Array[Button] = []
	var width := choices_global.size.x if choices_global.size.x > 0.0 else size.x
	for r: DialogueResponse in answers:
		var b := Button.new()
		b.text = r.text
		b.custom_minimum_size = Vector2(width, CHOICE_HEIGHT)
		b.add_theme_font_size_override("font_size", 8)
		for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			b.add_theme_color_override(c, CHOICE_TEXT_COLOR)
		if choice_look:
			for st in ["normal", "hover", "pressed", "focus", "disabled"]:
				b.add_theme_stylebox_override(st, choice_look.get_theme_stylebox(st))
		b.pressed.connect(func(): _chosen.emit(r))
		_choices.add_child(b)
		buttons.append(b)
	if choices_global.size.x > 0.0:
		var h := answers.size() * CHOICE_HEIGHT + maxi(answers.size() - 1, 0) * CHOICE_GAP
		_choices.position = choices_global.position + Vector2(0, choices_global.size.y - h) - global_position
		_choices.size = Vector2(width, h)
	else:
		_choices.position = Vector2(0, size.y + CHOICE_TOP_GAP)
		_choices.size = Vector2(size.x, 0)          # They all appear at once, no animation
	if Cursor.pad_mode and not buttons.is_empty():
		buttons[0].grab_focus()                 # Keys / gamepad: start on the first answer
	var picked: DialogueResponse = await _chosen
	Sfx.click()
	for c in _choices.get_children():
		c.queue_free()
	_choosing = false
	return picked


func _process(delta: float) -> void:
	if not is_typing:
		return
	if _pause > 0.0:
		_pause -= delta
		if _pause > 0.0:
			return
		delta = -_pause                  # Time left over after the pause
		_pause = 0.0
	_shown += characters_per_second * delta
	var total := text_label.get_total_character_count()
	while text_label.visible_characters < mini(int(_shown), total):
		var i := text_label.visible_characters
		text_label.visible_characters = i + 1
		_on_letter(i)
		var wait := _pause_after(i)
		if wait > 0.0:
			_pause = wait
			_shown = float(i + 1)
			break
	if text_label.visible_characters >= total:
		_finish_typing()


## How long to pause after letter i: only at the end of a sentence or clause, where a
## space follows (so "0.5" doesn't stop), and never at the very end of the line.
func _pause_after(i: int) -> float:
	if i + 1 >= _plain.length():
		return 0.0
	if _plain[i + 1] != " " and _plain[i + 1] != "\n":
		return 0.0
	var j := i
	while j > 0 and CLOSERS.contains(_plain[j]):
		j -= 1
	if STOPS.contains(_plain[j]):
		return stop_pause
	if COMMAS.contains(_plain[j]):
		return comma_pause
	return 0.0


## A letter appeared: blip every BLIP_EVERY letters (spaces don't count).
func _on_letter(index: int) -> void:
	var c := _plain.substr(index, 1)
	if c.strip_edges() == "":
		return
	_letters_since_blip += 1
	if _letters_since_blip < BLIP_EVERY:
		return
	_letters_since_blip = 0
	_blip.stream = Sfx.SOUNDS.get(voice, Sfx.SOUNDS["click"])
	_blip.volume_db = BLIP_VOLUME_DB.get(voice, VOICE_VOLUME_DB)
	_blip.pitch_scale = 1.0 + randf_range(-BLIP_PITCH_JITTER, BLIP_PITCH_JITTER)
	_blip.play()


## Any click that no button took advances the dialogue.
## A click anywhere on the box around the text moves it on, like clicking elsewhere does.
func _on_panel_input(event: InputEvent, panel: Control) -> void:
	if is_playing and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		advance()
		panel.accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_playing:
		return
	var clicked: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if clicked or event.is_action_pressed("ui_accept"):
		advance()
		get_viewport().set_input_as_handled()
