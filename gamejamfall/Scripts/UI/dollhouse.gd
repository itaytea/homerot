class_name Dollhouse
extends Control
## The Command screen's farm, seen from the side like a dollhouse (Sprites/command_dollhouse.png
## is the house and the ground). This draws the three bedrooms upstairs (a bunk bed each),
## the garden plots, the floors and the ladder, and moves the residents (FarmFigure) around:
## - people hurt on the road stay in their own bed
## - friends pair off and talk; lone wolves keep to a corner; the worn out lie down
## - everyone else wanders between the yard, downstairs and upstairs
## Click a person to give them a job (the Command screen opens the picker).

signal person_clicked(r: Resident, figure: FarmFigure)

# Layout, in game pixels (matches the dollhouse sprite: the house is x 92-233, y 29-111)
const GROUND_Y := 111.0               # Feet line outside and downstairs
const UPSTAIRS_Y := 69.0              # Feet line upstairs
const FLOOR_LINE_Y := 70              # The upstairs floor
const HOUSE_LEFT := 92
const HOUSE_RIGHT := 233
const LADDER_X := 225.0               # Up and down here (the floor has a hole above it)
const DOOR_TOP := 93                  # Doorway in the left wall, from here down to the ground
const GROUND_X := Vector2(8, 216)     # Walkable: the yard and downstairs, through the door
const UPSTAIRS_X := Vector2(98, 216)
const YARD_END := 86.0                # The yard is left of the house

# Bedrooms upstairs, left of the ladder: Balance.ROOMS rooms, a bunk bed in each
const ROOMS_LEFT := 93                # Inside of the house's left wall
const ROOM_W := 42                    # Each room's width (the walls between them are 1px)
const BED_W := 20
const BUNK_RISE := 14                 # The top bunk sits this far above the bottom one
const WALL_DOWN_TO := 48              # Walls between rooms stop here: a doorway below
const CEILING_Y := 30
const COLOR_NUMBER := Color(0.36, 0.34, 0.46)

# Garden plots in the yard
const PLOT_X0 := 6
const PLOT_STEP := 17
const PLOT_W := 12

# What happens where
const GOSSIP_X := 150.0               # The gossip holds court in the middle of downstairs
const LISTEN_OFFSETS := [-16, 16, -30, 30, -44, 44, -58, 58]
const ALONE_ZONES := [Vector3(10, 34, 0), Vector3(196, 214, 1), Vector3(98, 112, 1)]   # x from, x to, upstairs?
const TALK_SWAP := Vector2(1.2, 2.2)   # Seconds before the other friend talks
const WANDER_PAUSE := Vector2(2.5, 6.0)
const FRIEND_MOVE := Vector2(9.0, 15.0)

const COLOR_LINE := Color(0.09, 0.09, 0.1)
const COLOR_WALL := Color(0.604, 0.592, 0.725)      # The house's inside (matches the sprite)
const COLOR_WOOD := Color(0.36, 0.27, 0.22)
const COLOR_MATTRESS := Color(0.9, 0.88, 0.82)
const COLOR_SOIL := Color(0.33, 0.24, 0.18)
const COLOR_TIRED_SOIL := Color(0.52, 0.45, 0.38)
const COLOR_BLIGHT := Color(0.24, 0.22, 0.24)
const COLOR_SPORE := Color(0.62, 0.55, 0.7)
const COLOR_CROP := Color(0.36, 0.56, 0.28)

var _figures := {}                    # Resident -> FarmFigure
var _who := ""                        # Who's home (and who's in bed) at the last plan


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # The people catch clicks, not the house


# ================================================================ Who's here

