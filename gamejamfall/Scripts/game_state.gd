extends Node
## Autoload "GameState": the run. Each day is COMMAND (the farm: rooms, jobs, talks), then
## CONSEQUENCES (the night report). The possession itself lives in Rot.
##
## The loop, and nothing else: who sleeps with whom, who works beside whom, two talks a day,
## casting people out, food that needs every pair of hands, study toward the rite, and a
## twenty-night clock. The house starts full and only ever empties.

enum Stage { ADMISSION, COMMAND, CONSEQUENCES }   # ADMISSION (the door) isn't used in the cult

signal meals_changed(meals: int)
signal residents_changed
signal stage_changed(stage: Stage)
signal day_advanced(day: int)
signal game_over(reason: String, days_survived: int)
signal game_won(day: int)

var day := 1
var meals := 0:
	set(value):
		meals = value
		meals_changed.emit(meals)
var talks_left := 0                   # Conversations you still have the energy for today

var player: Resident                  # You: not in residents, but you have a bed
var residents: Array[Resident] = []   # Includes foragers who are away. The player is not in here.
var members: Array[Resident] = []     # Everyone who lived in the house this run (for the reckoning)
## Who sleeps where: Balance.ROOMS rooms of Balance.BEDS_PER_ROOM beds, each a Resident or null.
## Foragers away keep their bed.
var rooms: Array = []
var current_stage: Stage = Stage.COMMAND

var events: Array[Dictionary] = []    # Tonight's events, in order. Each has a "type" key.
var is_over := false
var lose_reason := ""

## Dread from the possession itself: nothing until the first death from it, then it follows
## how many people at home are really possessed (you included), known or not. See dread().
var _rot_dread := 0.0
var _first_rot_death := false

# The rite
var research := 0.0                   # Study, hidden from the player: 0-100. At 100 the rite can start.
var synth_nights := 0                 # Nights in a row the same person has kept the rite
var is_won := false
var _synth_resident: Resident = null

# Rationing: when tonight's food can't feed everyone, the night pauses and the
# night report asks the player who goes without (see resolve_ration)
var awaiting_ration := false
var ration_short := 0

var _used_names: Array[String] = []
## Everything that happened this run, as the player saw it: [{day, lines}], oldest first.
var event_log: Array = []
var people_by_name := {}              # name -> Resident, for everyone met this run (the log shows their faces)


# ================================================================
# Run setup
func start_new_run() -> void:
	day = 1
	meals = Balance.START_MEALS
	talks_left = Balance.TALKS_PER_DAY
	residents.clear()
	members.clear()
	_used_names.clear()
	event_log.clear()
	people_by_name.clear()
	events.clear()
	is_over = false
	lose_reason = ""
	research = 0.0
	synth_nights = 0
	is_won = false
	_synth_resident = null
	awaiting_ration = false
	ration_short = 0
	_rot_dread = 0.0
	_first_rot_death = false
	if Rot.prepared:                                 # The intro already picked this run's signs
		Rot.prepared = false
	else:
		Rot.reset()
	Social.reset()
	Pressures.reset()
	player = Resident.make_player()
	rooms.clear()
	for i in Balance.ROOMS:
		var room := []
		room.resize(Balance.BEDS_PER_ROOM)
		rooms.append(room)
	rooms[0][0] = player

	# The house starts full: five followers, two to a room (you in one bed), and one of
	# them is already possessed (a night or so in). Nobody knows who.
	for i in Balance.START_FOLLOWERS:
		var r := _make_person()
		residents.append(r)
		members.append(r)
		_give_bed(r)
	var mate := roommate_of(player)                  # A fair start: never the one sleeping beside you
	var first: Resident = residents.filter(func(r): return r != mate).pick_random()
	first.infect(randi_range(Balance.START_POSSESSED_NIGHT.x, Balance.START_POSSESSED_NIGHT.y))
	residents_changed.emit()
	day_advanced.emit(day)

	# The run opens on the first night: your premonition names the one sign you know.
	_event("premonition", {"symptom": Rot.SYMPTOM_PHRASES[Rot.confirmed[0]]})
	_event("full_house")
	_set_stage(Stage.CONSEQUENCES)


# ================================================================
# Stage flow

