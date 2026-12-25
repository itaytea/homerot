extends Node
## Autoload "Social": the personality simulation (prototype).
## Holds farm trust and every pair's relationship, scores people at jobs, and each
## night turns traits + stress into events. GameState calls in at fixed points:
##   reset() · on_admit() · on_exile() · night_events() (before eating)
##   feed() (who went hungry) · note_death() · after_night() (stress, relationships, trust)
## Numbers live in PersonalityData. F1 shows a debug panel with everything hidden.


## Jobs that people do together (their chemistry matters). Guard and Forage are solo.
const SHARED_TASKS := [Resident.Task.GARDENER, Resident.Task.RESEARCHER, Resident.Task.BUILDER, Resident.Task.PLOT_BUILDER]
const TASK_JOB := {
	Resident.Task.GUARD: "guard", Resident.Task.GARDENER: "garden", Resident.Task.FORAGER: "forage",
	Resident.Task.RESEARCHER: "research", Resident.Task.BUILDER: "build", Resident.Task.PLOT_BUILDER: "build",
}

var trust := PersonalityData.TRUST_START
var _rel := {}                  # "idA|idB" (smaller id first) -> -10..10
var _admitted_today := 0
var _exiled_today: Array = []   # Residents exiled since the last night
var _deaths_tonight: Array = []
var _rumour_news := ""          # The worst news a Gossip spread today ("Ronan going hungry")...
var _rumour_by: Resident = null # ...who spread it...
var _rumour_size := 0.0         # ...and how much trust it cost (one rumour line a night: the worst)
var _bonded_tonight := {}       # Pairs who already had their late-night talk tonight
var _fought_tonight := {}       # Residents (by id) who were already in a fight tonight
var ultimatum := {}             # {target, by, day}: these people want target exiled by that night, or they leave
var _soured_tonight := {}       # Pairs (by _key) whose relationship took a hit tonight: no late-night talk for them
var _quiet_nights := 0          # Pacing: quiet nights in a row (see PersonalityData.QUIET_NIGHT)
var _last_notable := 0          # Pacing: how many notable events last night had
var _exposed := {}              # Residents (by id) caught with a food stash: nobody needs to tell on them anymore
## Report lines that come every night and don't count towards a night being "eventful"
const ROUTINE_EVENTS := ["garden", "eaten", "researched", "research_0", "research_25", "research_50",
	"research_75", "research_ready", "synthesizing", "nobody_came", "quiet_road"]

var _debug: Label
var _debug_layer := CanvasLayer.new()


func _ready() -> void:
	_build_debug_panel()


func reset() -> void:
	trust = PersonalityData.TRUST_START
	_rel.clear()
	_admitted_today = 0
	_exiled_today.clear()
	_deaths_tonight.clear()
	_clear_rumour()
	ultimatum = {}
	_quiet_nights = 0
	_last_notable = 0
	_exposed.clear()


# ================================================================ Hooks from GameState

func on_admit(_r: Resident) -> void:
	_admitted_today += 1


func on_exile(r: Resident) -> void:
	_exiled_today.append(r)
	# The ones who demanded this exile (an ultimatum) got what they wanted: they don't gossip about it
	var involved: Array = [r]
	if not ultimatum.is_empty() and ultimatum.target == r:
		involved += ultimatum.by
	_trust_hit(PersonalityData.TRUST_EXILE, "you exiling %s" % r.name, involved)
	for o in _present():
		if o == r or is_friend(o, r): continue      # Friends grieve tonight instead (+3, see _grieve)
		o.stress = minf(o.stress + 0.5, 10.0)


func note_death(r: Resident) -> void:
	_deaths_tonight.append(r)


