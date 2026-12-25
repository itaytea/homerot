extends Node

enum Stage { ADMISSION, COMMAND, CONSEQUENCES }

signal meals_changed(meals: int)
signal materials_changed(materials: int)
signal residents_changed
signal visitors_changed
signal stage_changed(stage: Stage)
signal day_advanced(day: int)
signal game_over(reason: String, days_survived: int)
signal game_won(day: int)

var day := 1
var meals := 0:
	set(value):
		meals = value
		meals_changed.emit(meals)
var materials := 0:
	set(value):
		materials = value
		materials_changed.emit(materials)

var residents: Array[Resident] = []   # Includes foragers who are away. The player is not in here.
var visitors: Array[Resident] = []    # Today's people at the door
var current_stage: Stage = Stage.COMMAND

var events: Array[Dictionary] = []    # Tonight's events, in order. Each has a "type" key.
var is_over := false
var lose_reason := ""

# Cure
var research := 0.0                   # Hidden from the player: 0-100
var has_chemicals := false            # Brought back from the lab
var synth_nights := 0                 # Nights in a row the same person has synthesized
var is_won := false
var _synth_resident: Resident = null

# Rationing: when tonight's food can't feed everyone, the night pauses and the
# night report asks the player who goes without (see resolve_ration)
var awaiting_ration := false
var ration_short := 0                 # How many residents can't be fed tonight

var _skip_admission := false          # Set when nobody guarded last night, the farm is full, or the road is empty
var _visitors_tomorrow := 0           # Rolled each night (see _roll_visitors): who's on the road to the door
var _garden_yield_override := -1      # Set by events; -1 = normal yield
var raid_tonight := 0                 # Raiders you refused today: they come tonight wanting this many meals
var _last_raid_day := -100
var _poor_harvest := false            # Tonight's harvest is thin (its line plays just before the harvest line)
var _used_names: Array[String] = []  # Every name given out this run (visitors included)
var _used_greetings: Array[int] = [] # Greeting sets (v<n>) heard at the door this run
## Everything that happened this run, as the player saw it: [{day, lines}], oldest first.
## Night report lines are added by the report as they're shown; door and day decisions here.
var event_log: Array = []
var people_by_name := {}             # name -> Resident, for everyone met this run (the log shows their faces)
var _opening_night := false           # The run's first night: no random event, no thefts or fights
var max_residents: int = 5

# ================================================================
# Run setup
func start_new_run() -> void:
	day = 1
	meals = Balance.START_MEALS
	materials = 0
	max_residents = 5
	residents.clear()
	visitors.clear()
	_used_names.clear()
	_used_greetings.clear()
	event_log.clear()
	people_by_name.clear()
	raid_tonight = 0
	_last_raid_day = -100
	events.clear()
	is_over = false
	lose_reason = ""
	_skip_admission = false
	_visitors_tomorrow = 0
	research = 0.0
	has_chemicals = false
	synth_nights = 0
	is_won = false
	_synth_resident = null
	awaiting_ration = false
	ration_short = 0
	Social.reset()
	Pressures.reset()
	
	for i in 2:
		var r := _make_person(0.0)                 # Guaranteed healthy...
		r.known_status = Resident.Status.NEGATIVE  # ...and the player knows it
		residents.append(r)
	
	residents_changed.emit()
	day_advanced.emit(day)
	
	# The run opens on night 1's report, as if one resident guarded and one gardened.
	# The opening night is quiet: no random event, no thefts or fights.
	residents[0].task = Resident.Task.GUARD
	residents[1].task = Resident.Task.GARDENER
	_opening_night = true
	_resolve_night()
	_set_stage(Stage.CONSEQUENCES)


# ================================================================
# Stage flow