## Called by each stage scene when it's finished.
func end_stage() -> void:
	match current_stage:
		Stage.COMMAND:
			_resolve_night()
			_set_stage(Stage.CONSEQUENCES)   # The report plays even on a loss
		Stage.CONSEQUENCES:
			if is_won:
				game_won.emit(day)
			elif is_over:
				game_over.emit(lose_reason, day)
			else:
				_start_day()

func _start_day() -> void:
	day += 1
	talks_left = Balance.TALKS_PER_DAY
	day_advanced.emit(day)
	_set_stage(Stage.COMMAND)

func _set_stage(stage: Stage) -> void:
	current_stage = stage
	stage_changed.emit(stage)


# ================================================================
# Rooms

## [room, bed] of this person, or [-1, -1].
func bed_of(r: Resident) -> Vector2i:
	for i in rooms.size():
		var j: int = rooms[i].find(r)
		if j >= 0:
			return Vector2i(i, j)
	return Vector2i(-1, -1)

## Whoever sleeps in the other bed of this person's room (null if it's empty).
func roommate_of(r: Resident) -> Resident:
	var b := bed_of(r)
	if b.x < 0:
		return null
	for o in rooms[b.x]:
		if o != null and o != r:
			return o
	return null

## Put someone in a free bed: an empty room first, if there is one.
func _give_bed(r: Resident) -> void:
	for want_empty in [true, false]:
		for room: Array in rooms:
			if want_empty and room.count(null) < room.size():
				continue
			var j := room.find(null)
			if j >= 0:
				room[j] = r
				return

func _free_bed(r: Resident) -> void:
	var b := bed_of(r)
	if b.x >= 0:
		rooms[b.x][b.y] = null

## Swap whoever is in these two beds (either may be empty).
func swap_beds(a: Vector2i, b: Vector2i) -> void:
	var tmp = rooms[a.x][a.y]
	rooms[a.x][a.y] = rooms[b.x][b.y]
	rooms[b.x][b.y] = tmp
	residents_changed.emit()


# ================================================================
# Player actions

func can_talk(r: Resident) -> bool:
	return talks_left > 0 and r.is_present()

## A conversation: "news" (have they seen anything?) or "you" (how do you seem?).
## Returns the values for Dialogue/talk.dialogue (see Rot.talk_news / Rot.talk_about_you).
func talk(r: Resident, about: String) -> Dictionary:
	talks_left -= 1
	var said := Rot.talk_news(r) if about == "news" else Rot.talk_about_you(r)
	residents_changed.emit()
	return said

## Telling someone to leave happens in a conversation, so it costs one of the day's talks
## (TalkBox spends it when you ask).
func spend_talk() -> void:
	talks_left = maxi(talks_left - 1, 0)
	residents_changed.emit()

func can_exile(r: Resident) -> bool:
	return r.is_present()

func exile(r: Resident) -> bool:
	if not can_exile(r): return false
	log_line("You told %s to leave." % r.name)
	r.fate = "cast out"
	residents.erase(r)
	_free_bed(r)
	Social.on_exile(r)
	residents_changed.emit()
	return true

## You shot them (a talk, see TalkBox). Final. The others take it like an exile, and their
## friends grieve. They're counted on the reckoning with how many of them had done nothing.
func shoot(r: Resident) -> void:
	log_line("You shot %s." % r.name)
	r.fate = "shot"
	r.is_dead = true
	residents.erase(r)
	_free_bed(r)
	Social.on_exile(r, "shooting")
	residents_changed.emit()

## Someone leaves on their own (slipped away, walked out over an ultimatum).
func leave_for_good(r: Resident, how: String) -> void:
	r.fate = how
	residents.erase(r)
	_free_bed(r)

func assign_task(r: Resident, task: Resident.Task) -> void:
	if task == Resident.Task.GARDENER and not can_garden(r):
		return                                       # The plots are taken
	r.set_task(task)
	residents_changed.emit()

## Someone dies: out of the house and out of their bed. `how` is for the reckoning.
func kill(r: Resident, how := "died") -> void:
	r.is_dead = true
	r.fate = how
	residents.erase(r)
	_free_bed(r)


# ================================================================
# Helpers for UI

## Days until the twentieth night (0 on the last day).
func days_left() -> int:
	return maxi(Balance.WAVE_DAY - day, 0)

