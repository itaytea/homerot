extends Control
## Stays loaded the whole game. Swaps the current stage scene in StageHolder
## whenever GameState changes stage, and shows game over / the win screen.
## Every swap fades to black and back (FADE_TIME each way). Clicks are blocked
## while fading so nothing gets pressed twice.
## Main and StageHolder ignore the mouse, so clicks reach the dialogue boxes.

const FADE_TIME := 0.6
const DEATH_HOLD := 2.0        # Seconds of black while the death sound starts, before a night where someone died
const DEATH_EVENTS := ["died", "starved", "fight_killed", "forager_lost", "lab_lost", "raid_lost"]
const MENU_SCENE := "res://Scenes/main_menu.tscn"

@onready var holder: Control = $StageHolder
@onready var _fade: ColorRect = $FadeLayer/Fade

var _scenes := {
	GameState.Stage.ADMISSION: preload("res://Scenes/Admission.tscn"),
	GameState.Stage.COMMAND: preload("res://Scenes/Command.tscn"),
	GameState.Stage.CONSEQUENCES: preload("res://Scenes/Consequences.tscn"),
}
var _game_over_scene := preload("res://Scenes/GameOver.tscn")
var _win_scene := preload("res://Scenes/Win.tscn")
var _current: Node
var _pending: Node            # Scene waiting to be shown once the screen is black
var _fading := false
var _death_hold := false      # Next fade holds on black with the death sound
var _visitors_arrive := false # Next fade plays footsteps coming to the door
var _spores: Control          # Drifting spores over the stages (hidden on game over / win)


func _ready() -> void:
	# Connect BEFORE starting the run, or the first stage_changed is missed
	GameState.stage_changed.connect(_on_stage_changed)
	GameState.game_over.connect(_on_game_over)
	GameState.game_won.connect(_on_game_won)
	# Dread (late in a run): the screen drains of colour and the edges close in
	var dread_layer := CanvasLayer.new()
	dread_layer.layer = 5                       # Above the game, below the static (6) and fades (10)
	var dread_overlay := ColorRect.new()
	dread_overlay.set_script(preload("res://Scripts/UI/dread_overlay.gd"))
	dread_layer.add_child(dread_overlay)
	add_child(dread_layer)
	# Spores drift over every stage (more with infection and dread), under the dread border
	var spore_layer := CanvasLayer.new()
	spore_layer.layer = 4
	_spores = Control.new()
	_spores.set_script(preload("res://Scripts/UI/spores.gd"))
	_spores.size = Vector2(240, 135)
	spore_layer.add_child(_spores)
	add_child(spore_layer)
	_fade.color.a = 1.0          # Start black, fade in to the first scene
	Tutorial.runs_started += 1   # From the second run on, no intro and no tips
	GameState.start_new_run()


func _on_stage_changed(stage: int) -> void:
	if stage == GameState.Stage.CONSEQUENCES:
		_death_hold = GameState.events.any(func(e): return e.type in DEATH_EVENTS)
	_visitors_arrive = stage == GameState.Stage.ADMISSION
	_show(_scenes[stage].instantiate())


func _on_game_over(_reason: String, _days: int) -> void:
	_spores.hide()
	_show(_game_over_scene.instantiate())


func _on_game_won(_day: int) -> void:
	_spores.hide()
	_show(_win_scene.instantiate())


## Queue a scene. If a fade is already running, the newest request wins.
func _show(scene: Node) -> void:
	if _pending:
		_pending.free()          # Never entered the tree, so free() is safe
	_pending = scene
	if not _fading:
		_transition()


func _transition() -> void:
	_fading = true
	get_viewport().gui_release_focus()                   # Nothing on the old screen stays pressable
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP     # Block clicks during the fade
	if _current:                                         # First scene: already black
		await _tween_fade(1.0)
	if _death_hold:                                      # Someone died tonight: hold on black
		_death_hold = false
		Sfx.play("death")
		await get_tree().create_timer(DEATH_HOLD).timeout
	if _visitors_arrive:                                 # Someone's coming up to the door
		_visitors_arrive = false
		Sfx.play("footstepstowards")
	while _pending:
		if _current:
			_current.queue_free()
		_current = _pending
		_pending = null
		holder.add_child(_current)
	await _tween_fade(0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fading = false
	if _pending:                                         # Something arrived during fade-in
		_transition()


## Fade to black, run `swap` while the screen is black, fade back in.
## Used inside a stage (e.g. between visitors). Clicks are blocked meanwhile.
## If a stage swap is already fading, just runs `swap` straight away.
func fade_through(swap: Callable) -> void:
	if _fading:
		swap.call()
		return
	_fading = true
	get_viewport().gui_release_focus()
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _tween_fade(1.0)
	swap.call()
	await _tween_fade(0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fading = false
	if _pending:                                         # A stage swap arrived meanwhile
		_transition()


func _tween_fade(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", alpha, FADE_TIME)
	await tween.finished


## From the win / game over screen: fade to black, then back to the title screen.
func go_to_menu() -> void:
	if _fading:
		return
	_fading = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _tween_fade(1.0)
	get_tree().change_scene_to_file(MENU_SCENE)
