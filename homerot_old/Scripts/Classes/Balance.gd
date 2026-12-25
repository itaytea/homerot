class_name Balance
extends RefCounted

#character randomization
const PORTRAIT_COUNT := 1
const BASE_COUNT := 4
const CLOTHES_COUNT := 14
const FACE_COUNT := 10
const HAIR_COUNT := 18
## How often each visitor personality (v0, v1, ... in visitors.dialogue) shows up.
## 1.0 = regular, 0.5 = half as often, 0.25 = a quarter as often.
## Add one entry per new set; the number of entries is the number of sets.
const DIALOGUE_SET_WEIGHTS := [
	1.0, 1.0, 1.0, 1.0, 1.0, 1.0,                 # v0-v5
	1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0,  # v6-v14
	0.5,                                          # v15 picket fence
	0.25,                                         # v16 neighbor
	0.25,                                         # v17 rare (0.25): silent
	1.0,                                          # v18 yoohoo
	1.0,                                          # v19 hey <3
	1.0,                                          # v20 TREBLE TROUBLE
	0.1,                                         # v21  two dads
	1.0,                                          # v22 survivor
]

#
const FORAGE_DAYS := 2
const GARDEN_YIELD := 3                         # meals per gardener (x soil). A skilled gardener grows more (GREEN_THUMB_*)
const GREEN_THUMB_BONUS := 2                    # Extra meals from someone who got good at gardening...
const GREEN_THUMB_NIGHTS := 3                   # ...after gardening this many nights in a row (3-5: each person differs)
const POOR_HARVEST_YIELD := 2
const FORAGE_MIN := 3                         # meals a forager brings back
const FORAGE_MAX := 4
const FORAGE_MATERIALS_MIN := 1               # materials found on top of the meals
const FORAGE_MATERIALS_MAX := 2
const SPOIL_FREE := 8                        # Stored meals that keep...
const SPOIL_RATE := 0.25                     # ...and this share of anything above that rots each night (0 = off)
const GARDEN_PLOTS := 2                      # Plots at the start of a run...
const PLOT_COST := 5                         # ...a builder can add one for this many materials...
const MAX_PLOTS := 5                         # ...up to this many
const MAX_BEDS := 7                      # The house holds no more beds than this
const BED_COST := 5                      # C: only this many gardeners produce food; extras do nothing
const ROAD_INFECT_CHANCE := 0.2             # foragers can catch it on the road (the player isn't told)
const FORAGE_DEATH_CHANCE := 0.25            # B: chance a forager dies on the road (they never come back)
const FORAGER_HURT_CHANCE := 0.2             # a forager who makes it home comes back hurt (about 1 trip in 5)...
const HURT_DAYS := 3                         # ...and can't work for this many days

#disease parameters
const DISEASE_DAYS := 3
const VISITOR_INFECT_CHANCE := 0.5
const VISITOR_INFECT_CHANCE_PER_DAY := 0.01        # visitors get sicker each day until INFECT_RAMP_DAY...
const VISITOR_INFECT_CHANCE_PER_DAY_LATE := 0.02   # ...and faster after it (capped by INFECT_CHANCE_CAP)
const INFECT_RAMP_DAY := 10
const NO_GUARD_INFECT_CHANCE := 0.7
const NO_GUARD_ENTRY_CHANCE := 0.5             # with no guard, chance strangers get in that night
const TEST_FAIL_CHANCE := 0.05              # A: a test can come back inconclusive (meals still spent)
const TEST_FALSE_NEGATIVE_CHANCE := 0.05     # A: an infected person can wrongly test Clear (the player isn't told)


