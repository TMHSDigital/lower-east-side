extends Node
## Debug-only hooks, driven by command-line switches after `--`:
##   --autotest[=part]    play through the loop headless and exit 1 on any failure: one
##                        part (autotest.gd's PARTS), or all of them one after another
##   --continue-check     buy the businesses, save, restart the scene from the save and
##                        check the run comes back the same: businesses, registers, cash,
##                        goods, heat, tags and looted cars, and a job on dropped; then
##                        start from an M1 save and check it is converted (exit 1 if not)
##   --pose=edge|traffic|cards|courier|package|order|garage|wall|witness|street|lamp|tag|tagged|
##          pigeons|pigeons_fly|cop_alert|manhunt|patrol|patrol_lights|pause_keys|pause_unsaved|ledger|upkeep|for_sale|protection|anims|moves|wardrobe_m1|creator_street|creator_shop|creator_mirror|creator_build|creator_hair|creator_skin|brawl|aim|
##          fight|street_fight|turf|push|drive|fast_drive|waterfront|fdr|viaduct|bridge|map|title|title_confirm|title_unreadable|milestone|moves|driver   stand somewhere useful for a screenshot
##                        (drive: at the wheel, a scripted lap down the longest wide street;
##                        fast_drive: at top speed across the map, with no traffic)
##                        (map: the map screen open, with turf held, a push, a job and a waypoint)
##                        (title: the title screen, which every other switch here skips;
##                        title_confirm: with New Empire's confirm panel open;
##                        title_unreadable: with a save that can't be opened)
##                        (milestone: a milestone banner over the street)
##   --play               skip the title screen and go straight into play (manual testing;
##                        the run saves and loads as a normal launch does)
##                        (patrol poses are run by cop_director.gd, given the pose by main.gd)
##                        Plays and saves as usual
##   --heat               hold a hot day: Curtis Boone opens a hydrant
##   --rain[=x]           hold a shower of strength x (default 1) for a screenshot or bench
##   --seed=N             start a new run with seed N: its weather, car alarms and the
##                        fence's wanted item (every new run prints its seed; the
##                        map layout is fixed, baked in data/, and never changes)
##   --unbaked            draw the places, tag gates and turf zones from the map, as if
##                        nothing were baked, to test other layouts; never saves the run
##   --world-seed=N       the same, from world seed N instead of world.gd's
##   --bake-world         add what isn't baked yet to data/places.json and data/zones.json
##                        and quit (bake.gd; use tools/test.ps1 -BakeWorld)
##   --screenshot=out.png save a frame and quit
##   --time=day|dusk|night  set the clock before the screenshot or benchmark
##   --bench              after warm-up, average frame time, GPU time and draw calls
##                        over 300 frames (30 s for fast_drive), and the worst frame, print
##                        them and quit; --bench=settled waits 15 s and times 15 s
##   --glare=folder       look down long streets for balls of light, print what is
##                        found, write the pictures and quit (glare.gd; tools/test.ps1 -Glare)
##   SIGNPROBE=<n> (env)  stand in front of shop sign n
## The checks live beside this file: autotest.gd, continue_check.gd, poses.gd and
## bench.gd, each run from here; this file keeps the switches, the watchdog and the
## error catcher.
## main.gd adds this node only when read_switches() finds something, and
## read_switches() finds nothing in release builds, so exported games ignore them.

const Autotest := preload("res://scripts/debug/autotest.gd")
const Bench := preload("res://scripts/debug/bench.gd")
const Glare := preload("res://scripts/debug/glare.gd")
const ContinueCheck := preload("res://scripts/debug/continue_check.gd")
const Poses := preload("res://scripts/debug/poses.gd")
const Balance := preload("res://scripts/debug/balance.gd")
const Bake := preload("res://scripts/debug/bake.gd")

var switches := {}
var player: CharacterBody3D
var hud  # hud.gd

var _placed := {}
var _places  # placement.gd
var _failures: Array[String] = []
var _shot_frames := 0
# The parts, kept here so a coroutine still running in one is never freed with it.
var _poses: Poses
var _auto: Autotest
var _continue: ContinueCheck
var _bench: Bench
var _glare: Glare

