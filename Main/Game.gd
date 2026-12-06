extends Node2D
# Ring Bound: the core game.
#
# The world is kept in a canonical frame: the ring the player stands on is
# always centred on the origin, the player always sits on its top, and the
# next ring always floats directly above it. When the player leaps past the
# midpoint between the two rings, the whole world is rotated 180 degrees
# around the next ring (so its underside becomes its top) and the camera is
# given the opposite rotation, then eased back. That is the "world flip".

const GRAVITY = 1100.0
const HOP_V = 285.0          # apex ~37px: never enough to reach the next ring
const SETTLE_TIME = 1.2      # after landing on a new ring: it holds still, the countdown
                             # waits and leaping is locked, all ending at the same moment
const SPIN_RAMP_TIME = 0.4   # then the spin eases back up to full speed
const LEAP_V = 400.0         # apex well past the midpoint between rings
const APEX_BAND = 80.0       # below this vertical speed the jump "hangs"...
const APEX_GRAVITY = 0.55    # ...with lighter gravity
const FALL_GRAVITY = 1.3     # and falls back faster than it rose
const HOP_AIR = 0.6          # hop airtime with the curve above (for fair ring layout)
const TRAIL_LEN = 7
const LEAP_UPGRADE_WINDOW = 0.18
const COYOTE_TIME = 0.06
const HOP_BUFFER_TIME = 0.12
const FOOT = 5.0             # half width of the player's feet
const PLAYER_H = 22.0
const SPIKE_H = 12.0
const SPIKE_HALF = 7.0
const ORB_R = 5.0
const TOP = -PI / 2          # world angle of the player on the current ring
const FLIP_TIME = 0.6
const SWIPE_DIST = 22.0
const SAVE_PATH = "user://ringbound.cfg"
const MAGNET_RANGE = 85.0
const SLOW_SCALE = 0.5
const POWER_KINDS = ["slow", "shield", "magnet", "double", "float"]

enum St { TITLE, PLAYING, PAUSED, OVER }
enum P { GROUND, AIR, FALLING, DEAD }

class Ring:
	var center = Vector2.ZERO
	var radius = 64.0
	var phase = 0.0
	var spin = 1.4
	var osc_amp = 0.0
	var osc_freq = 0.0
	var t = 0.0
	var gaps = []     # [local_angle, half_width]
	var spikes = []   # local angles
	var orbs = []     # {a, h, kind, taken}
	var form = 0.0
	var broken = false
	var hue = 0.5
	var level = 0
	var spin_scale = 1.0

	func cur_spin():
		return spin + osc_amp * sin(t * osc_freq)

	func advance(delta, spinning):
		t += delta
		if spinning:
			phase = wrapf(phase + cur_spin() * spin_scale * delta, -PI, PI)
		form = min(1.0, form + delta * 2.5)

onready var cam = $Camera
onready var player = $Player
onready var sfx = $Sfx

var font_small
var state = St.TITLE
var cur = null
var nxt = null
var gap_dist = 80.0
var level = 0
var score = 0
var coins = 0
var best = 0
var best_rings = 0
var new_best = false
var ring_time = 0.0
var ring_time_max = 1.0
var tick_acc = 0.0
var grace = 0.0
var ramp = 1.0
var fresh_ring = false

# player
var p_state = P.GROUND
var h = 0.0
var v = 0.0
var coyote = 0.0
var hop_time = 0.0
var leaped = false
var hop_buffer = 0.0
var squash = 0.0
var anim_t = 0.0
var run_phase = 0.0
var blink_t = 2.0
var dust_t = 0.0
var ready_flash = 0.0
var deny_t = 0.0
var trail = []
var trail_tick = 0
var death_reason = ""
var over_time = 0.0

# camera
var flip_t = 1.0
var flip_from = 0.0
var shake = 0.0

# effects (all in world space, rebased on every flip)
var shards = []
var sparks = []
var popups = []

# touch
var touch_start = Vector2.ZERO
var touch_ms = 0
var touch_leaped = false

# power-ups: timed ones live in `active` (name -> seconds left, real time)
var POWERS = {
	"slow": {"name": "SLOW-MO", "col": Color(0.45, 0.75, 1.0), "dur": 4.0},
	"shield": {"name": "SHIELD", "col": Color(0.35, 1.0, 0.92), "dur": 0.0},
	"magnet": {"name": "MAGNET", "col": Color(1.0, 0.42, 0.42), "dur": 7.0},
	"double": {"name": "x2 SCORE", "col": Color(1.0, 0.62, 0.2), "dur": 8.0},
	"float": {"name": "FLOAT", "col": Color(0.88, 0.86, 1.0), "dur": 5.0},
}
var active = {}
var shield = false
var inv_t = 0.0
var time_scale = 1.0
var flyers = []

func _ready():
	randomize()
	font_small = DynamicFont.new()
	font_small.font_data = load("res://Fonts/DejaVuSans-Bold.ttf")
	font_small.size = 9
	load_best()
	new_world()
	state = St.TITLE

# ------------------------------------------------------------------ world