## How heavy the atmosphere is today, 0..1: the darker screen, spores, static, distorted faces.
## Whichever is worse: the possessed at home (after the first death, see _update_rot_dread),
## or the twentieth night closing in (Balance.DREAD_START_DAY..DREAD_FULL_DAY).
func dread() -> float:
	var t := clampf(float(day - Balance.DREAD_START_DAY) / (Balance.DREAD_FULL_DAY - Balance.DREAD_START_DAY), 0.0, 1.0)
	return maxf(t * t, _rot_dread)

## Each night: once someone has died of it, dread moves toward how many people at home are
## possessed right now (Balance.DREAD_SICK_FULL of them is the worst), at most DREAD_STEP a night.
func _update_rot_dread() -> void:
	if not _first_rot_death:
		return
	var sick := present_residents().filter(func(r): return r.is_infected).size() + (1 if player.is_infected else 0)
	var target := clampf(float(sick) / Balance.DREAD_SICK_FULL, Balance.DREAD_AFTER_DEATH, 1.0)
	_rot_dread = move_toward(_rot_dread, target, Balance.DREAD_STEP)

func present_residents() -> Array:
	return residents.filter(func(r): return r.is_present())

## Everyone at home on the farm, you first (for the farm view and the list).
func everyone_home() -> Array:
	return [player] + present_residents()

## Room on the plots for this person: they already garden, or fewer than GARDEN_PLOTS do.
func can_garden(r: Resident) -> bool:
	return r.task == Resident.Task.GARDENER or residents.filter(
		func(o): return o.is_present() and o.task == Resident.Task.GARDENER).size() < Balance.GARDEN_PLOTS

## Only GARDEN_PLOTS gardeners produce (assign_task won't let more garden anyway).
func productive_gardeners() -> int:
	var gardeners := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER).size()
	return mini(gardeners, Balance.GARDEN_PLOTS)

## Tasks this resident can be given right now. RITE appears once study is done, one person at a time.
func available_tasks(r: Resident) -> Array:
	var tasks := [Resident.Task.IDLE, Resident.Task.GARDENER, Resident.Task.FORAGER]
	if research < 100.0:
		tasks.append(Resident.Task.RESEARCHER)
	elif not residents.any(func(o): return o != r and o.task == Resident.Task.SYNTHESIZER):
		tasks.append(Resident.Task.SYNTHESIZER)
	return tasks

## Guaranteed food tomorrow morning: gardens minus mouths. Ignores foragers.
func projected_meals() -> int:
	var leaving := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.FORAGER).size()
	var mouths := present_residents().size() - leaving + 1
	return meals + productive_gardeners() * Balance.GARDEN_YIELD - mouths * Balance.MEALS_PER_PERSON


# ================================================================
# The night

