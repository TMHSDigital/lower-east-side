# Lower East Side: the empire game (design)

Date: 2026-12-20. Owner: TMHSDigital. Status: approved by the owner on 2026-12-20 (including the stash and the bust taking the goods in hand).

## Intent

Lower East Side today is a short sandbox run on a few real blocks of Manhattan: street hustles, three businesses, heat and cops, a $2,000 goal. The owner wants it built out into a full open-world game. The chosen direction is an **empire builder**: you start as a nobody working street hustles and rise to running the whole neighbourhood, by taking jobs from contacts, owning and growing businesses, and taking blocks from rival crews, while the police push back harder the bigger and louder you get.

It must stay an **original game**. Open-world crime mechanics are fine; nothing is copied from any existing game: no names, characters, missions, music, art, UI look or story beats. Real street names come from OpenStreetMap; every crew, contact, business brand and character is invented.

## Decisions made with the owner

| Topic | Decision |
|---|---|
| Core | Empire builder: one persistent save, grow from hustler to running the neighbourhood. |
| Map | The whole Lower East Side: about Houston St to Canal St / East Broadway, Bowery to the East River (about 1.0 x 1.5 km, 4 to 5 times today's area), loaded in chunks. |
| Driving | Yes: enter, steal and drive cars, with chases. |
| Opposition | Two or three original rival crews holding blocks, plus the existing heat and police system. |
| Combat | Fists, melee weapons (brass knuckles, bats, pipes and the like) and guns. |
| Gun aiming | Hold to lock on to the nearest threat and cycle targets; free aim over the shoulder as well. |
| Main loop | Jobs from contacts across the map, plus managing what you own (collect, upgrade, defend); hustles stay as quick money between jobs. |
| Build order | Approach A: fix the seams, then one thin playable slice of every new system on a slightly larger map, then widen. |
| Guns in slice | Yes: fists, two or three melee weapons and one handgun in the first slice. |
| Police in slice | Cops fight back in the slice: batons, and handguns at a new top heat level reached by attacking or shooting at cops. |
| Rival hostility | A crew attacks you on sight inside its turf once your rep passes a threshold. (Also, builder's call: hostile for good once you attack that crew anywhere.) |
| Downed | Fists and melee weapons knock people out; guns kill. A knockout costs the player some of what they carry; a death costs everything on them. |

## Goals

1. A playable **vertical slice** (Milestone 1) where every pillar exists in thin form: drive, fight with fists, melee and a handgun, take jobs from two contacts, take blocks from one rival crew, manage businesses, read a map, all on a fixed layout with a persistent save.
2. Then **widen** (Milestones 2 to 4) to the whole neighbourhood, three crews, more contacts, jobs, weapons, businesses and an own crew, without rewriting the slice.
3. Keep what works: the OSM-built city, the hustles, heat, foot cops, patrol car, day and night, rain, pedestrians, traffic, pigeons, the HUD and pause menu, the test harness and CI.
4. Keep the project's engineering bar: every rule unit-tested, every system exercised by the autotest, `tools/test.ps1` green, CI green on Godot 4.5.2 and 4.7.1, 60 fps target on a mid-range GPU at 1080p.

## Non-goals (for now)

- Multiplayer, online features, mod support.
- Voice acting, licensed music, cutscenes with lip-sync.
- Entering most buildings. Interiors are limited to a few owned businesses, if any, and not in Milestone 1.
- A written cinematic story campaign. Contacts have personalities and short lines of text; there is no long scripted plot in the slice.
- Realistic vehicle simulation. Driving is arcade-style.

## Anti-goals (a failure even if it technically works)

- Anything recognisable as another game's characters, missions, map look, UI or logo style.
- Gore, torture, sexual violence, or violence against bystanders being rewarded. Downed people fall and fade; no blood pools or dismemberment. Hurting pedestrians only ever costs you heat and reputation.
- Real gangs or real people. Crews are fictional; no real-world group names, colours or symbols.
- A bigger map that runs worse than today's or loads for more than a few seconds.
- Systems that are only reachable through debug switches, or that the autotest can't exercise.

## Constraints

- Godot 4.5 APIs only (CI also runs 4.7.1). GDScript and `.gdshader`.
- No paid or restrictively licensed assets. CC0 preferred (Kenney, Quaternius, ambientCG, Poly Haven); CC-BY allowed with credit in `assets/CREDITS.md`. Nothing that cannot be redistributed in a public repo (for example raw Mixamo files).
- All tests, screenshots and benchmarks go through `tools/test.ps1` (AGENTS.md). Commit by explicit path; no `project.godot`, `.uid` or `.import` churn unless a change truly needs it (new input actions or autoloads will need `project.godot`; those commits say so).
- Work on `main`, one change per commit, credit TMHSDigital only.
- The map stays OpenStreetMap-derived (ODbL, credited), bundled in `data/`.

## Approaches considered

- **A. Fix the seams, one thin playable slice of every system, then widen (chosen).** Something complete to play early; the risky parts (driving feel, gunplay, performance at scale, territory balance) surface while they are cheap to change.
- **B. Systems first.** Build driving, streaming, territory and combat each to completion, then content. Polished systems, but nothing fun until late, and integration problems appear last.
- **C. Map first.** Expand to the whole neighbourhood, then build the game on it. Feels big early but stays empty for a long time, and every later system is tuned at the largest scale.

## The game, as designed

### The fantasy and the loop

You arrive with nothing in a neighbourhood split between a few small crews. You hustle for cash (the existing car break-ins, fence, cards, dice, pickpocketing, tags, package runs), buy a first business, meet contacts who give you jobs, and earn **Reputation**. Rep unlocks better jobs, weapons and businesses. With money, rep and a weapon you start taking **turf**: city blocks held by a rival crew. Turf you hold pays protection income and makes your businesses safer; rivals try to take it back. The police watch all of it: the louder you are (gunfire, assaults, car theft in view), the harder they come.

An hour of play: take a job or two from contacts, collect from your businesses, upgrade one, defend a block a rival is pushing on, hustle between, push into a new block.

### World: one fixed city

- The run seed goes away as a layout source. The world is laid out from one fixed **world seed** (a constant) so places become landmarks you learn. Placement moves from "draw from one shared RNG in order" (#77) to a **registry of named places**: each place has a stable id, a kind, and a position found once from the map and then stored (in a generated data file the build checks in, or computed deterministically per place id). Adding a place never moves another.
- **Map coverage:** Milestone 1 grows the bounding box modestly (to about 1.5 to 2 times today's area) to give room for a rival's turf and a car chase. Milestone 2 goes to the whole LES with chunked loading (below).
- **Chunks:** the city is split into a grid of tiles (about 150 to 200 m). Each tile's buildings, signs, lamps, props and gameplay objects are built as a group. Tiles near the player are fully active; mid-distance tiles are visual only (no scripts processing); far tiles are hidden or reduced (merged low-detail mesh). Ped, traffic, pigeon and cop managers already recycle around the player and keep doing so.
- **Startup:** building the full map from OSM at launch must stay under about 3 s on the dev machine; if it doesn't, the built meshes are cached to the user folder after the first launch.

### Save: one persistent empire

- Save format **version 2**: cash on you, the stash, rep, heat, each crew's standing (neutral, hostile), owned businesses and their levels, turf ownership and control per block, contacts met and jobs done, weapons owned and ammo, the player's position, the time of day, stats. Version 1 saves (per-run) are not migrated: the game says the old run can't carry into the new version and starts a new empire. (Builder's call how to word it; keep the old file as a backup.)
- Autosave as today (every 30 s and on quit), plus after each job and turf change. One save slot in Milestone 1.
- The current "goal reached at $2,000" results screen becomes a **milestone**: the first of several empire milestones (first business, first block, first crew beaten, run the neighbourhood). Reaching the last is the game's ending; play continues after it.

### Money: on you and in the stash

(Proposed by the designer to give "everything on you" a meaning; not yet confirmed by the owner.)

- **Cash on you** is what busts, knockouts and deaths take from. The HUD shows it as today.
- The **stash** is money banked at any business you own (press E: "Stash $X") and, from Milestone 1, at one fixed safe spot. Stashed money can't be lost. Buying businesses, upgrades and weapons can be paid from the stash at a business you own; everywhere else you pay from cash on you.
- The goal line and empire milestones count cash on you plus the stash.

### Reputation

- A single **Rep** number and level (about 10 levels in total; Milestone 1 uses levels 0 to 3). Earned from jobs (most), taking turf, business milestones, and a little from hustles. Lost a little from busts and from hurting bystanders.
- Rep gates: contacts (each contact appears at a rep level), job tiers, weapon purchases, business purchases beyond the bodega.

### Contacts and jobs

- A **contact** is a named original character standing somewhere on the map (like today's courier), with a portrait-free text voice: a short greeting and job briefings. Milestone 1 has two contacts. Each offers jobs from a list; one job is offered at a time; a job can be declined.
- Jobs are **data**, not code per job: a job definition says its type, start, objective places, timers, pay, rep, heat and what spawns. A small set of **job types** covers most jobs:
  - *Delivery* (exists: the courier's package run): carry something to a place in time.
  - *Getaway / drive*: get a car, pick someone up, lose any pursuit, drop off.
  - *Collect*: lean on a shop owner in rival turf for money; may turn into a fight.
  - *Beat-down*: find a named rival and put them down (melee); witnesses add heat.
  - *Steal to order*: steal a specific kind of car and bring it to a garage.
  - *Defend*: hold a spot for N seconds against a rival push.
- Milestone 1 ships five jobs across the two contacts using at least four of these types. Each job has an autotest path that completes it.

### Turf

- The map is split into **blocks** (the city blocks between streets, from the road grid), grouped into **turf zones** of a few blocks each. Each zone has an owner (a rival crew, nobody, or you) and a **control** value 0 to 100.
- **Taking a zone:** drive control from the owner to you by (a) beating the crew's corner guys in the zone (a turf fight), (b) completing jobs there, (c) owning a business there. At 100 the zone flips to you. Neutral zones are taken by owning a business and doing work there.
- **Holding a zone:** a zone you own pays protection income into a collection point (like a business register) and lowers heat gain for hustles there a little. Rival crews periodically **push** on a zone you hold that borders theirs: a timed event, shown on the map, where their guys gather; ignore it and control drops; beat them and it holds. Pushes are rarer at night or right after you defended.
- Milestone 1: one rival crew, three or four zones on its side of the map, plus a few neutral ones.

### Rival crews

- Two or three **original crews** (Milestone 1: one), each with a name, a colour and a simple look (an outfit tint and an accessory on the shared character rig), a home zone, and a preferred weapon mix.
- Crew members on the street are **enemies** with health, a melee or pistol loadout, perception (sight cone, hearing gunshots) and simple behaviour: idle on corners, threaten, fight, flee when hurt, call friends within range.
- **When they turn on you:** each crew has a hostility rep threshold (the first crew: rep 2). Below it, they ignore you in their turf unless you provoke them. At or above it, they attack you on sight inside their turf. Attacking any member, doing a job against them, or pushing on their zones makes that crew hostile everywhere for good (saved per crew). Early hustles and the first contact sit outside rival turf.
- Crews and police dislike each other but don't fight in Milestone 1 (the builder may add it later).

### Combat

- **Health:** the player has health (100) that regenerates slowly out of combat. Enemies have health by type. Hits briefly stagger. No gore at any point: people fall and, if they don't get up, fade after a while.
- **Knocked out vs killed:** damage from fists and melee weapons **knocks out**: the person is down for a while, then gets up and leaves (enemies, cops) or is out (the player). Damage from a gun **kills**: the person stays down and fades. Whatever the mix of damage, the blow that takes health to zero decides which. Killing adds far more heat than knocking out; killing a cop adds the most and goes straight to the top heat level.
- **The player knocked out** (by melee, from rivals or cops): you come to where you fell after a few seconds, or are busted if a cop did it while you're Wanted. A knockout by a rival costs the goods in your hands and a share of the cash on you (builder's call, about a quarter); you keep your weapons.
- **The player killed** (by gunfire): you wake at the nearest owned business or the safe spot and lose **everything on you**: all cash on you, goods, weapons and ammo. The stash, businesses, turf and rep are kept. No permadeath.
- **Busted** (as today, by a cop catching you while Wanted or worse): half the cash on you, the goods in your hands, and the weapons on you.
- **Melee:** fists (combo of 2 to 3 hits), brass knuckles (faster, more damage), bat and pipe (slower, wider, knockdown). Light attack, a block or dodge, and a takedown on a staggered target. Melee weapons have durability or not: builder's call (lean no).
- **Guns:** Milestone 1 has one handgun with a magazine and reserve ammo, bought from a contact at rep 2 or found on a downed rival. **Aiming:** hold aim to lock on to the nearest threat in view (cycle with a button or flick), or free-aim over the shoulder with a crosshair; firing without aiming shoots straight ahead. Hitscan with a short tracer and muzzle flash; damage falls off with range. Later milestones add a shotgun, an SMG, and maybe a revolver.
- **Weapons in hand:** the player carries one melee weapon and one gun, plus fists; a weapon wheel or quick-switch keys.
- **Consequences:** firing a gun adds a lot of heat and alerts everyone within a large radius; assaulting someone adds heat; downing a cop adds the most heat and escalates. Pedestrians flee from fights and gunfire (extends today's run-from-crime).

### Police

- Keeps today's heat levels and foot cops, patrol car, sighting and laying low. Adds (all in Milestone 1):
  - A fifth level above Hunted for gunfire and downing cops: more patrol cars, cops with handguns.
  - Cops fight back: foot cops use batons (melee) up to Hunted and draw handguns at the new top level, which attacking or shooting at a cop reaches at once.
  - Patrol cars chase you when you drive, try to box you in, and you can lose them by breaking line of sight for long enough.
  - Busts happen when a cop catches you on foot (as today) or when your car is boxed in and you're pulled out.

### Driving

- Any parked car can be broken into (as today) **or** stolen and driven; traffic cars can be carjacked (heat, the driver flees). Entering and exiting have short animations or fades.
- Arcade handling: grip with mild drift, a handbrake turn, damage that degrades handling, then smoke, then a wreck you must leave. Collisions with props and pedestrians are forgiving (pedestrians dodge; hitting one is heat and rep loss).
- Camera: a chase camera behind the car with speed-based distance and FOV.
- Traffic reacts: honks (exists), brakes, swerves.
- The patrol car and new police cars pursue.
- Today's Kenney truck models are reused; more CC0 car models are added for variety.

### Management

- Businesses (bodega, laundromat, pizzeria, plus new ones in later milestones) get **two upgrade levels** each (bigger register, faster income, a lay-low perk), bought at the business.
- A **ledger** screen in the pause menu: what you own, income per minute, registers waiting, turf held and under threat.
- Protection income from turf collects at a point per zone.
- Milestone 3: hire **crew members** of your own to guard a zone or a business (reduces push success), paid per day.

### UI

- **Map screen** (new): the neighbourhood drawn from the road grid, with zones tinted by owner, your businesses, contacts, active job objectives, pushes in progress, and a player marker; zoom and pan; set a waypoint.
- **Minimap** (new): a small rotating map in a corner showing streets, the waypoint, cops, enemies in combat and objectives. The top arrow stays as an option.
- **HUD:** health bar near cash; weapon and ammo; rep level and progress; job objective text and timer; the existing heat bar (with its new top level), cop alert, goal line (becomes the next empire milestone).
- **Title screen** (#95): Continue, New Empire, Settings, Quit, over a live view of the city.
- All new text goes through one place, so a later translation pass is possible (not required now).

### Art and audio direction

- Keep the current look: OSM brick tenements, the facade shader with traced shop interiors, the street shader, day and night, rain.
- (Replaced since: people are Microsoft Rocketbox avatars and the player is made in the character creator; the mannequin is gone.) Characters stay on the shared mannequin rig, differentiated by outfit tints and simple accessories (hats, jackets, bags), with a CC0 or CC-BY animation set added for melee swings, punches, pistol aim and fire, hit reactions, falls, car entry and exit. The builder picks the source; candidates include Quaternius' CC0 animation library, retargeted to the rig.
- Weapons: simple CC0 or hand-built low-poly models (bat, pipe, knuckles, handgun).
- Audio: CC0 effects for punches, swings, gunshots (with distance falloff), car engine, skids, doors and impacts. Music remains out of scope.

## Milestones

| Milestone | Contents |
|---|---|
| **M0: Seams** | Business and place registry (#76), placement that doesn't depend on draw order (#77), shared hustle rules (#78), split debug_tools (#79); fixed world seed; save v2 with v1 handling. No new gameplay; everything still passes. |
| **M1: Slice** | Map 1.5 to 2 times today's; health, knockouts and deaths; the stash; fists, knuckles, bat, one handgun with lock-on and free aim; enemies; cops with batons and, at the new top heat level, handguns; one rival crew with 3 or 4 zones and its hostility rule; turf control, pushes and protection income; two contacts and five jobs; driving with patrol-car pursuit; rep 0 to 3; map screen and minimap; title screen; business upgrades and ledger. |
| **M2: The whole neighbourhood** | Chunked loading; the full LES bounding box; three crews; more traffic variety; performance pass. |
| **M3: Depth** | More contacts (4 to 6), 20 or more jobs, own crew, more weapons (shotgun, SMG), more businesses, crew-versus-police fights. |
| **M4: Ending and polish** | The empire milestones through to running the neighbourhood, balance, accessibility and settings pass, a release export. |

## Testing

- Every rule (damage, knockout versus kill, what each outcome takes, the stash, crew hostility, heat per act, control gain, push timing, job state machine, rep thresholds, save v2 round trip) gets unit tests in `tests/test_*.gd`.
- The autotest gains steps for each new system: drive a car a set distance and get out; win a fist fight; down an enemy with the handgun using lock-on; complete each of the five jobs; flip a zone; survive a push; upgrade a business; save and continue with turf and weapons intact (continue check).
- Screenshot poses for each new visual: a brawl, aiming with lock-on, driving at speed at night, the map screen, the minimap, a push in progress.
- `-Bench` gains a driving bench (a scripted drive through the busiest streets) alongside the current street bench. The M2 performance target: no worse than today's street bench at the full map size.

## Left to the builder

- Exact numbers: health, damage, ammo, prices, rep thresholds, control rates, push frequency (start from the existing economy: hustles earn about $60 to $300 a minute).
- Names and short lines for crews, contacts, jobs and new businesses (original, no real groups).
- The animation source and how it is retargeted.
- Whether vehicles use `VehicleBody3D` or a custom arcade body; what gives the best arcade feel at 60 fps.
- Tile size and level-of-detail scheme for chunks.
- The job definition format (Godot `Resource`, JSON in `data/`, or GDScript dictionaries).