## Match the figures to who's home: new people appear, exiled people walk off.
## `opening`: the screen just opened, so everyone starts where they'd be, not walking in.
func sync(opening := false) -> void:
	var home: Array = GameState.everyone_home()
	for r in _figures.keys():
		if not r in home:
			_send_off(_figures[r])
			_figures.erase(r)
	for r in home:
		if not _figures.has(r):
			var f := FarmFigure.new()
			add_child(f)
			f.setup(r)
			f.clicked.connect(func(who): person_clicked.emit(who, f))
			_figures[r] = f
			f.stand_at(Vector2(randf_range(100, 200), GROUND_Y))
	# Only re-plan when someone came, went, or needs (or no longer needs) a bed
	for r in home:
		_figures[r].day_signs = _visible_signs(r)
	var who := ",".join(home.map(func(r): return "%d%s" % [r.get_instance_id(), "z" if _exhausted(r) else ""]))
	if opening or who != _who:
		_who = who
		_plan(opening)
	queue_redraw()


## By day you see only the signs of whoever slept beside you last night, and only while they
## still share your room: the same signs the night report gave. Moving someone in shows nothing
## until they've slept there. Your own signs you never see.
func _visible_signs(r: Resident) -> Array:
	if r.is_player or not r.slept_beside_player or GameState.roommate_of(GameState.player) != r:
		return []
	return r.shown_tonight.duplicate()


func figure_of(r: Resident) -> FarmFigure:
	return _figures.get(r)


## END DAY: everything stops where it is and keeps today's look while the screen fades out
## (the night is worked out straight away, so heads would otherwise change colour, etc.).
func freeze() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	for f: FarmFigure in _figures.values():
		f.freeze()


## Everyone's role for the day. Called when the screen opens and when people come or go.
func _plan(opening: bool) -> void:
	var people: Array = _figures.values()
	for f: FarmFigure in people:
		f.role = ""
		f.partner = null
		f.bubble = FarmFigure.Bubble.NONE
	# 1. Hurt people stay in their own bed
	for f: FarmFigure in people:
		var b := GameState.bed_of(f.resident)
		if _exhausted(f.resident) and b.x >= 0:
			f.role = "bed"
			f.lie_down(_bed_feet(b.x * Balance.BEDS_PER_ROOM + b.y))
	# 2. Last night's rumour: everyone else crowds around the gossip
	var gossip := _gossip()
	if gossip and _figures.has(gossip[0]) and _figures[gossip[0]].role == "":
		var speaker: FarmFigure = _figures[gossip[0]]
		speaker.role = "gossip"
		speaker.bubble = FarmFigure.Bubble.TALK
		_go(speaker, Vector2(GOSSIP_X, GROUND_Y), opening)
		var slot := 0
		for f: FarmFigure in people:
			if f.role != "" or f.resident in gossip[1] or _lone(f.resident) or slot >= LISTEN_OFFSETS.size():
				continue
			f.role = "listen"
			f.partner = speaker
			_go(f, Vector2(GOSSIP_X + LISTEN_OFFSETS[slot], GROUND_Y), opening)
			slot += 1
	# 3. Lone wolves find a quiet corner
	var zone := 0
	for f: FarmFigure in people:
		if f.role == "" and _lone(f.resident):
			f.role = "alone"
			var z: Vector3 = ALONE_ZONES[zone % ALONE_ZONES.size()]
			f.zone = Vector2(z.x, z.y)
			var y := UPSTAIRS_Y if z.z > 0 else GROUND_Y
			f.set_meta("zone_y", y)
			_go(f, Vector2(randf_range(z.x, z.y), y), opening)
			zone += 1
	# 4. Friends pair up and talk
	for f: FarmFigure in people:
		if f.role != "":
			continue
		for o: FarmFigure in people:
			if o != f and o.role == "" and Social.is_friend(f.resident, o.resident):
				f.role = "friend"
				o.role = "friend"
				f.partner = o
				o.partner = f
				_meet(f, o, opening)
				break
	# 5. Everyone else wanders
	for f: FarmFigure in people:
		if f.role == "":
			f.role = "wander"
			if opening:
				var spot := _free_spot()
				f.stand_at(spot)
			f.think = randf_range(0.5, WANDER_PAUSE.y)


