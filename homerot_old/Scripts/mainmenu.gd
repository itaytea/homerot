extends Control
## Title screen: the title card with its START button. The intro music starts
## here (bass loop + swells) and carries on into the intro. START (or Enter)
## fades to black and opens the intro.

const FADE_TIME := 0.6
const INTRO_SCENE := "res://Scenes/Intro.tscn"
const GAME_SCENE := "res://Scenes/Main.tscn"      # From the second run on, the intro is skipped

@onready var _start: Button = $Start
@onready var _fade: ColorRect = $Fade

var _leaving := false


func _ready() -> void:
	Music.play_intro()
	_start.pressed.connect(_on_start)
	_fade.color.a = 1.0
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	_start.grab_focus()                  # Enter / A starts
	await _tween_fade(0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE


func focus_default() -> void:
	_start.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_on_start()


func _on_start() -> void:
	if _leaving: return
	_leaving = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _tween_fade(1.0)
	get_tree().change_scene_to_file(INTRO_SCENE if Tutorial.runs_started == 0 else GAME_SCENE)


func _tween_fade(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", alpha, FADE_TIME)
	await tween.finished
