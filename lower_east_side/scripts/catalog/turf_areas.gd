extends RefCounted
## How the ground the map gained after M1 is cut into turf zones where the streets alone
## don't give what the game wants: the hints for zones.gd's extend(), in map metres. Read
## when zones are baked (debug/bake.gd), or cut live; a baked zone never changes again.
##   poly           the area: the blocks with their centre in it
##   target_blocks  the most blocks one of its zones gets
##   cuts           lines [a, b] dividing a block that no street does

const AREAS: Array[Dictionary] = [
	# Tight blocks near the Bowery, south of Canal St: one or two to a zone.
	{"poly": [Vector2(-900, 520), Vector2(-470, 510), Vector2(-450, 745), Vector2(-590, 760), Vector2(-600, 815), Vector2(-880, 815), Vector2(-1080, 790)],
		"target_blocks": 2, "cuts": []},
	# Long zones by the river, north to south-west: the shore between two crossings, and the
	# blocks over the FDR or South St from it.
	{"poly": [Vector2(830, -70), Vector2(1180, -40), Vector2(1060, 560), Vector2(830, 470)],
		"target_blocks": 4, "cuts": [[Vector2(870, 515), Vector2(1040, 575)]]},  # Houston St to Grand St
	{"poly": [Vector2(660, 480), Vector2(830, 475), Vector2(1060, 570), Vector2(880, 960), Vector2(700, 790), Vector2(760, 640)],
		"target_blocks": 4, "cuts": [[Vector2(715, 790), Vector2(880, 950)]]},  # to Corlears Hook
	{"poly": [Vector2(570, 610), Vector2(755, 640), Vector2(700, 790), Vector2(860, 950), Vector2(510, 1030), Vector2(500, 900), Vector2(560, 780)],
		"target_blocks": 4, "cuts": [[Vector2(495, 890), Vector2(500, 1030)]]},  # to the foot of the viaduct
	{"poly": [Vector2(215, 845), Vector2(530, 835), Vector2(505, 1040), Vector2(212, 1070)],
		"target_blocks": 4, "cuts": [[Vector2(205, 900), Vector2(215, 1070)]]},  # to Rutgers Slip
	{"poly": [Vector2(-215, 830), Vector2(210, 810), Vector2(210, 1070), Vector2(-118, 1100), Vector2(-118, 1000), Vector2(-215, 985)],
		"target_blocks": 4, "cuts": [[Vector2(-125, 950), Vector2(-112, 1015)]]},  # to Pike Slip
	{"poly": [Vector2(-620, 800), Vector2(-470, 790), Vector2(-400, 890), Vector2(-225, 860), Vector2(-130, 980), Vector2(-130, 1030), Vector2(-585, 1120)],
		"target_blocks": 4, "cuts": [[Vector2(-590, 1030), Vector2(-575, 1110)]]},  # to Catherine Slip
	{"poly": [Vector2(-785, 950), Vector2(-595, 945), Vector2(-590, 1120), Vector2(-1020, 1240), Vector2(-1020, 1150), Vector2(-785, 1080)],
		"target_blocks": 4, "cuts": []},  # to the Brooklyn Bridge
]
