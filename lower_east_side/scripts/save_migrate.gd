extends RefCounted
## Turns an older save's data into the current format. Only data in and data out: no
## files, no scene. save_game.gd keeps the old file and writes the new one.

## A version 2 (M1) save as version 3. Everything in it is kept; what is new:
##   version    3
##   turf_rev   0: no crew that came after M1 has been given its turf yet (turf.gd)
##   job_runs   how often each job was done: once for every id in jobs_done
##   bills      {}: nothing is owed
##   notice     "grown": the player hasn't been told yet what changed. main.gd writes it
##              again with each save until they have been
## The M1 zones have the same ids today, so turf carries over as it is. `zone_ids` are the
## map's zones; one the map doesn't have is dropped, and the protection money waiting there
## goes to the stash. A field of the wrong type is left for GameState.load_save(), which
## gives it its default.
## {} if d isn't a version 2 save or there are no zones to match it against. d isn't changed.
static func v2_to_v3(d: Dictionary, zone_ids: Array) -> Dictionary:
	if not _is_number(d.get("version")) or d.version != 2 or zone_ids.is_empty():
		return {}
	var out := d.duplicate(true)
	out["version"] = 3
	out["turf_rev"] = 0
	out["bills"] = {}
	out["notice"] = "grown"
	var runs := {}
	if out.get("jobs_done") is Array:
		for id in out.jobs_done:
			if id is String:
				runs[id] = 1
	out["job_runs"] = runs
	if out.get("turf") is Dictionary:
		for id in out.turf.keys():
			if not zone_ids.has(id):
				out.turf.erase(id)
	if out.get("protection") is Dictionary:
		var loose := 0
		for id in out.protection.keys():
			if not zone_ids.has(id):
				var waiting = out.protection[id]
				loose += maxi(int(waiting), 0) if _is_number(waiting) else 0
				out.protection.erase(id)
		if loose > 0:
			var stash = out.get("stash")
			out["stash"] = (maxi(int(stash), 0) if _is_number(stash) else 0) + loose
	return out

static func _is_number(v) -> bool:
	return v is int or v is float
