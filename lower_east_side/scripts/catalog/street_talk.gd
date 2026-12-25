extends RefCounted
## What the regulars say (world/regulars.gd decides who says what, and when).
##
## A line is a String, or, once a speaker of the language has read it, a Dictionary
## {"text": the line, "lang": "es", "gloss": what it means}: text_of() takes both, and shows the
## meaning under it. {n}, {street} and {way} are filled in.
##
## They are people, not types: nobody's line is about where someone comes from.

## By what has just happened or how things stand, for anybody to say.
const ABOUT := {
	"crashed": ["That pole was there yesterday too.", "You parked that with your face.", "Insurance is a beautiful idea, isn't it.",
		"I felt that one in my fillings.", "They make a pedal for that. It's the wide one.", "Nine out of ten for noise.",
		"The car lost. For the record.", "Somebody taught you that. Somebody was paid."],
	"dented": ["That car's got more dents than my first marriage.", "You drove that here? On purpose?", "It's not a car anymore. It's evidence.",
		"I'd say wash it, but I think the dirt is structural.", "I've seen better shape on a stepped-on can."],
	"wanted": ["We didn't see you. We didn't see you last week either.", "Walk. Don't run. Running is a confession.",
		"Whatever it is you did, do it on the next block.", "You've got that look. The 'officer, I can explain' look.",
		"I saw nothing, he heard nothing, and she's visiting.", "Take the hat off. Put the hat on. Do something."],
	"cops_near": ["Two of them round the corner, honey. Walk like you pay taxes.", "Blue shirts, end of the block. Tie your shoe.",
		"There's a cop out there looking for somebody your size.", "Not that way, sweetheart. That way has a uniform on it."],
	"lost_them": ["They went that way. We told them that way.", "You can breathe now. Quietly.", "Lost them, huh. My taxes at work.",
		"Slow down. You're out of it, and you're making the pigeons nervous.", "I gave them a very good description of somebody else."],
	"busted": ["They let you out? They must need the bed.", "How's the precinct? Still that green?", "You look like you slept on a bench. A municipal one.",
		"First time's a mistake. After that it's a commute."],
	"downed": ["You were lying down in the street before. We noticed.", "Put something frozen on that.", "The other guy looks worse? Say yes. It's nicer.",
		"You got up. That's most of it."],
	"bat": ["Baseball's in the park. That's not where you're going, is it.", "Nice bat. Where's the ball?", "I had a nephew who carried one of those. Terrible batting average.",
		"Put the lumber down, you're scaring the pigeons."],
	"gun": ["Put that away, there's people eating.", "No. Not on this block. Pocket.", "That thing's heavier than you think, and I don't mean ounces.",
		"I see it. I'm choosing not to have seen it."],
	"bought": ["So you're a landlord now. I liked you better before.", "I hear you own something. Fix the light in the back.",
		"A business! Now you'll find out what tired is.", "Congratulations. The bills come on Tuesdays."],
	"tagged": ["Somebody wrote on the wall. Lovely. My eyes needed the exercise.", "You've got paint on your sleeve. Just making conversation.",
		"The spelling's fine. I'll give you that.", "I scrubbed that wall in seventy-eight. Go ahead, I'm retired."],
	"worked": ["Look who's got a job. Sort of.", "You're sweating like it was honest.", "In and out of every door on this street. I'd need new knees."],
	"held": ["Quiet lately. If that's you, thank you. If it's not, don't tell me.", "They say it's your block now. Then the hole in the sidewalk is yours too.",
		"Since you came round, nobody's bothered the kid at the bodega.", "Your block, huh? Garbage goes out Wednesday."],
	"rivals": ["The fellows in teal were by. Bad manners, good shoes.", "This is their corner, honey. We only sit on it.",
		"They look at us like furniture. Furniture hears everything."],
	"pushed": ["I haven't seen shoving like that since the bakery had a sale.", "They came, they went. You stayed. Hm.",
		"You held them off. My sister watched from the window. She gives you a seven."],
	"clothes": ["Look at you. Who died, and were they your size?", "New clothes. Same walk, though.", "That's sharp. Don't sit on these steps in it."],
	"rich": ["You walk like your pockets are heavy. Walk different.", "Don't flash that around. That's advice, it's free.",
		"Money like that wants a drawer to be in, not a pocket."],
	"running": ["Where's the fire?", "Slow down, it'll still be closed when you get there.", "Nobody runs on this block unless they took something.",
		"My knees hurt just watching that."],
	"driving": ["Hey! There's a horn for that!", "This is a street, not a career!", "Nice car. Whose is it?"],
	"rain": ["It's water. Nobody ever drowned on a stoop.", "I'm not going in. I paid rent on this step.", "The city's getting its bath. God knows it's due.",
		"This is nothing. You should have seen the ceiling in my kitchen.", "Good for the tomatoes. If anybody had tomatoes."],
	"morning": ["Morning. Some of us have been up since the garbage truck.", "Coffee first. Then crime.", "Look at that. Another one. They keep sending them.",
		"Best hour of the day. Nobody owes anybody anything yet."],
	"evening": ["There go the lights. Half of them, anyway.", "Now it's nice. Now you can hear yourself owe money.", "Dinner smells like four different apartments. I'd eat at any of them.",
		"This is the good part. Don't tell anybody uptown."],
	"night": ["You're up late. Or early. I stopped asking.", "Nothing good is open. Plenty is open, though.", "Two in the morning, this street tells the truth.",
		"Keep it down, people are pretending to sleep."],
	"cold": ["We know what you did. Keep walking.", "I've got nothing for you.", "You don't put hands on people here. Not on this block.",
		"I used to like you. That was a mistake, and it was mine."],
	"back": ["Is it over? It's over. My heart, though.", "I ran. At my age. For what.", "Thirty years I've sat here. I'm not moving for that.",
		"Everybody still got everything they came with?"],
	"heat": ["Hot? I left an egg on the sill and it asked for a towel.", "It's so hot the rats are taking the bus.", "Ninety-six. The number, not my age. Close, though.",
		"Somebody open a window. Somebody open a hydrant.", "I don't have a fan. I have a cousin who complains, and it moves the air."],
	"hydrant": ["Somebody opened one. I didn't see who. I saw everything else.", "Go stand in it. You need it more than the street does.",
		"Best show in the city, and the city pays for it.", "Forty years, same hydrant. Better than the beach, and no sand."],
	"wet": ["You're dripping on my step.", "Don't shake. You're not a dog. You're not, right?", "You went in with your shoes on. Bold."],
}

