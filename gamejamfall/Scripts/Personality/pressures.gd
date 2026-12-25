class_name Pressures
extends RefCounted
## Prototype: four ways to keep a settled farm from staying safe. Each has its own
## switch, so they can be tried alone or together. Set a switch to false to turn
## that pressure off completely.
##   WINTERS      every so often a few cold days halve the garden (food doesn't rot then)
##   SOIL_WEAR    a plot worked night after night yields less; a rested plot recovers
##   BLIGHT       a growing chance the fungus kills a plot for a few nights
##   JOB_FATIGUE  doing the same job night after night builds stress

## Bot results (adapting bot, 96 runs each; wins / late nights with 8+ meals spare):
##   none 27% / 46%   winter 12% / 23%   soil 17% / 26%   blight 19% / 37%   fatigue 18% / 45%
##   soil+fatigue 15% / 10%   winter+fatigue 18% / 35%   soil+blight 15% / 41%   winter+soil 7% / 33%
##   any three or all four: 0-1% spare late, mostly unwinnable at these numbers
## homerot cult: only job fatigue is on (lighter than the main game: later, slower, capped lower).
const WINTERS := false
const SOIL_WEAR := false
const BLIGHT := false
const JOB_FATIGUE := true

# Winters
const WINTER_EVERY := 12                 # Days in a season cycle...
const WINTER_LENGTH := 4                 # ...the last this-many of them are winter (days 9-12, 21-24, ...)
const WINTER_GARDEN_MULT := 0.5          # Garden yield in winter

# Soil (one value per plot, 1.0 = full yield)
const SOIL_WEAR_PER_NIGHT := 0.06        # A worked plot loses this... (was 0.08: a tad harsh)
const SOIL_REST_PER_NIGHT := 0.15        # ...an unworked one gains this back
const SOIL_MIN := 0.5                     # Was 0.4
const SOIL_TIRED := 0.6                  # Below this the report says the soil is worn out

# Blight
const BLIGHT_CHANCE_PER_DAY := 0.006     # Chance per night = day x this...
const BLIGHT_CHANCE_CAP := 0.2           # ...up to this
const BLIGHT_NIGHTS := 3                 # A blighted plot grows nothing for this many nights

# Job fatigue
const FATIGUE_AFTER := 7                 # Nights on the same job before it starts to grate (main game: 5)
const FATIGUE_STRESS_STEP := 0.25        # Extra stress per night past that, growing each night... (0.4)
const FATIGUE_STRESS_CAP := 1.5          # ...up to this per night (3.0)
const FATIGUE_DRIVEN_MULT := 0.5         # Driven people mind the grind less

const JOB_WORDS := {"IDLE": "doing nothing", "GARDENER": "the garden", "FORAGER": "foraging",
	"RESEARCHER": "the old books", "SYNTHESIZER": "the rite"}

## The farm's garden plots live here: one soil value per plot (a built plot adds one).
static var soil: Array[float] = []
static var blighted: Array[int] = []     # Nights left per plot (0 = healthy)
static var _streak := {}                 # resident id -> nights on the same job
static var _last_job := {}               # resident id -> that job
static var _warned_tired := false


static func reset() -> void:
	soil.clear()
	blighted.clear()
	for i in Balance.GARDEN_PLOTS:
		soil.append(1.0)
		blighted.append(0)
	_streak.clear()
	_last_job.clear()
	_warned_tired = false


# ================================================================ Winter

static func is_winter(day: int) -> bool:
	return WINTERS and (day - 1) % WINTER_EVERY >= WINTER_EVERY - WINTER_LENGTH

## Report lines ahead of and at the end of a winter.
static func winter_events(day: int) -> void:
	if not WINTERS: return
	if not is_winter(day) and not is_winter(day + 1) and is_winter(day + 2):
		GameState._event("winter_soon", {"length": WINTER_LENGTH})
	elif not is_winter(day) and is_winter(day + 1):
		GameState._event("winter_tomorrow", {"length": WINTER_LENGTH})
	elif is_winter(day) and not is_winter(day + 1):
		GameState._event("winter_ends")