func new_world():
	level = 0
	ready_flash = 0.0
	deny_t = 0.0
	trail.clear()
	active.clear()
	shield = false
	inv_t = 0.0
	time_scale = 1.0
	flyers.clear()
	grace = 0.0
	ramp = 1.0
	fresh_ring = false
	score = 0
	coins = 0
	new_best = false
	shards.clear()
	sparks.clear()
	popups.clear()
	cur = make_ring(0, TOP)
	cur.phase = 0.0
	cur.form = 1.0
	place_next()
	nxt.form = 1.0
	ring_time_max = time_for(0)
	ring_time = ring_time_max
	p_state = P.GROUND
	h = 0.0
	v = 0.0
	leaped = false
	hop_buffer = 0.0
	player.visible = true
	player.modulate = Color(1, 1, 1, 1)
	player.rotation = 0
	flip_t = 1.0
	cam.rotation = 0
	cam.position = cam_target()
	shake = 0.0

func place_next():
	nxt = make_ring(level + 1, null)
	gap_dist = rand_range(86.0, 102.0)
	nxt.center = Vector2(0, -(cur.radius + gap_dist + nxt.radius))

func time_for(n):
	return max(4.0, 9.0 - 0.25 * n)

func make_ring(n, safe_local):
	var r = Ring.new()
	r.level = n
	r.hue = fmod(0.52 + n * 0.083, 1.0)
	r.radius = rand_range(58.0, 72.0)
	r.phase = rand_range(-PI, PI)
	var base = min(1.35 + 0.06 * n, 2.8)
	r.spin = base if randf() < 0.5 else -base
	if n >= 5 and randf() < 0.35:
		r.osc_amp = min(0.4 * base, base - 1.3) * sign(r.spin)
		r.osc_freq = rand_range(1.2, 2.2)
	var smin = abs(r.spin) - abs(r.osc_amp)
	var smax = abs(r.spin) + abs(r.osc_amp)
	var air = HOP_AIR
	var foot_ang = FOOT / r.radius
	var spacing = max(0.42, smax * 0.38)
	var occupied = []
	if safe_local != null:
		occupied.append([safe_local, 1.4 if n == 0 else 0.9])
	else:
		# every ring keeps one clear landing zone, so a safe leap always exists
		occupied.append([rand_range(-PI, PI), 0.35 + smax * 0.15])

	# gaps: always narrow enough to clear with a single hop at the slowest spin
	var ng = int(clamp(1 + n / 3, 1, 3))
	var hw_max = (smin * air * 0.8 - 2.0 * foot_ang) * 0.5
	var hw_min = foot_ang + 0.05
	for _i in range(ng):
		if hw_max <= hw_min:
			break
		var hw = rand_range(lerp(hw_min, hw_max, min(0.3 + n * 0.04, 0.9)), hw_max)
		var a = find_slot(occupied, hw, spacing)
		if a == null:
			break
		occupied.append([a, hw])
		r.gaps.append([a, hw])
	r.gaps.sort_custom(self, "_sort_first")

	# spikes
	var ns = int(clamp(n / 2 + (1 if n < 2 else 0), 0, 5))
	var sh = SPIKE_HALF / r.radius
	for _i in range(ns):
		var a = find_slot(occupied, sh, spacing)
		if a == null:
			break
		occupied.append([a, sh])
		r.spikes.append(a)

	# coins: some above spikes (hop to grab), some on the ground, some floating
	for s in r.spikes:
		if randf() < 0.6:
			r.orbs.append({"a": s, "h": 40.0, "kind": "coin", "taken": false})
	var extra = 1 + randi() % 2
	for _i in range(extra):
		var a = find_slot(occupied, 0.1, 0.1)
		if a == null:
			break
		occupied.append([a, 0.1])
		r.orbs.append({"a": a, "h": 12.0 if randf() < 0.5 else 40.0, "kind": "coin", "taken": false})
	# power orbs
	if n >= 3 and randf() < 0.22:
		var a = find_slot(occupied, 0.1, 0.2)
		if a != null:
			occupied.append([a, 0.1])
			r.orbs.append({"a": a, "h": 40.0, "kind": "twist", "taken": false})
	if n >= 4 and randf() < 0.25:
		var a = find_slot(occupied, 0.1, 0.2)
		if a != null:
			occupied.append([a, 0.1])
			r.orbs.append({"a": a, "h": 40.0, "kind": "time", "taken": false})
	if n == 2 or (n > 2 and randf() < 0.3):
		var a = find_slot(occupied, 0.12, 0.2)
		if a != null:
			occupied.append([a, 0.12])
			var kind = pick_power()
			r.orbs.append({"a": a, "h": 12.0 if randf() < 0.35 else 40.0, "kind": kind, "taken": false})
	return r

func pick_power():
	# shields are the rarest; float is a little rarer than the rest
	var weights = {"slow": 3.0, "magnet": 3.0, "double": 3.0, "float": 2.0, "shield": 1.0}
	var total = 0.0
	for k in weights:
		total += weights[k]
	var roll = randf() * total
	for k in weights:
		roll -= weights[k]
		if roll <= 0.0:
			return k
	return "slow"

func _sort_first(a, b):
	return a[0] < b[0]

func find_slot(occupied, half, spacing):
	for _try in range(40):
		var a = rand_range(-PI, PI)
		var ok = true
		for o in occupied:
			if abs(angdiff(a, o[0])) < o[1] + half + spacing:
				ok = false
				break
		if ok:
			return a
	return null

static func angdiff(a, b):
	return wrapf(a - b, -PI, PI)

func is_solid(r, world_angle):
	if r.broken:
		return false
	if r.form < 1.0 and r != cur:
		return true
	if r == cur and active.has("float"):
		return true
	var local = world_angle - r.phase
	var foot_ang = FOOT / r.radius
	for g in r.gaps:
		if abs(angdiff(local, g[0])) < g[1] - foot_ang:
			return false
	return true

