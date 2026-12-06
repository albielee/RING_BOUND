extends Control
# All on-screen text, drawn directly so it stays crisp at any window size.

var game = null
var f_small
var f_mid
var f_big
var f_title
var t = 0.0

func _ready():
	game = get_node("../..")
	var data = load("res://Fonts/DejaVuSans-Bold.ttf")
	f_small = make_font(data, 10)
	f_mid = make_font(data, 14)
	f_big = make_font(data, 24)
	f_title = make_font(data, 34)

func make_font(data, size):
	var f = DynamicFont.new()
	f.font_data = data
	f.size = size
	f.use_filter = true
	return f

func _process(delta):
	t += delta
	update()

func centered(font, y, text, col):
	var w = font.get_string_size(text).x
	draw_string(font, Vector2((rect_size.x - w) * 0.5, y), text, col)

func shadowed(font, y, text, col):
	var w = font.get_string_size(text).x
	var x = (rect_size.x - w) * 0.5
	draw_string(font, Vector2(x + 1, y + 2), text, Color(0, 0, 0, 0.5 * col.a))
	draw_string(font, Vector2(x, y), text, col)

func dim():
	draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.02, 0.02, 0.06, 0.6))

func draw_powers():
	# slow-motion tint around the screen edges
	if game.time_scale < 0.95:
		var k = min(1.0, (1.0 - game.time_scale) / (1.0 - game.SLOW_SCALE))
		var c = Color(0.35, 0.6, 1.0, 0.10 * k)
		draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.3, 0.5, 1.0, 0.05 * k))
		for i in range(4):
			var m = 3.0 + i * 3.0
			draw_rect(Rect2(Vector2(m, m), rect_size - Vector2(m, m) * 2.0), c, false, 3.0)
	# list of active power-ups with draining bars
	var y = 50.0
	var names = []
	if game.shield:
		names.append("shield")
	for k in game.active.keys():
		names.append(k)
	for k in names:
		var info = game.POWERS[k]
		var col = info.col
		draw_circle(Vector2(15, y - 3), 5.0, Color(0, 0, 0, 0.4))
		draw_circle(Vector2(15, y - 3), 4.0, col)
		draw_string(f_small, Vector2(25, y + 2), info.name, Color(0, 0, 0, 0.6))
		draw_string(f_small, Vector2(24, y + 1), info.name, col)
		if k != "shield":
			var frac = clamp(game.active[k] / info.dur, 0.0, 1.0)
			var bx = 24.0
			draw_rect(Rect2(Vector2(bx, y + 4), Vector2(56, 2.5)), Color(1, 1, 1, 0.15))
			draw_rect(Rect2(Vector2(bx, y + 4), Vector2(56 * frac, 2.5)), col)
		y += 17.0

func _draw():
	var S = game.St
	var white = Color(1, 1, 1)
	var soft = Color(0.75, 0.82, 1.0)
	var accent = Color(0.55, 0.95, 1.0)
	match game.state:
		S.TITLE:
			draw_rect(Rect2(Vector2.ZERO, Vector2(rect_size.x, 150)), Color(0.02, 0.02, 0.06, 0.55))
			shadowed(f_title, 58, "RING", accent)
			shadowed(f_title, 94, "BOUND", Color(1, 0.55, 0.75))
			centered(f_small, 120, "Climb the tower of spinning rings", soft)
			var by = rect_size.y - 118
			draw_rect(Rect2(Vector2(0, by - 18), Vector2(rect_size.x, 136)), Color(0.02, 0.02, 0.06, 0.6))
			centered(f_small, by, "TAP  /  SPACE   hop over gaps & spikes", white)
			centered(f_small, by + 18, "SWIPE UP  /  ↑   leap to the next ring", white)
			centered(f_small, by + 36, "Leave each ring before its timer runs out", soft)
			if game.best > 0:
				centered(f_small, by + 58, "BEST  %d   (%d rings)" % [game.best, game.best_rings], Color(1, 0.85, 0.3))
			var a = 0.55 + 0.45 * sin(t * 4.0)
			centered(f_mid, by + 86, "TAP TO START", Color(1, 1, 1, a))
		S.PLAYING, S.PAUSED, S.OVER:
			draw_string(f_mid, Vector2(10, 22), str(game.score), white)
			var rings = "RING %d" % (game.level + 1)
			var w = f_small.get_string_size(rings).x
			draw_string(f_small, Vector2(rect_size.x - w - 10, 20), rings, accent)
			draw_string(f_small, Vector2(10, 36), "● %d" % game.coins, Color(1, 0.85, 0.3))
			var tm = "%.1fs" % game.ring_time
			var tw = f_small.get_string_size(tm).x
			var tc = soft if game.ring_time > 2.0 else Color(1, 0.4, 0.45)
			draw_string(f_small, Vector2(rect_size.x - tw - 10, 34), tm, tc)
			draw_powers()
			if game.state == S.PLAYING and game.level == 0 and game.ring_time > game.ring_time_max - 3.5:
				centered(f_small, rect_size.y - 24, "Swipe up / ↑ to leap", Color(1, 1, 1, 0.8))
			if game.state == S.PAUSED:
				dim()
				shadowed(f_big, rect_size.y * 0.45, "PAUSED", white)
				centered(f_small, rect_size.y * 0.45 + 24, "Tap or press Space to resume", soft)
			elif game.state == S.OVER and game.over_time > 0.35:
				dim()
				var y = rect_size.y * 0.32
				shadowed(f_big, y, "GAME OVER", Color(1, 0.45, 0.55))
				centered(f_small, y + 22, game.death_reason, soft)
				centered(f_small, y + 58, "SCORE", soft)
				shadowed(f_big, y + 86, str(game.score), white)
				centered(f_small, y + 108, "%d %s   ● %d %s" % [game.level, "ring" if game.level == 1 else "rings", game.coins, "coin" if game.coins == 1 else "coins"], soft)
				if game.new_best:
					var a2 = 0.6 + 0.4 * sin(t * 8.0)
					centered(f_mid, y + 136, "NEW BEST!", Color(1, 0.85, 0.3, a2))
				else:
					centered(f_small, y + 136, "BEST  %d" % game.best, Color(1, 0.85, 0.3))
				if game.over_time > 0.6:
					var a3 = 0.55 + 0.45 * sin(t * 4.0)
					centered(f_mid, y + 176, "TAP TO RETRY", Color(1, 1, 1, a3))
