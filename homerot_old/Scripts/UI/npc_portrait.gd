extends Control
## A visitor/resident drawn from the artist's modular parts (Sprites/npc modes/),
## stacked body > face > clothes > hair on the same 90x110 canvas as the original
## example sprite, so the alignment matches. Each part is picked by the resident's
## base_id / face_id / clothes_id / hair_id (0-based; the files are numbered from 1).
## The shadow is the same four parts flattened first (CanvasGroup), then darkened,
## so overlapping parts don't make darker patches.
## `distortion` (0..1) bends the head a little (Shaders/face_distort.gdshader): the door
## sets it from the dread, so new faces look less right as the outbreak closes in.

const PARTS_DIR := "res://Sprites/npc modes/"

@onready var _layers := [$Body/Base, $Body/Face, $Body/Clothes, $Body/Hair]
@onready var _shadow_layers := [$Shadow/Base, $Shadow/Face, $Shadow/Clothes, $Shadow/Hair]

var _distort := ShaderMaterial.new()      # Shared by every layer, so they bend together

## How bent the face is, 0 (normal) to 1.
var distortion := 0.0:
	set(value):
		distortion = value
		_distort.set_shader_parameter("amount", value)


func _ready() -> void:
	_distort.shader = preload("res://Shaders/face_distort.gdshader")
	for layer: Sprite2D in _layers + _shadow_layers:
		layer.material = _distort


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


func _part(folder: String, prefix: String, id: int) -> Texture2D:
	return load("%s%s/%s_%d.png" % [PARTS_DIR, folder, prefix, id + 1])
