extends RefCounted
## The river side's big structures as data, in map metres (x east, y south) from the map's
## origin: where the bridges, the raised part of the FDR Drive and the footbridges run, how
## high they are, and what closes them. The lines follow the mapped ways (OpenStreetMap);
## the shapes are this game's own. world/waterfront.gd builds them.
##
## A profile is [[metres along the line, height of the road surface], ...], straight between.

## The three bridges: scenery overhead. `ramp` is where the approach leaves the ground and where
## it is high enough to stand on piers, in metres along the line; `closed` is how far along the
## barrier stands. The Brooklyn Bridge comes down outside the map, so nothing of it is closed.
const BRIDGES: Array[Dictionary] = [
	{
		"id": "williamsburg", "width": 36.0, "color": Color(0.36, 0.42, 0.47),
		"line": [Vector2(134, 138), Vector2(256, 194), Vector2(720, 379), Vector2(964, 470), Vector2(1187, 556), Vector2(1868, 825)],
		"profile": [[152.0, 0.0], [214.0, 6.3], [400.0, 16.0], [760.0, 33.0], [1250.0, 41.0], [1865.0, 26.0]],
		"ramp": [152.0, 205.0], "closed": 154.0,
		"towers": [Vector2(1048, 502), Vector2(1545, 697)], "tower_height": 98.0, "stone": false,
	},
	{
		"id": "manhattan", "width": 28.0, "color": Color(0.30, 0.40, 0.50),
		"line": [Vector2(-655, 430), Vector2(-622, 508), Vector2(-580, 601), Vector2(-526, 729), Vector2(-385, 1060), Vector2(-165, 1575), Vector2(75, 2130)],
		"profile": [[22.0, 0.0], [96.0, 6.4], [300.0, 15.0], [525.0, 27.0], [1000.0, 41.0], [1850.0, 20.0]],
		"ramp": [22.0, 88.0], "closed": 24.0,
		"towers": [Vector2(-360, 1118), Vector2(-196, 1502)], "tower_height": 98.0, "stone": false,
	},
	{
		"id": "brooklyn", "width": 26.0, "color": Color(0.50, 0.44, 0.36),
		"line": [Vector2(-1300, 905), Vector2(-1131, 1087), Vector2(-405, 1850)],
		"profile": [[0.0, 10.0], [240.0, 21.0], [450.0, 35.0], [860.0, 41.0], [1301.0, 24.0]],
		"ramp": [], "closed": -1.0,
		"towers": [Vector2(-988, 1237), Vector2(-642, 1601)], "tower_height": 84.0, "stone": true,
	},
]

## The FDR Drive from about Montgomery St to the Brooklyn Bridge, on piers over South St.
const VIADUCT := {
	"id": "viaduct", "width": 16.0, "color": Color(0.44, 0.45, 0.46),
	"line": [Vector2(480, 904.5), Vector2(313, 922.5), Vector2(180, 938), Vector2(-153, 987), Vector2(-240, 1002), Vector2(-525, 1057),
		Vector2(-820, 1110), Vector2(-870, 1121), Vector2(-950, 1154), Vector2(-1040, 1212), Vector2(-1120, 1270), Vector2(-1260, 1378)],
	"profile": [[6.0, 0.0], [150.0, 6.6], [1900.0, 6.6]],
	"ramp": [6.0, 122.0], "closed": 7.0,
}

## The footbridges over the drivable part: [foot, top of its ramp, top of the other, foot], the
## city's side first. The second and third are where the map has one; the others are added, so
## that it is never more than 400 m to the next way across.
const FOOTBRIDGES: Array = [
	[Vector2(944.5, 220.4), Vector2(964.9, 225.2), Vector2(1013.6, 236.8), Vector2(1034.0, 241.6)],  # by Rivington St
	[Vector2(844.6, 498.3), Vector2(859.5, 509.7), Vector2(894.4, 536.6), Vector2(910.3, 548.8)],  # by Grand St
	[Vector2(717.0, 789.8), Vector2(732.0, 804.4), Vector2(754.0, 825.8), Vector2(769.0, 840.4)],  # Corlears Hook
	[Vector2(586.6, 861.0), Vector2(588.4, 882.0), Vector2(591.4, 913.0), Vector2(593.4, 934.0)],  # by Jackson St
]
const FOOTBRIDGE_WIDTH := 3.2
const FOOTBRIDGE_TOP := 5.6

## Where you can cross the FDR's line, north to south: Houston St's end at street level, the
## footbridges, and the first place the viaduct is high enough to walk under.
const CROSSINGS: Array[Vector2] = [
	Vector2(1042, 6), Vector2(989, 231), Vector2(877, 523), Vector2(743, 815), Vector2(590, 897), Vector2(330, 920.7),
]

## Where the FDR leaves the map at Houston St: a line of barriers across it.
const NORTH_END: Array[Vector2] = [Vector2(1022, -19), Vector2(1068, -19)]

## In the game traffic going north turns round at Houston St and comes back down the other side,
## so the drive is busy on both. Not on the map.
const TURNAROUND: Array[Vector2] = [
	Vector2(1042.4, 37.5), Vector2(1043.4, 27), Vector2(1041.4, 21.5), Vector2(1037.8, 19.6), Vector2(1034.2, 21.5), Vector2(1032.6, 27), Vector2(1032.6, 36.2),
]

## The land across the river, north to south-west (Brooklyn's and Queens' real coast, roughly).
const FAR_SHORE: Array[Vector2] = [
	Vector2(2088, -387), Vector2(1624, 497), Vector2(1582, 718), Vector2(1540, 1271), Vector2(1118, 1603), Vector2(612, 1492),
	Vector2(-190, 1603), Vector2(-654, 1713), Vector2(-949, 1990), Vector2(-1500, 2300),
]

## The shoreline past the two ends of world/outline.gd's SHORE, for the water to go on along.
const SHORE_NORTH: Array[Vector2] = [Vector2(1420, -1000), Vector2(1235, -280)]
const SHORE_WEST: Array[Vector2] = [Vector2(-1120, 1318), Vector2(-1270, 1440), Vector2(-1700, 1900)]

## The low wall between the FDR's two sides, halfway between them.
const MEDIAN: Array[Vector2] = [
	Vector2(485.3, 906.5), Vector2(558.1, 899.8), Vector2(569.6, 898.7), Vector2(581.3, 896.9), Vector2(604.7, 891.8), Vector2(626.2, 885.7), Vector2(637.1, 881.9), Vector2(659.2, 872.5),
	Vector2(680.2, 861.6), Vector2(700.1, 849.1), Vector2(719.2, 835.0), Vector2(728.1, 827.5), Vector2(737.2, 819.3), Vector2(745.9, 810.6), Vector2(761.3, 793.7), Vector2(775.8, 774.9),
	Vector2(782.5, 765.2), Vector2(794.4, 745.2), Vector2(799.4, 734.9), Vector2(808.8, 713.3), Vector2(927.1, 414.1), Vector2(940.2, 379.0), Vector2(982.6, 270.8), Vector2(990.7, 248.0),
	Vector2(997.8, 225.7), Vector2(1004.6, 202.7), Vector2(1016.6, 156.8), Vector2(1021.7, 133.5), Vector2(1026.3, 110.2), Vector2(1034.0, 63.8),
]

## The parks by the river (OpenStreetMap ways) that are laid with grass.
const GREENS: Array[int] = [108235832, 108235842, 1188665117]