# ------------------------------------------------------------------ loop

func _process(delta):
	if state == St.PAUSED:
		return
	var playing = state == St.PLAYING
	var real = delta
	if playing:
		update_powers(real)
	var target_scale = SLOW_SCALE if active.has("slow") else 1.0
	time_scale = lerp(time_scale, target_scale, 1.0 - exp(-10.0 * real))
	delta *= time_scale
	if playing:
		update_grace(delta)
	cur.advance(delta, playing or state == St.OVER)
	nxt.advance(delta, true)
	if playing:
		update_timer(delta)
		update_player(delta)
	elif state == St.OVER:
		over_time += real
		if p_state == P.FALLING:
			fall_step(delta)
	update_effects(delta)
	update_camera(real)
	update_player_sprite(delta)
	update()

func update_powers(delta):
	for k in active.keys():
		active[k] -= delta
		if active[k] <= 0.0:
			active.erase(k)
			sfx.play("power_end")
	inv_t = max(0.0, inv_t - delta)
	if active.has("magnet"):
		var target = player_pos() + Vector2(0, -PLAYER_H * 0.5)
		for r in [cur, nxt]:
			for o in r.orbs:
				if not o.taken and o.kind == "coin" and r.form >= 1.0:
					var p = orb_world_pos(r, o)
					if p.distance_to(target) < MAGNET_RANGE:
						o.taken = true
						flyers.append({"p": p, "life": 1.0})

func orb_world_pos(r, o):
	var a = o.a + r.phase
	return r.center + Vector2(cos(a), sin(a)) * (r.radius + o.h)

func activate(kind, pos):
	var info = POWERS[kind]
	if kind == "shield":
		shield = true
	else:
		active[kind] = info.dur
	popup(pos + Vector2(0, -12), info.name + "!", info.col)
	burst(pos, info.col, 16)
	sfx.play("power")

func use_shield(pos):
	shield = false
	inv_t = 0.8
	shake = max(shake, 3.0)
	burst(pos, POWERS["shield"].col, 20)
	popup(pos + Vector2(0, -16), "SAVED!", POWERS["shield"].col)
	sfx.play("shield_break")

func update_grace(delta):
	if grace > 0.0:
		grace = max(0.0, grace - delta)
		cur.spin_scale = 0.0
		if grace == 0.0:
			ramp = 0.0
			ready_flash = 0.45
			sfx.play("ready")
	elif ramp < 1.0:
		ramp = min(1.0, ramp + delta / SPIN_RAMP_TIME)
		cur.spin_scale = ramp * ramp * (3.0 - 2.0 * ramp)
	else:
		cur.spin_scale = 1.0

func update_timer(delta):
	if cur.broken:
		return
	if grace > 0.0:
		return
	ring_time -= delta
	if ring_time < 2.0:
		tick_acc += delta
		if tick_acc > 0.33:
			tick_acc = 0.0
			sfx.play("tick")
	if ring_time <= 0.0:
		ring_time = 0.0
		shatter(cur)
		cur.broken = true
		death_reason = "The ring crumbled"
		sfx.play("crumble")

func update_player(delta):
	hop_buffer = max(0.0, hop_buffer - delta)
	deny_t = max(0.0, deny_t - delta)
	ready_flash = max(0.0, ready_flash - delta)
	match p_state:
		P.GROUND:
			h = 0.0
			v = 0.0
			if is_solid(cur, TOP):
				coyote = 0.0
				if hop_buffer > 0.0:
					hop_buffer = 0.0
					do_hop()
			else:
				coyote += delta
				if coyote > COYOTE_TIME:
					start_fall()
		P.AIR:
			hop_time += delta
			v -= GRAVITY * gravity_scale(v) * delta
			h += v * delta
			# Only while moving away from this ring: straight after a transfer the
			# player is falling towards the new ring, and the new gap can be
			# shorter than the old one, which used to trigger a second transfer.
			if v > 0.0 and h > gap_dist * 0.5:
				transfer()
			elif h <= 0.0 and v < 0.0:
				if is_solid(cur, TOP):
					land()
				else:
					start_fall()
		P.FALLING:
			fall_step(delta)
			return
		P.DEAD:
			return
	check_spikes()
	check_orbs()

func gravity_scale(vel):
	if abs(vel) < APEX_BAND:
		return APEX_GRAVITY
	return FALL_GRAVITY if vel < 0.0 else 1.0

func fall_step(delta):
	v -= GRAVITY * 0.6 * delta
	h += v * delta
	player.rotation += delta * 6.0
	if h < -cur.radius * 0.85:
		h = -cur.radius * 0.85
		if p_state != P.DEAD:
			player.visible = false
			burst(player_pos(), Color(1, 1, 1), 14)
			if state == St.PLAYING:
				game_over()
			p_state = P.DEAD

func start_fall():
	if (shield or inv_t > 0.0) and not cur.broken:
		if inv_t <= 0.0:
			use_shield(player_pos())
		p_state = P.AIR
		h = 0.01
		v = HOP_V * 1.05
		hop_time = 1.0
		leaped = true
		squash = -0.3
		return
	p_state = P.FALLING
	v = min(v, 0.0)
	if death_reason == "":
		death_reason = "Fell through a gap"
	sfx.play("fall")

func do_hop():
	p_state = P.AIR
	v = HOP_V
	hop_time = 0.0
	leaped = false
	squash = -0.25
	dust_burst(player_pos(), 2)
	sfx.play("hop")