## Before eating: personalities act. Returns nothing; events go into GameState.events.
func night_events() -> void:
	_bonded_tonight.clear()
	_fought_tonight.clear()
	_soured_tonight.clear()
	_check_ultimatum()
	# Grief over people exiled during the day
	for gone in _exiled_today:
		_grieve(gone, "exiled")
	
	var candidates := []        # [{p, apply}]
	var people := _present()
	for r: Resident in people:
		var t := r.traits()
		# Selfish: steals when hungry or stressed
		if t.has("Selfish") and GameState.meals > 0:
			_add(candidates, 0.05 + 0.04 * r.stress + 0.25 * r.hunger, _theft.bind(r))
		# Hoarder: quietly hides a meal most nights; sometimes the stash is found
		if r.has_attribute("Hoarder"):
			if r.hoard >= 3: _add(candidates, 0.3, _stash_found.bind(r))
			elif GameState.meals > 1 and randf() < 0.35:
				GameState.meals -= 1
				r.hoard += 1
		# Volatile: fights once stressed, more readily with an enemy around
		if t.has("Volatile") and r.stress >= 6.0:
			var enemy := _an_enemy(r)
			_add(candidates, PersonalityData.FIGHT_CHANCE_PER_STRESS * (r.stress - 5.0) * (1.5 if enemy else 1.0), _fight.bind(r, enemy))
		# Anyone: voices a suspicion that someone is sick (likelier if someone really is)
		var sick_home := _present().any(func(o): return o != r and o.is_infected)
		var watchful := t.has("Skeptic") or r.has_attribute("Paranoid")
		var p_suspect := PersonalityData.SUSPECT_BASE + (PersonalityData.SUSPECT_SICK_BONUS if sick_home else 0.0)
		_add(candidates, p_suspect * (PersonalityData.SUSPECT_WATCHFUL_MULT if watchful else 1.0), _suspect_sick.bind(r))
		# Gossip: talks about people whatever their mood (a claim about someone's character)
		if r.has_attribute("Gossip"):
			_add(candidates, PersonalityData.GOSSIP_CLAIM_CHANCE, _accusation.bind(r))
		# Skeptic: makes a claim about someone's character
		if t.has("Skeptic") and r.stress >= 5.0:
			_add(candidates, PersonalityData.ACCUSE_CHANCE_PER_STRESS * (r.stress - 4.0), _accusation.bind(r))
		# Ideologue: splits the farm
		if r.has_attribute("Ideologue") and r.stress >= 7.0 and _friends(r).size() >= 2:
			_add(candidates, 0.3, _faction.bind(r))
		var mates := coworkers(r)
		# Intelligent: lectures coworkers
		if t.has("Intelligent") and not mates.is_empty():
			_add(candidates, 0.2, _lecture.bind(r, mates.pick_random()))
		# Nerd: a bonus discovery when researching alone
		if r.has_attribute("Nerd") and r.task == Resident.Task.RESEARCHER and mates.is_empty() and GameState.research < 100.0:
			_add(candidates, 0.25, _breakthrough.bind(r))
		# Driven: rivalry with another Driven coworker (once per pair), or collapse
		if t.has("Driven"):
			for o in mates:
				if o.has_trait("Driven") and r.id < o.id:
					_add(candidates, 0.4, _rivalry.bind(r, o))
			if r.stress >= 8.0 and r.task != Resident.Task.IDLE:
				_add(candidates, 0.35, _collapse.bind(r))
		# Withdrawn: leaves in the night
		if t.has("Withdrawn") and r.stress >= 8.0:
			_add(candidates, 0.25, _slip_away.bind(r))
		# Social: comforts someone stressed (a friend first, anyone they don't clash with otherwise)
		if t.has("Social"):
			var low := _present().filter(func(o): return o != r and o.stress >= 6.0 and not is_enemy(r, o) and chemistry(r, o) >= 0)
			low.sort_custom(func(a, b): return rel(r, a) > rel(r, b))
			if not low.is_empty():
				_add(candidates, 0.5 if is_friend(r, low[0]) else 0.3, _comfort.bind(r, low[0]))
		# Dread: late in a run, someone says the world is closing in on them
		var dread := GameState.dread()
		if dread > 0.0:
			_add(candidates, PersonalityData.CLOSING_IN_CHANCE * dread * (1.0 + r.stress / 5.0), _closing_in.bind(r))
		# A late night talking with whoever they get on with best (not friends yet)
		var match_ := _best_match(r)
		if match_ != null:
			_add(candidates, (0.06 + 0.04 * chemistry(r, match_)) * (1.5 if t.has("Social") else 1.0), _bonded.bind(r, match_))
		# A good guard keeps a sharp watch
		if r.task == Resident.Task.GUARD and job_score(r) >= 2:
			_add(candidates, 0.2, _night_watch.bind(r))
		# Low trust: people refuse to work
		if trust < PersonalityData.TRUST_DISSENT and r.task != Resident.Task.IDLE:
			_add(candidates, 0.25, _refuse_work.bind(r))
	
	# Pacing: roll each, then keep tonight's share. After a quiet night something always
	# happens; after a busy one, at most one thing. Each kind of event at most once a night.
	var budget := PersonalityData.EVENTS_PER_NIGHT + (1 if randf() < PersonalityData.EXTRA_EVENT_CHANCE else 0)
	var at_least := 0
	if _quiet_nights > 0:
		budget = maxi(budget, 2)
		at_least = 1
	if _last_notable >= PersonalityData.BUSY_NIGHT:
		budget = 1
	budget = mini(budget, PersonalityData.MAX_SOCIAL_EVENTS)
	var rolled := candidates.filter(func(c): return randf() < c.p)
	var picked := _weighted_pick(rolled, budget)
	if picked.size() < at_least:
		var rest := candidates.filter(func(c): return not c in picked and not _same_kind(c, picked))
		picked += _weighted_pick(rest, at_least - picked.size())
	# A stash found tonight comes first, so nobody tells on that person later tonight; kind
	# moments (a late talk, comfort) come last, so a fight or a falling out tonight can stop them
	picked.sort_custom(func(a, b): return _event_order(a) < _event_order(b))
	for c in picked:
		c.apply.call()

