class_name Resident
extends RefCounted
## A person: a visitor at the door, a resident, or you (GameState.player).

enum Status {UNKNOWN, INCONCLUSIVE, POSITIVE, NEGATIVE}
enum Task { IDLE, GUARD, GARDENER, FORAGER, RESEARCHER, LAB, SYNTHESIZER }

## Personality (from the main game, see PersonalityData): two attributes, each two of the
## seven traits. Their honesty (trait_name) comes from their FIRST attribute, the same one
## that picks their greeting (HONESTY, honesty()), and decides how they bend what they tell
## you (Rot.talk_news / Rot.talk_about_you):
##   selfish   - frames their enemies; honest about everyone else (and about you)
##   pleaser   - lies about you (always "you look fine") and covers for their friends
##   paranoid  - invents signs on people they've never shared a room or job with
## Each is wrong in one known way, so what they say can be worked out.
const TRAITS := ["selfish", "pleaser", "paranoid"]
## Each attribute's honesty, four of each.
const HONESTY := {
	"Thief": "selfish", "Schemer": "selfish", "Hoarder": "selfish", "Lone wolf": "selfish",
	"Charmer": "pleaser", "Team player": "pleaser", "Gossip": "pleaser", "Nerd": "pleaser",
	"Paranoid": "paranoid", "Ideologue": "paranoid", "Survivalist": "paranoid", "Hothead": "paranoid",
}

const NAMES := ["Itay", "Darinah", "Sam", "Keira", "Cameron", "Joan", "Iwa",
"August", "Kier", "Harini", "Breanna", "Kailey",
"Audrey", "Claire", "Jared", "Ian",
"Jamie", "Aiden", "AJ", "DJ", "Soda", "Jimmy", "Corey",
"Micheal", "Arman", "Joey", "Owen", "Casper",
"Chloe", "Ash", "Noelle", "Anthony", "James", "Williamson", "Marcus", "Justin",
"Kiran", "Meg", "Annaliese", "Christian", "Tina", "Ronan", "Rachel",
"Finn", "Will", "Emma", "Deirdre", "Anila", "Sadie", "Arley", "Valentina", "Ido"]

# -- identity --
var name : String
var portrait_id: int
var base_id: int
var clothes_id: int
var face_id: int
var hair_id: int
var voice: int          # Tone of voice for their text blips at the door: 0 low, 1 medium, 2 high
var id: int             # Unique per person, for relationships
var trait_name := "paranoid"   # Honesty: one of TRAITS, from their personality (honesty())
var is_player := false
static var _next_id := 1

# -- personality (hidden; ported from the main game) --
var attributes: Array = []      # 2 attribute names from PersonalityData.ATTRIBUTES
var stress := PersonalityData.STRESS_START
var hoard := 0                  # Hoarder: meals hidden away
var thefts := 0                 # Selfish: times they've stolen food (they get bolder)
var garden_skill := false       # Got good at gardening (GREEN_THUMB_NIGHTS in a row)
var shared_with := {}           # Resident ids they've ever shared a room or a job with (paranoid)

# -- the rot (hidden) --
var is_infected := false
var rot_night := 0      # Nights since they caught it
var onset_night := 3    # Signs start showing from this night
var contagious_night := 4   # From this night they infect their roommate
var is_dead := false
var was_possessed := false   # Ever possessed this run (for the reckoning at the end)
var fate := ""               # How they left the house: "died of it", "cast out", ... ("" = still there)
## What they've seen lately: [{who: Resident, symptom: String, night: int}]
var memory: Array = []
var shown_tonight: Array[String] = []   # The signs they showed last night
var slept_beside_player := false        # Shared your room last night: the only signs you see by day
var worked := -1          # The job they did today (set at nightfall; -1 for you), for job signs and job spread
var job_exposure := 0     # Days in a row they've worked beside someone contagious (2 and they catch it)
var back_today := false   # Came home from foraging tonight
var hungry_tonight := false

# -- what you know --
var known_status: Status = Status.UNKNOWN
var tested_day := -1    # The day of their last test (a Clear result goes out of date)

# -- the farm --
var days_on_farm := 0
var task: Task = Task.IDLE
var is_away := false
var forage_days_left := 0
var hunger := 0         # Nights without food in total (it adds up)
var rest_until := -1    # Can only rest (Idle) up to and including this day: hurt on the road
var hurt := false


## A new visitor. `infect_chance`: how likely they are to arrive with the rot.
static func random(infect_chance: float) -> Resident:
	var r := Resident.new()
	r.name = NAMES.pick_random()
	r.id = _next_id
	_next_id += 1
	var names: Array = PersonalityData.ATTRIBUTES.keys()
	names.shuffle()
	r.attributes = [names[0], names[1]]
	r.trait_name = r.honesty()
	r.voice = randi() % 3
	r.portrait_id = randi() % Balance.PORTRAIT_COUNT
	r.base_id = randi() % Balance.BASE_COUNT
	r.clothes_id = randi() % Balance.CLOTHES_COUNT
	r.face_id = randi() % Balance.FACE_COUNT
	r.hair_id = randi() % Balance.HAIR_COUNT
	if randf() < infect_chance:
		r.infect(randi_range(0, Balance.VISITOR_MAX_NIGHT))   # Maybe a few nights in already
	return r