## Called by each stage scene when it's finished
## (door empty, End Day pressed, report dialogue done).
func end_stage() -> void:
	match current_stage:
		Stage.ADMISSION:
			visitors.clear()          # Anyone not admitted is turned away
			visitors_changed.emit()
			_set_stage(Stage.COMMAND)
		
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
	day_advanced.emit(day)
	if _skip_admission:
		_skip_admission = false
		_set_stage(Stage.COMMAND)
		return
		
	visitors.clear()
	# Tonight's roll decided how many come; never more than free beds
	var count := mini(_visitors_tomorrow, max_residents - residents.size())
	for i in count:
		var v := _make_person(visitor_infect_chance())
		_pick_greeting(v)
		visitors.append(v)
	_maybe_raiders()
	visitors_changed.emit()
	
	_set_stage(Stage.ADMISSION)

func _set_stage(stage: Stage) -> void:
	current_stage = stage
	stage_changed.emit(stage)

# ================================================================
# Player actions
# Each returns true if it happened, so the UI can react (shake, sound, dialogue).

func is_farm_full() -> bool:
	return residents.size() >= max_residents
func can_test(r: Resident) -> bool:
	return not r.is_raider and meals >= Balance.TEST_COST and r.can_be_tested() and not r.refused_today()

## Door scene: if this returns true, play the visitor's "tested" cue.
func test_visitor(r: Resident) -> bool:
	if not can_test(r): return false
	if not _refuses_test(r):
		meals -= Balance.TEST_COST
		r.run_test(_test_fail_chance())
	_log_test(r)
	visitors_changed.emit()
	return true

## Residents can be retested any time (results can be wrong, and foragers can bring it home),
## except people already known to be infected: a positive result is always right.
func can_test_resident(r: Resident) -> bool:
	return meals >= Balance.TEST_COST and r.is_present() and r.known_status != Resident.Status.POSITIVE and not r.refused_today()

func test_resident(r: Resident) -> bool:
	if not can_test_resident(r): return false
	if not _refuses_test(r):
		meals -= Balance.TEST_COST
		r.run_test(_test_fail_chance())
	_log_test(r)
	residents_changed.emit()
	return true

## Personality prototype: a Paranoid person refuses half the time. No meal is spent,
## their status reads "Refused" for the rest of the day, and they can't be asked again
## until tomorrow. Anyone Intelligent on the farm halves failed tests.
func _refuses_test(r: Resident) -> bool:
	if r.has_attribute("Paranoid") and randf() < 0.5:
		r.refused_day = day
		return true
	return false

func _test_fail_chance() -> float:
	var smart := present_residents().any(func(o): return o.has_trait("Intelligent"))
	return Balance.TEST_FAIL_CHANCE * (0.5 if smart else 1.0)

func admit_visitor(r: Resident) -> bool:
	if r.is_raider or is_farm_full(): return false
	visitors.erase(r)
	residents.append(r)
	log_line("You let %s in." % r.name)
	Social.on_admit(r)
	visitors_changed.emit()
	residents_changed.emit()
	return true

## Raiders at the door: pay what they ask (if you have it) and they leave.
func pay_raiders(r: Resident) -> bool:
	if meals < r.raid_demand: return false
	meals -= r.raid_demand
	visitors.erase(r)
	log_line("You paid the raiders %d meals." % r.raid_demand)
	visitors_changed.emit()
	return true

## ...or refuse, and they come back tonight: tonight's guard has to fight them.
func refuse_raiders(r: Resident) -> void:
	raid_tonight = r.raid_demand
	visitors.erase(r)
	log_line("You refused the raiders.")
	visitors_changed.emit()

## Some mornings a raiding party is first at the door (see Balance.RAID_*).
func _maybe_raiders() -> void:
	if day < Balance.RAID_START_DAY or day - _last_raid_day < Balance.RAID_GAP or randf() >= Balance.RAID_CHANCE:
		return
	var r := Resident.random(0.0)
	r.name = "Raiders"
	r.is_raider = true
	r.raid_demand = clampi(ceili(meals * Balance.RAID_DEMAND_SHARE), Balance.RAID_DEMAND_MIN, Balance.RAID_DEMAND_MAX)
	visitors.push_front(r)
	_last_raid_day = day