func _exhausted(r: Resident) -> bool:
	return r.resting() or (not r.is_player and Pressures.JOB_FATIGUE and Pressures.streak(r) >= Pressures.FATIGUE_AFTER)


func _lone(r: Resident) -> bool:
	return r.has_attribute("Lone wolf")


## Last night's rumour, if there was one: [the gossip, the people it was about].
func _gossip() -> Array:
	for e in GameState.events:
		if e.type == "rumour" or e.type == "rumour_few":
			var teller: Resident = GameState.people_by_name.get(e.get("name", ""))
			if teller == null or not teller.is_present():
				return []
			var about: Array = GameState.residents.filter(func(r): return r != teller and r.name in str(e.get("news", "")))
			return [teller, about]
	return []


# ================================================================ Moving about

func _process(delta: float) -> void:
	for f: FarmFigure in _figures.values():
		f.think -= delta
		if f.think > 0.0 or f.is_walking():
			continue
		match f.role:
			"bed":
				f.think = 99.0
			"gossip":
				f.face_towards(f.feet.x + (1 if randf() < 0.5 else -1))   # Looks around at the crowd
				f.think = randf_range(1.5, 3.0)
			"listen":
				f.face_towards(f.partner.feet.x)
				f.bubble = FarmFigure.Bubble.SHOUT if randf() < 0.25 else FarmFigure.Bubble.NONE
				f.queue_redraw()
				f.think = randf_range(1.0, 3.0)
			"alone":
				var y: float = f.get_meta("zone_y", GROUND_Y)
				_go(f, Vector2(randf_range(f.zone.x, f.zone.y), y), false)
				f.think = randf_range(4.0, 9.0)
			"friend":
				_friend_tick(f)
			_:
				f.bubble = FarmFigure.Bubble.NONE
				_go(f, _free_spot(), false)
				f.think = randf_range(WANDER_PAUSE.x, WANDER_PAUSE.y)


## Friends: once both are there, they face each other and take turns talking.
## Every so often one of them suggests going somewhere else.
func _friend_tick(f: FarmFigure) -> void:
	var o := f.partner
	if o == null or not is_instance_valid(o) or o.is_walking():
		f.think = 0.3
		return
	var moves_left: float = f.get_meta("move_in", 0.0) - (Time.get_ticks_msec() / 1000.0)
	if moves_left <= 0.0 and f.get_instance_id() < o.get_instance_id():
		_meet(f, o, false)
		f.think = 0.5
		return
	f.face_towards(o.feet.x)
	o.face_towards(f.feet.x)
	if f.bubble == FarmFigure.Bubble.TALK:
		f.bubble = FarmFigure.Bubble.NONE
		o.bubble = FarmFigure.Bubble.TALK
	else:
		f.bubble = FarmFigure.Bubble.TALK
		o.bubble = FarmFigure.Bubble.NONE
	f.queue_redraw()
	o.queue_redraw()
	f.think = randf_range(TALK_SWAP.x, TALK_SWAP.y)
	o.think = f.think + 0.1


## Two friends pick a spot and walk there, side by side.
func _meet(a: FarmFigure, b: FarmFigure, opening: bool) -> void:
	var spot := _free_spot(true)
	var lo := UPSTAIRS_X.x if spot.y == UPSTAIRS_Y else GROUND_X.x
	var hi := UPSTAIRS_X.y if spot.y == UPSTAIRS_Y else GROUND_X.y
	spot.x = clampf(spot.x, lo + 6, hi - 6)
	_go(a, Vector2(spot.x - 6, spot.y), opening)
	_go(b, Vector2(spot.x + 6, spot.y), opening)
	a.bubble = FarmFigure.Bubble.NONE
	b.bubble = FarmFigure.Bubble.NONE
	var t := Time.get_ticks_msec() / 1000.0 + randf_range(FRIEND_MOVE.x, FRIEND_MOVE.y)
	a.set_meta("move_in", t)
	b.set_meta("move_in", t)
	a.think = 0.2
	b.think = 0.2