## What each of them has to say when nothing in particular is going on.
const OWN := {
	"Female_Party_02": ["I've seen everything on this block, and I'll testify to none of it.", "Sit up straight. You slouch like a question mark.",
		"I buried two husbands and one landlord. Guess who I miss.", "People say the block's changed. The block's fine. The people keep changing.",
		"I don't gossip. I inform.", "This is the third step from the top. The first two are for company, and I don't want any.",
		"You eat today? I'm asking, I'm not cooking.", "I had a hat like that. I had a whole life like that.",
		"They wanted to put me in the paper once. I told them I'd rather have the quarter.", "Everybody's in a hurry to get to the same place."],
	"Business_Male_07": ["Thirty-one years in the token booth. I've been yelled at through glass by professionals.", "I kept my first token. Fifteen cents. I like the weight.",
		"I wear the tie so I know what day it isn't.", "You ever make change for a man in a gorilla suit? Exact change. Very polite.",
		"Retirement's just sitting down on your own time.", "I can tell what train you missed by how you walk.",
		"They're talking about machines for the tokens. A machine never once said good morning. Neither did I.", "My doctor says walk more. I told him I'm watching other people do it."],
	"Medical_Female_01": ["I just did twelve hours. If you're bleeding, bleed quietly.", "I'm not on duty. That needs stitches, though.",
		"You know what I do to relax? This. This is it.", "Drink water. That's free. The next advice is a copay.",
		"I've seen the inside of half this neighborhood. It's mostly the same.", "One man tonight swallowed a key. His own. To win."],
	"Male_Adult_06": ["I'm not doing nothing. I'm between things.", "I got an interview Thursday. Don't make it weird.", "Mrs. B says stand up straight, so I'm standing. This is my straight.",
		"My beeper's at the shop. The shop's closed. It's been closed.", "I could've been on the team. Ask anybody. Don't ask the coach.", "You want to know who's who around here? Buy me a slice first."],
	"Female_Adult_09": ["I've had the same apartment since the rent was a joke. Now I'm the joke.", "That window up there, second floor? I have never once closed it.",
		"I knit. I also remember license plates. It's the same muscle.", "My daughter wants me to move someplace with a lawn. What would I say to a lawn?",
		"If you see a man with a ladder, tell him it's been eleven days.", "I water the fire escape. Something always comes up."],
	"Gardener_Male_01": ["Six buildings, one of me. Do the math, then don't call.", "The boiler and I have an understanding. I understand it hates me.",
		"You didn't see me sit down. I'm not sitting. I'm inspecting.", "They want hot water. I want a yacht. We're all waiting on somebody.",
		"I found a bowling ball in the drain. In the drain. Explain that to me.", "Boots are for the basement. Don't ask about the basement."],
	"Male_Adult_20": ["I work nights, sleep days, and see nobody. It's a good life if you don't like it.", "I drive a cab, so I know everybody's problem and nobody's name.",
		"A guy tipped me in fish once. It was good fish.", "You know the light on Delancey? It's personal now.", "I'm going up in five minutes. I've been saying that since March.",
		"Everybody wants the bridge. I tell them, the bridge doesn't want you."],
	"Sports_Male_04": ["Thirteen in the middle, and don't touch the skulls. That's the whole game, and I'm the best at it.", "You melt the crayon in the cap. Green slides best. That's not superstition, that's science.",
		"I'm a killer, technically. In skully. That's the word for it. Relax.", "Six feet of chalk and two people who won't let it go.", "The rain took my board Tuesday. I drew it again. It's straighter.",
		"I got a bottle cap I've had since third grade. No, you can't hold it."],
	"Female_Adult_17": ["He cheats. He blows on the cap. Watch him.", "I've been on seven for two days. Seven's cursed.", "I came down for milk. That was noon.",
		"Winner buys. That's the rule. He hates that rule.", "You step on my chalk, we're going to have a conversation.", "I teach fourth grade. This is where I go to be around calmer people."],
	"Male_Adult_01": ["I keep the score. Nobody trusts it, but nobody wants to do it.", "I'm next. I've been next since lunch.", "I moved here for the quiet. You can laugh.",
		"I tried it once. I hit a parked car. With a bottle cap.", "I'm learning. You don't say much, and you nod. I've got the nod."],
	"Female_Adult_04": ["We're a band. We've got a name and a radio. The rest is coming.", "We had a drummer. He got a girlfriend and a job, in that order.",
		"The super likes us. He bangs on the pipe in time.", "We don't need a stage. We need an outlet.", "This is the demo. No, the silence before it is on purpose.", "You're standing in front of the speaker. You're kind of making it better."],
	"Male_Adult_16": ["I play bass. That's why you never noticed.", "Four strings. I own three. It's a style.", "Our first show, nine people came. Four stayed. One was my mother.",
		"I'm growing my hair. This is it, growing.", "If the cops ask, it's folk music.", "I sold my bike for that amp. Now I walk to practice, with an amp."],
	"Female_Adult_12": ["I'm the manager. I tell them no. It's a full-time job.", "I got us a gig. It's a laundromat. It's a residency.", "Turn it down? This is down.",
		"I'm holding their jackets. That's how it starts.", "I write the songs. He writes the wrong notes.", "You look like you know somebody with a van."],
	"Business_Female_03": ["Seven dollars for a salad. I had it. I'm still angry.", "I take these shoes off on that step and I'm a person again.", "I sued a man today. Nice man. Terrible paperwork.",
		"Don't tell me anything. If you tell me, I know it.", "My office has a view. Of another office. They wave."],
	"Male_Adult_11": ["I move pianos. People ask what's the hard part. The piano.", "My back's got its own back problems.", "I don't start anything. I just stand near it till it stops.",
		"Fifth floor, no elevator, and she says 'careful, it's an antique.' Lady, so am I.", "I had half a sandwich here. I'm not accusing anybody. I'm looking around."],
	"Female_Adult_01": ["I run the laundry room schedule. I've had threats.", "Somebody's got my cart. I know who. They know I know.", "I had two cats. Now they tell me it's seven. I haven't counted.",
		"The mailman's late. He's in love again, it goes to his feet.", "Nice day. I don't trust it."],
	"Female_Adult_14": ["I did the crossword in pen. Then I did it again, right.", "This chair's older than the building. It's got better plumbing, too.", "I used to dance uptown. Now I sit downtown. Same shoes.",
		"You want quiet, go to the river. Even there somebody's fishing.", "I know a man who sells umbrellas when it rains and sunglasses when it doesn't. He's never been wrong."],
	"Female_Adult_08": ["I paint. Don't ask me houses or pictures. Whoever's paying.", "My landlord calls it a loft. It's a ceiling I hit my head on.", "I'm waiting on a check. I've been waiting so long I forgot whose.",
		"I like this corner. It's got bad light and good arguments.", "She beats me at cards and tells me it's luck. She keeps a second deck in her coat."],
	"Business_Male_06": ["Table nine sent back the water. The water.", "I've got ten minutes. I've had nine of them.", "I smile six hours a day. This is my other face. You're welcome.",
		"He tipped me in advice. 'Buy low.' I'm carrying soup.", "She cooks, I carry, he complains. That's a restaurant.", "Don't get the special. That's all I'll say."],
	"Chef_Female_01": ["It's a hundred and ten in that kitchen. This crate's my vacation.", "I burned my hand, my arm and a duck. The duck's all anybody mentions.", "If a man says he can cook, ask him who washes up.",
		"I've had the same knife eleven years. It's outlasted three owners.", "You're too thin. Or it's the coat. Either way, soup.", "Somebody ordered it well done. I sat down for a minute, out of respect."],
	"Sports_Female_02": ["Six miles before breakfast. Nobody was chasing me. You should try it.", "I run to the bridge and back. The bridge doesn't clap.", "You breathe like a radiator. Come out with me at six.",
		"I'm stretching. It only looks like I'm sitting.", "The river's prettiest when you can't smell it. So, February."],
	"Female_Adult_15": ["The bar let out. I'm what's left of it.", "I sing at a place down the street. You can hear it from here. That's not a compliment.", "I'm not lonely. I'm early. Or I'm very late.",
		"Funny what you hear at this hour. Somebody's always apologizing to a door.", "I like it when it's empty. You can see how somebody drew it."],
	"Construction_Male_01": ["Curtis Boone. Water commissioner. It's a volunteer position. I volunteered.", "This wrench has been in my family since I bought it.",
		"No, I don't have a permit. I have a wrench and a sense of duty.", "Hot day, closed hydrant. That's what I call a public works problem.",
		"The city's got a department for this. I'm the other department.", "I open it, I close it, I sweep up. Show me a mayor who does all three."],
}

