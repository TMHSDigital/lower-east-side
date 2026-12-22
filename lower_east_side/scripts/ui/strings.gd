extends RefCounted
## The words the map screen, the minimap, the map waypoint, the title screen and the
## milestone banner show, in one place, so a later translation pass has a single table
## to work through. Look a line up with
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
	"title_name": "LOWER EAST SIDE",
	"title_tagline": "Hustle your way up on real New York streets.",
	"title_continue": "Continue",
	"title_new": "New Empire",
	"title_settings": "Settings",
	"title_quit": "Quit",
	"title_loading": "Loading the neighbourhood...",
	"title_hint_keys": "Arrow keys or mouse to choose   Enter to select",
	"title_hint_pad": "D-pad to choose   A to select",
	"title_credit": "Map data (c) OpenStreetMap contributors",
	"title_summary": "%s on you   %s stashed\nRep level %d   %s   %s\n%s played",
	"save_failed": "Your run couldn't be saved. The game will keep trying.",
	"title_unreadable": "Your saved run couldn't be opened, so it was left alone.\nNothing in the file was changed. Restarting the game may help.",
	"title_confirm_head": "Start a new empire?",
	"title_confirm_body": "Your current run is kept as a backup file, %s, but the game won't load it again.",
	"title_confirm_body_unreadable": "The save that couldn't be opened is kept as a backup file, %s.",
	"title_confirm_yes": "Start fresh",
	"title_confirm_no": "Keep my run",
	"title_backup_failed": "Couldn't save a backup of your run, so nothing was changed. Try again, or keep your run.",
	"settings_back": "Back",
	"pause_quit_to_title": "Save and quit to title",
	"pause_quit": "Save and quit",
	"pause_save_failed": "Couldn't save. Press again to leave without saving",
	"pause_new_run": "New run",
	"pause_new_run_confirm": "New run: press again (this run is kept as a backup)",
	"pause_new_run_failed": "Couldn't back up this run, so nothing changed",
	"pause_new_run_save_failed": "Couldn't save. Press again to start over without saving",
	"milestone_kicker": "MILESTONE",
	"milestone_toast": "Milestone: %s",
	"results_keep": "Keep playing",
	"results_goes_on": "The game goes on. Next milestone: %s.",
	"results_all_done": "The game goes on. Every slice milestone is done.",
}

## The line for a key, or the key itself when the table has no such line.
static func t(key: String) -> String:
	return TEXT.get(key, key)