## Tonight's raid, if you refused them: no guard (or one asleep) and they take double;
## otherwise the best guard fights, and their guard skill decides it. Losing costs their life.
func _resolve_raid(guarded: bool) -> void:
	if raid_tonight <= 0:
		return
	var demand := raid_tonight
	raid_tonight = 0
	if not guarded:
		var taken := mini(demand * Balance.RAID_UNGUARDED_MULT, maxi(meals, 0))
		meals -= taken
		_event("raid_unguarded", {"amount": taken})
		return
	var guards := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GUARD)
	var best: Resident = guards[0]
	for g: Resident in guards:
		if Social.job_score(g, "guard") > Social.job_score(best, "guard"):
			best = g
	var score := Social.job_score(best, "guard")
	var win := clampf(Balance.RAID_WIN_BASE + Balance.RAID_WIN_PER_POINT * score, Balance.RAID_WIN_MIN, Balance.RAID_WIN_MAX)
	if randf() < win:
		best.stress = minf(best.stress + 1.0, 10.0)
		_event("raid_beaten_well" if score >= Balance.RAID_GOOD_GUARD else "raid_beaten", {"name": best.name})
		return
	best.is_dead = true
	residents.erase(best)
	Social.note_death(best)
	var lost := mini(demand, maxi(meals, 0))
	meals -= lost
	_event("raid_lost", {"name": best.name, "amount": lost})

## Door scene: play the visitor's "rejected" cue first, then call this.
func turn_away(r: Resident) -> void:
	log_line("You turned %s away." % r.name)
	visitors.erase(r)
	visitors_changed.emit()

func assign_task(r: Resident, task: Resident.Task) -> void:
	if r.resting() and task != Resident.Task.IDLE:
		return
	r.set_task(task)
	residents_changed.emit()

func can_exile(r: Resident) -> bool:
	return meals >= Balance.EXILE_COST and r.is_present()

func exile(r: Resident) -> bool:
	if not can_exile(r): return false
	meals -= Balance.EXILE_COST
	log_line("You exiled %s." % r.name)
	Social.on_exile(r)
	residents.erase(r)
	residents_changed.emit()
	return true
func can_build_bed() -> bool:
	return materials >= Balance.BED_COST and max_residents < Balance.MAX_BEDS
func build_bed() -> void:
	if not can_build_bed(): return
	materials -= 5
	max_residents += 1
	residents_changed.emit()
# ================================================================
# Helpers for UI

## How heavy the atmosphere is today, 0..1 (see Balance.DREAD_*). It eases in slowly:
## barely there for the first few days after DREAD_START_DAY, then builds faster.
func dread() -> float:
	var t := clampf(float(day - Balance.DREAD_START_DAY) / (Balance.DREAD_FULL_DAY - Balance.DREAD_START_DAY), 0.0, 1.0)
	return t * t


func present_residents() -> Array:
	return residents.filter(func(r): return r.is_present())

## D: visitors are more likely to be infected the longer the outbreak goes on.
## Visitors get sicker every day: slowly until INFECT_RAMP_DAY, then faster.
func visitor_infect_chance() -> float:
	if day >= Balance.WAVE_DAY:
		return Balance.INFECT_CHANCE_CAP              # After the wave, nearly everyone out there has it
	var early := mini(day - 1, Balance.INFECT_RAMP_DAY - 1)
	var late := maxi(day - Balance.INFECT_RAMP_DAY, 0)
	var chance := Balance.VISITOR_INFECT_CHANCE + early * Balance.VISITOR_INFECT_CHANCE_PER_DAY + late * Balance.VISITOR_INFECT_CHANCE_PER_DAY_LATE
	return minf(chance, Balance.INFECT_CHANCE_CAP)

## C: only GARDEN_PLOTS gardeners produce; any extra gardeners make nothing.
func productive_gardeners() -> int:
	var gardeners := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER).size()
	return mini(gardeners, Pressures.plot_count())   # Blighted plots grow nothing

