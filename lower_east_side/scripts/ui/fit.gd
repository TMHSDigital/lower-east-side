extends RefCounted
## Text that has only so much room.

const LEAST := 13

## Sets a label's words, in letters just small enough that they stay within `most` pixels.
static func say(l: Label, text: String, size: int, most: float) -> void:
	l.text = text
	var wide := l.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var fits := size if wide <= most else clampi(floori(size * most / wide), LEAST, size)
	if l.get_theme_font_size("font_size") != fits:
		l.add_theme_font_size_override("font_size", fits)