## Curtis Boone, when talked to: with the wrench, with a spray cap, and with the cap not on yet.
const WATER := {
	"wrench": ["Here, take my spare. Lefty loosey. You're deputized.", "You want one of these. I carry two. The city carries none.",
		"Take the old one. It's opened more water than Moses."],
	"cap": ["Spray cap. The firehouse gives them out free, if you're grown and you ask nice. Put it on and we're legal.",
		"Take a cap. Without it we use up everybody's shower for nine blocks.", "This turns a crime into a sprinkler. Go on, screw it in."],
	"fit": ["Cap goes on the front. Same as your hat.", "You've got the cap. The hydrant's got the problem. Introduce them.",
		"Put that cap on before somebody with a badge does the math."],
}

## Two of them, to each other: [who, line, who, line, ...].
const BETWEEN: Array = [
	["Female_Party_02", "Leonard, your tea's getting cold.", "Business_Male_07", "It's coffee, Adele.", "Female_Party_02", "Then it's old."],
	["Business_Male_07", "That's the third time that car's gone by.", "Female_Party_02", "Fourth. You blinked."],
	["Female_Party_02", "That boy needs a job.", "Male_Adult_06", "I'm standing right here, Mrs. B.", "Female_Party_02", "I know. That's the trouble."],
	["Medical_Female_01", "I'm falling asleep sitting up.", "Business_Male_07", "Thirty-one years I did that. They gave me a plaque."],
	["Female_Adult_09", "Gus, the hall light.", "Gardener_Male_01", "It's on the list.", "Female_Adult_09", "The list needs a light, too."],
	["Male_Adult_20", "Quiet tonight.", "Female_Adult_09", "Don't say it out loud."],
	["Sports_Male_04", "That was in the box.", "Female_Adult_17", "That was in Brooklyn."],
	["Female_Adult_17", "You blew on it.", "Sports_Male_04", "I was breathing.", "Female_Adult_17", "On it."],
	["Male_Adult_01", "So that's nine to seven.", "Sports_Male_04", "Whose nine?", "Male_Adult_01", "I was hoping you'd tell me."],
	["Female_Adult_04", "What if we start slow?", "Male_Adult_16", "We start late. That's kind of slow."],
	["Female_Adult_12", "We need a name people remember.", "Male_Adult_16", "What was the last one?", "Female_Adult_12", "Exactly."],
	["Business_Female_03", "Is that my newspaper, Walt?", "Male_Adult_11", "It was on the ground.", "Business_Female_03", "In front of my door."],
	["Female_Adult_01", "It was my dryer.", "Male_Adult_11", "It was my sock.", "Female_Adult_01", "We all lost something that day."],
	["Female_Adult_14", "Your deal.", "Female_Adult_08", "We don't have the cards out.", "Female_Adult_14", "I know. I'm ahead."],
	["Business_Male_06", "They want it without garlic.", "Chef_Female_01", "Then they want it from somebody else."],
	["Chef_Female_01", "How many out there?", "Business_Male_06", "Two tables and a man asking for the bathroom."],
]

## Mrs. Baptiste, about the coffee and what it buys.
const COFFEE := {
	"ask": ["Black, two sugars. There's a box by the bodega. Bring me one, and I might remember something.", "My hands are cold. It's a dollar, by the bodega. I'm not begging, I'm negotiating.",
		"You want to know where the car is. I want a coffee. Funny how that works."],
	"thanks": ["Now that's manners. {way}", "Two sugars. You asked somebody. {way}", "Hot. Good. Lean in. {way}", "You didn't hear it from me. {way}"],
	"again": ["I'm still on the first one, honey. {way}", "I've got a cup. I've got eyes, too. {way}"],
}

static func text_of(line, fill := {}) -> String:
	var t: String = line if line is String else str(line.get("text", ""))
	if line is Dictionary and str(line.get("gloss", "")) != "":
		t += "\n(%s)" % line.gloss
	return t.format(fill)

## Every line there is, for the tests.
static func all() -> Array:
	var out := []
	for by in [ABOUT, OWN, COFFEE, WATER]:
		for k in by:
			out.append_array(by[k])
	for talk in BETWEEN:
		for i in range(1, talk.size(), 2):
			out.append(talk[i])
	return out