const _FIRST := ["_stash_found"]
const _LAST := ["_bonded", "_comfort"]
func _event_order(c: Dictionary) -> int:
	var m: String = c.apply.get_method()
	return 0 if m in _FIRST else (2 if m in _LAST else 1)

## Pick up to n candidates, likelier ones more often, never two of the same kind.
func _weighted_pick(pool: Array, n: int) -> Array:
	var left := pool.duplicate()
	var out := []
	while out.size() < n and not left.is_empty():
		var total := 0.0
		for c in left: total += c.p
		var roll := randf() * total
		var chosen: Dictionary = left[left.size() - 1]
		for c in left:
			roll -= c.p
			if roll <= 0.0:
				chosen = c
				break
		out.append(chosen)
		left = left.filter(func(c): return not _same_kind(c, [chosen]))
	return out

func _same_kind(c: Dictionary, others: Array) -> bool:
	return others.any(func(o): return o.apply.get_method() == c.apply.get_method())

## Pacing: remember whether tonight was quiet or busy.
func _track_pacing() -> void:
	_last_notable = GameState.events.filter(func(e): return not e.type in ROUTINE_EVENTS).size()
	_quiet_nights = _quiet_nights + 1 if _last_notable <= PersonalityData.QUIET_NIGHT else 0


## Eating: unfed people get hungrier (and stressed); fed people reset.
## Returns the residents who starved (GameState removes them).
func feed(unfed: Array) -> Array:
	var starved := []
	var hungry_names := []
	for r: Resident in _present():
		if r in unfed:
			if r.has_attribute("Survivalist") and randf() < 0.5:
				GameState._event("own_supplies", {"name": r.name})
				continue
			r.hunger += 1
			r.stress = minf(r.stress + PersonalityData.UNFED_STRESS + (1.0 if r.has_trait("Selfish") else 0.0), 10.0)
			if r.hunger >= PersonalityData.HUNGER_DEATH:
				starved.append(r)
			else:
				hungry_names.append(r.name)
		else:
			r.hunger = 0
	# On a night with no food at all, the report already said everyone went hungry
	var no_food := GameState.events.any(func(e): return e.type == "no_food")
	if not hungry_names.is_empty() and not no_food:
		GameState._event("went_hungry", {"names": ", ".join(hungry_names)})
	if unfed.size() > 0:
		var gone_without := hungry_names + starved.map(func(s): return s.name)
		_trust_hit(PersonalityData.TRUST_UNFED * unfed.size(), "%s going hungry" % _and_list(gone_without) if not gone_without.is_empty() else "", unfed)
	return starved


## End of the night: grief, relationships drift, stress settles, trust recovers.
func after_night(unfed: Array) -> void:
	for dead in _deaths_tonight:
		_grieve(dead, "died")
	_spread_rumour()
	_track_pacing()
	_maybe_ultimatum()
	var people := _present()
	
	# Relationships drift: a little for everyone under one roof, more between people
	# sharing a job (chemistry decides which way)
	for i in people.size():
		for j in range(i + 1, people.size()):
			var a: Resident = people[i]
			var b: Resident = people[j]
			var c := chemistry(a, b)
			var drift := c * PersonalityData.REL_HOME_STEP + PersonalityData.REL_HOME_FAMILIARITY
			if a.task == b.task and a.task in SHARED_TASKS:
				drift += c * PersonalityData.REL_STEP + PersonalityData.REL_FAMILIARITY
			change_rel(a, b, drift)
	# People out on the road together look after each other
	var away := GameState.residents.filter(func(r): return r.is_away and not r.is_dead)
	for i in away.size():
		for j in range(i + 1, away.size()):
			var a: Resident = away[i]
			var b: Resident = away[j]
			if a.task == b.task and a.forage_days_left == b.forage_days_left:
				change_rel(a, b, PersonalityData.REL_ROAD, false)
	
	# Stress
	Pressures.track_jobs(people)
	_learn_gardening(people)
	for r: Resident in people:
		var up := Pressures.fatigue_stress(r)          # Same job night after night (prototype)
		var down := PersonalityData.STRESS_RECOVERY
		var mates := coworkers(r)
		for o in mates:
			if is_enemy(r, o): up += 1.0
			if is_friend(r, o): down += 0.5
		up += _deaths_tonight.size() * 1.0
		if r.has_trait("Driven") and r.task == Resident.Task.IDLE: up += 1.0
		if r.has_trait("Withdrawn") and not mates.is_empty(): up += 1.0
		if r.has_attribute("Lone wolf") and not mates.is_empty(): up += 1.0
		if r.has_trait("Social") and _friends(r).is_empty(): up += 0.5
		if r.has_trait("Intelligent") and r.task in [Resident.Task.GARDENER, Resident.Task.BUILDER, Resident.Task.PLOT_BUILDER, Resident.Task.GUARD]: up += 0.5
		if r.has_trait("Skeptic") and _admitted_today > 0: up += 0.5
		if r.has_attribute("Team player") and r.task != Resident.Task.IDLE and mates.is_empty(): up += 0.5
		if trust < PersonalityData.TRUST_LOW: up += 0.5
		if r.has_trait("Volatile"): up *= PersonalityData.VOLATILE_STRESS_MULT
		r.stress = clampf(r.stress - down + up, 0.0, 10.0)
	
	if unfed.is_empty() and _exiled_today.is_empty():
		trust = minf(trust + PersonalityData.TRUST_FAIR_NIGHT, 100.0)
	_admitted_today = 0
	_exiled_today.clear()
	_deaths_tonight.clear()