# ================================================================ Plots (soil + blight)

## A builder added a plot: fresh soil, no blight.
static func add_plot() -> void:
	soil.append(1.0)
	blighted.append(0)

static func total_plots() -> int:
	return soil.size()

## Healthy plots, best soil first. Gardeners work these in order.
static func open_plots() -> Array[int]:
	var plots: Array[int] = []
	for i in soil.size():
		if not BLIGHT or blighted[i] == 0:
			plots.append(i)
	plots.sort_custom(func(a, b): return soil[a] > soil[b])
	return plots

static func plot_count() -> int:
	return open_plots().size()

## Yield multiplier for the plot a gardener works (soil x winter).
static func plot_mult(plot: int, day: int) -> float:
	var m := soil[plot] if SOIL_WEAR else 1.0
	if is_winter(day): m *= WINTER_GARDEN_MULT
	return m

## Tonight, before the harvest: the blight may strike or lift.
static func before_harvest(day: int) -> void:
	if not BLIGHT: return
	for i in blighted.size():
		if blighted[i] > 0:
			blighted[i] -= 1
			if blighted[i] == 0:
				GameState._event("blight_gone")
	var healthy := range(blighted.size()).filter(func(i): return blighted[i] == 0)
	if healthy.size() > 0 and randf() < minf(day * BLIGHT_CHANCE_PER_DAY, BLIGHT_CHANCE_CAP):
		var plot: int = healthy.pick_random()
		blighted[plot] = BLIGHT_NIGHTS
		GameState._event("blight", {"nights": BLIGHT_NIGHTS})

## After the harvest: worked plots wear out, resting ones recover.
static func after_harvest(worked: Array[int], gardener_name: String) -> void:
	if not SOIL_WEAR: return
	for i in soil.size():
		if i in worked:
			soil[i] = maxf(soil[i] - SOIL_WEAR_PER_NIGHT, SOIL_MIN)
		else:
			soil[i] = minf(soil[i] + SOIL_REST_PER_NIGHT, 1.0)
	var worst: float = soil.min()
	if worst < SOIL_TIRED and not _warned_tired and gardener_name != "":
		_warned_tired = true
		GameState._event("soil_tired", {"name": gardener_name})
	elif worst >= 0.9:
		_warned_tired = false

static func soil_percent() -> int:
	var total := 0.0
	for s in soil: total += s
	return roundi(100.0 * total / maxf(soil.size(), 1))


# ================================================================ Job fatigue

## Call once per night with everyone at home, after jobs are final.
static func track_jobs(people: Array) -> void:
	for r: Resident in people:
		if r.task == Resident.Task.IDLE:
			_streak[r.id] = 0
		elif _last_job.get(r.id, -1) == r.task:
			_streak[r.id] = _streak.get(r.id, 0) + 1
		else:
			_streak[r.id] = 1
		_last_job[r.id] = r.task
		if JOB_FATIGUE and _streak[r.id] == FATIGUE_AFTER:
			GameState._event("job_fatigue", {"name": r.name, "job": JOB_WORDS.get(Resident.Task.keys()[r.task], "the work")})

## Extra stress tonight from doing the same job again.
static func fatigue_stress(r: Resident) -> float:
	if not JOB_FATIGUE: return 0.0
	var past: int = _streak.get(r.id, 0) - FATIGUE_AFTER + 1
	if past <= 0: return 0.0
	var s := minf(past * FATIGUE_STRESS_STEP, FATIGUE_STRESS_CAP)
	return s * (FATIGUE_DRIVEN_MULT if r.has_trait("Driven") else 1.0)

static func streak(r: Resident) -> int:
	return _streak.get(r.id, 0)


# ================================================================ Display

## Short tags for the Command header.
static func header_text(day: int) -> String:
	var tags: PackedStringArray = []
	if is_winter(day): tags.append("WINTER")
	if SOIL_WEAR: tags.append("SOIL %d%%" % soil_percent())
	if BLIGHT and blighted.any(func(n): return n > 0): tags.append("BLIGHT")
	return "   ".join(tags)
