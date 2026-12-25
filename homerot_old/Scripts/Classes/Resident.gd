class_name Resident
extends RefCounted

#-- general values --

#status on farm
enum Status {UNKNOWN, INCONCLUSIVE, POSITIVE, NEGATIVE}
enum Task { IDLE, GUARD, GARDENER, FORAGER, RESEARCHER, LAB, SYNTHESIZER, BUILDER, PLOT_BUILDER }

#possible names: waiting on sam to make list
const NAMES := ["Itay", "Darinah", "Sam", "Keira", "Cameron", "Joan", "Iwa", 
"August", "Kier", "Harini", "Breanna", "Kailey", 
"Audrey", "Claire", "Jared", "Ian", 
"Jamie", "Aiden", "AJ", "DJ", "Soda", "Jimmy", "Corey",
"Micheal", "Arman", "Joey", "Owen", "Casper",
"Chloe", "Ash", "Noelle", "Anthony", "James", "Williamson", "Marcus", "Justin",
"Kiran", "Meg", "Annaliese", "Christian", "Tina", "Ronan", "Rachel",
"Finn", "Will", "Emma", "James", "Deirdre", "Anila", "Sadie", "Arley", "Valentina", "Ido"]

# -- resident specific values --

#identity
var name : String
var portrait_id: int #for now, if darinah decides to have a randomized system itll be different
var base_id: int
var clothes_id: int
var face_id: int
var hair_id: int
var dialogue_id: int
var voice: int          # Tone of voice for their text blips at the door: 0 low, 1 medium, 2 high
#sickness - hidden variables
var is_infected := false
var days_until_death:= -1 #-1 if healthy
var is_dead := false

#personality (prototype) - hidden from the player, see Scripts/Personality/
var id: int                     # Unique per person, for relationships
var attributes: Array = []      # 2 attribute names from PersonalityData.ATTRIBUTES
var stress := PersonalityData.STRESS_START
var hunger := 0                 # Nights in a row without food
var hoard := 0                  # Hoarder: meals hidden away
var refused_day := -1           # Paranoid: the day they last refused a test (no asking again that day)
var rest_until := -1            # Can only rest (Idle) up to and including this day: collapsed, or hurt on the road
var hurt := false               # Resting because they got hurt (not just worn out)
var thefts := 0                 # Selfish: times they've stolen food (they get bolder)
var garden_skill := false       # Got good at gardening (GREEN_THUMB_NIGHTS in a row)
var is_raider := false          # A raiding party at the door, not a person to let in
var raid_demand := 0            # Meals the raiders want ({{raid_demand}} in visitors.dialogue)
static var _next_id := 1

#sickness - known variables
var known_status: Status = Status.UNKNOWN

#farm status
var days_on_farm := 0
var task: Task = Task.IDLE
var is_away := false
var forage_days_left := 0

	#create new visitor
static func random(infect_chance: float) -> Resident:
	var r := Resident.new()
	r.name = NAMES.pick_random()
	r.id = _next_id
	_next_id += 1
	# Two different attributes; the first one decides which greeting they use at the door
	var names: Array = PersonalityData.ATTRIBUTES.keys()
	names.shuffle()
	r.attributes = [names[0], names[1]]
	var sets: Array = DialogueGreetings.SETS.get(r.attributes[0], [])
	r.dialogue_id = sets.pick_random() if sets.size() > 0 else 0
	r.voice = randi() % 3
	r.portrait_id = randi() % Balance.PORTRAIT_COUNT
	r.base_id = randi() % Balance.BASE_COUNT
	r.clothes_id = randi() % Balance.CLOTHES_COUNT
	r.face_id = randi() % Balance.FACE_COUNT
	r.hair_id = randi() % Balance.HAIR_COUNT
	if randf() < infect_chance:
		r.is_infected = true
		#has a chance to be a few days into the infection already
		r.days_until_death = randi_range(1, Balance.DISEASE_DAYS) 
	return r

# -- Disease functions --

#fresh infection
#caught from someone who died (or a fight): the player sees who caught it, so their status is known
func infect() -> void:
	if is_infected or is_dead:
		return
	is_infected = true
	days_until_death = Balance.DISEASE_DAYS
	known_status = Status.POSITIVE

#checks if person dies, called once a night
func tick_disease() -> bool:
	if not is_infected or is_dead:
		return false
	days_until_death -= 1
	if days_until_death <= 0:
		is_dead = true
		return true
	return false

#reveals pos or neg upon a test, script calling should spend the meal
#can fail (TEST_FAIL_CHANCE) and come back inconclusive; the player may test again
#an infected person can also wrongly test Clear (TEST_FALSE_NEGATIVE_CHANCE); the player isn't told
func run_test(fail_chance: float = Balance.TEST_FAIL_CHANCE) -> void:
	if randf() < fail_chance:
		known_status = Status.INCONCLUSIVE
		return
	if is_infected and randf() >= Balance.TEST_FALSE_NEGATIVE_CHANCE:
		known_status = Status.POSITIVE
	else:
		known_status = Status.NEGATIVE

## Paranoid prototype: refused a test today (shows as "Refused"; ask again tomorrow).
func refused_today() -> bool:
	return refused_day == GameState.day

## Collapsed or hurt: Idle today, no other job.
func resting() -> bool:
	return GameState.day <= rest_until

func rest_days_left() -> int:
	return rest_until - GameState.day + 1

#untested or inconclusive: a test would still tell you something
func can_be_tested() -> bool:
	return known_status == Status.UNKNOWN or known_status == Status.INCONCLUSIVE

# -- Tasks --

#checks if person is alive and on farm
func is_present() -> bool:
	return not is_away and not is_dead

#assings task to person
func set_task(new_task: Task) -> void:
	if not is_present():
		return
	task = new_task

#foragers leave when the day ends (GameState calls this), so the player can change their mind until then
func depart() -> void:
	is_away = true
	forage_days_left = Balance.LAB_DAYS if task == Task.LAB else Balance.FORAGE_DAYS
	#they might catch it out there; unlike infect(), the player isn't told
	if not is_infected and randf() < Balance.ROAD_INFECT_CHANCE:
		is_infected = true
		days_until_death = Balance.DISEASE_DAYS
		
#call at night for anyone away. GameState wil later check is_dead:
func tick_forage() -> bool:
	if not is_away:
		return false
	forage_days_left -= 1
	return forage_days_left <= 0

func return_home() -> void:
	is_away = false
	forage_days_left = 0
	task = Task.IDLE
	#anyone back from the road might have caught it, so an old Clear result no longer counts
	if known_status != Status.POSITIVE:
		known_status = Status.UNKNOWN

# -- diaplay helpers, return String for UI --
func status_text(current_day: int = -1) -> String:
	if refused_today():
		return "Refused"
	match known_status:
		Status.POSITIVE:
			return "Infected"
		Status.NEGATIVE:
			return "Clear"
		Status.INCONCLUSIVE:
			return "Inconclusive"
		_:
			return "Unknown"

func task_text() -> String:
	if is_away:
		return "foraging (%dd)" % forage_days_left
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

# debug only
func debug_text() -> String:
	var clock := "healthy" if not is_infected else "%dd days left" % days_until_death
	return "%s | %s | %s | %s%s" % [name, clock, task_text(), " / ".join(attributes), " | Dead" if is_dead else ""]