## Tasks this resident can be given right now. Lab and Synthesize only appear once
## unlocked, and only one person at a time can hold each.
func available_tasks(r: Resident) -> Array:
	if r.resting():                            # Collapsed last night: a day of rest
		return [Resident.Task.IDLE]
	var tasks := [Resident.Task.IDLE, Resident.Task.GUARD, Resident.Task.GARDENER, Resident.Task.FORAGER]
	if research < 100.0:                       # Research is done once the lab unlocks
		tasks.append(Resident.Task.RESEARCHER)
	
	# Building: one bed builder and one plot builder at most, and only with the materials
	# left over after the other build job (so the same 5 materials can't be promised twice)
	if _materials_free_for(r) >= Balance.BED_COST and max_residents < Balance.MAX_BEDS \
			and not _someone_else_on(Resident.Task.BUILDER, r):
		tasks.append(Resident.Task.BUILDER)
	if _materials_free_for(r) >= Balance.PLOT_COST and Pressures.total_plots() < Balance.MAX_PLOTS \
			and not _someone_else_on(Resident.Task.PLOT_BUILDER, r):
		tasks.append(Resident.Task.PLOT_BUILDER)
		
	if research >= 100.0 and not has_chemicals and not _someone_else_on(Resident.Task.LAB, r):
		tasks.append(Resident.Task.LAB)
	if has_chemicals and not _someone_else_on(Resident.Task.SYNTHESIZER, r):
		tasks.append(Resident.Task.SYNTHESIZER)
	return tasks

## Materials not already promised to someone else's build job tonight.
func _materials_free_for(r: Resident) -> int:
	var free := materials
	if _someone_else_on(Resident.Task.BUILDER, r): free -= Balance.BED_COST
	if _someone_else_on(Resident.Task.PLOT_BUILDER, r): free -= Balance.PLOT_COST
	return free

func _someone_else_on(task: Resident.Task, r: Resident) -> bool:
	return residents.any(func(o): return o != r and o.task == task)

func has_guard() -> bool:
	return residents.any(func(r): return r.is_present() and r.task == Resident.Task.GUARD)

## Guaranteed food tomorrow morning: gardens minus mouths. Ignores foragers and events.
func projected_meals() -> int:
	var leaving := residents.filter(func(r): return r.is_present() and _is_trip(r.task)).size()
	var mouths := present_residents().size() - leaving + 1
	return meals + _garden_total(Balance.GARDEN_YIELD) - mouths * Balance.MEALS_PER_PERSON

## What the productive gardeners grow tonight, each by their own job score.
func _garden_total(base: int) -> int:
	var working := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER)
	var plots := Pressures.open_plots()               # Healthy plots, best soil first
	var total := 0
	for i in mini(working.size(), plots.size()):
		var grown := Social.garden_yield(working[i], base) + (Balance.GREEN_THUMB_BONUS if working[i].garden_skill else 0)
		total += roundi(grown * Pressures.plot_mult(plots[i], day) * (Balance.WAVE_GARDEN_MULT if day >= Balance.WAVE_DAY else 1.0))
	return total


# ================================================================
# The night

