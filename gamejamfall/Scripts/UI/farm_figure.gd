class_name FarmFigure
extends Control
## One resident in the Command screen's dollhouse: their head icon on a little body.
## The head is tinted for hunger like in the lists, but it doesn't shake here (only in menus).
## Dollhouse tells them where to walk; they can talk in speech bubbles, sleep in a bed,
## and be clicked (which opens the job picker). Hovering shows their name.
## Dollhouse hands over the signs you're allowed to see (only your roommate's, see
## Dollhouse._visible_signs), and the figure shows them all day: scratching (itching),
## a crossed-out "z" (insomnia), a scribble bubble (nonsense), a red anger mark
## (irritable), a little grey cloud (pouting), a red face (sunburn). With two signs, the
## figure switches between them every SIGN_FOR seconds. Real or innocent, they look the same.

signal clicked(r: Resident)

const BODY := Vector2i(12, 19)        # Head (12x11) on an 8-pixel body; feet are the bottom row
const BED_SIZE := Vector2i(20, 16)    # Lying in bed: head on the pillow, blanket over the rest
const WALK_SPEED := 14.0              # Pixels per second along a floor
const CLIMB_SPEED := 16.0             # ...and on the ladder
const LEAVE_SPEED := 1.6              # Exiled: they walk out this much faster, without looking back
const STEP_TIME := 0.18               # Legs swap this often while walking

const COLOR_LINE := Color(0.09, 0.09, 0.1)
const COLOR_PANTS := Color(0.22, 0.21, 0.28)
const COLOR_BUBBLE := Color(0.97, 0.96, 0.92)
const COLOR_TAG_BG := Color(0.97, 0.96, 0.92, 0.9)
const COLOR_SCRATCH := Color(0.78, 0.3, 0.28)
const COLOR_ANGER := Color(0.85, 0.18, 0.16)
const COLOR_CLOUD := Color(0.55, 0.56, 0.62)
const COLOR_RAIN := Color(0.42, 0.55, 0.78)
const COLOR_BURN := Color(0.95, 0.3, 0.22, 0.38)
const SIGN_FOR := 2.5                    # Seconds on each sign, when they show more than one

enum Bubble { NONE, TALK, SHOUT, SLEEP, SCRIBBLE, AWAKE }

var resident: Resident
var feet := Vector2.ZERO              # Bottom-centre pixel (standing) or the bed's left foot (in bed)
var facing := 1                       # 1 = right, -1 = left
var bubble := Bubble.NONE
var in_bed := false
var leaving := false                  # Exiled: walks out of the farm, then frees itself
var highlight := false                # Hovered in the list: the name shows, as if hovered here

var think := 0.0                      # Dollhouse: seconds until this person picks something new to do
var role := ""                        # Dollhouse: "bed", "gossip", "listen", "alone", "friend", "wander"
var partner: FarmFigure = null        # Who they're talking to ("friend"), or the gossip ("listen")
var zone := Vector2.ZERO              # "alone": the stretch of floor they keep to (x from, x to)
var day_signs: Array = []:            # Last night's signs, shown all day
	set(v):
		day_signs = v
		_sign_index = 0
		day_sign = "" if v.is_empty() else v[0]
		showing_sign = not v.is_empty() and not leaving
		queue_redraw()
var day_sign := ""                    # The one on show right now
var _sign_in := SIGN_FOR              # Seconds until the next one, with two or more
var _sign_index := 0
var showing_sign := false

var _path: Array[Vector2] = []
var _step := 0.0
var _legs := 0
var _shirt := Color(0.5, 0.5, 0.5)
var _skin := Color(0.8, 0.65, 0.5)
var _dots := 0.0                       # Talking: the dots fill in, one by one
var _hover := false
var _frozen := false                   # END DAY: keeps today's look (see Dollhouse.freeze)
var _tint := Color.WHITE
var _tag: Label

static var _colors := {}               # clothes/base -> [shirt, skin], worked out once