func do_leap():
	p_state = P.AIR
	v = LEAP_V
	hop_time = 0.0
	leaped = true
	squash = -0.4
	trail.clear()
	dust_burst(player_pos(), 5)
	sfx.play("leap")

func land():
	p_state = P.GROUND
	h = 0.0
	v = 0.0
	coyote = 0.0
	squash = 0.3
	sfx.play("land")
	dust_burst(player_pos(), 6 if leaped else 3)
	if fresh_ring:
		fresh_ring = false
		grace = SETTLE_TIME
		cur.spin_scale = 0.0
		squash = 0.45
		shake = max(shake, 1.5)
	if hop_buffer > 0.0:
		hop_buffer = 0.0
		do_hop()

func check_spikes():
	if cur.broken or h > SPIKE_H or inv_t > 0.0:
		return
	var local = TOP - cur.phase
	var foot = FOOT * 0.8
	for s in cur.spikes:
		var d = abs(angdiff(local, s)) * cur.radius
		if d < SPIKE_HALF + foot:
			var top = SPIKE_H * clamp(1.0 - max(0.0, d - foot) / SPIKE_HALF, 0.0, 1.0)
			if h < top - 1.0:
				if shield:
					use_shield(player_pos())
					p_state = P.AIR
					v = max(v, HOP_V * 0.9)
					hop_time = 1.0
					leaped = true
					return
				death_reason = "Spiked"
				kill()
				return

func check_orbs():
	var local = TOP - cur.phase
	for o in cur.orbs:
		if o.taken:
			continue
		var d = abs(angdiff(local, o.a)) * cur.radius
		if d < ORB_R + 6.0 and abs((h + PLAYER_H * 0.5) - o.h) < ORB_R + PLAYER_H * 0.5:
			o.taken = true
			var pos = cur.center + Vector2(cos(TOP), sin(TOP)) * (cur.radius + o.h)
			match o.kind:
				"coin":
					coins += 1
					add_score(25, pos, Color(1, 0.85, 0.3))
					sfx.play("coin")
					burst(pos, Color(1, 0.85, 0.3), 8)
				"twist":
					cur.spin = -cur.spin
					cur.osc_amp = -cur.osc_amp
					add_score(50, pos, Color(0.8, 0.5, 1))
					popup(pos + Vector2(0, -12), "TWIST!", Color(0.8, 0.5, 1))
					sfx.play("twist")
					burst(pos, Color(0.8, 0.5, 1), 12)
				"time":
					ring_time = min(ring_time + 3.0, ring_time_max + 3.0)
					add_score(50, pos, Color(0.4, 1, 0.6))
					popup(pos + Vector2(0, -12), "+3s", Color(0.4, 1, 0.6))
					sfx.play("time")
					burst(pos, Color(0.4, 1, 0.6), 12)
				_:
					activate(o.kind, pos)

func transfer():
	# Rotate the world 180 degrees about the next ring's centre and move that
	# centre to the origin: p' = c - p. The camera gets the same transform
	# plus a half turn, so nothing visibly jumps; then it eases back upright.
	var c = nxt.center
	var old = cur
	cur = nxt
	cur.center = Vector2.ZERO
	cur.phase = wrapf(cur.phase + PI, -PI, PI)
	cur.form = 1.0
	cur.spin_scale = 1.0
	fresh_ring = true
	grace = 0.0
	ramp = 1.0
	old.center = c
	old.phase = wrapf(old.phase + PI, -PI, PI)
	h = gap_dist - h
	v = -v
	for e in shards:
		e.p = c - e.p
		e.v = -e.v
	for e in sparks:
		e.p = c - e.p
		e.v = -e.v
	for e in popups:
		e.p = c - e.p
	for e in flyers:
		e.p = c - e.p
	for e in trail:
		e.p = c - e.p
	cam.position = c - cam.position
	flip_from = PI if cur.spin > 0 else -PI
	cam.rotation = flip_from
	flip_t = 0.0

	if not old.broken:
		shatter(old)
	level += 1
	add_score(100, Vector2(0, -cur.radius - 34), Color(0.6, 0.95, 1))
	ring_time_max = time_for(level)
	ring_time = ring_time_max
	death_reason = ""
	place_next()
	sfx.play("flip")

func kill():
	if p_state == P.DEAD:
		return
	p_state = P.DEAD
	player.visible = false
	burst(player_pos(), Color(1, 0.35, 0.45), 22)
	burst(player_pos(), Color(1, 1, 1), 10)
	shake = 7.0
	game_over()

func game_over():
	state = St.OVER
	active.clear()
	shield = false
	over_time = 0.0
	shake = max(shake, 4.0)
	sfx.play("death")
	if score > best:
		best = score
		new_best = true
	best_rings = max(best_rings, level)
	save_best()

func add_score(n, pos, col):
	if active.has("double"):
		n *= 2
	score += n
	popup(pos, "+" + str(n), col)

# ------------------------------------------------------------------ effects