func _resolve_night() -> void:
	events.clear()
	
	# 0. Foragers and the lab-goer set off now (they don't eat at home tonight)
	for r in residents:
		if r.is_present() and _is_trip(r.task):
			r.depart()
			
	# 1. Random event (may modify the steps below)
	if _opening_night:
		_garden_yield_override = -1
	else:
		_roll_event()
	
	# 1a. The outbreak wave: warnings, then the air itself is sick
	_wave_night()

	# 1b. Personalities (prototype): traits and stress turn into events. These come
	#     before the work, so a rivalry, a collapse or a refusal is reported (and counts)
	#     before the harvest numbers.
	if not _opening_night:
		Social.night_events()
	
	# 1c. Pressures (prototype): the blight may strike a plot
	if not _opening_night:
		Pressures.before_harvest(day)
	
	# 1d. Mold: stored food beyond SPOIL_FREE partly rots, so stockpiles can't grow forever
	#     (not in winter: the cold keeps it)
	var rotted := 0 if Pressures.is_winter(day) else ceili(maxi(meals - Balance.SPOIL_FREE, 0) * Balance.SPOIL_RATE)
	if rotted > 0:
		meals -= rotted
		_event("food_rotted", {"amount": rotted, "left": meals})
	
	# 2. Gardens, as one combined event. Only GARDEN_PLOTS gardeners produce (C).
	var yield_per := _garden_yield_override if _garden_yield_override >= 0 else Balance.GARDEN_YIELD
	var gardeners := productive_gardeners()
	if gardeners > 0:
		var grown := _garden_total(yield_per)       # Each gardener's job score changes their yield
		if _poor_harvest:
			# name: a gardener to blame (some lines use it); total: what the whole garden made tonight
			var tending := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER)
			_event("poor_harvest", {"amount": Balance.POOR_HARVEST_YIELD, "total": grown, "name": tending.pick_random().name})
		meals += grown
		# name: one of tonight's gardeners (the only one, if gardeners == 1)
		var working := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER)
		_event("garden", {"gardeners": gardeners, "amount": grown, "name": working.pick_random().name})
	# 2a. Worked plots wear out, resting ones recover (prototype)
	var worked_names := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.GARDENER)
	Pressures.after_harvest(Pressures.open_plots().slice(0, gardeners), worked_names[0].name if not worked_names.is_empty() else "")
		
	# 2b. Research: each researcher adds a hidden random amount. A line per researcher, then how it feels.
	var researchers := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.RESEARCHER)
	if not researchers.is_empty():
		var was_done := research >= 100.0
		for r in researchers:
			var gain := randf_range(Balance.RESEARCH_MIN, Balance.RESEARCH_MAX) + Social.job_score(r) * PersonalityData.RESEARCH_PER_POINT
			research = minf(research + maxf(gain, 1.0), 100.0)
			_event("researched", {"name": r.name})
		var cue := _research_cue(was_done)
		if cue != "":                                # Under 25% there's nothing to say yet
			_event(cue)
		if research >= 100.0:
			for r in researchers:                    # Nothing left to research: they go idle
				r.task = Resident.Task.IDLE
	
	# 2c. Builders: spend materials to build beds
	var builders := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.BUILDER)
	if not builders.is_empty():
		var b = builders[0]
		if materials >= Balance.BED_COST and max_residents < Balance.MAX_BEDS:
			materials -= Balance.BED_COST
			if Social.job_score(b) >= PersonalityData.BUILD_REFUND_SCORE:
				materials += 1                        # A skilled builder wastes less
			max_residents += 1
			_event("bed_built", {"name": b.name})
			b.task = Resident.Task.IDLE # Kick them back to idle so they don't drain materials infinitely
	
	# 2d. Plot builders: spend materials on a new garden plot (fresh soil)
	var plotters := residents.filter(func(r): return r.is_present() and r.task == Resident.Task.PLOT_BUILDER)
	if not plotters.is_empty():
		var p: Resident = plotters[0]
		if materials >= Balance.PLOT_COST and Pressures.total_plots() < Balance.MAX_PLOTS:
			materials -= Balance.PLOT_COST
			if Social.job_score(p) >= PersonalityData.BUILD_REFUND_SCORE:
				materials += 1                        # A skilled builder wastes less
			Pressures.add_plot()
			_event("plot_built", {"name": p.name, "plots": Pressures.total_plots()})
		p.task = Resident.Task.IDLE
	
	# 3. Travellers coming home. is_dead here reflects earlier nights, since the disease ticks below.
	#    B: even healthy travellers can die on the road.
	for r in residents.duplicate():
		if r.is_away and r.tick_forage():
			var is_lab: bool = r.task == Resident.Task.LAB
			var death_chance := Balance.LAB_DEATH_CHANCE if is_lab else Balance.FORAGE_DEATH_CHANCE
			if r.is_dead or randf() < death_chance:
				residents.erase(r)
				_event("lab_lost" if is_lab else "forager_lost", {"name": r.name})
			elif is_lab:
				has_chemicals = true
				r.return_home()
				_event("lab_returned", {"name": r.name})
			else:
				# Food and materials are found separately, so foraging always pays in food
				var new_meals := maxi(1, randi_range(Balance.FORAGE_MIN, Balance.FORAGE_MAX) + floori(Social.job_score(r, "forage") * PersonalityData.FORAGE_PER_POINT))
				var new_materials := randi_range(Balance.FORAGE_MATERIALS_MIN, Balance.FORAGE_MATERIALS_MAX)
				meals += new_meals
				materials += new_materials
				r.return_home()
				var haul := {"name": r.name, "amount": new_meals, "materials": new_materials, "food": meals}
				if randf() < Balance.FORAGER_HURT_CHANCE:     # About 1 trip in 5: hurt, a few days off
					r.rest_until = day + Balance.HURT_DAYS
					r.hurt = true
					haul["days"] = Balance.HURT_DAYS
					_event("forager_hurt", haul)          # Its own lines: back hurt, with the haul
				else:
					_event("forager_returned", haul)

	# (3b. Personalities moved up to 1b, before the work)
	_opening_night = false
	
	# 4. Eating. The player eats first. If what's left can't feed every resident,
	#    pause here: the night report asks the player who goes without, then calls
	#    resolve_ration(), which finishes the night. With nothing left at all, nobody
	#    eats (no choice to make). Running out of food never ends the run by itself:
	#    residents starve only after HUNGER_DEATH hungry nights in a row.
	var mouths := present_residents().size()
	var can_feed := maxi(meals - Balance.MEALS_PER_PERSON, 0) / Balance.MEALS_PER_PERSON
	if can_feed < mouths:
		if can_feed == 0:
			if mouths > 0: _event("no_food")
			_finish_night(present_residents())
			return
		ration_short = mouths - can_feed
		awaiting_ration = true
		_event("ration_needed", {"count": ration_short})
		return
	
	_finish_night([])