# ================================================================ Relationships and jobs

func _key(a: Resident, b: Resident) -> String:
	return "%d|%d" % [mini(a.id, b.id), maxi(a.id, b.id)]

func rel(a: Resident, b: Resident) -> float:
	return _rel.get(_key(a, b), 0.0)

func is_friend(a: Resident, b: Resident) -> bool:
	return rel(a, b) >= PersonalityData.FRIEND_AT

func is_enemy(a: Resident, b: Resident) -> bool:
	return rel(a, b) <= PersonalityData.ENEMY_AT

## Change a relationship; crossing a threshold makes a friendship or a falling out.
func change_rel(a: Resident, b: Resident, amount: float, announce := true) -> void:
	var before := rel(a, b)
	var after := clampf(before + amount, -10.0, 10.0)
	if amount < 0.0 and announce:
		_soured_tonight[_key(a, b)] = true
	if a.has_attribute("Lone wolf") or b.has_attribute("Lone wolf"):
		after = minf(after, 0.0)                     # Lone wolves bond with nobody
	_rel[_key(a, b)] = after
	if not announce:
		return
	if before < PersonalityData.FRIEND_AT and after >= PersonalityData.FRIEND_AT:
		GameState._event("became_friends", {"a": a.name, "b": b.name})
	elif before > PersonalityData.ENEMY_AT and after <= PersonalityData.ENEMY_AT:
		GameState._event("became_enemies", {"a": a.name, "b": b.name})

## Sum of every trait pairing between two people (doubled traits count twice).
func chemistry(a: Resident, b: Resident) -> int:
	var total := 0
	var ta := a.traits()
	var tb := b.traits()
	for x in ta:
		for y in tb:
			total += PersonalityData.chemistry(x, y) * ta[x] * tb[y]
	return total

func coworkers(r: Resident) -> Array:
	if not r.task in SHARED_TASKS:
		return []
	return _present().filter(func(o): return o != r and o.task == r.task)

## How good this person is at a job (their current one by default), including who
## they share it with: good chemistry or friends +1, bad chemistry or enemies -1,
## two Driven push each other +1, a Team player in company +1.
func job_score(r: Resident, job := "") -> int:
	var current: bool = job == "" or job == TASK_JOB.get(r.task, "")
	if job == "":
		job = TASK_JOB.get(r.task, "")
	if job == "":
		return 0
	var score := 0
	var t := r.traits()
	for x in t:
		score += PersonalityData.JOB_SCORES[x][job] * t[x]
	if current:
		for o in coworkers(r):
			var c := chemistry(r, o)
			if c >= 2 or is_friend(r, o): score += 1
			if c <= -2 or is_enemy(r, o): score -= 1
			if t.has("Driven") and o.has_trait("Driven"): score += 1
			if r.has_attribute("Team player"): score += 1
	return score

## Meals this gardener grows tonight (base = normal or poor-harvest yield)
func garden_yield(r: Resident, base: int) -> int:
	return maxi(0, base + floori(job_score(r, "garden") * PersonalityData.GARDEN_PER_POINT))

## Did tonight's guard doze off? (Only guards with a negative score can.)
func guard_dozed() -> bool:
	var guards := _present().filter(func(r): return r.task == Resident.Task.GUARD)
	if guards.is_empty(): return false
	var best: Resident = guards[0]
	for g in guards:
		if job_score(g) > job_score(best): best = g
	var s := job_score(best)
	if s < 0 and randf() < -s * PersonalityData.GUARD_ASLEEP_PER_POINT:
		GameState._event("guard_asleep", {"name": best.name})
		return true
	return false


# ================================================================ Events

