extends Reference
# Builds the game's 5x7 pixel font (a BitmapFont) from Fonts/pixel5x7.png.
# Glyphs sit in one row of 6x8 cells, in the order of CHARS.
# Lower-case letters reuse the capitals. Draw it at whole-number scales.

const CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,!?:'-+/%&()_●↑"

static func make():
	var tex = load("res://Fonts/pixel5x7.png")
	var chars = CHARS
	var font = BitmapFont.new()
	font.add_texture(tex)
	font.height = 8
	font.ascent = 7
	for i in range(chars.length()):
		var code = chars.ord_at(i)
		var rect = Rect2(i * 6, 0, 5, 7)
		font.add_char(code, 0, rect, Vector2.ZERO, 6)
		var ch = chars.substr(i, 1)
		if ch.to_lower() != ch:
			font.add_char(ch.to_lower().ord_at(0), 0, rect, Vector2.ZERO, 6)
	return font
