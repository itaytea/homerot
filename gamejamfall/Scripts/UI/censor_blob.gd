class_name CensorBlob
extends Control
## A pixelated censor block, black and red, where someone's head was (NpcPortrait.show_torso).
## Square cells in a rough oval, coloured by slow drifting noise: the colours crawl through
## it, and its edge breathes a little, but it stays exactly where it is.

const CELL := 3
## Palette colours (Scripts/palette.gd would fold other reds into the same one): black, rust,
## a dark plum. BANDS: where the noise (0..1) switches from one to the next.
const COLORS := [Color8(31, 36, 41), Color8(71, 36, 20), Color8(69, 40, 60), Color8(71, 36, 20)]
const BANDS := [0.42, 0.68, 0.82]
const DRIFT := 0.3                     # How fast the colours crawl
const EDGE_BREATHE := 0.35             # How fast the edge changes...
const EDGE_AMOUNT := 0.16              # ...and by how much (fraction of the oval)
const FRAME := 1.0 / 12.0              # Redraws a second: steppy, like old video

var _colour := FastNoiseLite.new()
var _edge := FastNoiseLite.new()
var _time := 0.0
var _wait := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colour.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_colour.frequency = 0.3
	_colour.seed = 11
	_edge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_edge.frequency = 0.9
	_edge.seed = 29


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	_wait -= delta
	if _wait <= 0.0:
		_wait = FRAME
		queue_redraw()


func _draw() -> void:
	var cols := int(size.x) / CELL
	var rows := int(size.y) / CELL
	for y in rows:
		for x in cols:
			var d := Vector2((x + 0.5) / cols - 0.5, (y + 0.5) / rows - 0.5) * 2.0
			var a := atan2(d.y, d.x)
			var reach := 0.84 + EDGE_AMOUNT * _edge.get_noise_3d(cos(a), sin(a), _time * EDGE_BREATHE)
			if d.length() > reach:
				continue
			var n := clampf(_colour.get_noise_3d(x, y, _time * DRIFT * 10.0) * 0.75 + 0.5, 0.0, 1.0)
			var band := 0
			while band < BANDS.size() and n > BANDS[band]:
				band += 1
			draw_rect(Rect2(x * CELL, y * CELL, CELL, CELL), COLORS[band])