const TEST_COST := 2                         # Tests are reliable now, so they cost more
const EXILE_COST := 1
const MEALS_PER_PERSON := 1
## Dread: the atmosphere closing in as the days go by (0 = normal, 1 = at its worst).
## Normal until DREAD_START_DAY, creeps in slowly (felt around day 25), peaks at DREAD_FULL_DAY.
## Drives the darker screen, more spores, a little static, and "closing in" talk at night.
const DREAD_START_DAY := 22
const DREAD_FULL_DAY := 45                   # The outbreak wave (WAVE_DAY)
const START_MEALS := 5                       # Food at the start of a run (before the scripted first night)

#visitors: the door gets quieter as the outbreak goes on
const VISITORS_MIN := 1
const VISITORS_MAX := 2                      # Up to this many on a busy day early on...
const VISITORS_MAX_LATE := 1                 # ...and only one at a time from LATE_VISITORS_DAY
const LATE_VISITORS_DAY := 10
const SURE_VISIT_DAYS := 3                   # Someone always comes on days 2..this
const VISIT_CHANCE_START := 0.8              # Chance anyone comes at all, right after SURE_VISIT_DAYS...
const VISIT_CHANCE_END := 0.2                # ...falling steadily to this by VISIT_FALLOFF_DAY
const VISIT_FALLOFF_DAY := 30
const INFECT_CHANCE_CAP := 0.9
const EVENT_CHANCE := 0.15                   # chance of a random event (poor harvest) each night

## Raiders: some mornings a raiding party comes to the door and demands food. Pay, or refuse
## and tonight's guard fights them (their guard skill decides). Losing costs the guard's life.
const RAID_START_DAY := 8                    # Never before this day
const RAID_CHANCE := 0.15                    # Chance on any day after that...
const RAID_GAP := 6                          # ...but not within this many days of the last raid
const RAID_DEMAND_SHARE := 0.4               # They ask for this share of your food...
const RAID_DEMAND_MIN := 3                   # ...but at least this many meals...
const RAID_DEMAND_MAX := 8                   # ...and at most this many
const RAID_WIN_BASE := 0.3                   # A guard's chance to win, plus... (was 0.45)
const RAID_WIN_PER_POINT := 0.12             # ...this per point of guard skill (Social.job_score)
const RAID_WIN_MIN := 0.1
const RAID_WIN_MAX := 0.75                   # Even the best guard can lose (was 0.9)
const RAID_GOOD_GUARD := 2                   # Guard skill at which beating them gets the "born guard" line
const RAID_UNGUARDED_MULT := 2               # Refused with nobody on guard: they take this many times their demand

## The outbreak wave: it reaches the farm on WAVE_DAY. Warnings before; after it, the air is
## sick (anyone can catch it, unseen), gardens give less, and nearly every visitor is infected.
const WAVE_DAY := 45
const WAVE_WARN_DAYS := [35, 40]             # "The wave is N days away" (and the night before WAVE_DAY)
const WAVE_AIR_INFECT_CHANCE := 0.15         # Each night after the wave: chance one healthy person catches it
const WAVE_GARDEN_MULT := 0.75               # Garden yield after the wave

#cure
const RESEARCH_MIN := 2.5                    # research % gained per researcher per night (random in this range)
const RESEARCH_MAX := 4.0                    # Was 5-8: the cure came too fast (~13 research nights, now ~25)
const LAB_DAYS := 4                          # trip to the old EPA building, there and back
const LAB_DEATH_CHANCE := 0.25               # chance the lab-goer dies on the road (plus road infection, like foragers)
const SYNTH_NIGHTS := 3                      # nights in a row one person must synthesize (and survive) to win


## Picks a visitor dialogue set at random, using DIALOGUE_SET_WEIGHTS.
static func pick_dialogue_set() -> int:
	var total := 0.0
	for w: float in DIALOGUE_SET_WEIGHTS:
		total += w
	var roll := randf() * total
	for i in DIALOGUE_SET_WEIGHTS.size():
		roll -= DIALOGUE_SET_WEIGHTS[i]
		if roll < 0.0:
			return i
	return DIALOGUE_SET_WEIGHTS.size() - 1
