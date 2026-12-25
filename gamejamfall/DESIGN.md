# homerot cult: prototype design

A cult on a farm in 1984. You lead it. You dream that something has taken one of your
followers, and it spreads. There is no test: only signs, what people tell you, and how
things turn out.

Cut down to the loop, with the main game's personalities on top.

## The loop

**Time:** each turn is a week, and ends with mass (the report). The code still calls them
day and night.

Each week, in a room of the house. Along the bottom: the folder, the middle box (the week,
food, talks, warnings; or a conversation), LOG and END WEEK.

- **The folder:** WEEK, TALKS and MEALS (now > after this week) along the top, everyone with
  a Summon button and their job below, the rooms at the bottom.
- **Rooms:** who sleeps with whom. Click two beds to swap.
- **Jobs:** who works beside whom.
  - **GARDEN:** food.
  - **STUDY:** works toward the rite and reveals signs.
  - **FORAGE:** away for 2 weeks, brings 3–4 meals.
  - **IDLE.**
  - **RITE,** once study is done.
- **Two talks:** summon someone from the folder. They appear in front of you, the
  conversation plays in the middle box, and your answers appear beside them.
  - "Seen anything odd?"
  - "How do I seem to you?"
  - "Shoot." Their name stays on the tab, the hand and gun come up over everything, they say
    one line by their personality, and one prompt waits: "Shoot". A white flash, and only
    their body is left, a censor block where the head was, until you summon someone else or
    the week ends.

Each mass, the report:

- **It spreads.** From the third mass of a possession, it passes to whoever sleeps in the
  same room (that week) and to anyone on the same job (idle, garden or study) on the second
  week in a row they work beside them. No dice. They die at their seventh mass.
- **Signs.** From their second mass, the possessed show one of the run's three real signs
  every week. Three signs can also come from that week's work:
  - garden: scratching
  - study: pouting
  - first week back from foraging: sunburn
  Insomnia, talking nonsense and a short temper have no innocent cause. A sign nobody's week
  explains is real; a job sign on someone who did that job might be innocent, or might be the
  run's real sign hiding behind it.
- **Who notices.** A roommate sees every sign. Coworkers only see the job signs (the other
  three happen at night).
- **You only see your roommate.** The report shows what whoever slept beside you showed, and
  that's all you see. Nobody else shows anything you can see:
  everyone else's signs come only from "Seen anything odd?". Witnesses know the true signs
  they saw, and their honesty bends what they say.
- **Food.** If there isn't enough, you choose who goes without. Three hungry weeks in total
  and they starve.

## The rules

- **The house:** 3 rooms, 2 beds each. You and five followers fill it. One of them starts
  possessed, never the one sharing your room. Nobody new ever comes, so every loss is permanent.
- **No tests:**
  - You find out late: anyone who dies of it was possessed.
  - A possessed person keeping the rite cracks the bell on the third morning. The rite
    starts over, and now you know about them.
  - A possessed person studying adds nothing, and nobody can tell.
- **Signs:**
  - Six exist: insomnia, talking nonsense, a short temper, scratching, pouting, sunburn.
    Each run, three of them are real.
  - The premonition names one. Study at 33% and 66% reveals the others.
  - The player never sees the full list.
- **Personality (from the main game, all of it):**
  - Everyone has two hidden attributes (Paranoid, Gossip, Thief, Hoarder, Lone wolf,
    Hothead, Nerd, Schemer, Charmer, Ideologue, Survivalist, Team player), each made of
    two of seven traits.
  - Chemistry between traits makes friends and enemies as people share a job or a room
    (rooms count like jobs here).
  - Traits make people better or worse at jobs, and give them stress (head turns orange,
    then red and shaking). Job fatigue is lighter than the main game: from the 7th week on
    the same job, at most 1.5 stress a week.
  - Night events: theft and stashes, fights (sometimes deadly, and the killer catches it from
    a possessed victim), claims about each other's character (never about possession), factions,
    lectures, rivalries, collapses, slipping away, comfort, sharing meals, late-night talks,
    rumours, grief, ultimatums, refusing work when trust is low. F1 shows everything hidden.
- **Honesty (set by the first attribute, the one that picks their greeting; no dice):**
  - **selfish** (Thief, Schemer, Hoarder, Lone wolf): frames their enemies with a sign
    nothing explains; honest about everyone else, and about you.
  - **pleaser** (Charmer, Team player, Gossip, Nerd): always says you look fine, and never
    tells you what they saw on a friend; honest about everyone else.
  - **paranoid** (Paranoid, Ideologue, Survivalist, Hothead): tells the truth when they saw
    something; when they didn't, names a sign on someone they've never shared a room or a
    job with.
  - Everyone sees you, so anyone can say how you seem.
- **Food:** 2 plots (so at most 2 gardeners; Garden greys out for everyone else) at 2 meals
  each. That feeds four of the six of you, so foraging matters every week. Every lost pair of hands
  costs food or the rite. Foraging is the only way ahead.
- **The clock:** the rite (study to 100%, then one person keeps it 3 masses in a row) must
  be done by the twentieth mass.
- **The reckoning:** after every run, a list of everyone. Who was really possessed, how
  each person left, and how many of the people you shot had done nothing.
- **Dread** (darkness, static, spores, distorted faces) builds after the first death and
  follows how many people are really possessed.

## Cut

- The door and seekers.
- Guard and raiders.
- The pilgrim trip.
- Foraging risks (catching it on the road, not coming back, coming back hurt).
- Spoiled food and bad harvests.
- Tests and relics.

## Numbers

Everything is in `Scripts/Classes/Balance.gd`.

Test bots that feed everyone first and study with the rest, 100 runs each (with
personalities on):

| Bot | Wins |
|---|---|
| Knows who's possessed and isolates them | 81 |
| Freezes the beds and waits | 4 |
| Swaps a new follower into your room each week | 8 |
| Same, plus two talks a week, casts out after two reports | 12 |
| Same, casts out after one report | 26 (about one innocent cast out per game) |

## Code map

| File | What it does |
|---|---|
| `Scripts/game_state.gd` | The run: rooms, jobs, talks, the night |
| `Scripts/Rot/rot.gd` | Signs, who notices, what people tell you |
| `Scripts/Personality/social.gd` | Personalities: relationships, stress, trust, night events (F1) |
| `Scripts/Personality/personality_data.gd` | Personality numbers and charts |
| `Scripts/Personality/pressures.gd` | Job fatigue |
| `Scripts/command.gd`, `Scenes/Command.tscn` | The week's screen |
| `Scripts/UI/folder_panel.gd` | The folder: week, talks, meals; summon and jobs; rooms |
| `Scripts/UI/talk_box.gd` | Conversations (in the middle box) |
| `Scripts/end_screen.gd` | The reckoning |
| `Dialogue/report.dialogue`, `Dialogue/talk.dialogue` | The words |
