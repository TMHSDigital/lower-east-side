extends RefCounted
## The debug switches a run was started with, after `--` on the command line: switch ->
## its value, or true. scripts/debug/debug_tools.gd lists them. Always empty in a release
## build (#11), which doesn't have the debug scripts either. The only script that reads
## the command line.

static func read() -> Dictionary:
	var out := {}
	if not OS.is_debug_build():
		return out
	for a in OS.get_cmdline_user_args():
		out[a.get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else true
	if OS.has_environment("SIGNPROBE"):
		out["SIGNPROBE"] = OS.get_environment("SIGNPROBE")
	return out
