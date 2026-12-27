extends RefCounted
## The game's icon on its window and in the taskbar. Godot shrinks the big picture for it, which
## gets rough, and sets it while the game still loads: the taskbar then stayed on a blank icon. So
## the game sets it again when it is up, from the drawing in the .ico that has the right size.

const FILE := "res://assets/icon/icon.ico"

static func apply() -> void:
	if DisplayServer.get_name() != "Windows":
		return
	var icon := picture(FileAccess.get_file_as_bytes(FILE), wanted(DisplayServer.screen_get_dpi(DisplayServer.window_get_current_screen())))
	if icon != null:
		DisplayServer.set_icon(icon)

## How big Windows wants a window's icon: 32 pixels, times the screen's scale.
static func wanted(dpi: int) -> int:
	return roundi(32.0 * dpi / 96.0)

## The smallest drawing in an .ico that is at least `size` pixels wide, or the biggest there is.
static func picture(ico: PackedByteArray, size: int) -> Image:
	var best := 0
	var at := 0
	for i in (ico.decode_u16(4) if ico.size() > 6 else 0):
		var entry := 6 + 16 * i
		var width: int = ico[entry] if ico[entry] > 0 else 256
		if best == 0 or (width < best and width >= size) or (width > best and best < size):
			best = width
			at = entry
	if best == 0:
		return null
	var from := ico.decode_u32(at + 12)
	var data := ico.slice(from, from + ico.decode_u32(at + 8))
	var out := Image.new()
	if data[0] == 0x89:  # the biggest one is a PNG
		return out if out.load_png_from_buffer(data) == OK else null
	# The others are plain pixels, blue first and the lowest row first.
	var pixels := data.slice(40, 40 + best * best * 4)
	for p in range(0, pixels.size(), 4):
		var blue := pixels[p]
		pixels[p] = pixels[p + 2]
		pixels[p + 2] = blue
	out.set_data(best, best, false, Image.FORMAT_RGBA8, pixels)
	out.flip_y()
	return out