func setup(r: Resident) -> void:
	resident = r
	var c := _body_colors(r)
	_shirt = c[0]
	_skin = c[1]
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func(): _hover = true; _update_tag())
	mouse_exited.connect(func(): _hover = false; _update_tag())
	_tag = Label.new()
	_tag.text = r.name
	_tag.add_theme_font_size_override("font_size", 8)
	_tag.add_theme_color_override("font_color", ResidentRows.COLOR_TEXT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = COLOR_TAG_BG
	bg.content_margin_left = 2
	bg.content_margin_right = 2
	_tag.add_theme_stylebox_override("normal", bg)
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag.hide()
	add_child(_tag)
	_place()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		clicked.emit(resident)


func freeze() -> void:
	_frozen = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover = false
	highlight = false
	_update_tag()


func set_highlight(on: bool) -> void:
	highlight = on
	_update_tag()


func _update_tag() -> void:
	_tag.visible = (_hover or highlight) and not leaving
	_tag.reset_size()
	var w := _tag.size.x
	_tag.position = Vector2(roundf(size.x / 2.0 - w / 2.0), -_tag.size.y - (2 if in_bed else 1))
	if bubble != Bubble.NONE:
		_tag.position.y -= 8


## Walk somewhere. `points` are feet positions, in order (Dollhouse works out the way).
func walk(points: Array[Vector2]) -> void:
	in_bed = false
	_path = points
	_place()


func is_walking() -> bool:
	return not _path.is_empty()


## Where they'll end up: the end of their walk, or where they stand now.
func destination() -> Vector2:
	return _path[-1] if not _path.is_empty() else feet


## Lie down in a bed whose left foot is at `bed_feet`.
func lie_down(bed_feet: Vector2) -> void:
	_path.clear()
	in_bed = true
	feet = bed_feet
	bubble = Bubble.SLEEP
	_place()


## Stand at a spot straight away (the screen opens with everyone already in place).
func stand_at(p: Vector2) -> void:
	_path.clear()
	in_bed = false
	feet = p
	_place()


func face_towards(x: float) -> void:
	if absf(x - feet.x) > 0.5:
		facing = 1 if x > feet.x else -1
		queue_redraw()


func _process(delta: float) -> void:
	showing_sign = not day_signs.is_empty() and not leaving
	if showing_sign and not _frozen:
		day_sign = day_signs[_sign_index % day_signs.size()]
		_sign_in -= delta
		if _sign_in <= 0.0:
			_sign_index += 1
			_sign_in = SIGN_FOR
			queue_redraw()
		elif day_sign in ["itching", "irritable", "pouting"]:
			queue_redraw()                    # These move
	if bubble == Bubble.TALK:
		var before := int(_dots)
		_dots = fmod(_dots + delta * 2.5, 4.0)
		if int(_dots) != before:
			queue_redraw()
	if _path.is_empty():
		return
	var target := _path[0]
	var climbing := absf(target.y - feet.y) > 0.1
	var speed := (CLIMB_SPEED if climbing else WALK_SPEED) * (LEAVE_SPEED if leaving else 1.0)
	if not climbing:
		face_towards(target.x)
	feet = feet.move_toward(target, speed * delta)
	_step += delta
	if _step >= STEP_TIME:
		_step = 0.0
		_legs = 1 - _legs
	if feet.distance_to(target) < 0.01:
		feet = target
		_path.pop_front()
		if _path.is_empty():
			_legs = 0
			if leaving:                       # Off the edge of the screen: gone
				queue_free()
				return
	if leaving and feet.x < 0.0:              # Fading as they step off the screen
		modulate.a = clampf(1.0 + feet.x / 16.0, 0.0, 1.0)
	_place()


func _place() -> void:
	if in_bed:
		size = Vector2(BED_SIZE)
		position = feet - Vector2(0, BED_SIZE.y - 1)
	else:
		size = Vector2(BODY)
		position = (feet - Vector2(6, BODY.y - 1)).round()
	_update_tag()
	queue_redraw()


func _draw() -> void:
	if resident == null:
		return
	var head := HeadIcon.for_resident(resident)
	if not _frozen:
		_tint = ResidentRows.stress_tint(resident)
	var tint := _tint
	if in_bed:
		# Head on the pillow, the blanket (their shirt colour) pulled up to the chin
		draw_texture_rect(head, Rect2(Vector2(2, 0), Vector2(HeadIcon.ICON_SIZE)), false, tint)
		draw_rect(Rect2(6, 10, 13, 4), _shirt)
		draw_rect(Rect2(6, 10, 13, 1), _shirt.lightened(0.2))
		_draw_bubble(Vector2(15, -3))
		return
	# Body: shirt with arms, then legs (they swap while walking)
	draw_rect(Rect2(3, 11, 6, 5), _shirt)
	draw_rect(Rect2(2, 12, 1, 3), _shirt.darkened(0.15))
	draw_rect(Rect2(9, 12, 1, 3), _shirt.darkened(0.15))
	draw_rect(Rect2(2, 15, 1, 1), _skin)
	draw_rect(Rect2(9, 15, 1, 1), _skin)
	if _legs == 0:
		draw_rect(Rect2(4, 16, 1, 3), COLOR_PANTS)
		draw_rect(Rect2(7, 16, 1, 3), COLOR_PANTS)
	else:
		draw_rect(Rect2(5, 16, 1, 3), COLOR_PANTS)
		draw_rect(Rect2(6, 16, 1, 2), COLOR_PANTS)
	# Head, mirrored when they face left
	if facing < 0:
		draw_set_transform(Vector2(BODY.x, 0), 0.0, Vector2(-1, 1))
	draw_texture_rect(head, Rect2(Vector2.ZERO, Vector2(HeadIcon.ICON_SIZE)), false, tint)
	draw_set_transform(Vector2.ZERO)
	if showing_sign and day_sign == "sunburn":
		draw_rect(Rect2(2, 5, 8, 4), COLOR_BURN)    # Burnt red across the face
	var shown := bubble
	if showing_sign and bubble == Bubble.NONE:
		match day_sign:
			"nonsense": bubble = Bubble.SCRIBBLE
			"insomnia": bubble = Bubble.AWAKE
	_draw_bubble(Vector2(6 + 4 * facing, -8))
	bubble = shown
	if showing_sign:
		_draw_sign()


## Itching: a hand at the arm and red scratch marks. Irritable: a red anger mark by the head
## that pulses. Pouting: a small grey cloud over them, dripping. (Sunburn is drawn on the face,
## insomnia and nonsense are bubbles.)
func _draw_sign() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	match day_sign:
		"itching":
			var side := 10 if facing > 0 else 1
			if int(t * 8.0) % 2 == 0:
				draw_rect(Rect2(side, 12, 1, 1), _skin)
			for k in 2:
				draw_rect(Rect2(side, 13 + k, 1, 1), COLOR_SCRATCH)
		"irritable":
			# A cross-shaped vein at the top corner of the head, popping in and out
			var x := 9 if facing > 0 else 1
			var big := int(t * 3.0) % 2 == 0
			draw_rect(Rect2(x, -1, 1, 1), COLOR_ANGER)
			draw_rect(Rect2(x + 2, -1, 1, 1), COLOR_ANGER)
			draw_rect(Rect2(x, 1, 1, 1), COLOR_ANGER)
			draw_rect(Rect2(x + 2, 1, 1, 1), COLOR_ANGER)
			if big:
				draw_rect(Rect2(x + 1, -2, 1, 1), COLOR_ANGER)
				draw_rect(Rect2(x + 1, 2, 1, 1), COLOR_ANGER)
		"pouting":
			# Their own little rain cloud
			draw_rect(Rect2(3, -6, 6, 2), COLOR_CLOUD)
			draw_rect(Rect2(4, -7, 3, 1), COLOR_CLOUD)
			for k in 2:
				var y := fmod(t * 6.0 + k * 1.5, 3.0)
				draw_rect(Rect2(4 + k * 3, roundf(-4.0 + y), 1, 1), COLOR_RAIN)


## A little speech bubble whose tail points down at (`at` + 1 below its bottom).
func _draw_bubble(at: Vector2) -> void:
	if bubble == Bubble.NONE:
		return
	var box := Rect2(at.x - 4, at.y, 9, 6)
	draw_rect(Rect2(box.position + Vector2(1, 0), Vector2(box.size.x - 2, box.size.y)), COLOR_BUBBLE)
	draw_rect(Rect2(box.position + Vector2(0, 1), Vector2(box.size.x, box.size.y - 2)), COLOR_BUBBLE)
	draw_rect(Rect2(at.x - 1 if facing > 0 else at.x + 1, at.y + 6, 1, 1), COLOR_BUBBLE)
	var ink := COLOR_LINE
	match bubble:
		Bubble.TALK:
			for i in mini(int(_dots) + 1, 3):
				draw_rect(Rect2(box.position.x + 2 + i * 2, box.position.y + 3, 1, 1), ink)
		Bubble.SHOUT:
			draw_rect(Rect2(box.position.x + 4, box.position.y + 1, 1, 2), ink)   # "!"
			draw_rect(Rect2(box.position.x + 4, box.position.y + 4, 1, 1), ink)
		Bubble.SCRIBBLE:
			# A scribble: words that don't add up
			for i in 5:
				draw_rect(Rect2(box.position.x + 2 + i, box.position.y + 2 + (i % 2) * 2 - (1 if i == 2 else 0), 1, 1), ink)
		Bubble.AWAKE:
			# A "z", crossed out: no sleep last night
			draw_rect(Rect2(box.position.x + 3, box.position.y + 1, 3, 1), ink)
			draw_rect(Rect2(box.position.x + 4, box.position.y + 2, 1, 1), ink)
			draw_rect(Rect2(box.position.x + 3, box.position.y + 3, 1, 1), ink)
			draw_rect(Rect2(box.position.x + 3, box.position.y + 4, 3, 1), ink)
			for i in 5:
				draw_rect(Rect2(box.position.x + 2 + i, box.position.y + 4 - i, 1, 1), COLOR_ANGER)
		Bubble.SLEEP:
			# A tiny "z"
			draw_rect(Rect2(box.position.x + 3, box.position.y + 1, 3, 1), ink)
			draw_rect(Rect2(box.position.x + 4, box.position.y + 2, 1, 1), ink)
			draw_rect(Rect2(box.position.x + 3, box.position.y + 3, 1, 1), ink)
			draw_rect(Rect2(box.position.x + 3, box.position.y + 4, 3, 1), ink)


## Shirt and skin colours, from the same parts as their door portrait.
static func _body_colors(r: Resident) -> Array:
	var key := "%d-%d" % [r.clothes_id, r.base_id]
	if _colors.has(key):
		return _colors[key]
	var shirt := _common_color("CLOTHES", "npc_clothes", r.clothes_id, Rect2i(10, 80, 70, 30), Color(0.45, 0.45, 0.5))
	var skin := _common_color("BASE", "npc_base", r.base_id, Rect2i(25, 25, 40, 30), Color(0.8, 0.65, 0.5))
	_colors[key] = [shirt, skin]
	return _colors[key]


## The most common solid colour in one area of a portrait part.
static func _common_color(folder: String, prefix: String, id: int, area: Rect2i, fallback: Color) -> Color:
	var tex: Texture2D = load("%s%s/%s_%d.png" % [HeadIcon.PARTS_DIR, folder, prefix, id + 1])
	if tex == null:
		return fallback
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	var counts := {}
	for y in range(area.position.y, mini(area.end.y, img.get_height())):
		for x in range(area.position.x, mini(area.end.x, img.get_width())):
			var p := img.get_pixel(x, y)
			if p.a > 0.9:
				var k := p.to_html(false)
				counts[k] = counts.get(k, 0) + 1
	var best := ""
	for k in counts:
		if best == "" or counts[k] > counts[best]:
			best = k
	return Color.html(best) if best != "" else fallback