func _theft(r: Resident) -> void:
	r.thefts += 1
	var bold := r.thefts > PersonalityData.BOLD_THIEF_AFTER    # Never caught: they stop being careful
	var want := randi_range(PersonalityData.BOLD_THIEF_MIN, PersonalityData.BOLD_THIEF_MAX) if bold else randi_range(1, 2)
	var amount := mini(want, GameState.meals)
	if amount <= 0: return
	GameState.meals -= amount
	r.hunger = 0
	GameState._event("food_stolen_bold" if bold else "food_stolen", {"amount": amount})
	# Someone may name a culprit: Skeptics and Gossips notice, others sometimes do
	var witnesses := _present().filter(func(o): return o != r)
	if witnesses.is_empty(): return
	var namer: Resident = null
	for o in witnesses:
		if o.has_trait("Skeptic") or o.has_attribute("Gossip"):
			namer = o
			break
	if namer == null and randf() < 0.25:
		namer = witnesses.pick_random()
	if namer:
		var accused := r
		# Schemers frame someone; Charmers talk the blame onto someone else
		if r.has_attribute("Schemer") or (r.has_attribute("Charmer") and randf() < 0.7):
			var others := witnesses.filter(func(o): return o != namer)
			if not others.is_empty(): accused = others.pick_random()
		# Already caught with a stash: everyone knows, so nobody bothers telling you
		if not _exposed.has(accused.id):
			GameState._event("tattle_theft", {"accuser": namer.name, "accused": accused.name})
			change_rel(namer, accused, -2.0)
			accused.stress = minf(accused.stress + 1.0, 10.0)
			_maybe_defend(accused, namer)
	_trust_hit(-1.0, "the missing food", [r])

func _stash_found(r: Resident) -> void:
	GameState.meals += r.hoard
	GameState._event("stash_found", {"name": r.name, "amount": r.hoard})
	r.hoard = 0
	_exposed[r.id] = true
	_trust_hit(-8.0, "%s's hidden stash" % r.name, [r])
	for o in _present():
		if o != r: change_rel(o, r, -2.0)

## A fight. Nobody fights twice in one night (several things can start one).
func _fight(r: Resident, target: Resident) -> void:
	if not r.is_present() or _fought_tonight.has(r.id): return
	if target == null or not target.is_present() or _fought_tonight.has(target.id):
		var others := _present().filter(func(o): return o != r and not _fought_tonight.has(o.id))
		if others.is_empty(): return
		target = others.pick_random()
	_fought_tonight[r.id] = true
	_fought_tonight[target.id] = true
	r.stress = minf(r.stress + 2.0, 10.0)
	target.stress = minf(target.stress + 2.0, 10.0)
	change_rel(r, target, -4.0)
	_trust_hit(-2.0, "the fight between %s and %s" % [r.name, target.name], [r, target])
	if randf() >= PersonalityData.FIGHT_KILL_CHANCE:
		var pair := [r.name, target.name]
		pair.shuffle()
		GameState._event("fight", {"a": pair[0], "b": pair[1]})
		return
	target.is_dead = true
	GameState.residents.erase(target)
	note_death(target)
	GameState._event("fight_killed", {"name": target.name, "killer": r.name})
	if target.is_infected and not r.is_infected:
		r.infect()
		GameState._event("infected_by_fight", {"name": r.name, "from": target.name})

## A claim about someone's character ("only cares about themselves"). It names one of
## the target's real traits CLAIM_ACCURACY of the time, otherwise a trait they don't have.
## A hint for the player, never proof.
func _accusation(r: Resident) -> void:
	if not r.is_present(): return
	var target := _an_enemy(r)
	if target == null:
		var others := _present().filter(func(o): return o != r)
		if others.is_empty(): return
		target = others.pick_random()
	var accuracy := PersonalityData.CLAIM_ACCURACY
	if r.has_trait("Intelligent"): accuracy = PersonalityData.CLAIM_ACCURACY_INTELLIGENT
	if r.has_attribute("Paranoid"): accuracy = PersonalityData.CLAIM_ACCURACY_PARANOID
	var has: Array = target.traits().keys()
	var lacks: Array = PersonalityData.TRAITS.filter(func(t): return not t in has)
	var true_claim := randf() < accuracy or lacks.is_empty()
	var claimed: String = has.pick_random() if true_claim else lacks.pick_random()
	GameState._event("claim_" + claimed.to_lower(), {"name": r.name, "other": target.name, "true": true_claim})   # "true" is hidden, for testing
	target.stress = minf(target.stress + 2.0, 10.0)
	change_rel(r, target, -3.0)
	if not true_claim:
		_trust_hit(-2.0, "what %s said about %s" % [r.name, target.name], [r, target])   # Unfair, and people can tell (a Gossip who was talked about doesn't spread it)
	_maybe_defend(target, r)
	# Paranoid quirk: accusing someone Volatile ends in a brawl
	if r.has_attribute("Paranoid") and target.has_trait("Volatile"):
		_fight(target, r)