func shatter(r):
	var n = 28
	var col = Color.from_hsv(r.hue, 0.55, 1.0)
	for i in range(n):
		var a = TAU * (i + 0.5) / n
		var local = a - r.phase
		var in_gap = false
		for g in r.gaps:
			if abs(angdiff(local, g[0])) < g[1]:
				in_gap = true
		if in_gap:
			continue
		var dir = Vector2(cos(a), sin(a))
		shards.append({
			"p": r.center + dir * r.radius,
			"v": dir * rand_range(30, 110) + Vector2(rand_range(-30, 30), rand_range(-30, 30)),
			"a": a + PI / 2, "av": rand_range(-6, 6),
			"len": TAU * r.radius / n * 0.85, "life": 1.0, "col": col})
	for s in r.spikes:
		var a = s + r.phase
		var dir = Vector2(cos(a), sin(a))
		sparks.append({"p": r.center + dir * r.radius, "v": dir * 80, "life": 0.8,
			"col": Color(1, 0.35, 0.45)})

func dust_burst(pos, n):
	for i in range(n):
		var side = -1.0 if i % 2 == 0 else 1.0
		sparks.append({"p": pos + Vector2(side * rand_range(2, 6), -1),
			"v": Vector2(side * rand_range(25, 60), rand_range(-25, -8)),
			"life": rand_range(0.25, 0.45), "col": Color(0.75, 0.8, 1.0, 0.6), "r": rand_range(1.2, 2.2)})

func burst(pos, col, n):
	for _i in range(n):
		var a = rand_range(0, TAU)
		sparks.append({"p": pos, "v": Vector2(cos(a), sin(a)) * rand_range(40, 160),
			"life": rand_range(0.4, 0.8), "col": col})

func popup(pos, text, col):
	popups.append({"p": pos, "text": text, "life": 1.0, "col": col})

func update_effects(delta):
	for e in shards:
		e.p += e.v * delta
		e.v *= 0.98
		e.a += e.av * delta
		e.life -= delta * 0.9
	for e in sparks:
		e.p += e.v * delta
		e.v *= 0.92
		e.life -= delta
	for e in popups:
		e.p.y -= 22 * delta
		e.life -= delta * 0.9
	var target = player_pos() + Vector2(0, -PLAYER_H * 0.5)
	for e in flyers:
		e.p = e.p.linear_interpolate(target, 1.0 - exp(-12.0 * delta))
		if e.p.distance_to(target) < 6.0:
			e.life = 0.0
			if state == St.PLAYING:
				coins += 1
				add_score(25, target + Vector2(0, -14), Color(1, 0.85, 0.3))
				sfx.play("coin")
				burst(target, Color(1, 0.85, 0.3), 5)
	flyers = filter_alive(flyers)
	shards = filter_alive(shards)
	sparks = filter_alive(sparks)
	popups = filter_alive(popups)

func filter_alive(list):
	var out = []
	for e in list:
		if e.life > 0.0:
			out.append(e)
	return out

func cam_target():
	return Vector2(0, -(cur.radius + gap_dist * 0.5) + 10)

func update_camera(delta):
	var target = cam_target()
	if p_state == P.AIR:
		target.y -= h * 0.3     # drift with the jump so it feels connected
	cam.position = cam.position.linear_interpolate(target, 1.0 - exp(-6.0 * delta))
	if flip_t < 1.0:
		flip_t = min(1.0, flip_t + delta / FLIP_TIME)
		var k = 0.5 - 0.5 * cos(flip_t * PI)   # ease in and out
		cam.rotation = lerp(flip_from, 0.0, k)
	shake = max(0.0, shake - delta * 14.0)
	cam.offset = Vector2(rand_range(-1, 1), rand_range(-1, 1)) * shake

func player_pos():
	return cur.center + Vector2(0, -(cur.radius + h))

func update_player_sprite(delta):
	# Procedural run cycle on top of the sprite frames: faster frames, a bounce
	# per step, a lean into the run, little feet, blinking and dust puffs.
	var feet_pos = player_pos()
	var eff_spin = abs(cur.cur_spin()) * cur.spin_scale
	var running = p_state == P.GROUND and state == St.PLAYING and eff_spin > 0.15
	var facing = -1.0 if cur.cur_spin() > 0 else 1.0
	player.flip_h = facing < 0
	squash = lerp(squash, 0.0, 1.0 - exp(-12.0 * delta))

	var bob = 0.0
	var step_squash = 0.0
	var lean = 0.0
	if running:
		var rate = 14.0 + eff_spin * 3.0           # sprite frames per second
		anim_t += delta * rate
		run_phase += delta * rate * PI / 4.0      # a step every 4 frames, a stride every 8
		var step = abs(sin(run_phase))
		bob = step * 2.2
		step_squash = (1.0 - step) * 0.08
		lean = 0.14 * facing * min(1.0, eff_spin / 2.0)
		dust_t -= delta
		if dust_t <= 0.0:
			dust_t = rand_range(0.08, 0.16)
			sparks.append({"p": feet_pos + Vector2(-facing * 4.0, -1.0),
				"v": Vector2(-facing * rand_range(20, 45), rand_range(-18, -6)),
				"life": rand_range(0.25, 0.4), "col": Color(0.75, 0.8, 1.0, 0.6), "r": rand_range(1.0, 2.0)})
	elif p_state == P.GROUND:
		anim_t += delta * 6.0
		run_phase = lerp(run_phase, 0.0, 0.2)
		step_squash = sin(OS.get_ticks_msec() * 0.004) * 0.03   # idle breathing
	elif p_state == P.AIR:
		anim_t += delta * 10.0
		step_squash = -clamp(v / 900.0, -0.12, 0.22)            # stretch up, squash down
		lean = facing * clamp(-v / 900.0, -0.16, 0.22)          # lean back rising, forward falling
	player.frame = int(anim_t) % 8

	# blinking (second row of the sheet)
	blink_t -= delta
	if blink_t <= 0.0:
		blink_t = rand_range(1.8, 4.0)
	if blink_t < 0.12 and p_state != P.DEAD:
		player.frame += 8

	# afterimage trail while leaping
	for e in trail:
		e.life -= delta * 3.5
	trail = filter_alive(trail)
	if p_state == P.AIR and leaped and state == St.PLAYING:
		trail_tick += 1
		if trail_tick % 2 == 0:
			trail.append({"p": player.position, "frame": player.frame, "flip": player.flip_h,
				"rot": player.rotation, "sc": player.scale, "life": 1.0})
			if trail.size() > TRAIL_LEN:
				trail.pop_front()

	var base = 0.38
	var sq = squash + step_squash
	player.scale = Vector2(base * (1.0 + sq * 0.6), base * (1.0 - sq))
	if p_state == P.FALLING:
		player.modulate.a = clamp(1.0 + h / cur.radius, 0.2, 1.0)
		player.position = feet_pos
	elif p_state != P.DEAD:
		player.modulate.a = 0.35 if inv_t > 0.0 and int(inv_t * 16.0) % 2 == 0 else 1.0
		player.rotation = lerp_angle(player.rotation, lean, 1.0 - exp(-14.0 * delta))
		player.position = feet_pos + Vector2(0, -bob)