## Somewhere to stand, away from everyone else (and well away from the lone wolves' corners).
## `roomy`: for two friends, who stand side by side.
func _free_spot(roomy := false) -> Vector2:
	var taken: Array[Vector2] = []
	for f: FarmFigure in _figures.values():
		if f.role == "alone":
			taken.append(Vector2(f.zone.x, f.get_meta("zone_y", GROUND_Y)))
			taken.append(Vector2(f.zone.y, f.get_meta("zone_y", GROUND_Y)))
		if f.role != "bed":
			taken.append(f.destination())
	var best := Vector2.ZERO
	var best_gap := -1.0
	for i in 16:
		var up := randf() < 0.35
		var p := Vector2(randf_range(UPSTAIRS_X.x, UPSTAIRS_X.y) if up else randf_range(GROUND_X.x + 8, GROUND_X.y), UPSTAIRS_Y if up else GROUND_Y)
		var gap := 999.0
		for t in taken:
			gap = minf(gap, absf(t.x - p.x) + (40.0 if t.y != p.y else 0.0))
		if gap > (26.0 if roomy else 16.0):
			return p
		if gap > best_gap:
			best_gap = gap
			best = p
	return best


## Walk to `p` (or just be there, when the screen opens). Changing floors goes by the ladder.
func _go(f: FarmFigure, p: Vector2, now: bool) -> void:
	if now:
		f.stand_at(p)
		return
	var path: Array[Vector2] = []
	var from := f.feet
	if f.in_bed:
		from = Vector2(f.feet.x + 10, UPSTAIRS_Y)
		f.stand_at(from)
	if absf(from.y - p.y) > 0.5:
		path.append(Vector2(LADDER_X, from.y))
		path.append(Vector2(LADDER_X, p.y))
	path.append(p)
	f.walk(path)


## Exiled: they walk out of the door, across the yard and off the left of the screen, then
## they're gone (FarmFigure frees itself at the end of the walk).
func _send_off(f: FarmFigure) -> void:
	f.leaving = true
	f.role = "leaving"
	f.bubble = FarmFigure.Bubble.NONE
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path: Array[Vector2] = []
	if f.in_bed:
		f.stand_at(Vector2(f.feet.x + 10, UPSTAIRS_Y))
	if absf(f.feet.y - GROUND_Y) > 0.5:
		path.append(Vector2(LADDER_X, f.feet.y))
		path.append(Vector2(LADDER_X, GROUND_Y))
	path.append(Vector2(-16, GROUND_Y))
	f.walk(path)


# ================================================================ Drawing the house

func _bed_count() -> int:
	return Balance.ROOMS * Balance.BEDS_PER_ROOM


## Where a bed's left foot is. Bed i is room i / 2: the bottom bunk, then the top one.
func _bed_feet(i: int) -> Vector2:
	var room := i / Balance.BEDS_PER_ROOM
	var x := ROOMS_LEFT + room * (ROOM_W + 1) + (ROOM_W - BED_W) / 2
	return Vector2(x, UPSTAIRS_Y - (i % Balance.BEDS_PER_ROOM) * BUNK_RISE)