## Someone says another person looks sick. When someone at home really is infected,
## the suspicion lands on them SUSPECT_ACCURACY of the time; otherwise on someone healthy.
func _suspect_sick(r: Resident) -> void:
	if not r.is_present(): return
	var others := _present().filter(func(o): return o != r)
	if others.is_empty(): return
	var sick := others.filter(func(o): return o.is_infected)
	var healthy := others.filter(func(o): return not o.is_infected)
	var accuracy := PersonalityData.SUSPECT_ACCURACY
	if r.has_trait("Intelligent"): accuracy = PersonalityData.SUSPECT_ACCURACY_INTELLIGENT
	if r.has_attribute("Paranoid"): accuracy = PersonalityData.SUSPECT_ACCURACY_PARANOID
	var target: Resident
	if not sick.is_empty() and (healthy.is_empty() or randf() < accuracy):
		target = sick.pick_random()
	else:
		target = healthy.pick_random()
	GameState._event("suspect_sick", {"name": r.name, "other": target.name, "true": target.is_infected})   # "true" is hidden, for testing
	target.stress = minf(target.stress + 1.0, 10.0)
	change_rel(r, target, -1.0 if target.is_infected else -2.0)

func _faction(r: Resident) -> void:
	GameState._event("faction", {"name": r.name})
	_trust_hit(-10.0, "%s's faction" % r.name, [r])
	var friends := _friends(r)
	for o in _present():
		if o != r and not o in friends:
			o.stress = minf(o.stress + 1.0, 10.0)

func _lecture(r: Resident, other: Resident) -> void:
	GameState._event("lecture", {"name": r.name, "other": other.name})
	for o in coworkers(r):
		o.stress = minf(o.stress + 1.0, 10.0)
		change_rel(r, o, -1.0)

func _breakthrough(r: Resident) -> void:
	GameState.research = minf(GameState.research + 5.0, 99.9)
	GameState._event("nerd_breakthrough", {"name": r.name})

func _rivalry(a: Resident, b: Resident) -> void:
	GameState._event("rivalry", {"a": a.name, "b": b.name})
	a.stress = minf(a.stress + 1.0, 10.0)
	b.stress = minf(b.stress + 1.0, 10.0)

func _collapse(r: Resident) -> void:
	r.task = Resident.Task.IDLE
	r.rest_until = GameState.day + 1             # They spend tomorrow resting
	r.hurt = false
	r.stress = maxf(r.stress - 3.0, 0.0)
	GameState._event("collapse", {"name": r.name})

func _slip_away(r: Resident) -> void:
	if not r.is_present(): return
	var taken := 0
	if r.has_attribute("Lone wolf"):
		taken = mini(randi_range(1, 2), maxi(GameState.meals, 0))
		GameState.meals -= taken
	GameState.residents.erase(r)
	GameState._event("slipped_away", {"name": r.name, "amount": taken})
	_grieve(r, "slipped away")                      # Their friends take it hard

func _comfort(r: Resident, other: Resident) -> void:
	if not r.is_present() or not other.is_present(): return
	other.stress = maxf(other.stress - 2.0, 0.0)
	GameState._event("comfort", {"name": r.name, "other": other.name})
	change_rel(r, other, PersonalityData.REL_COMFORT)

## Rationing: after the player picks who goes without, someone who's eating may give
## their meal to one of them and go hungry instead. Returns the new list of who goes without.
## Givers: not Selfish, not hungry themselves, not the other's enemy. A friend is likeliest.
func _can_give(g: Resident, u: Resident, unfed: Array, gave: Array) -> bool:
	return not g in unfed and not g in gave and g.hunger == 0 and not g.has_trait("Selfish") and not is_enemy(g, u)

func share_meals(unfed: Array) -> Array:
	var result := unfed.duplicate()
	var gave := []
	for u: Resident in unfed:
		var givers := _present().filter(func(g): return _can_give(g, u, result, gave))
		givers.sort_custom(func(a, b): return rel(a, u) > rel(b, u))
		for g: Resident in givers:
			var p := PersonalityData.SHARE_FRIEND if is_friend(g, u) else (PersonalityData.SHARE_SOCIAL if g.has_trait("Social") else PersonalityData.SHARE_ANYONE)
			if randf() < p:
				result.erase(u)
				result.append(g)
				gave.append(g)
				u.stress = maxf(u.stress - 1.0, 0.0)
				GameState._event("shared_food", {"name": g.name, "other": u.name})
				change_rel(g, u, PersonalityData.REL_SHARED_FOOD)
				break
	return result