func draw_feet():
	if not player.visible or p_state == P.FALLING or p_state == P.DEAD:
		return
	var base = player_pos()
	var facing = -1.0 if player.flip_h else 1.0
	var running = p_state == P.GROUND and state == St.PLAYING and abs(cur.cur_spin()) * cur.spin_scale > 0.15
	for i in range(2):
		var off = Vector2(-3.0 + 6.0 * i, -1.0)
		if running:
			var ph = run_phase + i * PI
			off = Vector2(cos(ph) * 4.5 * facing, -max(0.0, sin(ph)) * 3.0 - 1.0)
		elif p_state == P.AIR:
			off = Vector2((-2.0 + 4.0 * i) * 0.8, -2.0 + (2.0 if v < 0 else 0.0))
		var p = base + off.rotated(player.rotation)
		draw_set_transform(p, 0, Vector2(1.0, 0.7))
		draw_circle(Vector2.ZERO, 3.4, Color(0.086, 0.094, 0.19))
		draw_circle(Vector2.ZERO, 2.4, Color(0.86, 0.89, 1.0))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

# ------------------------------------------------------------------ input

func _unhandled_input(e):
	if e is InputEventScreenTouch:
		if e.pressed:
			touch_start = e.position
			touch_ms = OS.get_ticks_msec()
			touch_leaped = false
			press_hop()
		return
	if e is InputEventScreenDrag:
		if not touch_leaped and OS.get_ticks_msec() - touch_ms < 350:
			if touch_start.y - e.position.y > SWIPE_DIST:
				touch_leaped = true
				press_leap()
		return
	if e.is_action_pressed("pause"):
		toggle_pause()
	elif e.is_action_pressed("hop"):
		press_hop()
	elif e.is_action_pressed("leap"):
		press_leap()

func press_hop():
	match state:
		St.TITLE:
			start_game()
		St.PAUSED:
			toggle_pause()
		St.OVER:
			if over_time > 0.6:
				new_world()
				start_game()
		St.PLAYING:
			if p_state == P.GROUND:
				do_hop()
			elif p_state == P.AIR:
				hop_buffer = HOP_BUFFER_TIME

func press_leap():
	match state:
		St.PLAYING:
			if grace > 0.0:
				# not charged yet: hop instead, and show it
				deny()
				if p_state == P.GROUND:
					do_hop()
			elif p_state == P.GROUND:
				do_leap()
			elif p_state == P.AIR and not leaped and hop_time < LEAP_UPGRADE_WINDOW and v > 0:
				# a swipe that started as a tap: upgrade the hop to a leap
				v += LEAP_V - HOP_V
				leaped = true
				trail.clear()
				hop_buffer = 0.0
				squash = -0.4
				sfx.play("leap")
		_:
			press_hop()

func deny():
	if deny_t <= 0.0:
		sfx.play("deny")
	deny_t = 0.3

func start_game():
	state = St.PLAYING
	ring_time_max = time_for(0)
	ring_time = ring_time_max
	death_reason = ""
	grace = SETTLE_TIME          # the first ring settles too, so every ring starts the same way
	cur.spin_scale = 0.0
	sfx.play("start")

func toggle_pause():
	if state == St.PLAYING:
		state = St.PAUSED
	elif state == St.PAUSED:
		state = St.PLAYING

func _notification(what):
	if what == MainLoop.NOTIFICATION_WM_FOCUS_OUT and state == St.PLAYING:
		state = St.PAUSED

# ------------------------------------------------------------------ save

func load_best():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = int(cfg.get_value("score", "best", 0))
		best_rings = int(cfg.get_value("score", "best_rings", 0))

func save_best():
	var cfg = ConfigFile.new()
	cfg.set_value("score", "best", best)
	cfg.set_value("score", "best_rings", best_rings)
	cfg.save(SAVE_PATH)

# ------------------------------------------------------------------ drawing

