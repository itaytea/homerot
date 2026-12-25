extends Control
## Shown when the cure is synthesized. Play Again starts a new run.

func _ready() -> void:
	$Box/Text.text = "The rite was done in week %d.\nThe house is clean. You're sure of it." % GameState.day
	$Box/PlayAgain.pressed.connect(GameState.start_new_run)
