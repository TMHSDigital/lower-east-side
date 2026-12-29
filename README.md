<div align="center">

<img src=".github/assets/banner.jpg" alt="A green street sign that says Lower East Side, over a night chase in the rain: a patrol car with its lights on behind a black sedan, by a lit noodle house with washing on the fire escape above it" width="100%" />

<br />
<br />

[![Tests](https://img.shields.io/github/actions/workflow/status/TMHSDigital/lower-east-side/tests.yml?branch=main&style=flat-square&label=tests&labelColor=0a0a0e)](https://github.com/TMHSDigital/lower-east-side/actions/workflows/tests.yml)
[![Godot](https://img.shields.io/badge/Godot-4.5%2B-478cbf?style=flat-square&logo=godotengine&logoColor=white&labelColor=0a0a0e)](https://godotengine.org)
[![Code: GDScript](https://img.shields.io/badge/code-GDScript%20%2B%20shaders-2eaa5a?style=flat-square&labelColor=0a0a0e)](lower_east_side/scripts)
[![Map data: ODbL](https://img.shields.io/badge/map%20data-OpenStreetMap%20ODbL-7ebc6f?style=flat-square&labelColor=0a0a0e)](https://www.openstreetmap.org/copyright)
[![License: all rights reserved](https://img.shields.io/badge/license-all%20rights%20reserved-e8c547?style=flat-square&labelColor=0a0a0e)](LICENSE)

**A small open-world crime game set on the real streets of Manhattan's Lower East Side.**<br />
Break into cars, work the card table, buy the corner grocery, and stay one step ahead of the cops.<br />
The streets are real. The shops, the brands and the people are invented.

[**Website**](https://tmhsdigital.github.io/lower-east-side/) ·
[Screenshots](#screenshots) ·
[The hustle](#the-hustle) ·
[Quick start](#quick-start) ·
[How it works](#how-it-works) ·
[Tests](#tests) ·
[Roadmap](#roadmap) ·
[Contributing](#contributing)

</div>

<br />

<a id="screenshots"></a>

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/chase.gif" alt="Moving picture: on a rainy night, a patrol car with red and blue lights follows a black sedan up Allen Street, past lit shops and fire escapes with laundry" width="100%" />
      <sub><b>Lights in the mirror.</b> Drive while you are Wanted and the patrol cars come after you. Get out of their sight and stay there.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/smash.gif" alt="Moving picture: a purple pickup truck drives along the sidewalk past a fish market and a bakery, sends a fruit stand flying and scares up the pigeons" width="100%" />
      <sub><b>Not a parking spot.</b> Cars knock over what stands on the sidewalk. Fruit stands and newspaper boxes fly, lamps bend, and each hit costs you speed.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/flat.gif" alt="Moving picture: at night, a dark red sedan drives past a pizzeria and other lit shops on a bare rear rim that throws sparks" width="100%" />
      <sub><b>Flat tire.</b> Police bullets, a curb or a hydrant can burst one. Drive on long enough and the bare rim throws sparks.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/corner.jpg" alt="At night, the player in front of a grocery that has no name on its sign, with a green fruit stand on the sidewalk and beer and phone card ads in the window" width="100%" />
      <sub><b>No sign needed.</b> About two hundred shops have names of their own, and a few never bothered. Where there is room, the goods stand out on the sidewalk.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/laundry.jpg" alt="Looking up at a red brick house: washing hangs from every landing of its fire escape, and more dries on a rack at a window" width="100%" />
      <sub><b>Somebody lives here.</b> Laundry on the fire escapes, flower boxes, air conditioners, and people at the windows. Some blocks are busier than others.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/roof.jpg" alt="Tar roofs with TV antennas and skylights at dusk, with lit shops on the street below and towers behind" width="100%" />
      <sub><b>Up on the roof.</b> Antennas, vents, chimneys, and here and there the folding chairs somebody carried up.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/fight.gif" alt="Moving picture: outside a lit discount store, the player fights two rivals in teal; one runs off and one goes down" width="100%" />
      <sub><b>Two against one.</b> A punch counts when it lands. Three quick ones stagger, and one more puts them down.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/dice.gif" alt="Moving picture: the player kneels at a stoop and throws dice; a five and a two win $25" width="100%" />
      <sub><b>Street dice.</b> A dice game on a stoop: 7 or 11 wins, 2, 3 or 12 loses, anything else is the point.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/bodega.jpg" alt="The player stands in front of Tres Lunas Grocery after dark; a prompt offers to buy it for $600" width="100%" />
      <sub><b>Tres Lunas Grocery.</b> $600 and it is yours, with somebody in an apron behind the counter.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/barber.jpg" alt="A lit barber shop at night: a barber at work on a customer in a cape, seen through the window; a flower box above and trash bags at the curb" width="100%" />
      <sub><b>Open late.</b> Every shop has a door that fits its trade, and there are people inside.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/lenny.jpg" alt="The player talks to Lenny Two-Carts, a courier in a plaid shirt with a hand truck full of boxes; laundry hangs on the fire escapes across the avenue" width="100%" />
      <sub><b>Lenny Two-Carts.</b> Your first contact. He has boxes that need to be somewhere else.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/cards.jpg" alt="The player at a folding card table on the sidewalk; a timing bar asks to press E in the green zone" width="100%" />
      <sub><b>Find the Queen.</b> Stop the needle on the green to win, or on the yellow for the big payout.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/hydrant.jpg" alt="People stand on the sidewalk in front of a bakery and a fish market, around an open hydrant that sprays water across the street" width="100%" />
      <sub><b>Heat wave.</b> On hot days somebody opens a hydrant, and the block comes out to stand around it.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/night.gif" alt="Moving picture: on a rainy night, the player walks past the lit windows of a fish market and a bakery, with a fruit stand behind them" width="100%" />
      <sub><b>After dark.</b> Lamps, neon and lit windows shine on the street, and fewer people see what you do.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src=".github/assets/tag.jpg" alt="The player sprays a large pink and orange KRUMB tag on a white shop gate" width="100%" />
      <sub><b>Putting up a tag.</b> The KRUMB crew wants its name up, and pays by the gate.</sub>
    </td>
    <td width="50%" valign="top">
      <img src=".github/assets/creator.jpg" alt="The character creator: the player on the sidewalk beside a menu of shirts, jackets and jeans to choose from" width="100%" />
      <sub><b>The thrift shop.</b> Face, build, hair, skin and clothes: you make your own character on a real block of the map.</sub>
    </td>
  </tr>
</table>

<a id="the-hustle"></a>

## The hustle

You start with nothing. The game opens on its title screen, over a slow look down the street a run starts on: **Continue** picks up your saved run (it shows your cash on you, the stash, your rep level, the businesses you own, the blocks you hold and the time played), **New Empire** starts over in the character creator (with a run saved, it asks first), **Credits** names everybody whose work is in the game, and **Settings** and **Quit** do what they say. Keys, mouse and a controller all work there. A new run starts facing the first car worth breaking into, with one short line at a time to say what to do next.

The character creator stands on a real block of the map with three shops side by side: the **barber** has a mirror for the face, the build and the hair, the **pharmacy** changes the skin and the eyes, and the **thrift shop** has the clothes. Random and Undo help along, and **Start** begins the run from anywhere in it. Only then is an old save set aside as `save_backup.json`; going back to the title keeps the old run. It works with the keyboard alone, with a mouse, or with a controller alone.

During a run, the barbers and thrift shops marked **OPEN** (pink dots on the map) sell haircuts, brows and clothes for the cash on you. Trying things on is free, Buy asks before it takes the money, and leaving puts your own clothes back; what you bought stays yours. They let nobody in who is Wanted, has a cop close by, carries goods or is on a job against the clock. A run saved before there was a character creator gets the whole creator once, for free, at its first barber.

Then build an empire, one **milestone** at a time. The line under the heat, top right, shows the next one and how close you are ("NEXT  Established: $1,540 / $2,000"):

1. **First business**: own a business.
2. **Established**: own a business and have $2,000, the stash counted. The run summary comes up (your time, best time, busts and how you played), and the game goes on.
3. **First block**: hold a zone of turf.

Each milestone shows a banner and a toast once, the first time, and saves the run. Two more, **Crew beaten** and **Run the neighborhood**, come in later milestones of the build.

| Hustle | How it works | Pays |
|---|---|---|
| **Car break-ins** | Walk up to a parked car and press E. You come away with a car stereo, a camcorder, a cassette player, a pager or a sunglasses case. The car is back 75 seconds later. About one car in four has a blinking red alarm light: it gives a camcorder or a pager, but the alarm adds more than twice the heat. | Loot to sell |
| **The fence** | He works out of Goldfinch Pawn & Gold. Sell whatever you're carrying, no questions asked. He's a long walk from where you start. Every 3 minutes he asks for one item and pays double for it; his prompt says which. | $60 to $440 an item |
| **Find the Queen** | A street card game with a timing bar. Green wins, yellow wins big, anything else loses. It draws heat, more on a loss than a win, and the dealer won't play while the cops are after you. | $55, or $90 on yellow |
| **Street dice** | A dice game on a stoop. Pick a stake of $25, $50 or $100, then roll two dice: 7 or 11 wins, 2, 3 or 12 loses, and any other total is the point, rolled again until it comes back (win) or a 7 (lose). Win or lose, it draws heat, and nobody plays while the cops are after you. | Your stake, or you lose it |
| **Package runs** | Lenny Two-Carts, the courier on the sidewalk, is your first contact. Press E to talk and he offers a package run; press E again to take it, or walk away to pass. He names a drop-off 120 to 300 m away: get there before the clock runs out (the HUD shows the objective and the time left, the arrow shows the way) and the package is delivered. It draws a little heat, he won't deal while the cops are after you, and there's one job at a time, with 45 seconds between his runs. Late, knocked out or busted, the package is gone and there's no pay. | $120 to $200, more for the longer runs, and a little rep |
| **Contacts and jobs** | Contacts are people around the neighborhood who give out jobs. Talk to one (E) to hear what they have, E again to take it, walk off to pass. One job at a time; while you're on one, other contacts tell you to come back. A job can have a time limit, and fails if the clock runs out or you go down or get busted: no pay, but you can take it again. Done, it pays to the cash on you, adds rep and saves the game. A second contact, Dot Varga, only shows up once you reach rep level 2. A job you were on when the game saved is dropped when you continue, and a message says so (the contact offers it again).<br><br>**Lenny Two-Carts** (the courier): package runs from the start; at rep level 1 a **special order**: steal one particular parked truck, orange with white stripes (the arrow shows it), and drive it to Brisk Auto Body within 4 minutes, in one piece (a wreck fails it); at rep level 2 **back rent**: stand in the doorway of a shop in Vesper Boys turf for a few seconds till the owner pays, unless he calls two of the crew, who you put down first.<br>**Dot Varga**: at rep level 2 a **beat-down**: find Wick Danner, a Vesper Boy with his name over his head, and put him down (fists pay in full; a gun kills him, pays half and brings the heat of a killing); at rep level 3 **stand your ground**: hold a spot in a zone you hold for a minute while the crew comes at you in waves (leave the spot and the minute starts again). She won't offer it while you hold no zone. The back rent and the beat-down are jobs against the Vesper Boys: take one and the crew is hostile everywhere for good. | Package runs $120 to $200; the other jobs $550 to $1,250 (about two and a half times what hustling makes in the same time), +40 rep each (the defense also counts as a push held) |
| **Pickpocketing** | Come up behind or beside someone strolling the sidewalk and press E to lift their wallet. Not from the front, not on someone running, and each person has a 3-minute cooldown. Hang about in front of someone, or by someone you've already robbed, and the game tells you why there's no wallet. It draws a little heat; one time in four they notice and run, which adds more, and more again with a cop close by. The slowest money in the game, but the heat fades faster than it builds. | $10 to $30 |
| **Graffiti tags** | A street crew called KRUMB wants its name up. Ten shut shop gates around the map are marked with chalk and a spray can. Stand at one and press E: spraying takes 2.5 seconds, with a hiss and a bar, and walking off or a cop coming close stops it. The HUD shows how many gates the crew has left, and the arrow points to the nearest one once there's nothing more pressing. It draws a little heat, more if someone sees it. The tag stays on the gate for the rest of the run. | $40 to $80, more on the wide streets, and $150 for tagging every gate |
| **The bodega** | Tres Lunas Grocery, on the corner. Buy it for $600. The register fills by $14 every 15 seconds, up to $400. Come back and collect. | $42 a minute after upkeep |
| **The laundromat** | Bluebird Laundromat. Buy it for $1,500 once the bodega is yours. The register fills by $25 every 15 seconds, up to $1,000. | $75 a minute after upkeep |
| **The stash** | Press G (d-pad down) at a business you own, or at the steel LOCKUP door near where you start, to bank all the cash on you. Hold it for 0.6 seconds to take the whole stash back out. A bust takes half your cash on you and never touches the stash; the Established milestone counts both. The HUD shows STASH under your cash. For now buying a business is paid from cash on you, so take your money out first; upgrades can take from the stash. | Safe money |
| **Reputation** | Your name on the street, shown as REP level and progress above the health bar. Hustles earn a little (sells, card and dice wins, deliveries, wallets, tags), buying a business earns more, and a bust (-15) or hurting a civilian (-5) costs. Levels start at 100, 300 and 700 rep and each shows a banner. | Standing |
| **Turf** | The map is cut into turf zones of a few city blocks each. A rival crew, the **Vesper Boys** (in teal jackets and hoodies), holds four zones in the middle of the east side, well away from where you start; a toast says when you step into or out of their turf. Take a zone and it's yours: a banner, +60 rep. Hustles in a zone you hold draw a quarter less heat: car break-ins, pickpocketing (a mark who notices and shouts too), tags, the card game and street dice. Gunfire, fights, car theft, carjacking and killings don't get the cut, and nor do jobs or package runs. In their zones each of their corner guys you put down moves the zone +15 your way, and owning a business there +40, until it reaches 100. A zone nobody holds is yours once you own a business there and do work there (a business and a job, or two jobs); businesses alone, however many, get it only halfway. A package run delivered in a zone nobody holds counts a quarter (four packages take it, or a business and two packages), but not in a crew's; the back rent and the beat-down count toward the zone they're done in (+25 control). | Turf and rep |
| **Protection** | Every zone you hold has a PROTECTION point on a sidewalk near its middle: the blocks pay $6 a minute into it, up to $60. All your zones together pay at most $70 a minute, so past eleven zones each one pays a bit less. Press E there to collect it into the cash on you. The arrow points to one worth collecting once nothing more pressing is on. Lose the zone and what was waiting goes with it. | Income from turf |
| **The pizzeria** | Pizzeria Zagarella. Buy it for $2,500 once the laundromat is yours. The register fills by $42 every 15 seconds, up to $2,000. | $126 a minute after upkeep |
| **Upkeep** | Once a day (8 minutes of play) each business you own pays its bills from its register: a quarter of what it earns in a day, so $112 for a new bodega, and more as you upgrade. If the register is short the rest is owed, never more than one day's worth, and what the business makes next pays it off first. Upkeep never touches the cash on you or the stash, and you never lose a business over it. One message a day says what was paid and owed. A business you've just bought gets at least one full day before its first bill. | Costs you, a little |
| **Upgrades** | Every business you own has two upgrades, bought at its door: hold E (X) for a second, one level at a time. Level 2 costs $300 at the bodega, $450 at the laundromat and $750 at the pizzeria, and makes the register hold half as much again and pay a quarter more each time (the bodega: up to $600, $18 every 15 seconds). Level 3 costs the full price and makes laying low there cool heat six times as fast instead of four, keeping level 2's register and income. The prompt shows the next level's price and what it does. You pay from the cash on you first, then the stash. Each upgrade is +25 rep. An upgraded storefront's sign changes color (gold at level 2, mint at level 3) and its title shows LV 2 or LV 3. | Bigger income, a better hideout |
| **The ledger** | A second tab in the pause menu (Esc, then Ledger): every business you own with its level, income a minute after upkeep, what's in its register and any upkeep it owes; every zone you hold with its control and any push on it, with the time left; the protection money waiting; and your cash on you, stash and total income a minute after upkeep. | Your empire at a glance |
| **The map** | Press M (Back on a controller) for the full map; the game pauses while it's up, and M, Esc or B closes it. It shows the streets, each block washed in the color of whoever holds it (gold for you, teal for the Vesper Boys, faint for nobody), your businesses and the ones for sale, the contacts you're known to, the job's next stop, a push on your turf (its blocks pulse red), protection money waiting, the LOCKUP and you, pointing the way the camera looks. A small key in the corner names the marks. Zoom with the mouse wheel or +/- (LB/RB or the triggers), pan by dragging or with WASD, the arrows or the left stick. Click to set a waypoint, click it again to clear it (A at the cross in the middle on a controller). A waypoint comes before everything else the arrow would show, a push or a job included, and clears itself once you're within 10 m. It isn't saved. | Find your way |
| **The minimap** | A small map in the bottom-left corner, 120 m round you each way, turned so the way the camera looks is up: the streets and the turf colors, a push on your turf, cops and patrol cars (blue dots), anyone fighting you (red dots), the job's next stop (orange) and where the arrow points (a yellow pin, held to the edge when it's further off). It stays up while you drive. | Your surroundings |

### Heat

Every crime raises your **heat**. It starts to cool 6 seconds after your last one; once you are Wanted, not before the first cop has reached you (or half a minute has gone by). At **night** there are fewer eyes on the street, and crimes add a quarter less heat. To shed it faster, **lay low** in a business you own: stand at its door and heat cools four times as fast (six times at a level 3 business), straight away, unless a cop is within 15 m.

| Heat | Status | What happens |
|---|---|---|
| 0 to 24 | **Calm** | Nobody's watching. |
| 25 to 49 | **Noticed** | People are starting to look. |
| 50 to 74 | **Wanted** | Two cops on foot come looking for you, with batons. |
| 75 to 99 | **Hunted** | Four cops in the area. |
| 100 and up | **Manhunt** | Five cops, and they draw handguns. In the open they put you down in 6 to 8 seconds, longer if you run; their first shots are the wildest. |

Ordinary crimes stop short of a Manhunt. Hitting a cop, or shooting at one, is a **Manhunt** at once; killing one sends the heat to the top (150), so it lasts. Gunshots (28 heat each, day or night) and killings (40) can push you into one too.

### Fighting

Your health bar sits bottom right, under your rep and over the weapon in your hand. Left mouse (RB) punches or swings; three quick presses make a combo, the third hit (or any bat hit) staggers, and a blow on a staggered target is a takedown. A blow counts when the fist arrives, not when you press: whoever steps back in time is missed. What you fight with is in your hand to see, and in theirs. Hold C (LB) to raise your guard: melee blows land at half and you move slowly. Health comes back by itself, 4 a second, once you've gone 6 seconds without a hit. You start with your fists. **Lenny** sells brass knuckles ($80) and, from rep level 1, a bat ($120); **Dot** sells a handgun ($600, from rep level 2) and its rounds ($60 for a magazine of 12, until you carry the 60 you can). When a contact has something for you, their prompt shows a second line ("Hold E: Buy KNUCKLES ($80)"): hold E (X) for a second to buy it, paid from the cash on you. They don't sell you what you already carry, or knuckles once you have the bat. A rival with a gun drops it when you put them down: walk over it to pick it up (the gun if you have none, and a magazine of rounds); it's gone after a minute. Cops don't drop theirs. Z / Q switch weapons; hold right mouse to aim and lock on, Tab to switch target, left mouse to fire, R to reload. A bust or a gunshot death takes every weapon and round.

### Rival crew

The Vesper Boys stand on the corners of their zones in twos, two to four to a zone, most with fists, knuckles or a bat and about one in three with a handgun. They show up as you come within about 120 m of their turf and are gone once you're 160 m off; a corner you clear fills again after 45 seconds. While your rep is under level 2 they leave you be, even on their corners; from rep level 2 they come for you on sight inside the zone they stand in. Hit any one of them and the whole crew is against you for good, anywhere you meet them, and that is saved with the run. Knocked out, they get up after a while and walk off; shot, they stay down. Lose a zone to you and its guys walk off.

**Pushes.** Every few minutes the Vesper Boys push on one of your zones that borders theirs: a toast says where ("The Vesper Boys are moving on Ridge Street (240 m)"), a PUSH ON YOUR TURF banner shows, and the arrow points to them with the time left, before anything else, even a job. Three to five of them gather on open ground in the middle of the zone for 90 seconds, and they've come to fight. Every second they stand there the zone loses a point of control, whether you're there or not. Put them all down (or run them off) and you hold it: TURF HELD, +30 rep, and the zone is back at 100. Let its control reach 0 and the zone is theirs again. Pushes come less often at night and for five minutes after you beat one, and never while none of your zones touches theirs. A push in progress is not saved.

Below Wanted, cops leave you be, and those who came for you walk off. From Wanted up they come for you and **fight back**: a baton up close, and in a Manhunt a handgun from a few meters off. A cop you knock out gets up after 15 seconds and, if the heat is still on, comes after you again.

If a cop catches you while you're Wanted or worse, you're **busted**: they take half the cash on you (not your stash), any goods in your hands and every weapon, and your heat resets.

When your health runs out, what you lose depends on the blow. A **knockout** (fists, melee) costs a quarter of the cash on you and the goods; you lie there 4 seconds, then get up where you fell at half health with your weapons. A cop's knockout while you're Wanted or worse is a bust instead. A **gunshot death** costs all the cash on you, the goods, every weapon and round; you wake at full health at the nearest business you own, or the lockup. The stash is never touched. Either way the police lose interest: your heat is gone. Any job or package in progress fails when you go down. A cop has to stay within arm's reach for a little over a second to make the arrest: the screen edges glow red and a **COP ON YOU: RUN!** meter fills while it happens, and red arrows at the screen edge point to cops close by but out of view.

A black-and-white **patrol car** cruises the streets. Once you're Noticed, if it sees you within 30 m it lights up, whoops its siren and keeps your heat from cooling for a while. A sighting adds a little heat, but never a whole level, and at most once every 20 seconds. From Wanted up it heads your way and drops cops off at the curb.

People on the sidewalk run from trouble: a break-in within 12 m, or you with the cops on your tail. If someone was within 8 m of a break-in, a pickpocketing or a tag, they are a **witness** and add +5 heat (less at night), once per crime however many saw it.

### Driving

Any parked car can still be broken into with E, or **stolen with F** and driven off (+18 heat, a little more than a break-in, less at night, and its alarm goes off if it has one). A car in traffic that has stopped or is crawling can be **carjacked** with F (+30 heat, less at night): the driver jumps out and runs. Inside, the chase camera sits behind the car, pulling back and widening as you speed up; the mouse or right stick looks around and the view swings back behind once you drive on. The tires hold only so much: at town speed the car turns in its own street, but fast it runs wide, squealing, so brake for the corner. The body leans in turns and dips under the brakes, and the handbrake swings the back round for a tight turn. Walls and other cars don't stop you dead: you scrape along them, but a hard knock dents the car, breaks glass and damages it, and it then drives slower and slides more, smokes below 40%, and at 0 is a wreck that won't move: get out. The HUD shows your speed in MPH and the car's condition. You can't punch or shoot from the wheel.

**Flat tires.** Armed police shoot at your tires in a manhunt: the first bullets rarely find one, but the longer they keep hitting the car, the likelier it gets. Hitting a curb, a hydrant or a wall at high speed can burst one too; ordinary bumps and curb hops never do. A flat goes with a bang and a hiss, wobbles and flaps, and FLAT stands next to your speed. The car pulls a little to that side, is slower and brakes worse, but it still drives; two flats are much worse. After a while the bare rim scrapes along in a shower of sparks. To fix it, stop in front of **Brisk Auto Body** (it is on the map) and press E at the wheel: $40 a tire. Or take another car. It works the other way round as well: shoot out a tire of a patrol car and it drops out of the chase, though the shots bring more heat.

**Car chases.** Drive while you're Wanted or worse and the patrol car comes after you: faster than traffic, always turning your way, passing cars in its lane, and once it's close with a clear line it leaves the lane to pull alongside or nose into you. A ram at speed knocks a little off your car's health. Hunted brings a second patrol car and a Manhunt a third, from out of view at least 120 m off; while you drive, patrol cars out of view get red arrows at the screen edge too. While they're on you your heat doesn't cool. Break line of sight with every patrol car and cop (nobody within 60 m with a clear view of your car) for 12 seconds while Wanted, 20 while Hunted or 30 in a Manhunt and you've **lost them**: the toast says so, heat cools again and the extra cars drive off, until a cop or patrol car runs into you again. Stop with a patrol car up against you (within 4 m, under 1 m/s, for 3 seconds) and you're **boxed in**: pulled out and busted, the same as a bust on foot. Anyone you're fighting can't reach you at the wheel: their blows and bullets hit the car instead, until it's a wreck, and you can always get out of a wreck.

People on the sidewalk jump out of the way of a slow car; at speed there's no time, and running someone down knocks them out and counts as assaulting them (heat and -5 rep). A fighter or a cop you hit takes a beating by how fast you were going, never a killing. Traffic brakes for you and swerves round a car left in its lane. F again gets you out, on the curb side if there's room, else the other side, else the nearest open spot: never inside a wall. A car you leave stays where you left it until you're far away. Jump out of one that is still rolling, and whoever it hits is on you. Above about 13 mph you hit the street in a roll and it hurts, the more the faster you went; at 56 mph it costs two thirds of your health, though a jump alone never knocks you out. Cars at the curb and in traffic rock and dent when you run into them. What stands on the sidewalk goes flying: pay phones, mailboxes, newspaper boxes, meters, trash and old furniture. Each hit costs a little speed. Lamp posts and street signs bend, and a broken hydrant sends up a fountain. A car flipped onto its side or roof is put back on its wheels after 3 seconds, and the edge of the map stops a car as it stops you. Saving at the wheel puts you back on foot beside where the car was.

<a id="quick-start"></a>

## Quick start

You need permission to run the current version (see [License and credits](#license)). With it:

1. Install [Godot 4.5 or later](https://godotengine.org/download) (the standard build, not .NET).
2. Clone the repo and open `lower_east_side/project.godot` in Godot.
3. Press **F5**.

The map ships with the repo, so the game runs offline. If `data/les.json` is missing, it downloads the same area from OpenStreetMap on first run and caches it. If that download fails, press R to try again.

| Action | Keyboard and mouse | Controller |
|---|---|---|
| Move | WASD | Left stick |
| Look | Mouse | Right stick |
| Sprint | Shift | Click the left stick |
| Jump | Space | A |
| Use, steal, buy | E | X |
| Stash cash (hold to take it out) | G | D-pad down |
| Buy a weapon or rounds from a contact (hold) | E | X |
| Upgrade a business you own (hold) | E | X |
| Previous / next weapon | Z / Q | D-pad left / right |
| Punch or swing (three quick presses make a combo) | Left mouse | RB |
| Block (hold) | C | LB |
| Aim the gun (hold: locks on to the nearest target in view) | Right mouse | LT |
| Fire (from the hip when not aiming) | Left mouse, with the gun out | RT |
| Reload | R | B |
| Switch target while aiming | Tab | Click the right stick |
| Get into a car (steal, carjack) or out of it | F | Y |
| Drive: gas, brake and reverse, steer | W / S, A / D | Left stick, or RT gas and LT brake |
| Handbrake (in a car) | Space | A |
| Map (pauses; again, or Esc, closes it) | M | Back |
| On the map: zoom | Mouse wheel, + / - | LB / RB, or the triggers |
| On the map: pan | Drag, WASD or the arrows | Left stick |
| On the map: set a waypoint, or clear it | Click, or click on it | A (at the cross in the middle) |
| Pause, settings, the ledger, quit to the title, quit | Esc | Start |
| On the title: choose, select | Arrows or mouse, Enter or click | D-pad, A |
| Fullscreen | F11 | |

The keyboard keys can be changed in the pause menu under Keys: select an action, then press the new key. The pause menu also has three switches: **Top arrow** (the arrow at the top of the screen that points where to go next) and **Minimap**, both on to start with, and **Low graphics**, which draws a coarser picture for a slower machine. The pause menu lists the controls and has the credits too.

You get up to speed and stop over a fraction of a second rather than instantly, and steer only a little in mid-jump. People on foot, cops and rivals too, go round parked cars. On a controller, a slight push of the stick walks slowly. The view widens a little at a sprint. The right stick turns slowly near the middle, for aiming, and at full speed at the rim. The camera keeps clear of walls and passing cars: it pulls in at once when something gets in the way and eases back out afterwards.

The run saves every 30 seconds, at each milestone and when you quit, and Continue on the title picks up where you left off, down to the goods in your hands and your heat. Esc > New run starts over in the character creator after a second press; Start there keeps the old run as `save_backup.json` (if the backup can't be written, nothing changes and the creator says so); Esc > Save and quit to title goes back to the title. The game also pauses when its window loses focus.

<a id="how-it-works"></a>

## How it works

There are no hand-built levels. At startup the game reads an OpenStreetMap export of the whole Lower East Side, from East Houston Street and the Bowery down past Chatham Square to the Brooklyn Bridge and east to the river (about 2.4 km by 1.8 km), and builds the neighborhood from it:

- **More than 2,000 buildings** are extruded from their real footprints, at their mapped height, or 4 to 6 floors when the height isn't mapped. What makes them look lived in (laundry, cables, antennas, goods in front of the shops) is chosen house by house, and only the part near you is built.
- **Streets** are laid at their real widths, with lane markings, and a ring of backdrop blocks closes off the edge of the map on land. On the river side there is a promenade with a railing, the East River and its far shore. You can drive the FDR Drive from Houston Street down to South Street; the rest of it runs overhead, like the Williamsburg, Manhattan and Brooklyn Bridges, which are closed.
- **Gameplay is placed by searching the map**, not by hand. The bodega, laundromat, pizzeria, card table, dice stoop, fence and courier go on open sidewalk at the building line, cars park at the curb, and corner signs go where there's room for the plate.
- **Shops** have a door that fits the trade, with a card behind the glass that says whether they are open, and people inside: somebody behind the counter, a barber at work, now and then a customer. You see them from the street; the ones you can go into are the barbers and thrift shops described above.
- **Rain showers** roll in every few minutes and last a minute or two. The sky goes gray, the streets turn wet and glossy and reflect the street lamps and shop windows, rings spread on the puddles, and the rain hisses. The sky grays a little before a shower and clears a little after. Walkers hurry, and about half of them put up an umbrella. It's only atmosphere: nothing about the game changes in the rain.
- **Traffic** honks at you if you stand in its way on the road (never on the sidewalk): a short double beep after about a second, a longer honk if you stay put. Brake lights glow as cars slow, and an amber blinker flashes before a car turns at a corner. The horn is made in code, with no sound files.
- **The regulars** sit on the stoops, crates and chairs of eight blocks: 22 people, each always the same, out at their own hours. They talk to each other and to whoever comes by, about what you did lately, how you look and what the police are up to, and a line you've heard doesn't come back for at least eight minutes. They look at whoever speaks, make room when you walk up, run from shots, a fight beside them or a car coming at them, and come back when it's quiet. Hurting one costs what hurting any passer-by does, and the block won't speak to you for a while.
- **Mrs. Baptiste** has the third step from the top on Allen Street. Bring her a coffee ($1 from the urn beside the bodega) and she tells you where the nearest patrol car is; for 90 seconds the minimap shows the police however far off they are.
- **Hot days and open hydrants.** Some days are heat waves: the second day of a run, and about two in five after that. Around noon Curtis Boone, who appointed himself water commissioner, opens a hydrant on Ludlow or Norfolk Street, and people come out to stand round it. Cars crawl through the water and come out clean; walk in and it pushes you along and you're wet for a while, which the stoops will mention. Talk to Curtis for a wrench (it opens any hydrant on a hot day, for a little rep and a little heat) and for a spray cap: with the cap on it's legal and runs until evening, without it the city shuts it after about two minutes. Shutting one means holding E, so a press too many while you talk to him does nothing, and opening the same one again soon after costs no more heat. There's pressure for only one at a time.
- **Bystanders** run from trouble: a blow landing within 15 m or a gunshot within 40 m sends walkers running, and pigeons scatter at a shot. You can hurt a walker (30 hp): a hit makes them flinch and run, a second one knocks them down, and they get up after about 6 seconds and run from you; two gunshots kill. Hurting one costs heat once per downing (`assault_civilian`, +12) and 5 rep, and a killing is the kill heat on top. A body fades after a few seconds and someone new turns up on a sidewalk near you, so the streets never empty. Walkers never fight back, and aim lock and swings go for a fighter before a walker.
- **Pigeons** peck about in a few flocks on the sidewalks and corners near you. Sprint past or walk into one, let a car drive close, or bring a chase or a crime nearby, and it bursts up and flies off down the street, then lands again somewhere close a little later. There are fewer at night and none in a shower. It's only atmosphere.
- **One neighborhood, the same every time.** You start on a sidewalk near the middle of the map and everything else is placed around you, each place found from its own fixed generator, so the bodega is where you left it in every run. The weather, the car alarms and the fence's wanted item still change from run to run.

| Script | Job |
|---|---|
| [`main.gd`](lower_east_side/scripts/main.gd) | Loads the map, then places the player, gameplay objects, traffic and pedestrians |
| [`city_builder.gd`](lower_east_side/scripts/city_builder.gd) | OpenStreetMap data to building and street meshes |
| [`placement.gd`](lower_east_side/scripts/placement.gd) | Finds curbside and parking spots |
| [`world/world.gd`](lower_east_side/scripts/world/world.gd) | The fixed world seed and each place's own generator |
| [`world/world_data.gd`](lower_east_side/scripts/world/world_data.gd) | Reads where every place, tag gate and turf zone was baked (`data/places.json`, `data/zones.json`) |
| [`catalog/turf_areas.gd`](lower_east_side/scripts/catalog/turf_areas.gd) | How the newer ground is cut into turf where the streets alone don't decide it: tight blocks near the Bowery, long zones by the river |
| [`catalog/places.gd`](lower_east_side/scripts/catalog/places.gd) | Every place on the map, in placing order, with where it may go |
| [`road_grid.gd`](lower_east_side/scripts/road_grid.gd) | Fast "is this on a street?" lookups |
| [`signs.gd`](lower_east_side/scripts/signs.gd) | Street-corner and shop signs |
| [`crowd.gd`](lower_east_side/scripts/crowd.gd) | Everybody but the player: who plays the pedestrians, the contacts, the rival crew and the cops, read in the background while the city is built |
| [`pedestrian.gd`](lower_east_side/scripts/pedestrian.gd) | People strolling the sidewalks, who follow you around the city and run from crime |
| [`regular.gd`](lower_east_side/scripts/regular.gd), [`world/regulars.gd`](lower_east_side/scripts/world/regulars.gd) | One of the people on the stoops, and all of them: who is out, who speaks and what about. Who they are is in `catalog/regulars.gd`, what they say in `catalog/street_talk.gd`, and `world/stoop.gd` builds the steps |
| [`world/hydrants.gd`](lower_east_side/scripts/world/hydrants.gd), [`world/spray.gd`](lower_east_side/scripts/world/spray.gd) | Open hydrants: who opens and shuts them and what you can do with a wrench and a spray cap; and the water itself |
| [`day_night.gd`](lower_east_side/scripts/day_night.gd) | The 8-minute day: dusk, night with lit windows, dawn |
| [`street_lights.gd`](lower_east_side/scripts/street_lights.gd) | Street lamps that glow at night; only the nearest few are real lights |
| [`world/street_glow.gd`](lower_east_side/scripts/world/street_glow.gd) | The light that lamps, neon and shops throw on the street and the houses, as one map for the whole city |
| [`world/ground.gd`](lower_east_side/scripts/world/ground.gd) | The roadway, the curbs and the sidewalks: a map of how far every spot is from the curb, and the paint and manholes on it (`data/streets.bin`) |
| [`world/dressing.gd`](lower_east_side/scripts/world/dressing.gd) | What fills the streets near you: parked cars, trash, hydrants, fences, awnings, neon, fire escapes, air conditioners, what stands on the roofs, steam |
| [`world/street_kit.gd`](lower_east_side/scripts/world/street_kit.gd) | The pay phones, mailboxes, newspaper boxes, meters and old furniture that `dressing.gd` puts along the curb |
| [`world/knocks.gd`](lower_east_side/scripts/world/knocks.gd), [`world/keeper.gd`](lower_east_side/scripts/world/keeper.gd) | What cars knock over or bend, and how it flies; how the people who work on the sidewalk get out of the way and set up again |
| [`world/doors.gd`](lower_east_side/scripts/world/doors.gd) | Where each storefront has its door |
| [`window_icon.gd`](lower_east_side/scripts/window_icon.gd) | The game's icon on its window and in the taskbar |
| [`cars.gd`](lower_east_side/scripts/cars.gd) | The cars: which models there are, their paint and where their lamps sit |
| [`world/tiles.gd`](lower_east_side/scripts/world/tiles.gd) | How much detail each 160 m tile of the city has, by where the player is |
| [`cop_director.gd`](lower_east_side/scripts/cop_director.gd) | Sends cops in, or away, as your heat changes, runs the patrol cars and the car chase |
| [`patrol_car.gd`](lower_east_side/scripts/patrol_car.gd) | The police cruiser: drives like traffic, spots you when you're Noticed or worse, flashes its lights, whoops its siren, drops cops at the curb, and chases your car |
| [`game_state.gd`](lower_east_side/scripts/game_state.gd) | Cash, heat, busts, run counts and the milestones reached; the `GameState` autoload every script reads |
| [`catalog/milestones.gd`](lower_east_side/scripts/catalog/milestones.gd) | The empire's milestones as data, each with a pure condition on a snapshot of the run |
| [`player.gd`](lower_east_side/scripts/player.gd) | Movement, camera and controller bindings |
| [`hud.gd`](lower_east_side/scripts/hud.gd) | Cash, heat, prompts and the card game's timing bar |
| [`street_dice.gd`](lower_east_side/scripts/street_dice.gd) | The dice stoop; its panel is `dice_panel.gd` and its rules `dice_rules.gd` |
| [`waypoint.gd`](lower_east_side/scripts/waypoint.gd) | The arrow to a push, the job's next step, the fence, a business, a car to break into a hand of cards or a gate to tag |
| [`courier.gd`](lower_east_side/scripts/courier.gd) | The courier, contact 1: his look, the drop-off spots, and the walk, pay and time of a package run |
| [`jobs/contact.gd`](lower_east_side/scripts/jobs/contact.gd), [`jobs/job_runner.gd`](lower_east_side/scripts/jobs/job_runner.gd) | A contact: talking, offering and taking a job, showing up by rep; running the job on: its steps, clock, the people and car it brings, failure and pay |
| [`jobs/job_spawns.gd`](lower_east_side/scripts/jobs/job_spawns.gd), [`world/garage.gd`](lower_east_side/scripts/world/garage.gd) | What a job puts in the world (the special order's truck, crew members coming for you); the body shop door the truck goes to |
| [`catalog/contacts.gd`](lower_east_side/scripts/catalog/contacts.gd), [`catalog/jobs.gd`](lower_east_side/scripts/catalog/jobs.gd) | The contacts and the jobs, as data, with the check that a job's places and step kinds exist |
| [`pickpocket.gd`](lower_east_side/scripts/pickpocket.gd) | Lifting a wallet from someone on the sidewalk |
| [`graffiti.gd`](lower_east_side/scripts/graffiti.gd) | Tag spots: finding the gates, spraying, pay and heat; `shaders/graffiti.gdshader` draws the shutter, chalk and tag |
| [`world/waterfront.gd`](lower_east_side/scripts/world/waterfront.gd), [`catalog/waterfront.gd`](lower_east_side/scripts/catalog/waterfront.gd) | The river side: promenade, railing, water and far shore, the three bridges, the raised FDR, the barriers and the footbridges; where they go, as data |
| [`pigeons.gd`](lower_east_side/scripts/pigeons.gd) | Flocks of pigeons that peck, scatter from runners, cars, chases and crimes, and land again; one MultiMesh, animated by `shaders/pigeon.gdshader` |
| [`weather.gd`](lower_east_side/scripts/weather.gd) | Rain showers: streaks, wet streets, grayer light and the rain sound |
| [`leave.gd`](lower_east_side/scripts/leave.gd) | Closes the game: stops every sound first |
| [`pause_menu.gd`](lower_east_side/scripts/pause_menu.gd) | Pause menu, settings and key rebinding |
| [`world/upkeep.gd`](lower_east_side/scripts/world/upkeep.gd) | The businesses' daily bills |
| [`ui/ledger.gd`](lower_east_side/scripts/ui/ledger.gd) | The ledger tab in the pause menu: businesses, turf, protection and totals |
| [`ui/map_view.gd`](lower_east_side/scripts/ui/map_view.gd) | The map drawn flat: streets and turf tints as one cached mesh, the marks, the world-to-map transform |
| [`ui/map_screen.gd`](lower_east_side/scripts/ui/map_screen.gd) | The full-screen map on M: pause, zoom, pan, the key, setting and clearing the waypoint |
| [`ui/minimap.gd`](lower_east_side/scripts/ui/minimap.gd) | The corner minimap: 120 m round you, turned with the camera, cops, fighters, the job and the arrow's target |
| [`ui/title_screen.gd`](lower_east_side/scripts/ui/title_screen.gd) | The title screen: Continue with its summary, New Empire and its confirm panel, Settings, Credits, Quit, over a camera pan of the street a run starts on |
| [`ui/credits.gd`](lower_east_side/scripts/ui/credits.gd), [`ui/first_steps.gd`](lower_east_side/scripts/ui/first_steps.gd), [`ui/moment.gd`](lower_east_side/scripts/ui/moment.gd) | The credits page; the first minutes' prompts, one at a time; the moment a business becomes yours |
| [`creator/`](lower_east_side/scripts/creator/) | The character creator: the walk between its shops, looks and steps back (`creator.gd`), what each shop offers and Random (`choices.gd`), and everything drawn on its screens (`board.gd`) |
| [`catalog/shops.gd`](lower_east_side/scripts/catalog/shops.gd), [`world/shop_door.gd`](lower_east_side/scripts/world/shop_door.gd) | The barbers and thrift shops of a run: which are open and every price, and the door that lets you in or says why not |
| [`ui/strings.gd`](lower_east_side/scripts/ui/strings.gd) | The words of the map, the minimap, the title screen and the milestone banner in one table, for a later translation |
| [`key_bindings.gd`](lower_east_side/scripts/key_bindings.gd) | Rebindable keyboard keys, saved in `settings.cfg` |
| [`settings.gd`](lower_east_side/scripts/settings.gd) | Settings, key bindings and the best time, kept in `settings.cfg` |
| [`save_game.gd`](lower_east_side/scripts/save_game.gd) | Saving and continuing a run |
| [`results.gd`](lower_east_side/scripts/results.gd) | The run summary when you're Established |
| [`debug/debug_tools.gd`](lower_east_side/scripts/debug/debug_tools.gd) | The watchdog and error catcher for the debug tools and the list of their switches, which [`switches.gd`](lower_east_side/scripts/switches.gd) reads (debug builds only; the only script that reads the command line). It runs [`autotest.gd`](lower_east_side/scripts/debug/autotest.gd), [`continue_check.gd`](lower_east_side/scripts/debug/continue_check.gd), [`poses.gd`](lower_east_side/scripts/debug/poses.gd), [`bench.gd`](lower_east_side/scripts/debug/bench.gd) and [`balance.gd`](lower_east_side/scripts/debug/balance.gd) (the economy by numbers) beside it |
| [`interactable.gd`](lower_east_side/scripts/interactable.gd) | The base for everything you press E at: its use area, prompt and floating title |
| [`business.gd`](lower_east_side/scripts/business.gd), [`fence.gd`](lower_east_side/scripts/fence.gd), [`card_table.gd`](lower_east_side/scripts/card_table.gd), [`car_target.gd`](lower_east_side/scripts/car_target.gd) | The businesses (and their upgrades), the fence, the card game and the parked cars (with their alarms) |
| [`cop.gd`](lower_east_side/scripts/cop.gd), [`cop_alert.gd`](lower_east_side/scripts/cop_alert.gd) | A cop on foot and its arrest; the HUD's bust meter and arrows to cops out of view |
| [`traffic_car.gd`](lower_east_side/scripts/traffic_car.gd) | Traffic: driving the street network, horns, brake lights and turn signals |
| [`vehicles/drivable_car.gd`](lower_east_side/scripts/vehicles/drivable_car.gd), [`car_camera.gd`](lower_east_side/scripts/vehicles/car_camera.gd), [`enter_exit.gd`](lower_east_side/scripts/vehicles/enter_exit.gd) | Driving: the car's arcade handling, damage, smoke and wreck, flip and edge recovery, running into people; the chase camera; stealing, carjacking and getting out |
| [`vehicles/pursuit.gd`](lower_east_side/scripts/vehicles/pursuit.gd) | Car chase rules: losing the police out of sight, being boxed in, patrol cars per heat level |
| [`map_data.gd`](lower_east_side/scripts/map_data.gd) | Checks and reads the OpenStreetMap JSON |
| [`art.gd`](lower_east_side/scripts/art.gd), [`controls.gd`](lower_east_side/scripts/controls.gd) | Shared materials, models, fonts and sounds; the key and button names shown in prompts |
| [`quiet_run.gd`](lower_east_side/scripts/quiet_run.gd) | Keeps test, screenshot and bench runs muted, unfocused and off-screen |

To play a different part of the city, change the outline in `scripts/world/outline.gd`, and `START_AT` (the player's start), `M1_BBOX` (where the first turf zones go; the rest of the outline gets the others) and `ORIGIN` at the top of `city_builder.gd` to points in it, then delete `data/les.json`. The game downloads the new area and caches it under its own name. The places, tag gates and turf zones are baked for the bundled map, so also delete `data/places.json` and `data/zones.json`: the game then draws them from your map. Run `tools/test.ps1 -BakeWorld` to write them down again: without `data/zones.json` a run can't be saved.

<a id="tests"></a>

## Tests

Run every test, screenshot and benchmark through `tools/test.ps1` (PowerShell 7, Windows). It is silent and never takes the screen, keyboard or mouse, and it exits non-zero if anything fails:

```powershell
./tools/test.ps1                     # unit tests, every autotest part three times, --continue-check: headless, no sound
./tools/test.ps1 -Unit               # or -Autotest [-Part core] [-Runs N], or -Continue
./tools/test.ps1 -Screenshot shots/out.png -Pose street -Time dusk [-Rain]
./tools/test.ps1 -Bench
./tools/test.ps1 -Autotest -Runs 1 -Seed 12345   # replay the seed a failed check printed
./tools/test.ps1 -Screenshot shots/title.png -Pose title -Time dusk   # the title screen
./tools/test.ps1 -Screenshot shots/creator.png -Pose creator_mirror   # the character creator (also creator_street, _shop, _build, _hair, _skin; visit_barber and visit_thrift are the shops of a run)
./tools/test.ps1 -Screenshot shots/keys.png -Pose pause_keys -Size 1280x720   # a smaller window
./tools/test.ps1 -Glare shots/glare  # pictures down long streets at night; fails if there is a ball of white light in one
./tools/test.ps1 -Balance            # the economy by numbers: cash a minute from hustles, jobs and businesses
./tools/test.ps1 -BakeWorld          # add places that aren't in data/places.json yet, and turf zones for ground that has none to data/zones.json; draw data/streets.bin again if the streets changed
./tools/test.ps1 -Autotest -Runs 1 -WorldSeed 2   # try another layout, drawn from the map (-Unbaked: from the usual seed)
```

Every run gets a temporary user folder of its own, so tests never see or change your save and settings; the script fails if a file in the real folder changes during a run, so don't play the game while it works.

The autotest, the continue check, screenshots, the bench, the unit tests and every `--pose` skip the title screen (`--pose=title` shows it). To skip it by hand, run the game with `--play` (from a terminal: `godot --path lower_east_side -- --play`); that run saves and continues like a normal one.

The map layout is fixed: every place (the start, the businesses, the hustles, the contacts, the parked cars and the tag gates) was found once from its own generator on one world seed (`scripts/world/world.gd`) and written down in `data/places.json`, and the turf zones in `data/zones.json`, so every run and every player gets the same neighborhood, and the autotests must all print the same `PLACES` line. Every new run still prints its own seed (`RUN new seed=...`), which decides the weather, the car alarms and the fence's wanted item; `-Seed` (or `--seed=N` by hand) replays those, so a check that failed on one seed can be run again.

Screenshots and `-Bench` need the GPU renderer, so they open a window, but a quiet one: no audio driver, created without focus at 160x90 in a corner, then moved off every screen and grown to 1600x900 (or the `-Size` asked for) by the game before it renders anything you keep (a small corner for a few seconds of loading is all that shows). The game also guards itself: any test, screenshot or bench switch mutes every audio bus, ignores the saved fullscreen setting, never captures the mouse and parks a window off-screen (`scripts/quiet_run.gd`), even when launched by hand.

These are the headless commands the script runs (it also adds `--audio-driver Dummy` and a 300 s timeout); CI runs them on every push and pull request, on Godot 4.5.2 and 4.7.1, with the unit tests, the continue check and each autotest part as separate jobs:

```sh
# Unit tests: game rules, map data checks, card timing and assist, cop spawns and counts, settings, pause, saves, waypoint, results, keys, street dice, businesses, card game outcomes, car break-ins and the fence, the pizzeria, car alarms, laying low, the fence's wanted item, pedestrians, day and night, package runs, contacts and the job framework (every job validates, each kind of step, failing on the clock, a knockout or a bust, paid once, a saved job dropped on load), the five slice jobs (the special order's own car and its wreck, the back rent paid outright or after a fight, a knockout paying in full and a killing half, the defense's waves and its need of a zone, a fighter downed early still counting, going down on a job costing once), witnesses, street lamps and car lights, rain showers, pickpocketing, walkers in the rain and pickpocket pay, graffiti tags, car horns, brake lights and turn signals, no honking at the sidewalk, pickpocket hints, gates left and the spray hiss, the patrol car, pigeons, every place from its own generator on a fixed world, turf zones from the city blocks, the rival crew and taking a zone, pushes and protection income, driving (handling, damage and wrecks, flip and edge recovery, getting out onto open ground, running into people, stealing and carjacking, traffic swerving), car chases (losing them, boxing in, the patrol car's pursuit and rams, extra patrol cars, blows and bullets on a car), daily upkeep (paid from the register, what is owed, one bill a day however the clock moves, none on the title or while paused, old saves), business upgrades (prices, each level's effects, paying from the stash, the top level, the save), the ledger's rows, the turf heat cut for hustles, the map and minimap (the map transform round trip, a map waypoint outranking a job and clearing within 10 m, turf tints by owner, the minimap's draw budget), and the milestones and the title screen (each condition, banners once, a loaded save catching up silently, the save round trip, the Continue summary, New Empire's confirm panel and backup, the pause menu's New run keeping a backup too, which launches show the title), a killed walker with no spot to come back at waiting hidden and trying again, far signs fading out, the quiet window's size switch, the economy by numbers (jobs paying 2 to 4 times the hustles, everything you can own earning no more than the jobs, rep level 3 within an hour or so), and buying weapons from the contacts (rep gates, the cash on you, nothing offered twice, rounds up to the cap) and the gun a downed rival drops, the opening (the prompts, the credits, the arrow never sending you on the same errand twice running), and the ground (the roadway below the curb, parked cars off doors, crossings and lanes)
godot --headless --path lower_east_side --script res://tests/run_tests.gd

# Plays the whole loop (steal, sell, cards, dice, cops, bodega and its level 2 upgrade, the first two milestones and their banners, once each, a package run taken from the courier as a job, the second contact showing up at rep level 2, a graffiti tag, the patrol car, pigeons, a turf fight that takes a rival zone, a push on it beaten and one left to drain, stealing a parked car and driving it 150 m, a carjacking, a car chase that ends boxed in and one where you lose them, then the special order, the back rent, the beat-down and the defense, each taken from its contact and done, knuckles bought from Lenny and a handgun from Dot, then the map: opened paused, a waypoint set by a click that the arrow and minimap point to, cleared within 10 m) and checks every step. All of that is the part called core; --autotest=core runs one part, --autotest runs them all
godot --headless --path lower_east_side -- --autotest

# Buys the bodega and upgrades it to level 2, takes Dot's beat-down, saves at the wheel of a stolen car, restarts from the save and checks the run comes back the same (on foot beside the car, weapons kept), tags, turf and milestones included (no banner again), with the job dropped, offered again and nobody it brought left
godot --headless --path lower_east_side -- --continue-check
```

On a fresh clone, `tools/test.ps1` imports the project first; by hand, run `godot --headless --path lower_east_side --import` once, or open the project in the editor. Never start `godot` for a test without `--headless` except through `tools/test.ps1`.

There are more debug switches, such as screenshot poses, in [`lower_east_side/README.md`](lower_east_side/README.md).

Working on the code:

- `tools/test.ps1` needs PowerShell 7 on **Windows** (it hides and parks the game window with Windows APIs). On Linux or macOS, run the headless commands above directly, as CI does; screenshots and the bench aren't available there yet.
- Don't commit changes to `project.godot`, `.uid` files or `.import` churn: opening the project in a newer editor rewrites them. Stage files by path (`git add path/to/file`), not with `git add -A`.
- The project targets Godot 4.5; use 4.5 APIs only. CI also runs 4.7.1.
- A change to the gameplay comes with a check in the autotest or a unit test that would catch it breaking.

<a id="releases"></a>

## Releases

[`CHANGELOG.md`](CHANGELOG.md) says what is new in each version, and [`docs/releasing.md`](docs/releasing.md) how a version is made. Releases on GitHub are a number and notes: the game itself is not offered for download here.

<a id="roadmap"></a>

## Roadmap

- [x] A neighborhood built from OpenStreetMap, with storefronts, street signs and street sound
- [x] Car break-ins and a fence
- [x] Find the Queen
- [x] A bodega to buy and collect from
- [x] Heat, cops on foot and busts
- [x] Traffic on the real street network
- [x] People walking the sidewalks
- [x] Day and night
- [x] Controller support
- [x] Pause menu and settings
- [x] Save and continue a run
- [x] A waypoint to the fence and the bodega
- [x] Results screen and new run
- [x] Title screen, and milestones in place of the single goal
- [x] Street dice
- [x] A second business: the laundromat
- [x] A third business: the pizzeria
- [x] Pickpocketing
- [x] Rain showers
- [x] Graffiti tags
- [x] Horns, brake lights and turn signals
- [x] A patrol car that spots you and drops off cops
- [x] Pigeons on the sidewalks that scatter when you run through them

**Milestone 1, the slice (done):** a map about twice the size; health, knockouts and deaths; the stash; fists, knuckles, a bat and a handgun with lock-on; rival fighters; cops with batons, and handguns in a Manhunt; the Vesper Boys with their zones, corner guys and hostility; turf control, pushes and protection income; two contacts and five jobs; driving, stealing and carjacking, and car chases; rep levels 0 to 3; the map and the minimap; the title screen and the milestones; business upgrades and the ledger.

What comes next, from the [design](docs/superpowers/specs/2026-12-20-empire-design.md):

- [ ] **Milestone 2, the whole neighborhood:** the city loaded in chunks, the full Lower East Side, three rival crews, more kinds of traffic, and a performance pass.
- [ ] **Milestone 3, depth:** four to six contacts and twenty or more jobs, a crew of your own, more weapons (a shotgun, an SMG), more businesses, and crews fighting the police.
- [ ] **Milestone 4, the ending and polish:** the empire milestones through to running the neighborhood, balance, an accessibility and settings pass, and a release build.

<a id="contributing"></a>

## Contributing

Bug reports and ideas are very welcome: [open an issue](https://github.com/TMHSDigital/lower-east-side/issues). For a bug, say what you did, what happened and what you expected; a screenshot helps, and so do your system and graphics card. For an idea, say what you would like to do or see in the game.

Please don't send code. The game is going to be sold, so it is written in one place, and pull requests are not taken any more. Thank you to [flaviomartil](https://github.com/flaviomartil), who made the police show up on time (see the license below).

<a id="license"></a>

## License and credits

Copyright (c) 2026 TMHSDigital. All rights reserved. You may look at the code on GitHub, and fork it there as GitHub's terms allow. To use, change, share or sell the game or any part of it, you need written permission. The [LICENSE](LICENSE) file has the full notice.

Some things are not covered by that:

- **Earlier versions**, up to and including commit `89ba40d`, stay available under the [Apache License 2.0](lower_east_side/LICENSE-APACHE-2.0.txt).
- **Police starting points:** code by [flaviomartil](https://github.com/flaviomartil) (commit `12f7f20`), under the [Apache License 2.0](lower_east_side/LICENSE-APACHE-2.0.txt), changed since.
- **The map data and everything below** keep their own licenses.

What others made:

- **Map data** (`les.json`, and `streets.bin`, `places.json` and `zones.json` made from it, in `lower_east_side/data`) is derived from [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, and is available under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/). You may use it under those terms.
- **The player:** body, clothes and hair made from [MakeHuman](http://www.makehumancommunity.org) data (MPFB and the MakeHuman system assets), CC0.
- **Everyone else:** [Microsoft Rocketbox](https://github.com/microsoft/Microsoft-Rocketbox) avatar library, Copyright (c) 2020 Microsoft, MIT ([notice](lower_east_side/assets/people/LICENSE-Rocketbox.txt)), some of them repainted.
- **Walking, fighting, gun, fall and driving animations** from [Quaternius](https://quaternius.com)' Universal Animation Library, CC0, retargeted to all of them. The standing move and what people do on the stoops (sitting, talking, drinking) are from Microsoft Rocketbox as well.
- **Fonts:** League Gothic and Atkinson Hyperlegible, under the SIL Open Font License (license files in `lower_east_side/assets/fonts`).
- **Cars** by [Daniel Zhabotinsky](https://sketchfab.com/DanielZhabotinsky), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changed: badges and lettering removed, simplified, repainted. Each model is listed in the full credits.
- **The bag** the player carries: "Handbag" by [RichArtCG](https://sketchfab.com/3d-models/handbag-0c32b5e717bd4a76a0420120f919e003), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changed: simplified, handles and straps made new, repainted.
- **Street textures** from [ambientCG](https://ambientcg.com), the **sky** and the **street props** from [Poly Haven](https://polyhaven.com), CC0. Graffiti, neon and signs are made up for this game.
- **Sound effects** from [Kenney](https://kenney.nl), CC0.

Full asset credits are in [`lower_east_side/assets/CREDITS.md`](lower_east_side/assets/CREDITS.md).