func _draw():
	draw_ring(nxt, false)
	draw_ring(cur, true)
	draw_trail()
	draw_power_auras()
	draw_feet()
	draw_leap_meter()
	for e in flyers:
		draw_circle(e.p, ORB_R * 0.8, Color(1, 0.85, 0.3))
	for e in shards:
		var d = Vector2(cos(e.a), sin(e.a)) * e.len * 0.5
		var c = e.col
		c.a = clamp(e.life, 0, 1)
		draw_line(e.p - d, e.p + d, c, 3.0, true)
	for e in sparks:
		var c = e.col
		c.a = clamp(e.life * 1.5, 0, 1)
		draw_circle(e.p, e.get("r", 1.6), c)
	for e in popups:
		var c = e.col
		c.a = clamp(e.life * 1.5, 0, 1)
		var w = font_small.get_string_size(e.text).x
		draw_string(font_small, e.p - Vector2(w * 0.5, 0), e.text, c)

func draw_trail():
	var tex = player.texture
	for i in range(trail.size()):
		var e = trail[i]
		var a = e.life * 0.45 * float(i + 1) / trail.size()
		var sc = e.sc
		if e.flip:
			sc.x = -sc.x
		var fr = int(e.frame)
		draw_set_transform(e.p, e.rot, sc)
		draw_texture_rect_region(tex, Rect2(-32, -63, 64, 64),
			Rect2((fr % 8) * 64, (fr / 8) * 64, 64, 64), Color(0.6, 0.9, 1.0, a))
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func draw_leap_meter():
	# small charge meter over the head while the leap is cooling down,
	# and a chevron that pops when it is ready again
	if state != St.PLAYING or not player.visible or p_state == P.FALLING:
		return
	var p = player_pos() + Vector2(0, -PLAYER_H - 9)
	if deny_t > 0.0:
		p.x += sin(deny_t * 60.0) * 2.0
	if grace > 0.0:
		var frac = 1.0 - grace / SETTLE_TIME
		var col = Color(1, 0.4, 0.45) if deny_t > 0.0 else Color(0.6, 0.95, 1.0)
		draw_arc(p, 4.0, 0, TAU, 16, Color(1, 1, 1, 0.18), 2.0, true)
		draw_arc(p, 4.0, TOP, TOP + TAU * frac, int(max(3, 16 * frac)), col, 2.0, true)
	elif ready_flash > 0.0:
		var k = ready_flash / 0.45
		var sz = 3.0 + (1.0 - k) * 3.0
		var col = Color(0.6, 0.95, 1.0, k)
		draw_line(p + Vector2(-sz, sz * 0.5), p + Vector2(0, -sz * 0.5), col, 2.0, true)
		draw_line(p + Vector2(0, -sz * 0.5), p + Vector2(sz, sz * 0.5), col, 2.0, true)

func draw_power_auras():
	if not player.visible or p_state == P.DEAD:
		return
	var t = OS.get_ticks_msec() * 0.001
	var body = player_pos() + Vector2(0, -PLAYER_H * 0.5)
	if active.has("magnet"):
		var mc = POWERS["magnet"].col
		for i in range(6):
			var a0 = t * 1.5 + i * TAU / 6.0
			draw_arc(body, MAGNET_RANGE, a0, a0 + 0.5, 6, Color(mc.r, mc.g, mc.b, 0.25), 1.5, true)
	if active.has("float"):
		var fc = POWERS["float"].col
		# light bridges over the current ring's gaps
		for g in cur.gaps:
			var a0 = g[0] - g[1] + cur.phase
			var a1 = g[0] + g[1] + cur.phase
			var steps = 6
			for j in range(steps):
				var aa = lerp(a0, a1, (j + 0.5) / steps)
				draw_circle(cur.center + Vector2(cos(aa), sin(aa)) * cur.radius, 1.6,
					Color(fc.r, fc.g, fc.b, 0.6 + 0.3 * sin(t * 8.0 + j)))
		var fp = player_pos()
		draw_set_transform(fp, 0, Vector2(1.0, 0.35))
		draw_circle(Vector2.ZERO, 9.0, Color(fc.r, fc.g, fc.b, 0.25 + 0.1 * sin(t * 10.0)))
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	if shield:
		var sc = POWERS["shield"].col
		var rr = 17.0 + sin(t * 5.0) * 0.8
		draw_circle(body, rr, Color(sc.r, sc.g, sc.b, 0.10))
		draw_arc(body, rr, 0, TAU, 32, Color(sc.r, sc.g, sc.b, 0.7), 1.5, true)
		draw_arc(body, rr - 4.0, -2.4, -1.6, 6, Color(1, 1, 1, 0.6), 1.5, true)

func draw_power_icon(kind, p, k, t):
	var info = POWERS[kind]
	var pc = info.col
	var white = Color(1, 1, 1, k)
	var dark = Color(0.08, 0.09, 0.18, k)
	draw_circle(p, ORB_R * 2.2 * (1.0 + 0.15 * sin(t * 6.0)), Color(pc.r, pc.g, pc.b, 0.2 * k))
	draw_circle(p, ORB_R * 1.25, Color(pc.r, pc.g, pc.b, k))
	match kind:
		"slow":
			draw_colored_polygon(PoolVector2Array([p + Vector2(-2.6, -3.2), p + Vector2(2.6, -3.2), p]), dark)
			draw_colored_polygon(PoolVector2Array([p + Vector2(-2.6, 3.2), p + Vector2(2.6, 3.2), p]), dark)
		"shield":
			draw_arc(p, ORB_R * 0.75, 0, TAU, 14, dark, 1.4, true)
			draw_circle(p + Vector2(-1.2, -1.2), 1.0, white)
		"magnet":
			draw_arc(p + Vector2(0, 0.4), 2.6, 0, PI, 8, dark, 1.8, true)
			draw_line(p + Vector2(-2.6, 0.4), p + Vector2(-2.6, -2.8), dark, 1.8)
			draw_line(p + Vector2(2.6, 0.4), p + Vector2(2.6, -2.8), dark, 1.8)
		"double":
			draw_set_transform(p, 0, Vector2(0.62, 0.62))
			var tw = font_small.get_string_size("x2").x
			draw_string(font_small, Vector2(-tw * 0.5, 3.5), "x2", dark)
			draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		"float":
			for yy in [-1.6, 1.4]:
				draw_line(p + Vector2(-2.6, yy + 1.4), p + Vector2(0, yy - 1.2), dark, 1.4, true)
				draw_line(p + Vector2(0, yy - 1.2), p + Vector2(2.6, yy + 1.4), dark, 1.4, true)

