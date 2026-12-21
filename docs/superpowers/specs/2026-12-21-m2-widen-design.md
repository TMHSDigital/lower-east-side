# Milestone 2: the whole neighbourhood (design)

Date: 2026-12-21. Owner: TMHSDigital. Status: approved by the owner on 2026-12-21.
Parent: `2026-12-20-empire-design.md` (approved). Its rules, non-goals and anti-goals still hold; this document only adds to them or makes them concrete. "My call" marks a choice the designer made, which the owner can overturn.

## Intent

Milestone 1 proved every system on a few blocks: driving, fighting, jobs, turf, businesses, one rival crew. It is now a complete but small game, and money stops mattering once you own three businesses. M2 makes it the neighbourhood the empire fantasy needs: the real Lower East Side down to the river, two more crews that each force you to play differently, new people to work for, and an economy where going out and doing something still pays better than waiting.

## What the owner decided

| Topic | Decision |
|---|---|
| Contents | Map, crews and content together. Each new crew brings its own area, a contact with 2 or 3 jobs, and a business or two. |
| Map extent | Houston St south to the Brooklyn Bridge, the Bowery east to the East River, with the waterfront and the FDR. |
| Map loading | Approach A: build everything at launch, split into tiles. |
| Crew style | Each plays differently. One gun crew holding tight blocks. One car crew doing hit-and-runs and chasing in cars, reusing M1's pursuit code. |
| Business income | Lower income, plus a daily upkeep paid from the register. |
| Repeat jobs | A job's first run is as written, with full pay and rep. After that it comes back on a cooldown with a new target or place, the same pay and less rep. |
| FDR | The ground-level northern part is drivable, with footbridges or crossings to the river. Traffic then drops onto South St, under the viaduct, which is scenery overhead. |
| Old saves | Carry over, remap turf. Keep cash, stash, rep, weapons, businesses and milestones. Each held block maps to the new zone at the same location; unmatched blocks go back to their crew. |

## Goals

1. You can walk or drive from Houston St to the Brooklyn Bridge and from the Bowery to the river with no loading screens, no holes and no streets that end inside a building.
2. All three crews can be told apart within a minute of meeting them, by how they fight and not just by colour.
3. Each new area has a reason to go there: a crew, a contact, jobs, a business, and street hustles.
4. Active play (jobs) earns at least as much as everything you own put together, protection included.
5. An M1 save opens in M2 with nothing the player earned missing.
6. It runs no worse than M1.

## Non-goals

- Own crew members, shotgun and SMG, crew-against-police or crew-against-crew fights, 20 or more jobs (all M3).
- The ending, the balance of the whole game, accessibility, a release export (M4).
- Interiors, swimming, boats, the subway, driving across the bridges.
- The roughly 60 minor items deferred from M1, unless M2 touches that code.
- Making every neutral zone winnable. The "run the neighbourhood" milestone stays inactive until M3.

## Anti-goals

- A big empty map: long stretches with nothing to do and nobody about.
- New crews that are the Vesper Boys with a different jacket.
- Ethnic stereotypes. The new areas include Chinatown and Two Bridges. Crews, contacts and businesses there must not be built from ethnic clichés, and no crew is defined by ethnicity. No real gang names, colours or symbols.
- An old save that loads but quietly loses money, turf or a business.
- Upkeep that feels like a punishment: the player never loses a business or cash in hand because of it.

## Constraints

- Everything in the parent spec's Constraints section and in `AGENTS.md`: Godot 4.5 APIs, CC0 or CC-BY assets, all runs through `tools/test.ps1`, no visible windows, work on `main` only, credit TMHSDigital only.
- The map stays OpenStreetMap data (ODbL, credited), bundled in `lower_east_side/data/`.
- Unit tests, autotest and continue check stay green on Godot 4.5.2 and 4.7.1. CI gives the autotest and the continue check 300 s each and the whole job 15 minutes.

## How it works today (what M2 changes)

