extends Node2D
# Screen-space background: a slowly drifting starfield that turns with the
# camera, so the world flip reads as the whole universe rolling over.

const W = 260.0
const H = 426.0
var stars = []
var t = 0.0
var game = null

func _ready():
	game = get_node("../..")
	for _i in range(90):
		stars.append({
			"p": Vector2(rand_range(-W, W), rand_range(-H, H)),
			"s": rand_range(0.4, 1.4),
			"tw": rand_range(0, TAU),
			"depth": rand_range(0.2, 1.0)})

func _process(delta):
	t += delta
	update()

func _draw():
	var centre = Vector2(W, H) * 0.5
	var rot = -game.cam.rotation
	draw_rect(Rect2(Vector2.ZERO, Vector2(W, H)), Color(0.043, 0.055, 0.102))
	for i in range(4):
		draw_circle(centre + Vector2(0, 40), 260.0 - i * 55.0, Color(0.09, 0.07, 0.2, 0.12))
	for s in stars:
		var p = s.p + Vector2(0, t * 6.0 * s.depth)
		p.y = wrapf(p.y, -H, H)
		p = p.rotated(rot) + centre
		var a = 0.35 + 0.35 * sin(t * 2.0 + s.tw)
		draw_circle(p, s.s, Color(0.8, 0.85, 1.0, a * s.depth))