## Called by the night report once the player has picked exactly ration_short
## residents to go without food. They starve; then the rest of the night plays out.
func resolve_ration(unfed: Array) -> void:
	if not awaiting_ration: return
	awaiting_ration = false
	ration_short = 0
	_finish_night(unfed)

func _finish_night(unfed: Array) -> void:
	# 4. Eating (continued): someone may give their meal to a person picked to go without
	#    (prototype), then everyone fed eats, plus the player
	unfed = Social.share_meals(unfed)
	var fed := present_residents().filter(func(r): return not r in unfed).size()
	var eaten := mini((fed + 1) * Balance.MEALS_PER_PERSON, meals)   # The player goes without too if there's nothing
	meals -= eaten
	if eaten > 0:
		_event("eaten", {"amount": eaten, "left": meals})
	
	# 4b. Hunger (prototype): going without adds hunger and stress; only someone
	#     who goes HUNGER_DEATH nights in a row starves. A sick one spreads it.
	for r in Social.feed(unfed):
		if not r in residents: continue
		Social.note_death(r)
		r.is_dead = true
		residents.erase(r)
		_event("starved", {"name": r.name})
		if r.is_infected:                             # A sick body infects one more person
			var victim := _random_healthy()
			if victim != null:
				victim.infect()
				_event("infected", {"name": victim.name, "from": r.name})

	# 5. Disease. Collect deaths first, then infect, so nobody infected tonight also ticks tonight.
	var died_on_farm: Array[Resident] = []
	for r in residents.duplicate():
		if r.tick_disease() and not r.is_away:   # Deaths while away stay hidden until due back
			residents.erase(r)
			died_on_farm.append(r)
			Social.note_death(r)
			_event("died", {"name": r.name})
			
	for dead in died_on_farm:                         # Each death infects one more person
		var victim := _random_healthy()
		if victim != null:
			victim.infect()
			_event("infected", {"name": victim.name, "from": dead.name})
			
	# 5b. Personalities: grief, relationships, stress, trust
	Social.after_night(unfed)
	
	# 6. Time on farm
	for r in residents:
		if r.is_present():
			r.days_on_farm += 1
			
	# 6b. Synthesis: the same person, SYNTH_NIGHTS nights in a row, surviving each night.
	#     Anyone who died tonight is already gone, so their night doesn't count.
	var synth: Resident = null
	for r in residents:
		if r.is_present() and r.task == Resident.Task.SYNTHESIZER:
			synth = r
			break
			
	if has_chemicals and synth != null:
		if synth != _synth_resident:
			if synth_nights > 0: _event("synthesis_interrupted")
			synth_nights = 0
			_synth_resident = synth
		synth_nights += 1
		_event("synthesizing", {"name": synth.name, "nights": synth_nights, "total": Balance.SYNTH_NIGHTS})
		if synth_nights >= Balance.SYNTH_NIGHTS:
			is_won = true
			_event("cure_done", {"name": synth.name})
			residents_changed.emit()
			return
	else:
		if synth_nights > 0: _event("synthesis_interrupted")
		synth_nights = 0
		_synth_resident = null
		
	residents_changed.emit()

	# 7. Lose check: the run only ends when you're the last one left.
	#    game_over is emitted after the report plays (see end_stage).
	if residents.is_empty():   # Includes foragers who are away, since they may come home
		_lose("lost_alone", "You are the last one standing.")
		return

	Pressures.winter_events(day)                       # Prototype: winter warnings
	var guarded := has_guard() and (day == 1 or not Social.guard_dozed())   # The scripted opening night's guard stays awake
	_resolve_raid(guarded)
	if residents.is_empty():   # The raid may have taken the last one
		_lose("lost_alone", "You are the last one standing.")
		return
	_visitors_tomorrow = _roll_visitors(day + 1)
	
	# 8. Farm full: no one can be let in, so tomorrow's door is skipped (and no one slips in)
	if is_farm_full():
		_skip_admission = true
		if not has_guard(): _event("no_guard")
		_event("farm_full")
	
	# 8b. Nobody on the road: no one at the door tomorrow, and no one to slip in tonight
	elif _visitors_tomorrow == 0:
		_skip_admission = true
		if not guarded: _event("no_guard")
		_event("quiet_road")
		
	# 9. No guard: tomorrow's visitors may slip in overnight (then tomorrow's admission is skipped)
	elif not guarded:
		if randf() < Balance.NO_GUARD_ENTRY_CHANCE:
			_forced_entry(_visitors_tomorrow)
		else:
			_event("no_guard")
			_event("nobody_came")


