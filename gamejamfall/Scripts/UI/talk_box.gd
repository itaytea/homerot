class_name TalkBox
extends Node
## A conversation on the Command screen. You summon someone (from the folder): they appear in
## front of you (their portrait), their name goes on the tab, and they open with a line in their
## own manner (a hint at their honesty). Your answers appear beside them, over the room.
## Asking what they've seen, or how you seem, uses up one of the week's talks
## (Balance.TALKS_PER_DAY); "Never mind" is free.
## "Shoot." also costs a talk. The box keeps their name, the hand and the gun come up over
## everything (the prompt included), they say one thing by their personality ("gunpoint"),
## and one prompt waits in the middle: "Shoot". Click it: the death sound, a white flash, and when it fades only their body
## is left, a censor block where the head was. It stays in the room until you summon someone
## else or the week ends. talk() returns "shot" (Command tells GameState), otherwise "".
## What they say comes from Rot.talk_news / Rot.talk_about_you; the lines are in
## Dialogue/talk.dialogue. What they told you goes in the log.

signal started
signal finished
signal shot_started       # The gun comes up
signal shot_finished      # ...and the flash has faded

const TALK: DialogueResource = preload("res://Dialogue/talk.dialogue")
const ASK_NEWS := "Seen anything odd?"         # Must match the answers in talk.dialogue
const ASK_YOU := "How do I seem to you?"
const ASK_SHOOT := "Shoot."
const FLASH_IN := 0.08                          # Seconds to white...
const FLASH_HOLD := 0.7                         # ...held...
const FLASH_OUT := 1.4                          # ...then back to the room
const GUN_RISE := 0.3
const GUNPOINT_TYPE_SPEED := 30.0               # Letters a second for what they say at gunpoint
const CHOICES := Rect2(142, 30, 95, 59)        # The answers, beside them: bottom-aligned, over the room
const FADE := 0.25

var dialogue: Control                           # The DialogueBox in the middle box
var portrait: Control                           # NpcPortrait, in front of the room
var tab_label: Label                            # The tab above the box: their name while you talk
var hide_while_talking: Array[Control] = []     # The box's usual contents ("...")
var gun: Control                                # The hand and the gun (full screen, hidden)
var shoot_prompt: Button                        # "Shoot", in the middle of the screen (hidden)
var flash: ColorRect                            # White, over everything (hidden)
var is_talking := false


func talk(r: Resident) -> String:
	is_talking = true
	started.emit()
	for c in hide_while_talking:
		c.hide()
	tab_label.text = r.name
	(tab_label.get_parent() as Control).size.x = tab_label.get_minimum_size().x + 7
	dialogue.text_label.text = ""
	dialogue.text_label.show()
	dialogue.voice = Sfx.VOICES_BY_TONE[r.voice]
	dialogue.choices_global = CHOICES
	portrait.show_resident(r)
	portrait.distortion = GameState.dread()        # Faces look less right as it closes in
	portrait.modulate.a = 0.0
	portrait.show()
	await _fade(portrait, 1.0)
	var opening := {"name": r.name, "trait": r.trait_name, "attribute": r.attributes[0] if not r.attributes.is_empty() else "", "talks": GameState.talks_left}
	await dialogue.play(TALK, "talk_open", [opening])
	var asked := _last_answer()
	var result := ""
	if asked == ASK_SHOOT:
		GameState.spend_talk()
		await _shoot(opening)
		result = "shot"                            # What's left of them stays in the room
	else:
		var about := "news" if asked == ASK_NEWS else ("you" if asked == ASK_YOU else "")
		if about != "":
			var said := GameState.talk(r, about)
			await dialogue.play(TALK, said.cue, [said])
			var lines: Array[String] = dialogue.shown_lines.duplicate()
			if said.get("move", false):
				await dialogue.play(TALK, "news_move", [said])
				lines.append_array(dialogue.shown_lines)
			GameState.log_line("You asked %s %s %s" % [r.name, "if they'd seen anything." if about == "news" else "how you seem.", " ".join(PackedStringArray(lines))])
		await _fade(portrait, 0.0)                 # They go back to work
		portrait.hide()
	dialogue.text_label.hide()
	for c in hide_while_talking:
		c.show()
	is_talking = false
	finished.emit()
	return result


## Their name and "..." in the box, the gun comes up, one prompt. Then the shot: death sound,
## white, and the body.
func _shoot(opening: Dictionary) -> void:
	shot_started.emit()
	var line: DialogueLine = await DialogueManager.get_next_dialogue_line(TALK, "gunpoint", [opening])
	var said := line.text if line else "..."
	dialogue.text_label.text = said
	dialogue.text_label.visible_ratio = 0.0
	create_tween().tween_property(dialogue.text_label, "visible_ratio", 1.0, said.length() / GUNPOINT_TYPE_SPEED)
	gun.position.y = 30.0
	gun.modulate.a = 0.0
	gun.show()
	var t := create_tween().set_parallel()
	t.tween_property(gun, "position:y", 0.0, GUN_RISE).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.tween_property(gun, "modulate:a", 1.0, GUN_RISE * 0.6)
	await t.finished
	shoot_prompt.show()
	if Cursor.pad_mode:
		shoot_prompt.grab_focus()
	await shoot_prompt.pressed
	shoot_prompt.hide()
	dialogue.text_label.visible_ratio = 1.0
	Sfx.play("death")
	flash.color.a = 0.0
	flash.show()
	await _fade_rect(flash, 1.0, FLASH_IN)
	gun.hide()
	portrait.show_torso()
	await get_tree().create_timer(FLASH_HOLD).timeout
	await _fade_rect(flash, 0.0, FLASH_OUT)
	flash.hide()
	shot_finished.emit()


func _fade_rect(c: ColorRect, to: float, time: float) -> void:
	var t := create_tween()
	t.tween_property(c, "color:a", to, time)
	await t.finished


func _fade(c: Control, to: float) -> void:
	var t := create_tween()
	t.tween_property(c, "modulate:a", to, FADE)
	await t.finished


## The answer you just picked ("" if none).
func _last_answer() -> String:
	return dialogue.shown_lines[-1].trim_prefix("> ") if not dialogue.shown_lines.is_empty() else ""