func _resolve_night() -> void:
	events.clear()

	# 0. Personalities act first (theft, fights, someone refusing to work...): these come
	#    before the work, so a collapse or a refusal means they didn't do their job tonight.
	Social.night_events()

	# What everyone did today (for the signs their day causes, and who worked beside whom)
	for r in residents:
		r.worked = Resident.Task.FORAGER if r.is_away else r.task
		r.back_today = false
		r.hungry_tonight = false
	player.hungry_tonight = false

	# 0. Foragers set off now (they don't eat at home tonight, can't catch it or spread it while
	#    away, and keep their bed)
	for r in residents:
		if r.is_present() and r.task == Resident.Task.FORAGER:
			r.depart()
	_clock_night()

	# 1. Gardens
	var gardeners := productive_gardeners()
	if gardeners > 0:
		var working := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER).slice(0, gardeners)
		var grown := 0
		for g: Resident in working:                   # Personality: some are better at it than others
			grown += Social.garden_yield(g, Balance.GARDEN_YIELD) + (Balance.GREEN_THUMB_BONUS if g.garden_skill else 0)
		meals += grown
		_event("garden", {"gardeners": gardeners, "amount": grown, "name": working.pick_random().name})

	# 2. Study: a line per person, then how it feels. Thresholds reveal the other signs.
	var researchers := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.RESEARCHER)
	if not researchers.is_empty():
		var before := research
		for r in researchers:
			if not r.is_infected:                    # The possessed read all night and learn nothing (nobody can tell)
				var gain := randf_range(Balance.RESEARCH_MIN, Balance.RESEARCH_MAX) + Social.job_score(r) * PersonalityData.RESEARCH_PER_POINT
				research = clampf(research + maxf(gain, 0.0), 0.0, 100.0)
			_event("researched", {"name": r.name})
		var cue := _research_cue(before >= 100.0)
		if cue != "":
			_event(cue)
		for at: float in Balance.RESEARCH_REVEALS:
			if before < at and research >= at:
				var s := Rot.confirm_next()
				if s != "":
					_event("sign_confirmed", {"symptom": Rot.SYMPTOM_PHRASES[s], "left": Rot.strain.size() - Rot.confirmed.size()})
		if research >= 100.0:
			for r in researchers:
				r.task = Resident.Task.IDLE

	# 3. Foragers coming home. Anyone it killed while they were away doesn't come back.
	for r in residents.duplicate():
		if r.is_away and r.tick_forage():
			if r.is_dead:
				kill(r, "died of it, away")
				_event("forager_lost", {"name": r.name})
			else:
				var new_meals := maxi(1, randi_range(Balance.FORAGE_MIN, Balance.FORAGE_MAX) + floori(Social.job_score(r, "forage") * PersonalityData.FORAGE_PER_POINT))
				meals += new_meals
				r.return_home()
				r.back_today = true
				_event("forager_returned", {"name": r.name, "amount": new_meals, "food": meals})

	# 4. Eating. If there isn't enough for everyone (you included), pause here: the report
	#    asks who goes without (you can pick yourself), then calls resolve_ration(), which
	#    finishes the night. With nothing at all, nobody eats and there's nothing to pick.
	var mouths := present_residents().size() + 1
	var can_feed := meals / Balance.MEALS_PER_PERSON
	if can_feed < mouths:
		if can_feed == 0:
			_event("no_food")
			_finish_night(present_residents() + [player])
			return
		ration_short = mouths - can_feed
		awaiting_ration = true
		_event("ration_needed", {"count": ration_short})
		return
	_finish_night([])


## Called by the night report once the player has picked who goes without.
func resolve_ration(unfed: Array) -> void:
	if not awaiting_ration: return
	awaiting_ration = false
	ration_short = 0
	_finish_night(unfed)

