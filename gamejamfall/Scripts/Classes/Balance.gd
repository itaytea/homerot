class_name Balance
extends RefCounted
## Every number a designer might want to tweak, in one place. Edit, press play.

#character randomization
const PORTRAIT_COUNT := 1
const BASE_COUNT := 4
const CLOTHES_COUNT := 14
const FACE_COUNT := 10
const HAIR_COUNT := 18

# ================================================================ The house
## 3 rooms with 2 beds each. You sleep in one of them. The house starts full and nobody new
## ever comes: every loss is permanent.
const ROOMS := 3
const BEDS_PER_ROOM := 2
const START_FOLLOWERS := 5                    # You and five followers...
const START_POSSESSED_NIGHT := Vector2i(0, 0) # ...and one of them (never your roommate) is this many nights in

# ================================================================ The possession
## Nights since someone caught it. It counts up every night, at home or away foraging.
## Nothing here is left to chance, so a death can always be traced back.
const SYMPTOM_ONSET := 2                      # Real signs every night from this night...
const CONTAGIOUS_FROM := 3                    # ...they pass it on from this night...
const DEATH_NIGHT := 7                        # ...and they die on this night
const ROOM_INFECT_CHANCE := 1.0               # A contagious person always gives it to their roommate...
const JOB_DAYS_TO_CATCH := 2                  # ...and to anyone who works beside someone contagious this many
                                              # days in a row (same job: idle, garden or study). Foragers and
                                              # whoever keeps the rite work alone.
const REAL_SYMPTOMS := 3                      # Of the six signs, this many are real in each run

## Signs. Every night, everyone possessed past onset shows one of the run's real signs. On
## top of that, everyone shows the sign their day caused (Rot.JOB_SIGNS): garden, study,
## idle, the rite, coming home from foraging, or going hungry. Nothing else causes a sign.
## Roommates and coworkers always notice each other; everyone notices you. The night report
## only has what your own roommate showed; by day, everyone shows last night's signs.
const MEMORY_NIGHTS := 3                      # People forget what they saw after this many nights
const VISITOR_MAX_NIGHT := 4                  # (Resident.random: how far in someone may start)

# ================================================================ Talking
const TALKS_PER_DAY := 2                      # Conversations a day (telling someone to leave is one)

## Traits (one per follower, hidden). Each is wrong in one known way:
const PLEASER_SLIP := 0.25                    # Pleaser only leaves signs out: chance they tell you one they saw
const ALARMIST_INVENT := 0.5                  # Alarmist only adds signs: when they saw nothing, chance they make one up
const ALARMIST_WORRY_ABOUT_YOU := 0.5         # ...and the same about you

# ================================================================ Food
## Food is tight on purpose: three gardeners feed a full house (you and five) with nothing
## left over, so every pair of hands that's lost, sent away or kept apart costs either
## food or the rite. Foraging is the only way to get ahead.
const GARDEN_PLOTS := 2                       # At most this many people can garden at once
const GARDEN_YIELD := 2                       # Meals per gardener
const FORAGE_DAYS := 2                        # Foragers are away this many nights...
const FORAGE_MIN := 3                         # ...and bring back this many meals
const FORAGE_MAX := 4
const MEALS_PER_PERSON := 1
const GREEN_THUMB_BONUS := 1                  # Extra meals from someone who got good at gardening (main game: 2)...
const GREEN_THUMB_NIGHTS := 3                 # ...after gardening this many nights in a row (3-5: each person differs)
const HUNGER_DEATH := 3                       # Nights without food in total (they add up) before someone starves
const START_MEALS := 6                        # One night's food for a full house

# ================================================================ Atmosphere
## Dread: the atmosphere closing in (0 = normal, 1 = at its worst). Nothing until the first
## death from it, then it follows how many people at home are really possessed, known or not...
const DREAD_SICK_FULL := 3.0                  # This many possessed at home (you included) is the worst
const DREAD_AFTER_DEATH := 0.15               # Once someone has died of it, it never quite goes away
const DREAD_STEP := 0.25                      # It moves at most this much a night
## ...or from the twentieth night closing in, whichever is worse.
const DREAD_START_DAY := 10
const DREAD_FULL_DAY := 20

# ================================================================ The clock
## The rite has to be done by the twentieth night, or it has all of you.
const WAVE_DAY := 20
const WAVE_WARN_DAYS := [10, 15]              # "N nights left" (and the night before WAVE_DAY)

# ================================================================ The rite (how you win)
const RESEARCH_MIN := 5.0                     # Study % per person per night (random in this range):
const RESEARCH_MAX := 7.0                     # two people take about 8 nights, one about 17
const RESEARCH_REVEALS := [33.0, 66.0]        # Each of these reveals another real sign
                                              # (one is known from the start: see Rot.reset)
const SYNTH_NIGHTS := 3                       # Then one person keeps the rite this many nights in a row
