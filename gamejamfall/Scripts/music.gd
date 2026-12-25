extends Node
## Autoload "Music": the layered soundtrack. All eight stems play together in
## sync (one AudioStreamSynchronized) and loop forever; layers fade in and out
## with the game. Stems are 96 seconds (40 bars at 100 bpm), so they always line up.
##
## Each stem's file name in the OST says where it plays:
## - motif, swells: always (menu, intro, every week and mass, game over, winning)
## - swansong: the menu and the intro only (play_intro)
## - drums, bass, guitar: days (the house) without dread
## - piano: nights (the mass report) without dread
## - synth: days and nights without dread
## "Without dread": GameState.dread() is below DREAD_QUIET (it rises after the first death
## and as the twentieth mass closes in). Checked whenever the stage changes.
## Losing leaves only the "always" layers; winning brings every game layer in.

const STEMS := [
	["motif", "res://Music/ogg/motif.ogg"],
	["swells", "res://Music/ogg/swells.ogg"],
	["swansong", "res://Music/ogg/swansong.ogg"],
	["drums", "res://Music/ogg/drums.ogg"],
	["bass", "res://Music/ogg/bass.ogg"],
	["guitar", "res://Music/ogg/guitar.ogg"],
	["piano", "res://Music/ogg/piano.ogg"],
	["synth", "res://Music/ogg/synth.ogg"],
]
const ALWAYS := ["motif", "swells"]
const INTRO := ["swansong"]                       # Menu and intro, with ALWAYS
const DAY := ["drums", "bass", "guitar"]          # Days without dread
const NIGHT := ["piano"]                          # Nights without dread
const DAY_AND_NIGHT := ["synth"]                  # Both, without dread
const DREAD_QUIET := 0.15                         # Below this much dread, the "without dread" layers play
const MUSIC_VOLUME_DB := -6.0          # Overall music volume
const FADE_SECONDS := 4.8              # Two bars at 100 bpm
const SILENT_DB := -60.0

var _player := AudioStreamPlayer.new()
var _sync := AudioStreamSynchronized.new()
var _index := {}          # stem name -> index in the synchronized stream
var _level := {}          # stem name -> current loudness, 0..1
var _tweens := {}


func _ready() -> void:
	_sync.stream_count = STEMS.size()
	for i in STEMS.size():
		var stream: AudioStream = load(STEMS[i][1])
		stream.loop = true
		_sync.set_sync_stream(i, stream)
		_sync.set_sync_stream_volume(i, SILENT_DB)
		_index[STEMS[i][0]] = i
		_level[STEMS[i][0]] = 0.0
	_player.stream = _sync
	_player.volume_db = MUSIC_VOLUME_DB
	_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_player)
	_player.play()
	GameState.stage_changed.connect(_on_stage_changed)
	GameState.game_over.connect(_on_game_over)
	GameState.game_won.connect(_on_game_won)


## The menu and the intro: swansong and the "always" layers, nothing else.
func play_intro() -> void:
	_play(ALWAYS + INTRO)


func _on_stage_changed(stage: int) -> void:
	var on: Array = ALWAYS.duplicate()
	if GameState.dread() < DREAD_QUIET:
		on += DAY_AND_NIGHT + (NIGHT if stage == GameState.Stage.CONSEQUENCES else DAY)
	_play(on)


func _on_game_over(_reason: String, _days: int) -> void:
	_play(ALWAYS)


func _on_game_won(_day: int) -> void:
	_play(ALWAYS + DAY + NIGHT + DAY_AND_NIGHT)


## Fade these stems in and every other one out.
func _play(on: Array) -> void:
	for stem in _index:
		_fade(stem, stem in on)


# ---------------------------------------------------------------- Fading

func _fade(stem: String, on: bool, delay := 0.0) -> void:
	var target := 1.0 if on else 0.0
	if _tweens.has(stem) and _tweens[stem].is_valid():
		_tweens[stem].kill()
	if is_equal_approx(_level[stem], target):
		return
	var tween := create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_method(_set_level.bind(stem), _level[stem], target, FADE_SECONDS)
	_tweens[stem] = tween


func _set_level(value: float, stem: String) -> void:
	_level[stem] = value
	var db := SILENT_DB if value <= 0.001 else maxf(linear_to_db(value), SILENT_DB)
	_sync.set_sync_stream_volume(_index[stem], db)


## For debugging / the F1 overlay: which layers are on right now.
func layer_levels() -> Dictionary:
	return _level.duplicate()