func _draw() -> void:
	# Upstairs floor, with a hole for the ladder
	draw_rect(Rect2(HOUSE_LEFT + 1, FLOOR_LINE_Y, LADDER_X - 5 - HOUSE_LEFT - 1, 1), COLOR_LINE)
	draw_rect(Rect2(LADDER_X + 5, FLOOR_LINE_Y, HOUSE_RIGHT - LADDER_X - 5, 1), COLOR_LINE)
	# Ladder
	for x in [LADDER_X - 4, LADDER_X + 3]:
		draw_rect(Rect2(x, FLOOR_LINE_Y - 6, 1, GROUND_Y - FLOOR_LINE_Y + 7), COLOR_WOOD)
	for y in range(FLOOR_LINE_Y - 4, int(GROUND_Y), 4):
		draw_rect(Rect2(LADDER_X - 3, y, 6, 1), COLOR_WOOD)
	# Doorway in the left wall
	draw_rect(Rect2(HOUSE_LEFT, DOOR_TOP + 1, 1, GROUND_Y - DOOR_TOP), COLOR_WALL)
	draw_rect(Rect2(HOUSE_LEFT - 1, DOOR_TOP, 4, 1), COLOR_LINE)
	# Bedrooms: walls between them (with a doorway below), a number on each, a bunk bed in each
	for room in Balance.ROOMS:
		var x0 := ROOMS_LEFT + room * (ROOM_W + 1)
		if room > 0:
			draw_rect(Rect2(x0 - 1, CEILING_Y, 1, WALL_DOWN_TO - CEILING_Y), COLOR_LINE)
		_draw_number(room + 1, Vector2(x0 + ROOM_W / 2 - 1, CEILING_Y + 3))
	for i in _bed_count():
		_draw_bed(_bed_feet(i), i % Balance.BEDS_PER_ROOM > 0)
	# Garden plots
	for i in Balance.GARDEN_PLOTS:
		_draw_plot(i)


## A room number, in pixels (3 wide, 5 tall)
func _draw_number(n: int, at: Vector2) -> void:
	const DIGITS := {1: ["010", "110", "010", "010", "111"], 2: ["111", "001", "111", "100", "111"], 3: ["111", "001", "011", "001", "111"]}
	var rows: Array = DIGITS.get(n, DIGITS[1])
	for y in rows.size():
		for x in 3:
			if rows[y][x] == "1":
				draw_rect(Rect2(at.x + x, at.y + y, 1, 1), COLOR_NUMBER)


## A bed, `at` = its left foot on the floor (a bunk stands on posts over the bed below).
func _draw_bed(at: Vector2, bunk: bool) -> void:
	var x := at.x
	var y := at.y
	if bunk:
		draw_rect(Rect2(x, y, 1, BUNK_RISE), COLOR_WOOD)
		draw_rect(Rect2(x + 19, y, 1, BUNK_RISE), COLOR_WOOD)
	draw_rect(Rect2(x, y - 7, 2, 8), COLOR_WOOD)            # Headboard
	draw_rect(Rect2(x + 18, y - 4, 2, 5), COLOR_WOOD)       # Footboard
	draw_rect(Rect2(x + 2, y - 1, 16, 1), COLOR_WOOD)       # Frame
	draw_rect(Rect2(x + 2, y - 4, 16, 3), COLOR_MATTRESS)
	draw_rect(Rect2(x + 2, y - 5, 4, 1), COLOR_MATTRESS)    # Pillow


## A garden plot: soil and crops.
func _draw_plot(i: int) -> void:
	var x := float(PLOT_X0 + i * PLOT_STEP)
	var blighted := false
	var soil := 1.0
	var colour := COLOR_BLIGHT if blighted else COLOR_TIRED_SOIL.lerp(COLOR_SOIL, clampf((soil - 0.5) / 0.5, 0.0, 1.0))
	draw_rect(Rect2(x, GROUND_Y - 2, PLOT_W, 3), colour)
	draw_rect(Rect2(x + 1, GROUND_Y - 3, PLOT_W - 2, 1), colour)
	if blighted:
		for k in [2, 6, 9]:
			draw_rect(Rect2(x + k, GROUND_Y - 4 - (k % 2), 1, 1), COLOR_SPORE)
		return
	var crops := clampi(roundi(soil * 5.0), 1, 5)
	for k in crops:
		var cx := x + 1 + k * 2
		draw_rect(Rect2(cx, GROUND_Y - 5, 1, 2), COLOR_CROP)
		draw_rect(Rect2(cx + (1 if k % 2 == 0 else -1), GROUND_Y - 6, 1, 1), COLOR_CROP)