## You. Not in GameState.residents, but you have a bed, a figure on the farm, a row in the
## list, and you can catch it. Clicking yourself lets you test yourself.
static func make_player() -> Resident:
	var r := Resident.new()
	r.name = "You"
	r.is_player = true
	r.id = 0
	r.voice = randi() % 3
	r.base_id = randi() % Balance.BASE_COUNT
	r.clothes_id = randi() % Balance.CLOTHES_COUNT
	r.face_id = randi() % Balance.FACE_COUNT
	r.hair_id = randi() % Balance.HAIR_COUNT
	return r


# -- the rot --

## They catch it (silently: nobody knows until a test, or the signs).
func infect(nights_in := 0) -> void:
	if is_infected or is_dead:
		return
	is_infected = true
	was_possessed = true
	rot_night = nights_in
	onset_night = Balance.SYMPTOM_ONSET
	contagious_night = Balance.CONTAGIOUS_FROM

func shows_signs() -> bool:
	return is_infected and rot_night >= onset_night

func is_contagious() -> bool:
	return is_infected and rot_night >= contagious_night

## One more night with the rot. Returns true if it killed them.
func tick_disease() -> bool:
	if not is_infected or is_dead:
		return false
	rot_night += 1
	if rot_night >= Balance.DEATH_NIGHT:
		is_dead = true
		return true
	return false

## A test strip. Always right, but only about today.
func run_test() -> void:
	known_status = Status.POSITIVE if is_infected else Status.NEGATIVE
	tested_day = GameState.day

## A Clear from before today: they may have caught it since.
func clear_is_old() -> bool:
	return known_status == Status.NEGATIVE and tested_day < GameState.day

## A test would still tell you something new.
func can_be_tested() -> bool:
	return known_status != Status.POSITIVE and not (known_status == Status.NEGATIVE and tested_day == GameState.day)

## Something they saw: "who" showed "symptom".
func remember(who: Resident, symptom: String) -> void:
	memory.append({"who": who, "symptom": symptom, "night": GameState.day})

func forget_old() -> void:
	memory = memory.filter(func(m): return GameState.day - m.night < Balance.MEMORY_NIGHTS and not m.who.is_dead)


# -- the farm --

## Hurt on the road: Idle today, no other job.
func resting() -> bool:
	return GameState.day <= rest_until

func rest_days_left() -> int:
	return rest_until - GameState.day + 1

func is_present() -> bool:
	return not is_away and not is_dead

func set_task(new_task: Task) -> void:
	if not is_present():
		return
	task = new_task

## Foragers leave when the day ends (GameState calls this), so the player can change their mind until then.
func depart() -> void:
	is_away = true
	forage_days_left = Balance.FORAGE_DAYS

## Called at night for anyone away. Returns true when they're due home.
func tick_forage() -> bool:
	if not is_away:
		return false
	forage_days_left -= 1
	return forage_days_left <= 0

func return_home() -> void:
	is_away = false
	forage_days_left = 0
	task = Task.IDLE


# -- display helpers --

func status_text() -> String:
	match known_status:
		Status.POSITIVE:
			return "Possessed"
		Status.NEGATIVE:
			return "Clear" if tested_day == GameState.day else "Clear d%d" % tested_day
		Status.INCONCLUSIVE:
			return "Inconclusive"
		_:
			return "Unknown"

func task_text() -> String:
	if is_away:
		return "foraging (%dw)" % forage_days_left
	return Task.keys()[task].capitalize()

# -- personality helpers --

## Trait -> how many times this person has it (1, or 2 if both attributes share it)
func traits() -> Dictionary:
	var out := {}
	for a in attributes:
		for t in PersonalityData.traits_of_attribute(a):
			out[t] = out.get(t, 0) + 1
	return out

func has_trait(t: String) -> bool:
	return traits().has(t)

func has_attribute(a: String) -> bool:
	return a in attributes

## How they bend the truth: set by their first attribute (HONESTY).
func honesty() -> String:
	return HONESTY.get(attributes[0] if not attributes.is_empty() else "", "paranoid")

func has_shared_with(o: Resident) -> bool:
	return shared_with.has(o.id)

# debug only
func debug_text() -> String:
	var clock := "healthy" if not is_infected else "night %d (signs %d, spreads %d)" % [rot_night, onset_night, contagious_night]
	return "%s | %s | %s | %s (%s)%s" % [name, clock, task_text(), " / ".join(attributes), trait_name, " | Dead" if is_dead else ""]
