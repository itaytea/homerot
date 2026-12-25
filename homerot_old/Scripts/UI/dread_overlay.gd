extends ColorRect
## Dread overlay (Shaders/dread.gdshader): as GameState.dread() rises late in a run, the
## screen drains of colour, darkens a little, and the edges close in. Main adds it on a
## CanvasLayer above the game (below the static and the fades). Changes fade over a few
## seconds, so a new day eases in rather than snapping.

const FADE_PER_SECOND := 0.1
const HOLE_FOLLOW := 9.0        # How quickly the gap in the border catches up with the mouse
const HOLE_FADE := 4.0          # How quickly the gap opens and closes (per second)

var _amount := -1.0
var _hole := Vector2(-999, -999)   # Where the border is pushed aside (follows the mouse)
var _hole_on := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://Shaders/dread.gdshader")
	material = mat


func _process(delta: float) -> void:
	var target := GameState.dread()
	_amount = target if _amount < 0.0 else move_toward(_amount, target, FADE_PER_SECOND * delta)
	var mat := material as ShaderMaterial
	mat.set_shader_parameter("amount", _amount)
	visible = _amount > 0.001
	# The mouse pushes the border aside so you can see what's under it (not with keys / gamepad)
	var mouse := get_local_mouse_position()        # Game pixels: this rect covers the 240x135 screen
	var over := not Cursor.pad_mode and Rect2(Vector2.ZERO, size).has_point(mouse)
	_hole = mouse if _hole_on <= 0.0 else _hole.lerp(mouse, 1.0 - exp(-HOLE_FOLLOW * delta))
	_hole_on = move_toward(_hole_on, 1.0 if over else 0.0, HOLE_FADE * delta)
	mat.set_shader_parameter("hole_pos", _hole)
	mat.set_shader_parameter("hole_strength", _hole_on)