func _finish_night(unfed: Array) -> void:
	# 4. Eating (continued): someone may give up their meal for one of the unfed (a friend
	#    likeliest). Everyone fed eats, you included. The unfed get hungrier.
	var you_eat := not player in unfed and meals >= Balance.MEALS_PER_PERSON
	unfed = Social.share_meals(unfed.filter(func(r): return not r.is_player))
	var fed := present_residents().filter(func(r): return not r in unfed).size() + (1 if you_eat else 0)
	var eaten := mini(fed * Balance.MEALS_PER_PERSON, meals)
	meals -= eaten
	if eaten > 0:
		_event("eaten", {"amount": eaten, "left": meals})
	for r: Resident in Social.feed(unfed):
		kill(r, "starved")
		Social.note_death(r)
		_event("starved", {"name": r.name})
	if not you_eat:                                   # Hunger adds up: it never resets
		player.hunger += 1
		player.hungry_tonight = true

	# 5. The possession. Signs first (as people are tonight), then it spreads through rooms
	#    and shared jobs, then everyone who has it is a night further along.
	var home: Array = present_residents()
	home.append(player)
	Rot.night_signs(home)
	var newly: Array[Resident] = []
	for room: Array in rooms:
		for a in room:
			for b in room:
				if a == null or b == null or a == b or not _sleeps_home(a) or not _sleeps_home(b):
					continue
				if a.is_contagious() and not b.is_infected and not b in newly and randf() < Balance.ROOM_INFECT_CHANCE:
					newly.append(b)
	# By day: anyone who has worked beside someone contagious JOB_DAYS_TO_CATCH days in a row
	var home_now: Array = present_residents()
	for b: Resident in home_now:
		if b.is_infected:
			continue
		var beside := b.worked in Rot.TOGETHER and home_now.any(
				func(a): return a != b and a.worked == b.worked and a.is_contagious())
		b.job_exposure = b.job_exposure + 1 if beside else 0
		if b.job_exposure >= Balance.JOB_DAYS_TO_CATCH and not b in newly:
			newly.append(b)
	for r in newly:
		r.infect()                                    # Silent: nobody sees it happen
	for r in residents.duplicate():
		if r.tick_disease() and not r.is_away:        # Deaths while foraging show when they're due back
			kill(r, "died of it")
			Social.note_death(r)
			_first_rot_death = true
			_event("died", {"name": r.name})
	if player.tick_disease():
		_lose("you_died", "It took you.")
		return
	if player.hunger >= Balance.HUNGER_DEATH:
		_lose("you_starved", "You starved.")
		return
	_update_rot_dread()
	# 5b. Personalities: grief, relationships (from sharing a job or a room), stress, trust
	Social.after_night(unfed)
	for r in residents:
		r.forget_old()
		if r.is_present():
			r.days_on_farm += 1

	# 6. The rite: the same person, SYNTH_NIGHTS nights in a row.
	var synth: Resident = null
	for r in residents:
		if r.is_present() and r.task == Resident.Task.SYNTHESIZER:
			synth = r
			break
	if synth != null:
		if synth != _synth_resident:
			if synth_nights > 0: _event("synthesis_interrupted")
			synth_nights = 0
			_synth_resident = synth
		synth_nights += 1
		_event("synthesizing", {"name": synth.name, "nights": synth_nights, "total": Balance.SYNTH_NIGHTS})
		if synth_nights >= Balance.SYNTH_NIGHTS and synth.is_infected:
			# A possessed person can't finish the rite: the bell cracks, and now you know about them
			_event("rite_failed", {"name": synth.name})
			synth.known_status = Resident.Status.POSITIVE
			synth.tested_day = day
			synth_nights = 0
			_synth_resident = null
		elif synth_nights >= Balance.SYNTH_NIGHTS:
			is_won = true
			_event("cure_done", {"name": synth.name})
			residents_changed.emit()
			return
	else:
		if synth_nights > 0: _event("synthesis_interrupted")
		synth_nights = 0
		_synth_resident = null

	residents_changed.emit()

	# 7. The clock: no rite by the twentieth night, and the run is over.
	if day >= Balance.WAVE_DAY:
		_event("wave_arrived")
		_lose("wave_end", "The rite wasn't finished by the twentieth mass.")




## Home tonight, in their bed (you always are).
func _sleeps_home(r: Resident) -> bool:
	return r.is_player or r.is_present()


# ================================================================
# Helpers

## "Ann", "Ann and Bo", "Ann, Bo and Cy"
static func and_list(names: Array) -> String:
	if names.size() <= 1:
		return "" if names.is_empty() else str(names[0])
	return ", ".join(PackedStringArray(names.slice(0, -1))) + " and " + str(names[-1])

func _research_cue(was_done: bool) -> String:
	if research >= 100.0: return "research_ready" if was_done else "research_breakthrough"
	if research >= 75.0: return "research_75"
	if research >= 50.0: return "research_50"
	if research >= 25.0: return "research_25"
	return ""

## The countdown lines in the night report.
func _clock_night() -> void:
	if day in Balance.WAVE_WARN_DAYS:
		_event("wave_warning", {"days": Balance.WAVE_DAY - day})
	elif day == Balance.WAVE_DAY - 1:
		_event("wave_tomorrow")

func _lose(event_type: String, reason: String) -> void:
	is_over = true
	lose_reason = reason
	_event(event_type)


# ================================================================
# Internals

## Resident.random() with a name nobody has had yet this run.
func _make_person() -> Resident:
	var r := Resident.random(0.0)
	var here := residents.map(func(p): return p.name)
	var fresh := Resident.NAMES.filter(func(n): return n not in _used_names and n not in here)
	if fresh.is_empty():
		fresh = Resident.NAMES.filter(func(n): return n not in here)
	if not fresh.is_empty():
		r.name = fresh.pick_random()
	_used_names.append(r.name)
	people_by_name[r.name] = r
	return r

## Adds a line under today's day in the log.
func log_line(text: String) -> void:
	if event_log.is_empty() or event_log[-1].day != day:
		event_log.append({"day": day, "lines": []})
	event_log[-1].lines.append(text)

func _event(type: String, data := {}) -> void:
	data["type"] = type
	events.append(data)
	print("[Day %d] %s" % [day, data])   # Lets you play the loop from the Output panel
