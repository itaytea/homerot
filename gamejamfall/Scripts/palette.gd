extends CanvasLayer
## Autoload "Palette": snaps the whole screen to the game's 16 colours and puts it on an old
## CRT (Shaders/palette.gdshader), on top of everything else, the cursor and fades included.
## The sprites themselves are untouched. `enabled` = false shows the raw screen; `crt` = false
## keeps the palette but drops the CRT.

const SHADER := preload("res://Shaders/palette.gdshader")

var enabled := true:
	set(on):
		enabled = on
		if _rect: _rect.visible = on

var crt := true:
	set(on):
		crt = on
		if _rect and _rect.material: (_rect.material as ShaderMaterial).set_shader_parameter("crt", on)

var _rect := ColorRect.new()


func _ready() -> void:
	layer = 128
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("crt", crt)
	_rect.material = m
	_rect.visible = enabled
	add_child(_rect)