func draw_ring(r, is_cur):
	if r.broken:
		return
	var k = r.form
	var ease_k = 1.0 - pow(1.0 - k, 3)
	var R = r.radius * (0.4 + 0.6 * ease_k)
	var c = r.center
	var col = Color.from_hsv(r.hue, 0.55, 1.0, k)
	var faint = Color(col.r, col.g, col.b, 0.16 * k)
	var glow = Color(col.r, col.g, col.b, 0.18 * k)

	# hub and spokes make the spin readable
	draw_circle(c, 4.0, faint)
	for i in range(3):
		var a = r.phase + i * TAU / 3.0
		var d = Vector2(cos(a), sin(a))
		draw_line(c + d * 7.0, c + d * (R - 12.0), faint, 2.0, true)

	# solid arcs between gaps
	if r.gaps.empty():
		draw_arc(c, R, 0, TAU, 72, glow, 8.0, true)
		draw_arc(c, R, 0, TAU, 72, col, 3.0, true)
	else:
		var n = r.gaps.size()
		for i in range(n):
			var g = r.gaps[i]
			var g2 = r.gaps[(i + 1) % n]
			var a0 = g[0] + g[1]
			var a1 = g2[0] - g2[1]
			if i == n - 1:
				a1 += TAU
			if a1 <= a0:
				continue
			var pts = int(max(4, (a1 - a0) / TAU * 72))
			draw_arc(c, R, a0 + r.phase, a1 + r.phase, pts, glow, 8.0, true)
			draw_arc(c, R, a0 + r.phase, a1 + r.phase, pts, col, 3.0, true)
			for a in [a0, a1]:
				draw_circle(c + Vector2(cos(a + r.phase), sin(a + r.phase)) * R, 2.2, col)

	# spikes
	var spike_col = Color(1, 0.33, 0.43, k)
	for s in r.spikes:
		var a = s + r.phase
		var d = Vector2(cos(a), sin(a))
		var tn = Vector2(-d.y, d.x)
		var pts = PoolVector2Array([
			c + d * (R - 1) + tn * SPIKE_HALF,
			c + d * (R + SPIKE_H * ease_k),
			c + d * (R - 1) - tn * SPIKE_HALF])
		draw_colored_polygon(pts, spike_col)

	# orbs
	var pulse = 1.0 + 0.15 * sin(r.t * 6.0)
	for o in r.orbs:
		if o.taken:
			continue
		var a = o.a + r.phase
		var d = Vector2(cos(a), sin(a))
		var p = c + d * (R + o.h * ease_k)
		match o.kind:
			"coin":
				draw_circle(p, ORB_R * 1.6 * pulse, Color(1, 0.85, 0.3, 0.15 * k))
				draw_circle(p, ORB_R * 0.8, Color(1, 0.85, 0.3, k))
				draw_circle(p + Vector2(-1, -1), 1.2, Color(1, 1, 0.9, k))
			"twist":
				draw_circle(p, ORB_R * 1.9 * pulse, Color(0.75, 0.45, 1, 0.18 * k))
				draw_circle(p, ORB_R, Color(0.75, 0.45, 1, k))
				draw_arc(p, ORB_R * 0.55, r.t * 4.0, r.t * 4.0 + PI * 1.4, 10, Color(1, 1, 1, k), 1.3, true)
			"time":
				draw_circle(p, ORB_R * 1.9 * pulse, Color(0.4, 1, 0.6, 0.18 * k))
				draw_circle(p, ORB_R, Color(0.4, 1, 0.6, k))
				draw_line(p, p + Vector2(0, -3), Color(0.05, 0.2, 0.1, k), 1.3)
				draw_line(p, p + Vector2(2.2, 0), Color(0.05, 0.2, 0.1, k), 1.3)
			_:
				draw_power_icon(o.kind, p, k, r.t)

	# countdown arc on the current ring (fixed to the screen, like a clock)
	if is_cur and state != St.TITLE:
		var frac = clamp(ring_time / ring_time_max, 0.0, 1.0)
		var tc = Color(1, 0.3, 0.35).linear_interpolate(Color(col.r, col.g, col.b), clamp(frac * 2.0, 0, 1))
		if ring_time < 2.0 and int(ring_time * 6.0) % 2 == 0:
			tc = Color(1, 1, 1)
		tc.a = 0.85
		if frac > 0.0:
			draw_arc(c, R - 9.0, TOP, TOP + TAU * frac, int(max(3, 64 * frac)), tc, 2.0, true)