## A check run that hasn't finished by then fails with the last step it reached,
## well inside CI's 300 s limit, rather than being killed without a reason.
const WATCHDOG_SECS := 240.0
## How a check run ends; tests swap it for a recorder.
var quit_fn: Callable = func(code: int): get_tree().quit(code)
var _done := false  # a check run quits once, whatever calls finish again
var _step := "start"  # the last step the autotest logged, for the watchdog
var _errors: ErrorCatcher

## Catches script errors (a null access, a bad call) while a check run is on. They
## don't stop the run by themselves, so without this one could break a step
## silently, or stop the autotest's coroutine so it never finishes.
class ErrorCatcher extends Logger:
	var _lock := Mutex.new()
	var _on := false
	var _caught: Array[String] = []

	func capture(on: bool) -> void:
		_lock.lock()
		_on = on
		_lock.unlock()

	func caught() -> Array[String]:
		_lock.lock()
		var out := _caught.duplicate()
		_lock.unlock()
		return out

	# Called from any thread, for every error the engine logs.
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return  # plain push_error()s, ours included, are reported where they happen
		_lock.lock()
		if _on:
			_caught.append("%s:%d: %s" % [file, line, rationale if rationale != "" else code])
		_lock.unlock()

func _is_check_run() -> bool:
	return switches.has("--autotest") or switches.has("--continue-check")

