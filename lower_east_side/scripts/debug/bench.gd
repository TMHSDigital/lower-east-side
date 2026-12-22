extends RefCounted
## --bench: let the city settle for 200 frames, then average 300 frames and print them.
## With --pose=fast_drive it times 30 s of driving instead, which crosses about five of the
## city's tiles (world/tiles.gd). `frame` is the average, which one hitch can shift; `median`
## it can't. `worst` is the longest frame, `p99` the longest but for 1%.

const SETTLE := 200
const FRAMES := 300
const LONG_USEC := 30_000_000

var _frames := 0
var _times := PackedInt32Array()
var _gpu := 0.0
var _draws := 0
var _last := 0
var _total := 0
var _went := 0.0  # metres the player moved meanwhile
var _was := Vector3.ZERO

## Called from debug_tools.gd's _process once per frame while --bench is on.
func frame(dt: Node) -> void:
	_frames += 1
	var now := Time.get_ticks_usec()
	var long: bool = str(dt.switches.get("--pose", "")) == "fast_drive"
	if _frames == 1:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.viewport_set_measure_render_time(dt.get_viewport().get_viewport_rid(), true)
	elif _frames > SETTLE:
		_times.append(now - _last)
		_total += now - _last
		_gpu += RenderingServer.viewport_get_measured_render_time_gpu(dt.get_viewport().get_viewport_rid())
		_draws += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_went += dt.player.global_position.distance_to(_was)
	_last = now
	_was = dt.player.global_position
	var n := _times.size()
	if (long and _total >= LONG_USEC) or (not long and n == FRAMES):
		var sorted := _times.duplicate()
		sorted.sort()
		print("BENCH frame %.2f ms, gpu %.2f ms, draw calls %d, median %.2f ms, p99 %.2f ms, worst %.2f ms%s" % [_total / 1000.0 / n, _gpu / n, _draws / n,
			sorted[n / 2] / 1000.0, sorted[int(n * 0.99)] / 1000.0, sorted[-1] / 1000.0, ", went %.0f m" % _went if long else ""])
		dt.get_tree().quit()
