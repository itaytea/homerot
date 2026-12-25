extends Control
## A visitor/resident drawn from the artist's modular parts (Sprites/npc modes/),
## stacked body > face > clothes > hair on the same 90x110 canvas as the original
## example sprite, so the alignment matches. Each part is picked by the resident's
## base_id / face_id / clothes_id / hair_id (0-based; the files are numbered from 1).
## The shadow is the same four parts flattened first (CanvasGroup), then darkened,
## so overlapping parts don't make darker patches.
## `distortion` (0..1) bends the head a little (Shaders/face_distort.gdshader): the door
## sets it from the dread, so new faces look less right as the outbreak closes in.
## show_torso(): after you shoot them, only the body below the neck is left, with a censor
## block where the head was (CensorBlob, slowly crawling noise in black and red). show_resident() brings the whole person back.

const PARTS_DIR := "res://Sprites/npc modes/"

@onready var _layers := [$Body/Base, $Body/Face, $Body/Clothes, $Body/Hair]
@onready var _shadow_layers := [$Shadow/Base, $Shadow/Face, $Shadow/Clothes, $Shadow/Hair]

var _distort := ShaderMaterial.new()      # Shared by every layer, so they bend together
const TORSO_FROM := 62                    # The neck, in the 90x110 parts: show_torso() keeps what's below
const BLOB := Rect2(28, 46, 36, 27)       # The censor block, over where the head was
var _blob := CensorBlob.new()

## How bent the face is, 0 (normal) to 1.
var distortion := 0.0:
	set(value):
		distortion = value
		_distort.set_shader_parameter("amount", value)


func _ready() -> void:
	_distort.shader = preload("res://Shaders/face_distort.gdshader")
	for layer: Sprite2D in _layers + _shadow_layers:
		layer.material = _distort
	_blob.position = BLOB.position
	_blob.size = BLOB.size
	_blob.hide()
	add_child(_blob)


func show_resident(r: Resident) -> void:
	var textures := [
		_part("BASE", "npc_base", r.base_id),
		_part("FACE", "npc_face", r.face_id),
		_part("CLOTHES", "npc_clothes", r.clothes_id),
		_part("HAIR", "npc_hair", r.hair_id),
	]
	for i in textures.size():
		_layers[i].texture = textures[i]
		_shadow_layers[i].texture = textures[i]
	_distort.set_shader_parameter("seed", float(hash(r.name) % 1000))   # Each face bends its own way
	_set_torso(false)


## Shot: the head is gone (face and hair hidden, the body cut off at the neck), a censor block on top.
func show_torso() -> void:
	distortion = 0.0
	_set_torso(true)


func _set_torso(on: bool) -> void:
	for i in [1, 3]:                                   # Face, hair
		_layers[i].visible = not on
		_shadow_layers[i].visible = not on
	for i in [0, 2]:                                   # Body, clothes: from the neck down
		for layer: Sprite2D in [_layers[i], _shadow_layers[i]]:
			layer.region_enabled = on
			layer.region_rect = Rect2(0, TORSO_FROM, 90, 110 - TORSO_FROM)
			layer.position.y = TORSO_FROM if on else 0
	_blob.visible = on


func _part(folder: String, prefix: String, id: int) -> Texture2D:
	return load("%s%s/%s_%d.png" % [PARTS_DIR, folder, prefix, id + 1])