- `city_builder.gd` merges all 969 buildings into one mesh with one trimesh collider, and all streets into another. The M1 logs show the city build at about 0.3 to 0.64 s, not counting signs, lamps and places, which come after.
- The map area is a latitude/longitude rectangle (`BBOX`), about 0.89 by 0.77 km. **Every map coordinate is measured from its centre**, including the saved player position and tags, so changing the box moves them all.
- Turf zones are cut from the street grid in scan order and named `z01`, `z02` and so on, so a bigger map renames them all. The M1 map gives 74 blocks in 24 zones; the Vesper Boys start with four.
- Places are drawn from the list of street points near the start. New map data changes that list, so existing places could move.
- Traffic is 8 cars started on the 12 longest streets of the whole map. They don't stay near the player.
- `--balance`: hustles average $138 a minute, jobs $330 to $360. Three fully upgraded businesses make $1,872. Each held zone pays up to $90.
- A game day is 8 minutes. Rep levels run 0 to 3.

Measured from OpenStreetMap on 2026-12-21, for a rough outline along Houston St, the Bowery, the Brooklyn Bridge and the river: about 2.5 km² and 2,000 buildings, so 3.7 times today's area and about twice the buildings. (Earlier notes said 5 times and 5,000; that was an overestimate.) In the wider box around that outline, 34 streets run through a building footprint for more than about 4 m, and 24 of those have no tunnel or bridge tag.

## Approaches

| | What | Trade-off |
|---|---|---|
| **A. All at launch, in tiles (picked by the owner)** | The builder makes the whole city at startup, split into tiles. A tile manager sets how much of each tile is live. | Everything is in memory, which is fine at this size. Reuses the code that works. |
| B. Pre-baked, streamed tiles | A tool bakes tiles into scene files that load and unload in the background. | Lightest at runtime and scales to all of Manhattan, but adds a baking step and large generated files, and every map fix means re-baking. |
| C. Built on demand | Tiles are built as the player approaches. | Shortest startup, but would hitch during car chases, the worst possible moment. |

## The map

**Outline.** The playable area is a polygon, not a rectangle: Houston St, the Bowery and Chatham Square, the Brooklyn Bridge, the river. Houston St, the Bowery and the shoreline all run at an angle, so a rectangle would take in parts of the East Village, Little Italy and open water. Everything that uses the rectangle today (car limits, turf, traffic, ground, backdrop) uses the polygon instead. The outline is that polygon plus the M1 box, because the M1 map's north-east corner lies just past Houston St. Any ground playable in M1 stays playable, apart from the Williamsburg Bridge approach (below).

**Fixed origin.** Coordinates keep being measured from the centre of the M1 box, whatever the new extent is. Saved positions and tags stay valid.

**Existing places stay put.** The spots of every M1 place, the parked cars and the ten tag gates are recorded once in a checked-in data file, and the game reads them from there. New places are found once and recorded the same way. A unit test checks that every recorded spot is still open ground. To keep that true, the current map data is kept as it is inside the M1 box, and only the ground outside it uses new data.

**Edges.** Land edges keep the backdrop blocks. The river edge is a promenade with a railing, then water, with a simple far shore. The railing stops people and cars. Anyone who still ends up in the water is put back on the promenade (my call: no swimming and no drowning).

**Bridges.** The Williamsburg, Manhattan and Brooklyn Bridges are scenery overhead, and their approaches are closed by barriers. Streets under them stay open. The Williamsburg approach on Delancey St is the one piece of M1 street that closes: today it is built as a flat road, which is wrong once there is a river. A save standing on it moves to the nearest open sidewalk.

