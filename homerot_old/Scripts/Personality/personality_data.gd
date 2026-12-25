class_name PersonalityData
extends RefCounted
## Everything about personalities that a designer might want to tweak, in one place.
## Matches the "Homerot: Personalities design doc". Edit numbers here, press play.
##
## Terms: a TRAIT is a hidden building block; an ATTRIBUTE is 2 traits plus a quirk;
## a resident has 2 attributes. If both attributes share a trait, it counts twice.

const TRAITS := ["Driven", "Selfish", "Volatile", "Skeptic", "Withdrawn", "Social", "Intelligent"]

## Attributes and their traits. Quirks live in social.gd. Which visitor greeting sets each
## attribute uses lives in Dialogue/greetings.gd (written by the Dialogue Desk export).
const ATTRIBUTES := {
	"Paranoid":    {"traits": ["Skeptic", "Volatile"]},
	"Gossip":      {"traits": ["Social", "Skeptic"]},
	"Thief":       {"traits": ["Selfish", "Volatile"]},
	"Hoarder":     {"traits": ["Selfish", "Withdrawn"]},
	"Lone wolf":   {"traits": ["Driven", "Withdrawn"]},
	"Hothead":     {"traits": ["Volatile", "Driven"]},
	"Nerd":        {"traits": ["Withdrawn", "Intelligent"]},
	"Schemer":     {"traits": ["Selfish", "Intelligent"]},
	"Charmer":     {"traits": ["Intelligent", "Social"]},
	"Ideologue":   {"traits": ["Skeptic", "Driven"]},
	"Survivalist": {"traits": ["Skeptic", "Withdrawn"]},
	"Team player": {"traits": ["Social", "Driven"]},
}

## Trait x job scores, -2..+2 (the Jobs chart). An attribute's score is the sum of its traits.
const JOBS := ["guard", "garden", "forage", "research", "build"]
const JOB_SCORES := {
	"Driven":      {"guard": 0,  "garden": 1, "forage": 1,  "research": 1,  "build": 1},
	"Selfish":     {"guard": -1, "garden": 0, "forage": 2,  "research": 0,  "build": 0},
	"Volatile":    {"guard": 1,  "garden": 0, "forage": 0,  "research": 0,  "build": 1},
	"Skeptic":     {"guard": 2,  "garden": 0, "forage": 0,  "research": -1, "build": 0},
	"Withdrawn":   {"guard": 1,  "garden": 0, "forage": 1,  "research": 0,  "build": 1},
	"Social":      {"guard": -1, "garden": 1, "forage": -1, "research": -1, "build": 0},
	"Intelligent": {"guard": 0,  "garden": 0, "forage": -1, "research": 2,  "build": 0},
}

## Trait x trait chemistry, -2..+2 (the Chemistry chart). Symmetric: each pair listed once.
const CHEMISTRY := {
	"Driven|Driven": -1, "Driven|Selfish": -1, "Driven|Volatile": -1, "Driven|Social": 2, "Driven|Intelligent": 1,
	"Selfish|Selfish": -2, "Selfish|Volatile": -1, "Selfish|Skeptic": -1, "Selfish|Withdrawn": 1, "Selfish|Social": -1,
	"Volatile|Volatile": -2, "Volatile|Skeptic": -1, "Volatile|Social": 1, "Volatile|Intelligent": -1,
	"Skeptic|Skeptic": 1, "Skeptic|Withdrawn": 1, "Skeptic|Social": -2, "Skeptic|Intelligent": -1,
	"Withdrawn|Withdrawn": 1, "Withdrawn|Social": -1, "Withdrawn|Intelligent": 1,
	"Social|Social": 2,
	"Intelligent|Intelligent": 1,
}

# ---------------------------------------------------------------- Tuning

## How much a job score changes the work. Garden: meals per gardener. Forage: meals.
## Research: research % per researcher. Build: 2+ refunds a material.
const GARDEN_PER_POINT := 0.5          # 2 points = +1 meal (rounded down: 1 point = nothing, -1 = -1)
const FORAGE_PER_POINT := 0.5
const RESEARCH_PER_POINT := 1.0
const BUILD_REFUND_SCORE := 2
const GUARD_ASLEEP_PER_POINT := 0.25   # Each point below 0: chance the guard dozes off

## Stress, 0..10 per resident
const STRESS_START := 2.0
const STRESS_RECOVERY := 1.5           # Lost each night, before anything adds to it
const VOLATILE_STRESS_MULT := 1.3      # Volatile people's stress rises faster
const STRESS_TENSE := 5.0              # Head icon turns orange
const STRESS_BREAKING := 8.0           # Head icon turns red and shakes

## Hunger (simple version until the survival overhaul): +1 for each night without food,
## back to 0 when fed, death at HUNGER_DEATH.
const HUNGER_DEATH := 3
const UNFED_STRESS := 2.0

