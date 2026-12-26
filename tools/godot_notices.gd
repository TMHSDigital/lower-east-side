extends SceneTree
## Writes the license of the Godot engine and of everything built into it to the file given
## after --, from the engine that runs this. tools/release.ps1 puts it into each build.

func _initialize() -> void:
	var out := PackedStringArray(["This game is made with Godot Engine (godotengine.org).\n", Engine.get_license_text(),
		"\nGodot Engine contains the work of others:\n"])
	for part in Engine.get_copyright_info():
		out.append("\n== %s ==" % part.name)
		for p in part.parts:
			for c in p.copyright:
				out.append("Copyright (c) " + c)
			out.append("License: " + p.license)
	out.append("\n\nThe text of these licenses:")
	var texts := Engine.get_license_info()
	for id in texts:
		out.append("\n== %s ==\n%s" % [id, texts[id]])
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string("\n".join(out) + "\n")
	f.close()
	quit()