**The FDR** (the owner's pick). In reality it is at ground level north of about Montgomery St, and on a viaduct from there to the Brooklyn Bridge. The ground-level stretch is a wide, fast road you can drive on, with no pedestrians on the roadway. Footbridges or crossings, at least one every 400 m or so, let you walk to the promenade; the real ones are used where the map data has them. A crossing must not force cars to stop. Where the viaduct starts, traffic is led onto South St, which runs underneath it, and the viaduct is scenery overhead.

**Streets through buildings (#100).** When the street network is built, any stretch that runs through a building footprint for more than a few metres, or is tagged as a tunnel or covered, is dropped from the drivable network. No street left in the network may be a dead end created by that trimming that traffic can't turn round in.

**Map data.** The bundled file is refreshed for the new outline and holds only the fields the game reads. The download fallback fetches the same area.

## Tiles

- A square grid of about 160 m (the builder may pick 150 to 200). Each building belongs to the tile holding its centre, and streets are split at tile edges.
- **Near** (the player's tile and its neighbours): everything on. **Mid**: visible, with no per-frame work and no small props. **Far**: buildings only, or hidden where fog and buildings already block the view.
- **The economy never sleeps.** Registers, protection, upkeep, cooldowns and pushes run the same wherever the player is. Tiles only switch off looks, animation and people.
- Changing a tile's state must never cause a visible pop close to the player or a frame spike while driving at top speed.
- **Colliders stay on for the whole city** (my call). Traffic, cops and placement checks cast rays beyond the near tiles, and static colliders cost little when nothing touches them. Revisit only if the benchmark shows a cost.
- **Startup:** from starting the map build to the title being usable, under 3 s on the dev machine, signs, lamps and places included. If it takes longer, the built tiles are cached in the user folder after the first launch. The cache is rebuilt whenever the map data or the builder's version changes, and a damaged cache is ignored and rebuilt.

## Streets that feel alive

- **Traffic follows the player.** Cars far behind are recycled onto streets ahead, out of sight, so any area is as busy as today's streets. Cars being chased, carjacked or used by a job are never recycled.
- **Variety:** at least four kinds of vehicle (for example sedan, taxi, van, box truck) from CC0 models, differing in size and handling when driven. No real makes or liveries.
- **Hustles in every area** (my call): each new crew's area gets a card table or a dice game, and parked cars to break into. There is still one fence. Existing hustle spots don't move.
- People and pigeons already recycle around the player and keep doing so. The waterfront gets both.

## Turf

- **The 24 M1 zones keep their exact borders** (my call), recorded in a checked-in data file. Re-cutting them could cost an old save turf it had earned. A zone at the old map's edge doesn't grow; new ground gets new zones.
- The new ground is cut into about 25 to 35 more, so 50 to 60 in all (my call). The gun crew's are small and tight; those along the waterfront are long.
- **Zone ids become stable:** the finished zones are recorded in the same file with fixed ids, so later map changes don't rename or re-cut them.
- New crews start only on ground outside the M1 map, so they never take land an old save already held.
- The Vesper Boys start on the same ground as in M1.
- A crew only pushes on zones that border its own. There is still one push at a time across the map (my call), so three crews don't mean three times the interruptions.
- **"Crew beaten"** becomes active. It is reached when any one crew that started with turf holds none. (Today's unused rule would need all crews gone.) The map and ledger show each crew's remaining zones.

## The crews

Names are working names. The builder checks they match no real group and may change them.

| | Vesper Boys (exists) | The Candlemen (gun crew) | The Slipway Crew (car crew) |
|---|---|---|---|
| Area | As in M1 | Tight blocks in the south-west, near the Bowery and south of Canal St | The south-east: the waterfront, South St and the FDR |
| Zones at the start | 4 | 5, packed together | 6, strung along the wide streets |
| Hostile from rep level | 2 | 4 | 3 |
| Carries | Mostly melee, some handguns | Mostly handguns, a few with melee to cover them | Bats and pipes, few handguns |
| How they fight | Rush you | Hold ground: keep their distance, stay near cover, don't chase beyond their zone | Arrive by car, hit, leave |
| How you beat them | Fists and a bat | Use corners to break their line of sight, flank them, or draw them out one at a time | Wreck or steal the car, or get off the street where cars can't follow |
| Their push on your zone | 3 to 5 people gather (as in M1) | Fewer people, armed, who take up spots and hold them | A raid by one or two cars |

**Gun crew detail.** Members choose standing spots beside building corners, step out to fire and step back. They keep M1's wind-up before a shot, so a player who watches can react. They don't leave their own zone's edge by more than about 20 m, so running away always works.

**Car crew detail.**
- Their cars cruise their own zones, two people in each, and count toward normal traffic. At most two are out near the player at once.
- They also keep one or two people on foot at a hangout in each of their zones. Downing them, or anyone who gets out of a crew car in the zone, counts toward taking it as a corner guy does in M1. Wrecking or stealing a crew car there counts as one more. So their turf can be taken by fighting, like any crew's.
- When hostile, they chase with M1's pursuit steering. They try to ram you if you're driving. If you're on foot, they pull up, get out and fight, then get back in and leave once hurt or after about 20 s.
- Being hit by their car knocks you down and counts as melee damage: it can knock you out but never kill you.
- Nobody shoots from a car (my call, as in M1; it needs its own aiming and balance work).
- They lose you the way the police do: out of sight for long enough. The police don't take sides or chase the crew. If you're also wanted, both can be after you at once.
- A **raid** on your zone: the car stops at the protection point, and the crew smash it up. Each second they're there drains control, as a push does, and when they leave they take what the protection point held. Stop them before they drive off and you keep it. A raid is announced before the car arrives, with enough warning to drive there from anywhere on the map. If you ignore it, it plays out without you, as pushes do today, and you lose the control and the money at that point.
- Their cars can be stolen or wrecked, like any other car. Doing either provokes the crew.

A provoked crew is hostile everywhere, as in M1, but its cars chase you outside its turf only if they were already chasing.

## Contacts, jobs and rep

- Rep goes up to **level 5** (two new levels). The thresholds are the builder's to tune.
- **Two new contacts**, each standing in neutral ground at the edge of the new crew's area:
  - Car crew's side, rep level 3: someone who runs a repair yard and is tired of the Slipway Crew's noise.
  - Gun crew's side, rep level 4: someone who keeps books for half the shops on those blocks and wants the Candlemen gone.
- **Five or six new jobs**, two or three per contact, in M1's data format. At least one per contact is against the local crew and credits a zone there. Together they must include:
  - A **getaway**: pick someone up, lose the pursuit, drop them off. M1's job types list it, but no M1 job uses it.
  - A job that uses the FDR or South St at speed.
  - A job in the gun crew's blocks that can be finished without firing a shot.
- **Repeats:** every job, M1's included, can be done again after its first run. A repeat has a cooldown, a new target or place, the same pay and about a quarter of the rep (my number). A contact offers unfinished first runs before repeats. A repeat doesn't need new story text, but must not claim something the first run already settled: Wick Danner is a one-time target, and later runs name someone else. Repeats against a crew stop while that crew holds no turf.
- Jobs already done in an old save come back as repeats.
- Zone credit works on repeats too, so jobs stay a way to take turf.
- M1 jobs that say "crew" mean the Vesper Boys, and must keep going to Vesper turf now that there are three crews.
- Job pay stays at 2 to 4 times the hustle rate, and longer trips pay for the distance.
- The two contacts and jobs that pay best must not require the player to have beaten a crew first.

## Businesses and money

**Three new businesses** (working ideas): a tyre shop and a fish market on the car crew's side, and a pawnshop on the gun crew's side. They work like the existing ones, with the same two upgrades. The new ones need a rep level as well as the price: 3 on the car crew's side, 4 on the gun crew's. The three M1 businesses keep needing only the price, so nobody's early game gets slower to open up (my call; the parent spec suggested a rep level for everything past the bodega).

**Targets, checked by `--balance` and its unit test:**

| | Today | M2 |
|---|---|---|
| The three M1 businesses, fully upgraded, after upkeep | $1,872 a minute | About $180 a minute |
| All six businesses, fully upgraded, after upkeep | – | About $250 a minute |
| Protection from every zone you hold, together | $90 per zone, no limit | At most about $80 a minute |
| **Everything you own, together** | – | **No more than the job rate ($330 to $360 a minute)** |
| Time for the bodega to pay for itself | 2 minutes | 10 to 15 minutes |

- **Upkeep** is taken once per game day (8 minutes) from each business's register, at about a quarter of what the business earns in a day, and rises with its level.
- If the register is short, the rest is owed, and the business's next income pays it off first. Upkeep never touches cash on you or the stash, never closes a business, and owes at most one day (my call: emptying the register just before the day ends delays the bill but doesn't dodge it).
- Upkeep only runs during play, not while the game is closed.
- The business prompt and the ledger show income after upkeep, and anything owed. A short daily message sums up upkeep across all businesses.
- Purchase and upgrade prices stay as they are for the three M1 businesses.

## Old saves

Save format **version 3**. A version 2 save is converted when it is opened:

- **Kept as is:** cash, stash, rep, weapons and ammo, heat, businesses with their levels and registers, milestones, contacts met, jobs done, tags, each crew's standing, stats, time of day and position. If the saved position is no longer open ground, the player starts at the nearest open sidewalk.
- **Turf:** the M1 zones' outlines are recorded in a small data file. Because those zones keep their borders, each old zone becomes the same zone with its new id, with its owner, progress and waiting protection money intact. The owner's rule for unmatched ground stays as the safety net: a held zone that can't be matched goes back to its crew, and any protection money there goes to the stash.
- **Between build stages:** a save made partway through M2 must also open in later stages. Any stage that changes who starts where converts older saves, so a new crew always gets its turf unless the player already holds it.
- **"Crew beaten"** is awarded on loading if the Vesper Boys hold nothing after the conversion.
- The version 2 file is kept as a backup beside the save before anything is written. If the conversion fails, the old file is left untouched and the title says so; it never starts a new run over it.
- A one-time message says the neighbourhood has grown and that businesses now pay less and have upkeep.
- Version 1 saves are handled as today.

The parked M1 problem goes in with this: the player's inventory follows a load, but not a reset, so a fresh run could keep the last run's weapons.

## Performance

- **Target:** the street benchmark (night) and the driving benchmark are no worse than M1's, measured on the same machine on the same day, within 5%. Add a waterfront view and a drive across the whole map as new benchmarks.
- Worst case to check: a car crew and the police both chasing the player in the busiest tile.
- The five per-frame costs in #91 are fixed, because each one grows with the map.

## Testing

- Unit tests for every new rule: the outline, tile assignment, street trimming, zone ids, the v2 to v3 conversion (including partial control, an unmatched zone and a damaged file), job repeats, upkeep and debt, each crew's behaviour choices, crew beaten, and job validity.
- A real M1 save, produced by the M1 build, is kept as a test fixture and converted in both the unit tests and the continue check.
- The autotest gains: a drive across the map, a fight with each new crew, a car crew raid, every new job, and an upkeep day. It must fit CI's limits (300 s per step, 15 minutes per job); if needed it's split into parts that run as parallel jobs.
- Layout-dependent flakes (#97, #98) are fixed before the map grows, because a new layout will bring them back. #101 stays under watch.
- Screenshots of each new area, the river, each new crew, the full map screen, all through `tools/test.ps1`.
- Timing budgets count physics steps, not seconds.

## Issues

- **Fixed by M2:** #100, #91, #97, #98.
- **Believed done in M0 and M1, to verify and close:** #71, #76, #77, #79. **To check:** #70, #78, #67.

## Build order (my call)

Each stage leaves the game playable, tested and pushed:

1. **Seams, on today's map:** fixed origin, recorded places, stable zone ids, save v3 with the conversion, upkeep and the new income numbers, the flaky checks.
2. **The map:** new data and outline, street trimming, tiles, river, bridges, FDR, startup time.
3. **Life:** traffic that follows the player, new vehicles, hustles in the new areas, the performance pass.
4. **The car crew's side:** crew, contact, jobs, businesses.
5. **The gun crew's side:** crew, contact, jobs, business.
6. **Finish:** balance, "crew beaten", documentation, final review.

The car crew comes first because it carries the most risk: it depends on chases working well on the new streets.

## Left to the builder

- Final names, lines, looks and colours, within the anti-goals. The three crews' colours must be easy to tell apart on the map, including for colour-blind players.
- Exact numbers not given here: rep thresholds, prices of the new businesses, health, damage, timings and crew loadout shares.
- Exact borders of the new zones and crew home zones, within the areas given.
- Tile size within the range, what each distance level shows, and the cache format.
- How cover spots are found, and how crew cars share code with the patrol car.
- Which CC0 vehicle models to use.
- What the far shore, promenade and bridges look like, in the game's current style.