## Relationships, -10..+10 per pair
const REL_STEP := 0.5                  # Per night sharing a job: chemistry x this...
const REL_FAMILIARITY := 0.75          # ...plus this: working together builds familiarity
const REL_HOME_STEP := 0.15            # Every night living under one roof: chemistry x this...
const REL_HOME_FAMILIARITY := 0.15     # ...plus this (good matches drift together even on different jobs)
const REL_ROAD := 1.0                  # Per night two people are out on the road together
const REL_BONDED := 2.0                # A late night talking (good chemistry)
const REL_SHARED_FOOD := 3.0           # Someone gave up their meal for you

# Claims: what residents say about each other. Hints, never proof.
const GOSSIP_CLAIM_CHANCE := 0.15      # Per night: a Gossip makes a claim about someone (any mood)
const CLAIM_ACCURACY := 0.6            # Chance a claim about someone's character is true...
const CLAIM_ACCURACY_INTELLIGENT := 0.8   # ...from an Intelligent accuser
const CLAIM_ACCURACY_PARANOID := 0.35     # ...from a Paranoid one
const SUSPECT_BASE := 0.02             # Per person per night: chance they voice a suspicion someone's sick...
const SUSPECT_SICK_BONUS := 0.08       # ...more when someone at home really is sick (they notice things)
const SUSPECT_WATCHFUL_MULT := 1.5     # Skeptics and the Paranoid speak up more often
const SUSPECT_ACCURACY := 0.6          # When someone is sick: chance the suspicion falls on them...
const SUSPECT_ACCURACY_INTELLIGENT := 0.8
const SUSPECT_ACCURACY_PARANOID := 0.35   # ...(otherwise it falls on someone healthy)
const SHARE_FRIEND := 0.5              # Chance a friend gives their meal to someone picked to go without...
const SHARE_SOCIAL := 0.25             # ...a Social person who isn't their friend...
const SHARE_ANYONE := 0.05             # ...anyone else (never the Selfish, the hungry, or an enemy)
const REL_DEFENDED := 2.0              # Someone stood up for you when you were accused
const REL_COMFORT := 1.5
const FRIEND_AT := 3.5
const ENEMY_AT := -5.0

## Trust, 0..100 for the whole farm
const TRUST_START := 60.0
const TRUST_EXILE := -10.0
const TRUST_UNFED := -3.0              # Per person left hungry (x GOSSIP_TRUST_MULT if a Gossip is around)
const TRUST_FAIR_NIGHT := 2.0          # Everyone fed, nobody exiled
const GOSSIP_TRUST_MULT := 1.5         # A Gossip on the farm makes every trust loss this much bigger
const TRUST_LOW := 30.0                # Below this: everyone's stress creeps up
const TRUST_DISSENT := 15.0            # Below this: people start refusing work

## Events
## Dread (late in a run): someone says the world feels like it's closing in
const CLOSING_IN_CHANCE := 0.08        # Per resident at full dread, x(1 + stress / 5)
const CLOSING_IN_STRESS := 0.25        # Everyone else who hears it
## Thieves get bolder: after this many thefts without being exiled, they take more
const BOLD_THIEF_AFTER := 3
const BOLD_THIEF_MIN := 2
const BOLD_THIEF_MAX := 4
## Ultimatums: when trust is low, people who can't stand someone demand you exile them
const RUMOUR_CROWD := 4               # A Gossip tells "everyone" only with this many people on the farm (fewer: rumour_few)
const ULTIMATUM_CHANCE := 0.3          # Each night trust is below TRUST_LOW (one at a time)
const ULTIMATUM_MIN_ENEMIES := 2       # The target needs at least this many enemies on the farm
const ULTIMATUM_TRUST_MET := 3.0       # Trust back when you give them what they asked
const MAX_SOCIAL_EVENTS := 3           # Never more personality events than this in one night
## Pacing: how many personality events a night gets, so nights aren't feast or famine
const EVENTS_PER_NIGHT := 1            # Usual number of personality events a night...
const EXTRA_EVENT_CHANCE := 0.35       # ...with this chance of one more
const QUIET_NIGHT := 1                 # A night with this many notable events or fewer is quiet:
                                       #   the next night gets up to 2, and at least 1 for sure
const BUSY_NIGHT := 5                  # A night with this many or more is busy: the next gets at most 1
const FIGHT_KILL_CHANCE := 0.15
const FIGHT_CHANCE_PER_STRESS := 0.08  # Per stress point above 5
const ACCUSE_CHANCE_PER_STRESS := 0.06 # Per stress point above 4


static func traits_of_attribute(attribute: String) -> Array:
	return ATTRIBUTES[attribute].traits


static func chemistry(trait_a: String, trait_b: String) -> int:
	var key := "%s|%s" % [trait_a, trait_b]
	if CHEMISTRY.has(key):
		return CHEMISTRY[key]
	return CHEMISTRY.get("%s|%s" % [trait_b, trait_a], 0)
