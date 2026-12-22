extends RefCounted
## --bench: let the city settle for 200 frames, then average 300 frames and print them.
## --bench=settled waits 15 s and times 15 s, to compare builds without the first seconds.
## With --pose=fast_drive it times 30 s of driving instead, which crosses about five of the
## city's tiles (world/tiles.gd). `frame` is the average, which one hitch can shift; `median`
## it can't. `worst` is the longest frame, `p99` the longest but for 1%.

const SETTLE := 200
const FRAMES := 300
const LONG_USEC := 30_000_000
## --bench=settled: well past the busy first seconds, and by the clock, so that every build
## is timed over the same stretch of a drive.
const SETTLED_WAIT_USEC := 15_000_000
const SETTLED_USEC := 15_000_000

var _frames := 0
var _times := PackedInt32Array()
var _gpu := 0.0
var _draws := 0
var _last := 0
var _start := 0
var _total := 0
var _went := 0.0  # metres the player moved meanwhile
var _was := Vector3.ZERO

## Called from debug_tools.gd's _process once per frame while --bench is on.
func frame(dt: Node) -> void:
	_frames += 1
	var now := Time.get_ticks_usec()
	var settled: bool = str(dt.switches.get("--bench", "")) == "settled"
	var fast: bool = str(dt.switches.get("--pose", "")) == "fast_drive"
	var enough := SETTLED_USEC if settled else LONG_USEC if fast else 0
	if _frames == 1:
		_start = now
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(dt.get_viewport().get_viewport_rid(), true)
	elif (now - _start > SETTLED_WAIT_USEC) if settled else _frames > SETTLE:
		_times.append(now - _last)
		_total += now - _last
		_gpu += RenderingServer.viewport_get_measured_render_time_gpu(dt.get_viewport().get_viewport_rid())
		_draws += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_went += dt.player.global_position.distance_to(_was)
	_last = now
	_was = dt.player.global_position
	var n := _times.size()
	if (_total >= enough) if enough > 0 else n == FRAMES:
		var sorted := _times.duplicate()
		sorted.sort()
		print("BENCH frame %.2f ms, gpu %.2f ms, draw calls %d, median %.2f ms, p99 %.2f ms, worst %.2f ms%s" % [_total / 1000.0 / n, _gpu / n, _draws / n,
			sorted[n / 2] / 1000.0, sorted[int(n * 0.99)] / 1000.0, sorted[-1] / 1000.0, ", went %.0f m" % _went if fast else ""])
		dt.get_tree().quit()
