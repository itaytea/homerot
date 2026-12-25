class_name Shake
extends Control
## Jitters a pixel or so in place, a few times a second (a stressed resident's head icon).
## Put it on a node inside a plain holder Control, so a container never moves it back.

@export var amount := 1.0       ## How far it jumps, in pixels
@export var interval := 0.08    ## Seconds between jumps

var _wait := 0.0


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = interval
	position = Vector2(randi_range(-1, 1), randi_range(-1, 1)) * amount