static func read_switches() -> Dictionary:
	var out := {}
	if not OS.is_debug_build():
		return out
	for a in OS.get_cmdline_user_args():
		out[a.get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else true
	if OS.has_environment("SIGNPROBE"):
		out["SIGNPROBE"] = OS.get_environment("SIGNPROBE")
	return out

func _ready() -> void:
	set_process(switches.has("--screenshot") or switches.has("--bench"))
	if _is_check_run():
		_errors = ErrorCatcher.new()
		_errors.capture(true)
		OS.add_logger(_errors)
		var dog := Timer.new()
		dog.wait_time = WATCHDOG_SECS
		dog.one_shot = true
		dog.ignore_time_scale = true  # autotest.gd runs the city part at double speed
		dog.autostart = true
		dog.process_mode = Node.PROCESS_MODE_ALWAYS  # the results screen pauses the game
		dog.timeout.connect(_on_watchdog)
		add_child(dog)

func _exit_tree() -> void:
	if _errors:
		OS.remove_logger(_errors)
		if not _done:
			_carried_errors.append_array(_errors.caught())  # the continue check's first pass

## Script errors caught by a check run's first pass, before the continue check
## reloads the scene; the second pass reports them.
static var _carried_errors: Array[String] = []

func _on_watchdog() -> void:
	if _done:
		return
	_check(false, "the check run finished within %d s (timed out after: %s)" % [WATCHDOG_SECS, _step])
	if switches.has("--continue-check"):
		_finish_continue_check()
	else:
		_finish_autotest()

## Every failed check, one AUTOTEST FAIL line each, script errors included. Printed
## last, so the end of a failed run's log always says why it exits 1.
func failure_report() -> String:
	var lines: Array[String] = []
	for f in _failures:
		lines.append("AUTOTEST FAIL " + f)
	return "\n".join(lines)

## Ends a check run once: turns caught script errors into failures, restates the
## failures and quits with 1 if there are any. Returns false if it already ended.
func _end_check_run(label: String) -> bool:
	if _done:
		print("%s already finished; ignoring a second finish" % label)
		return false
	_done = true
	if _errors:
		_errors.capture(false)
		for e in _carried_errors + _errors.caught():
			_check(false, "no script errors (%s)" % e)
		_carried_errors.clear()
	if not _failures.is_empty():
		print(failure_report())
	print("%s %s: %d failure(s)" % [label, "FAILED" if _failures.size() > 0 else "PASSED", _failures.size()])
	return true

## Stops sounds still playing and gives the audio thread a moment to drop them, so
## the engine doesn't report their streams as leaked at exit.
func _quit_cleanly(code: int) -> void:
	for p in get_tree().root.find_children("*", "AudioStreamPlayer", true, false) \
			+ get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		p.stop()
	if is_inside_tree():
		await get_tree().create_timer(0.1, true, false, true).timeout
	quit_fn.call(code)

func _process(_delta: float) -> void:
	if switches.has("--bench"):
		if _bench == null:
			_bench = Bench.new()
		_bench.frame(self)
		return
	# `godot --path . -- --screenshot=out.png` saves a frame and quits.
	_shot_frames += 1
	if _shot_frames == 160:
		get_viewport().get_texture().get_image().save_png(switches["--screenshot"])
		get_tree().quit()

func probe_sign(fronts: Array) -> void:
	# SIGNPROBE: stand back from one shop sign, facing it.
	if not switches.has("SIGNPROBE") or fronts.is_empty():
		return
	var f: Dictionary = fronts[int(switches["SIGNPROBE"]) % fronts.size()]
	var nn := Vector3(f.n.x, 0, f.n.y)
	player.global_position = Vector3(f.xz.x, 0.34, f.xz.y) + nn * 9.0
	player.face_yaw(atan2(nn.x, nn.z))

func after_spawn(placed: Dictionary, street_samples: Array, bmax: Vector2, places) -> void:
	# Runs once the gameplay objects and traffic are in place.
	_placed = placed
	_places = places
	if switches.has("--time"):
		# Fractions of the day_night.gd cycle: mid-morning, mid-dusk, deep night.
		var at: float = {"day": 0.1, "dusk": 0.5625, "night": 0.75}.get(switches["--time"], 0.1)
		GameState.elapsed = 480.0 * at
	_poses = Poses.new()
	_poses.run_view(self, street_samples, bmax)
	if switches.has("--autotest"):
		_start_autotest()
	if switches.has("--continue-check"):
		_continue = ContinueCheck.new()
		_continue.run(self)
	_poses.run(self)
	if switches.has("--glare"):
		_glare = Glare.new()
		_glare.run(self, street_samples)
	if switches.has("--balance"):
		_run_balance()
	if switches.has("--bake-world"):
		_quit_cleanly(Bake.run(get_parent(), switches))

## The autotest parts the switches ask for: all for a plain --autotest, one for
## --autotest=<part>, and none for a name that isn't a part.
static func parts_wanted(sw: Dictionary) -> Array[String]:
	var asked = sw.get("--autotest")
	if asked is bool:
		return Autotest.PARTS
	var out: Array[String] = []
	if Autotest.PARTS.has(str(asked)):
		out.append(str(asked))
	return out

## Runs the parts asked for. An unknown part fails the run: running nothing must not pass.
func _start_autotest() -> void:
	var parts := parts_wanted(switches)
	if parts.is_empty():
		_check(false, "--autotest=%s names a part (%s)" % [switches["--autotest"], ", ".join(Autotest.PARTS)])
		_finish_autotest()
		return
	_auto = Autotest.new()
	_auto.run(self, parts)

## --balance: prints the economy by numbers (balance.gd), measured on this map, and quits.
func _run_balance() -> void:
	await get_tree().create_timer(0.5).timeout  # turf and pushes have their zones by then
	for line in Balance.report(Balance.measure(get_parent())):
		print(line)
	_quit_cleanly(0)

## Stands the player by the nearest facade; see poses.gd.
func _stand_by_wall():
	return Poses.stand_by_wall(self)

## main.gd calls this when the map can't be loaded or downloaded: the autotest and
## the continue check fail straight away, with the reason, rather than hang.
func map_failed(why: String) -> void:
	if switches.has("--bake-world"):
		_quit_cleanly(1)
		return
	if not (switches.has("--autotest") or switches.has("--continue-check")):
		return
	_check(false, "the map loads (%s)" % why)
	if switches.has("--continue-check"):
		_finish_continue_check()
	else:
		_finish_autotest()

## Called by main.gd before it reads the save: point it at a scratch file, and
## start the first pass from a new run.
static func begin_continue_check() -> void:
	ContinueCheck.begin()

func _finish_continue_check() -> void:
	if not _end_check_run("CONTINUE_CHECK"):
		return
	ContinueCheck.finish()
	_quit_cleanly(1 if _failures.size() > 0 else 0)

func _check(ok: bool, what: String) -> void:
	# Autotest assertion: logged either way, counted when it fails.
	print("AUTOTEST %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
		push_error("AUTOTEST FAIL " + what)

func _calm_down() -> void:
	GameState.heat = 0.0
	GameState.heat_changed.emit(0.0)
	for cop in get_tree().get_nodes_in_group("cops"):
		cop.queue_free()

func _finish_autotest() -> void:
	if not _end_check_run("AUTOTEST"):
		return
	if not switches.has("--screenshot"):
		_quit_cleanly(1 if _failures.size() > 0 else 0)