func _bonded(a: Resident, b: Resident) -> void:
	if not a.is_present() or not b.is_present() or is_friend(a, b): return
	if _key(a, b) in _bonded_tonight: return            # Both of them may have rolled it
	if is_enemy(a, b) or _key(a, b) in _soured_tonight: return   # Not with someone they just fell out with
	_bonded_tonight[_key(a, b)] = true
	a.stress = maxf(a.stress - 1.0, 0.0)
	b.stress = maxf(b.stress - 1.0, 0.0)
	var before := is_friend(a, b)
	change_rel(a, b, PersonalityData.REL_BONDED, false)
	# One line either way: a new friendship, or just a good night
	if not before and is_friend(a, b):
		GameState._event("became_friends", {"a": a.name, "b": b.name})
	else:
		GameState._event("bonded", {"a": a.name, "b": b.name})

## Someone accused: a friend (or a Social person who isn't on the accuser's side) may speak up.
func _maybe_defend(accused: Resident, accuser: Resident) -> void:
	for o in _present():
		if o == accused or o == accuser or is_enemy(o, accused): continue
		var p := 0.6 if is_friend(o, accused) else (0.25 if o.has_trait("Social") else 0.0)
		if randf() < p:
			GameState._event("defended", {"name": o.name, "other": accused.name})
			accused.stress = maxf(accused.stress - 1.0, 0.0)
			change_rel(o, accused, PersonalityData.REL_DEFENDED)
			change_rel(o, accuser, -1.0)
			return

func _night_watch(r: Resident) -> void:
	trust = minf(trust + 2.0, 100.0)
	GameState._event("night_watch", {"name": r.name})

func _refuse_work(r: Resident) -> void:
	r.task = Resident.Task.IDLE
	GameState._event("refused_work", {"name": r.name})

## Hopelessness: they say the world is closing in, and it weighs on everyone who hears it.
func _closing_in(r: Resident) -> void:
	GameState._event("closing_in", {"name": r.name})
	for o in _present():
		if o != r:
			o.stress = minf(o.stress + PersonalityData.CLOSING_IN_STRESS, 10.0)


func _grieve(gone: Resident, _how: String) -> void:
	for o in _present():
		if is_friend(o, gone):
			o.stress = minf(o.stress + 3.0, 10.0)
			if o.has_trait("Social"):
				GameState._event("grief", {"name": o.name, "other": gone.name})


# ================================================================ Helpers

func _present() -> Array:
	return GameState.present_residents()

func _friends(r: Resident) -> Array:
	return _present().filter(func(o): return o != r and is_friend(r, o))

## Whoever this person gets on with best, if it's a good match and they aren't friends yet.
func _best_match(r: Resident) -> Resident:
	var best: Resident = null
	var best_c := 1
	for o in _present():
		if o == r or is_friend(r, o) or is_enemy(r, o): continue
		var c := chemistry(r, o)
		if c > best_c:
			best = o
			best_c = c
	return best

func _an_enemy(r: Resident) -> Resident:
	for o in _present():
		if o != r and is_enemy(r, o):
			return o
	return null

func _add(list: Array, p: float, apply: Callable) -> void:
	list.append({"p": clampf(p, 0.0, 0.9), "apply": apply})

## Trust goes down. A Gossip on the farm (not one of the people involved) spreads the
## news, so the loss is GOSSIP_TRUST_MULT bigger. `news` finishes "everyone heard about ...".
## The worst news of the day becomes tonight's rumour line (see _spread_rumour).
func _trust_hit(amount: float, news := "", involved: Array = []) -> void:
	var gossip: Resident = null
	for o in _present():
		if o.has_attribute("Gossip") and not o in involved and not o in _exiled_today:
			gossip = o
			break
	if gossip:
		amount *= PersonalityData.GOSSIP_TRUST_MULT
		if news != "" and -amount > _rumour_size:
			_rumour_news = news
			_rumour_by = gossip
			_rumour_size = -amount
	trust = clampf(trust + amount, 0.0, 100.0)

## Tonight's rumour line: who spread what. Day-time news (an exile) waits for the night report.
func _spread_rumour() -> void:
	if _rumour_by != null and _rumour_by.is_present():
		# "Everyone heard" only works with a crowd: on a small farm, the rumour_few lines
		var kind := "rumour" if _present().size() >= PersonalityData.RUMOUR_CROWD else "rumour_few"
		GameState._event(kind, {"name": _rumour_by.name, "news": _rumour_news})
	_clear_rumour()

func _clear_rumour() -> void:
	_rumour_news = ""
	_rumour_by = null
	_rumour_size = 0.0

## "Ann", "Ann and Bo", "Ann, Bo and Cy"
## Someone with a knack for it (Driven or Social: a garden score of 1+) who gardens 3-5
## nights in a row gets good at it for good (GameState adds GREEN_THUMB_BONUS meals).
func _learn_gardening(people: Array) -> void:
	for r: Resident in people:
		if r.garden_skill or r.task != Resident.Task.GARDENER or trait_score(r, "garden") < 1:
			continue
		if Pressures.streak(r) >= Balance.GREEN_THUMB_NIGHTS + r.id % 3:
			r.garden_skill = true
			GameState._event("green_thumb", {"name": r.name})