## How many people come to the door on this day. Someone always comes on the first
## few days; after that the road empties out: fewer days with anyone at all, and
## from LATE_VISITORS_DAY only one at a time.
func _roll_visitors(for_day: int) -> int:
	if for_day > Balance.SURE_VISIT_DAYS:
		var t := clampf(float(for_day - Balance.SURE_VISIT_DAYS) / float(Balance.VISIT_FALLOFF_DAY - Balance.SURE_VISIT_DAYS), 0.0, 1.0)
		if randf() >= lerpf(Balance.VISIT_CHANCE_START, Balance.VISIT_CHANCE_END, t):
			return 0
	var most := Balance.VISITORS_MAX if for_day < Balance.LATE_VISITORS_DAY else Balance.VISITORS_MAX_LATE
	return randi_range(Balance.VISITORS_MIN, most)


# ================================================================
# Helpers

func _random_healthy() -> Resident:
	var healthy := residents.filter(func(r): return r.is_present() and not r.is_infected)
	return null if healthy.is_empty() else healthy.pick_random()

func _is_trip(task: Resident.Task) -> bool:
	return task == Resident.Task.FORAGER or task == Resident.Task.LAB

## Which progress message plays after tonight's research.
func _research_cue(was_done: bool) -> String:
	if research >= 100.0: return "research_ready" if was_done else "research_breakthrough"
	if research >= 75.0: return "research_75"
	if research >= 50.0: return "research_50"
	if research >= 25.0: return "research_25"
	return ""

