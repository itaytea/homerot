extends Node
## Autoload "Rot": the run's strain, the signs people show at night, what residents notice,
## and what they tell you when you talk to them.
##
## Six signs. Each run, REAL_SYMPTOMS of them are real: the possessed show one real sign every
## night from Balance.SYMPTOM_ONSET. Three of the six also have an innocent cause, the job
## someone did today (JOB_SIGNS): scratching (garden), pouting (study), sunburn (first day
## back from foraging). The other three (insomnia, nonsense, irritability) only ever mean
## possession. So: a sign nobody's day explains is real; a job sign on someone who did that
## job may be innocent, or may be the run's real sign hiding behind it.
## The player never sees the list of six: they start knowing one real sign (the premonition
## names it), and study reveals the others one at a time (Balance.RESEARCH_REVEALS).
## Who notices: a roommate sees every sign; coworkers only see job signs (the other three
## happen at night). Everyone sees you. People remember what they've seen (Resident.memory)
## and their honesty bends what they say.

const SYMPTOMS := ["insomnia", "nonsense", "irritable", "itching", "pouting", "sunburn"]
const SYMPTOM_NAMES := {
	"insomnia": "Not sleeping",
	"nonsense": "Talking nonsense",
	"irritable": "A short temper",
	"itching": "Scratching",
	"pouting": "Pouting",
	"sunburn": "Sunburn",
}
## The same signs in the old words, as the intro and the texts name them
## ("You will know it by its ...", "The old texts name another sign: ...")
const SYMPTOM_PHRASES := {
	"insomnia": "insomnolence",
	"nonsense": "babble",
	"irritable": "choler",
	"itching": "itching",
	"pouting": "sullenness",
	"sunburn": "blistered skin",
}
## The innocent cause of a job sign: the job someone did today, or coming home from
## foraging ("back").
const JOB_SIGNS := {
	Resident.Task.GARDENER: "itching",          # Nettles and soil
	Resident.Task.RESEARCHER: "pouting",        # A night with the old books puts anyone in a mood
	"back": "sunburn",                          # Days on the road
}
## Signs coworkers can see too (they happen by day). The rest only a roommate notices.
const DAY_SIGNS := ["itching", "pouting", "sunburn"]
## Jobs where people spend the day side by side (and notice each other)
const TOGETHER := [Resident.Task.IDLE, Resident.Task.GARDENER, Resident.Task.RESEARCHER]

var strain: Array = []          # The real signs this run (hidden until research confirms them)
var confirmed: Array = []       # Real signs confirmed so far, in the order they were found
var prepared := false           # The intro already picked this run's signs (see prepare)


## The intro picks the run's signs early, so it can name the first one. The run then keeps them.
func prepare() -> void:
	reset()
	prepared = true


func reset() -> void:
	strain = SYMPTOMS.duplicate()
	strain.shuffle()
	strain = strain.slice(0, Balance.REAL_SYMPTOMS)
	confirmed = [strain[0]]                   # The one sign the government has confirmed


func is_confirmed(s: String) -> bool:
	return s in confirmed

## Research crossed a threshold: confirm the next real sign. Returns it ("" if none left).
func confirm_next() -> String:
	for s in strain:
		if not s in confirmed:
			confirmed.append(s)
			return s
	return ""


# ================================================================ The night

## Who shows what tonight, and who notices. `people`: everyone home, you included.
## You only ever see what your own roommate showed: the night report (sign_<symptom> events),
## and the same signs on the farm by day. Everyone else you have to ask about.
func night_signs(people: Array) -> void:
	for p: Resident in people:
		p.shown_tonight.clear()
		for s in signs_for(p):
			if not s in p.shown_tonight:
				p.shown_tonight.append(s)
		var mate := GameState.roommate_of(p)
		p.slept_beside_player = not p.is_player and mate == GameState.player
		# Who they've ever shared a room or a job with (a paranoid witness trusts only them)
		for o: Resident in people:
			if o != p and (o == mate or (p.worked == o.worked and p.worked in TOGETHER)):
				p.shared_with[o.id] = true
		for s in p.shown_tonight:
			for o: Resident in GameState.present_residents():
				if o == p:
					continue
				# Everyone keeps an eye on you; a roommate sees everything; coworkers see day signs
				if p.is_player or o == mate or (s in DAY_SIGNS and p.worked == o.worked and p.worked in TOGETHER):
					o.remember(p, s)
			if not p.is_player and mate == GameState.player:
				GameState._event("sign_" + s, {"name": p.name})


## The signs this person's day explains (what an innocent person would show tonight).
func signs_for_innocent(p: Resident) -> Array:
	var out := []
	if p.back_today:
		out.append(JOB_SIGNS["back"])
	elif JOB_SIGNS.has(p.worked):
		out.append(JOB_SIGNS[p.worked])
	return out


