extends RefCounted
## The words the map screen, the minimap and the map waypoint show, in one place, so a
## later translation pass has a single table to work through. Look a line up with
## Strings.t("key"); a key that is missing comes back as itself, so a typo shows on screen
## instead of failing silently.

const TEXT := {
	"map_title": "LOWER EAST SIDE",
	"map_hint_keys": "Wheel or +/- zoom   Drag or WASD pan   Click set waypoint, click it again to clear   %s or Esc close",
	"map_hint_pad": "Left stick pan   LB/RB or triggers zoom   A set or clear waypoint at the cross   Back or B close",
	"map_credit": "Map data (c) OpenStreetMap contributors",
	"legend": "KEY",
	"legend_you": "You",
	"legend_held": "Your turf",
	"legend_crew": "%s turf",
	"legend_neutral": "Nobody's",
	"legend_owned": "Your business",
	"legend_for_sale": "For sale",
	"legend_contact": "Contact",
	"legend_job": "Job",
	"legend_push": "Push on your turf",
	"legend_protect": "Protection waiting",
	"legend_lockup": "Lockup",
	"legend_waypoint": "Waypoint",
	"waypoint_set": "Waypoint set",
	"waypoint_cleared": "Waypoint cleared",
	"waypoint_reached": "You're at the waypoint",
	"arrow_waypoint": "WAYPOINT",
	"lockup": "LOCKUP",
	"setting_top_arrow": "Top arrow",
	"setting_minimap": "Minimap",
}

## The line for a key, or the key itself when the table has no such line.
static func t(key: String) -> String:
	return TEXT.get(key, key)