## A job score from personality alone (no coworkers): what someone is naturally inclined to.
func trait_score(r: Resident, job: String) -> int:
	var score := 0
	var t := r.traits()
	for x in t:
		score += PersonalityData.JOB_SCORES[x][job] * t[x]
	return score


## Ultimatums: when trust is low, the people who can't stand someone demand you exile them
## by the next night, or they'll leave. One at a time. (Command shows it as a warning.)
func _maybe_ultimatum() -> void:
	if not ultimatum.is_empty() or trust >= PersonalityData.TRUST_LOW:
		return
	if randf() >= PersonalityData.ULTIMATUM_CHANCE:
		return
	var people := _present()
	var target: Resident = null
	var foes: Array = []
	for r: Resident in people:
		var e := people.filter(func(o): return o != r and is_enemy(o, r))
		if e.size() >= PersonalityData.ULTIMATUM_MIN_ENEMIES and e.size() > foes.size():
			target = r
			foes = e
	if target == null:
		return
	foes = foes.slice(0, 3)
	ultimatum = {"target": target, "by": foes, "day": GameState.day + 1}
	GameState._event("ultimatum", {"names": _and_list(foes.map(func(o): return o.name)), "target": target.name})

## The night it's due: if the target is still on the farm, the ones who asked leave.
func _check_ultimatum() -> void:
	if ultimatum.is_empty() or GameState.day < ultimatum.day:
		return
	var target: Resident = ultimatum.target
	var by: Array = ultimatum.by.filter(func(o): return o in GameState.residents and not o.is_dead)
	ultimatum = {}
	if by.is_empty():
		return
	var names := _and_list(by.map(func(o): return o.name))
	if target.is_dead or not target in GameState.residents:
		trust = minf(trust + PersonalityData.ULTIMATUM_TRUST_MET, 100.0)
		GameState._event("ultimatum_met", {"names": names, "target": target.name})
		return
	GameState._event("ultimatum_left", {"names": names, "target": target.name})
	for o: Resident in by:
		GameState.residents.erase(o)
		_grieve(o, "left")


static func _and_list(names: Array) -> String:
	if names.size() <= 1: return "".join(names)
	return ", ".join(names.slice(0, -1)) + " and " + str(names[-1])


# ================================================================ Debug panel (F1)

func _build_debug_panel() -> void:
	_debug_layer.layer = 50
	_debug_layer.visible = false
	add_child(_debug_layer)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.85)
	bg.size = Vector2(240, 135)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debug_layer.add_child(bg)
	_debug = Label.new()
	_debug.position = Vector2(3, 2)
	_debug.size = Vector2(234, 131)
	_debug.add_theme_font_size_override("font_size", 8)
	_debug.add_theme_constant_override("line_spacing", -2)
	_debug.add_theme_color_override("font_color", Color(0.92, 0.92, 0.85))
	_debug_layer.add_child(_debug)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		_debug_layer.visible = not _debug_layer.visible


func _process(_delta: float) -> void:
	if not _debug_layer.visible:
		return
	var lines := ["TRUST %d   %s    F1 closes" % [roundi(trust), Pressures.header_text(GameState.day)]]
	if Pressures.SOIL_WEAR or Pressures.BLIGHT:
		var plots := []
		for i in Pressures.soil.size():
			plots.append("plot %d %d%%%s" % [i + 1, roundi(Pressures.soil[i] * 100), " blight %d" % Pressures.blighted[i] if Pressures.blighted[i] > 0 else ""])
		lines.append("   " + "   ".join(plots))
	for r: Resident in GameState.residents:
		var job: String = TASK_JOB.get(r.task, "")
		var job_txt := "" if job == "" else "  %s %+d" % [job, job_score(r)]
		var away := " (away)" if r.is_away else ""
		lines.append("%s%s: %s  S%.1f H%d%s x%d%s" % [r.name, away, " / ".join(r.attributes), r.stress, r.hunger,
			job_txt, Pressures.streak(r), "  SICK" if r.is_infected else ""])
		var ties := []
		for o in GameState.residents:
			if o == r: continue
			if is_friend(r, o): ties.append("+" + o.name)
			elif is_enemy(r, o): ties.append("-" + o.name)
			elif r.id < o.id and absf(rel(r, o)) >= 2.0: ties.append("%s %+.0f" % [o.name, rel(r, o)])
		if not ties.is_empty():
			lines.append("   " + "  ".join(ties))
	if not GameState.visitors.is_empty():
		lines.append("At the door:")
		for v in GameState.visitors:
			lines.append("   %s: %s%s" % [v.name, " / ".join(v.attributes), "  SICK" if v.is_infected else ""])
	_debug.text = "\n".join(lines)