func _roll_event() -> void:
	_garden_yield_override = -1
	_poor_harvest = false
	if randf() >= Balance.EVENT_CHANCE: return
	
	# Phase 7: replace with a weighted pick from an event list.
	var any_gardener := residents.any(func(r): return r.is_present() and r.task == Resident.Task.GARDENER)
	if any_gardener:
		_garden_yield_override = Balance.POOR_HARVEST_YIELD
		_poor_harvest = true                # Reported at the harvest, right before its numbers

## The outbreak wave (Balance.WAVE_*): it's coming, it's here, and after it anyone can catch it.
func _wave_night() -> void:
	if day in Balance.WAVE_WARN_DAYS:
		_event("wave_warning", {"days": Balance.WAVE_DAY - day})
	elif day == Balance.WAVE_DAY - 1:
		_event("wave_tomorrow")
	elif day == Balance.WAVE_DAY:
		_event("wave_arrived")
	if day >= Balance.WAVE_DAY and randf() < Balance.WAVE_AIR_INFECT_CHANCE:
		var victim := _random_healthy()
		if victim != null:
			var known := victim.known_status
			victim.infect()                   # Nobody sees it happen:
			victim.known_status = known       # their file still says what it said before

func _forced_entry(count: int) -> void:
	_skip_admission = true
	_event("no_guard")
	for i in count:
		if is_farm_full(): break
		var r := _make_person(maxf(Balance.NO_GUARD_INFECT_CHANCE, visitor_infect_chance()))
		residents.append(r)
		_event("slipped_in", {"name": r.name})
	residents_changed.emit()

func _lose(event_type: String, reason: String) -> void:
	is_over = true
	lose_reason = reason
	_event(event_type)


# ================================================================
# Internals

## Resident.random() with a name nobody has had yet this run. Once every name
## has been used, it falls back to one nobody currently here has.
func _make_person(infect_chance: float) -> Resident:
	var r := Resident.random(infect_chance)
	var here := (residents + visitors).map(func(p): return p.name)
	var fresh := Resident.NAMES.filter(func(n): return n not in _used_names and n not in here)
	if fresh.is_empty():
		fresh = Resident.NAMES.filter(func(n): return n not in here)
	if not fresh.is_empty():
		r.name = fresh.pick_random()
	_used_names.append(r.name)
	people_by_name[r.name] = r
	return r

## Greeting sets (v<n> in visitors.dialogue) don't repeat until every one has been heard.
## The visitor leads with whichever of their attributes still has an unheard set; if
## neither does, they lead with a random attribute that does and keep their first one
## as their second (so the personality mix stays random). Once every set has been
## heard, a new cycle starts.
func _pick_greeting(v: Resident) -> void:
	var open := PersonalityData.ATTRIBUTES.keys().filter(func(a): return _unheard_sets(a).size() > 0)
	if open.is_empty():
		_used_greetings.clear()
		open = PersonalityData.ATTRIBUTES.keys()
	if v.attributes[0] in open:
		pass
	elif v.attributes[1] in open:
		v.attributes = [v.attributes[1], v.attributes[0]]
	else:
		var lead: String = open.pick_random()
		v.attributes = [lead, v.attributes[0]]
	v.dialogue_id = _unheard_sets(v.attributes[0]).pick_random()
	_used_greetings.append(v.dialogue_id)

func _unheard_sets(attribute: String) -> Array:
	var sets: Array = DialogueGreetings.SETS.get(attribute, [])
	return sets.filter(func(g): return not g in _used_greetings)

## Adds a line under today's day in the log.
func log_line(text: String) -> void:
	if event_log.is_empty() or event_log[-1].day != day:
		event_log.append({"day": day, "lines": []})
	event_log[-1].lines.append(text)

func _log_test(r: Resident) -> void:
	if r.refused_today():
		log_line("%s refused to be tested." % r.name)
	else:
		log_line("You tested %s: %s." % [r.name, r.status_text().to_lower()])

func _event(type: String, data := {}) -> void:
	data["type"] = type
	events.append(data)
	print("[Day %d] %s" % [day, data])   # Lets you play the loop from the Output panel