## Tonight's signs for this person: what their day caused, then a real one if they're possessed.
func signs_for(p: Resident) -> Array:
	var out := signs_for_innocent(p)
	if p.shows_signs():
		out.append(strain.pick_random())
	return out




# ================================================================ Talking
## People only talk about those they share a room or a job with (one of TOGETHER). That's
## also all they see of each other. You're the exception: everyone keeps an eye on you.

## Who `r` sees enough of to talk about: their roommate (you included) and whoever did the
## same job as them yesterday.
func close_to(r: Resident) -> Array:
	var near: Array = []
	var mate := GameState.roommate_of(r)
	if mate != null and (mate.is_player or mate.is_present()):
		near.append(mate)
	if r.worked in TOGETHER:
		for o: Resident in GameState.present_residents():
			if o != r and o.worked == r.worked and not o in near:
				near.append(o)
	return near

## "Seen anything?" What `r` tells you. Returns values for Dialogue/talk.dialogue:
## {cue, name, trait, other, symptom, mate, move}. cue is news_sign (other showed symptom),
## news_nothing, news_all_well (a pleaser covering for a friend), or news_nobody (they
## don't room or work with anyone and have nothing to say).
## How each honesty bends it (no dice: the same situation always gets the same kind of answer):
##   selfish   - an enemy at home: they frame them (a sign nothing explains). Otherwise the truth.
##   pleaser   - never tells you what they saw on a friend. The truth about anyone else.
##   paranoid  - the truth if they saw something; if not, a sign on someone they've never
##               shared a room or a job with.
## move: they'd rather not share a room with mate (they saw a sign on them, or can't stand them).
func talk_news(r: Resident) -> Dictionary:
	r.forget_old()
	var out := {"cue": "news_nothing", "name": r.name, "trait": r.trait_name, "other": "", "symptom": "", "mate": "", "move": false}
	var home: Array = GameState.present_residents().filter(func(o): return o != r)
	var seen: Array = r.memory.filter(func(m): return not m.who.is_player and m.who in home)
	seen.reverse()                                    # Newest first
	var hid_friend := false
	if r.trait_name == "pleaser":
		var told := seen.filter(func(m): return not Social.is_friend(r, m.who))
		hid_friend = told.size() < seen.size()
		seen = told
	var claim: Dictionary = seen[0] if not seen.is_empty() else {}
	match r.trait_name:
		"selfish":
			var enemies := home.filter(func(o): return Social.is_enemy(r, o))
			if not enemies.is_empty():
				var foe: Resident = enemies[0]
				var real := seen.filter(func(m): return m.who == foe)
				claim = real[0] if not real.is_empty() else {"who": foe, "symptom": _damning_sign(foe)}
		"paranoid":
			if claim.is_empty():
				var strangers := home.filter(func(o): return not r.has_shared_with(o))
				if not strangers.is_empty():
					var who: Resident = strangers.pick_random()
					claim = {"who": who, "symptom": _damning_sign(who)}
	if not claim.is_empty():
		out.cue = "news_sign"
		out.other = claim.who.name
		out.symptom = claim.symptom
		r.memory.erase(claim)                         # Ask again tomorrow for something new
	elif hid_friend:
		out.cue = "news_all_well"
	elif close_to(r).filter(func(o): return not o.is_player).is_empty():
		out.cue = "news_nobody"
	# They'd rather move: they saw a sign on their roommate, or can't stand them (they don't say which)
	var mate := GameState.roommate_of(r)
	if mate != null and not mate.is_player and (Social.is_enemy(r, mate) or r.memory.any(func(m): return m.who == mate and not m.symptom in DAY_SIGNS)):
		out.move = true
		out.mate = mate.name
	return out


## A made-up sign that would look bad: one their day doesn't explain.
func _damning_sign(who: Resident) -> String:
	var ok := signs_for_innocent(who)
	return SYMPTOMS.filter(func(x): return not x in ok).pick_random()


## "Do I seem alright?" What `r` tells you about yourself. Anyone can say (everyone sees you).
## A pleaser always says you look fine; everyone else tells you the truth.
## {cue: you_sign or you_fine, name, trait, symptom}
func talk_about_you(r: Resident) -> Dictionary:
	r.forget_old()
	var out := {"cue": "you_fine", "name": r.name, "trait": r.trait_name, "symptom": ""}
	var seen: Array = r.memory.filter(func(m): return m.who.is_player)
	var truth := "" if seen.is_empty() else str(seen[-1].symptom)
	if truth != "" and r.trait_name != "pleaser":
		out.cue = "you_sign"
		out.symptom = truth
	return out
