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
const SETTLE_TIME = 1.0      # after landing on a new ring the world drops into slow motion and
							 # speeds back up over this many (real) seconds; leaping unlocks
							 # when full speed returns
const SETTLE_MIN_SCALE = 0.25  # how slow it gets right after landing
const SETTLE_HOLD = 0.25     # fraction of SETTLE_TIME spent at the slowest before speeding up
const LEAP_V = 400.0         # apex well past the midpoint between rings
const APEX_BAND = 80.0       # below this vertical speed the jump "hangs"...
const APEX_GRAVITY = 0.55    # ...with lighter gravity
const FALL_GRAVITY = 1.3     # and falls back faster than it rose
const HOP_AIR = 0.6          # hop airtime with the curve above (for fair ring layout)
const TRAIL_LEN = 10
const COYOTE_TIME = 0.06
const HOP_BUFFER_TIME = 0.12
const FOOT = 5.0             # half width of the player's feet
const PLAYER_H = 22.0
const SPIKE_H = 12.0
const SPIKE_HALF = 7.0
const ORB_R = 5.0
const MINE_R = 4.5           # core radius of a floating spike (its points are drawn longer)
const MINE_H = 40.0          # floats at hop height, like the high coins
const TOP = -PI / 2          # world angle of the player on the current ring
const BOTTOM = PI / 2        # world angle of the inside floor under the player
const CEIL_H = -3.0          # feet height when running on the inside ceiling
const INSIDE_MAX_V = 480.0   # terminal speed while falling across the inside
const FLIP_PUSH = 90.0       # push away from the surface when you flip gravity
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
	var ispikes = []  # spikes on the inside of the ring, pointing to the centre
	var orbs = []     # {a, h, kind, taken}
	var mines = []    # floating spike balls: {a, h, alive}
	var form = 0.0
	var broken = false
	var hue = 0.5
	var bonus = false  # bonus rings: no hazards, lots of coins
	var level = 0

	func cur_spin():
		return spin + osc_amp * sin(t * osc_freq)

	var flash = 0.0   # gold flash when all its coins are collected

	func advance(delta, spinning):
		t += delta
		flash = max(0.0, flash - delta * 2.5)
		if spinning:
			phase = wrapf(phase + cur_spin() * delta, -PI, PI)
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
var settle = 0.0
var fresh_ring = false

# player
var p_state = P.GROUND
var h = 0.0
var v = 0.0
var coyote = 0.0
var hop_time = 0.0
var leaped = false
var inside = false      # running inside the current ring (fell through a gap)
var gdir = 1            # gravity: 1 pulls down the screen, -1 pulls up (flipped)
var inside_hints = 0
var hop_buffer = 0.0
var squash = 0.0
var anim_t = 0.0
var run_phase = 0.0
var blink_t = 2.0
var dust_t = 0.0
var deny_t = 0.0
var trail = []
var trail_tick = 0
# juice
var coin_combo = 0
var combo_t = 0.0
var close_set = {}
var hitstop = 0.0
var screen_flash = 0.0
var banner_t = 0.0
var banner_text = ""
var next_bonus = 7      # ring number where the next bonus run starts
var bonus_left = 0      # bonus rings still to generate in the current run
var cam_kick = Vector2.ZERO
var waves = []
var muted = false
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
var power_scale = 1.0
var flyers = []

func _ready():
	randomize()
	font_small = preload("res://Fonts/PixelFont.gd").make()
	load_best()
	new_world()
	state = St.TITLE

# ------------------------------------------------------------------ world

func new_world():
	level = 0
	next_bonus = 6 + randi() % 4
	bonus_left = 0
	coin_combo = 0
	combo_t = 0.0
	close_set.clear()
	hitstop = 0.0
	screen_flash = 0.0
	banner_t = 0.0
	cam_kick = Vector2.ZERO
	waves.clear()
	deny_t = 0.0
	trail.clear()
	active.clear()
	shield = false
	inv_t = 0.0
	time_scale = 1.0
	power_scale = 1.0
	flyers.clear()
	settle = 0.0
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
	inside = false
	gdir = 1
	inside_hints = 0
	hop_buffer = 0.0
	player.visible = true
	player.modulate = Color(1, 1, 1, 1)
	player.rotation = 0
	flip_t = 1.0
	cam.rotation = 0
	cam.position = cam_target()
	shake = 0.0

func place_next():
	var n = level + 1
	if bonus_left == 0 and n >= next_bonus:
		bonus_left = 1
		next_bonus = n + bonus_left + 9 + randi() % 6
	if bonus_left > 0:
		bonus_left -= 1
		nxt = make_bonus_ring(n)
	else:
		nxt = make_ring(n, null)
	gap_dist = rand_range(86.0, 102.0)
	nxt.center = Vector2(0, -(cur.radius + gap_dist + nxt.radius))
	if cur.bonus:
		nxt.mines.clear()  # stepping off a bonus run is never a trap
	prune_overhead_mines()

func make_bonus_ring(n):
	# a slow, hazard-free gold ring covered in coins: a wave of them that
	# rises from the ground to hop height and back
	var r = Ring.new()
	r.level = n
	r.bonus = true
	r.hue = 0.13
	r.radius = rand_range(62.0, 72.0)
	r.phase = rand_range(-PI, PI)
	var base = min(1.3 + 0.03 * n, 2.0)
	r.spin = base if randf() < 0.5 else -base
	var count = 16
	var wiggle = randf() * TAU
	for i in range(count):
		var a = -PI + (i + 0.5) * TAU / count
		var hh = 12.0 + 28.0 * (0.5 + 0.5 * sin(i * TAU / 8.0 + wiggle))
		r.orbs.append({"a": a, "h": round(hh), "kind": "coin", "taken": false})
	return r

# ------------------------------------------------------------- fairness

const SIM_DT = 1.0 / 30.0

func prune_overhead_mines():
	# Floating spikes hanging from the ring above can be hit by any hop. Both rings
	# spin on their own, so check ahead in time: whenever a gap or spike reaches
	# the runner, at least one hop timing has to clear it without touching a
	# floating spike. Any hanging spike that breaks that is removed.
	if nxt.mines.empty():
		return
	for o in cur.orbs:
		if o.kind == "twist" and not o.taken:
			nxt.mines.clear()  # a twist would change the timing: keep it simple
			return
	var horizon = min(time_for(level) + 4.0, 12.0)
	var steps = int(horizon / SIM_DT)
	var cp = ring_phases(cur, steps)
	var np = ring_phases(nxt, steps)
	var hop = hop_heights()
	var bad = []
	for k in range(steps):
		bad.append(ground_hazard(cur, TOP - cp[k]))
	for m in nxt.mines.duplicate():
		if not hops_fair(cp, np, bad, hop, [m]):
			nxt.mines.erase(m)
	while not nxt.mines.empty() and not hops_fair(cp, np, bad, hop, nxt.mines):
		nxt.mines.pop_back()

func ring_phases(r, steps):
	var out = []
	var ph = r.phase
	var t = r.t
	for _k in range(steps):
		out.append(ph)
		ph += (r.spin + r.osc_amp * sin(t * r.osc_freq)) * SIM_DT
		t += SIM_DT
	return out

func hop_heights():
	var out = []
	var hh = 0.0
	var vv = HOP_V
	while true:
		vv -= GRAVITY * gravity_scale(vv) * SIM_DT
		hh += vv * SIM_DT
		if hh <= 0.0:
			break
		out.append(hh)
	return out

func ground_hazard(r, local):
	for g in r.gaps:
		if abs(angdiff(local, g[0])) < g[1] - FOOT / r.radius + 0.02:
			return true
	for sp in r.spikes:
		if abs(angdiff(local, sp)) < (SPIKE_HALF + FOOT) / r.radius + 0.02:
			return true
	return false

func hops_fair(cp, np, bad, hop, mines):
	var steps = bad.size()
	var air = hop.size()
	for k in range(int(0.6 / SIM_DT), steps):
		if not bad[k] or bad[k - 1]:
			continue
		# a hazard arrives at step k: there must be a window of takeoff times
		# (at least 0.1s wide, so it's humanly hittable) that clears it
		var ok = false
		var run = 0
		for s in range(k - 1, max(0, k - 20) - 1, -1):
			if bad[s]:
				break
			if takeoff_ok(s, np, bad, hop, mines):
				run += 1
				if run >= 3:
					ok = true
					break
			else:
				run = 0
		if not ok:
			return false
	return true

func takeoff_ok(s, np, bad, hop, mines):
	var air = hop.size()
	var land = s + air + 1
	if land + 2 >= bad.size():
		return true
	if bad[land] or bad[land + 1] or bad[land + 2]:
		return false
	for j in range(air):
		if mine_hits_at(np[s + 1 + j], hop[j], mines):
			return false
	return true

func mine_hits_at(nphase, hh, mines):
	var body = cur.center + Vector2(0, -(cur.radius + hh + PLAYER_H * 0.5))
	for m in mines:
		var a = m.a + nphase
		var pos = nxt.center + Vector2(cos(a), sin(a)) * (nxt.radius + m.h)
		if abs(pos.x - body.x) < MINE_R + 7.0 and abs(pos.y - body.y) < MINE_R + PLAYER_H * 0.5 + 1.0:
			return true
	return false

func time_for(n):
	return max(4.0, 9.0 - 0.25 * n)

func ring_time_for(r):
	# bonus rings give a little longer to sweep up their coins
	return time_for(r.level) + (2.0 if r.bonus else 0.0)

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
		occupied.append([rand_range(-PI, PI), 0.35 + smax * 0.15, smax * 0.15])

	# gaps: always narrow enough to clear with a single hop at the slowest spin
	# one gap on the first ring; after that a second one is likely, more so later on
	var ng = 1
	if n >= 1 and randf() < min(0.45 + 0.03 * n, 0.75):
		ng = 2
	var hw_max = (smin * air * 0.8 - 2.0 * foot_ang) * 0.5
	var hw_min = foot_ang + 0.05
	# Falling in through a gap always lands you on the same stretch of the inside
	# floor (half a turn round, minus how far the ring spins during the fall).
	# That stretch is kept clear, so dropping in is never an instant death, and
	# no gap is placed where another gap's landing stretch would be.
	var t_fall = inside_fall_time(r.radius)
	var inner_occ = []   # the inside only meets gaps, landing spots and inside spikes
	var lands = []       # [angle, half width] of each gap's landing stretch
	for _i in range(ng):
		if hw_max <= hw_min:
			break
		var hw = rand_range(lerp(hw_min, hw_max, min(0.3 + n * 0.04, 0.9)), hw_max)
		if not r.gaps.empty():
			# extra gaps are narrower, so fast rings still have room for them
			hw = min(hw, max(hw_min, 0.26))
		var placed = false
		for _try in range(20):
			var a = find_slot(occupied, hw, spacing)
			if a == null:
				break
			var land = wrapf(a + PI - r.spin * t_fall, -PI, PI)
			# (a drop from the top of a hop takes a little longer, hence the spin margin)
			var zone = hw + foot_ang + abs(r.osc_amp) * t_fall + abs(r.spin) * 0.12 + 0.12
			var ok = true
			for g2 in r.gaps:
				if abs(angdiff(land, g2[0])) < zone + g2[1]:
					ok = false
			for l in lands:
				if abs(angdiff(a, l[0])) < l[1] + hw:
					ok = false
			if ok:
				occupied.append([a, hw])
				r.gaps.append([a, hw])
				lands.append([land, zone])
				placed = true
				break
		if not placed and r.gaps.size() == 1 and n >= 6:
			# Fast rings spin too far during the fall for two gaps to both drop you
			# onto clear floor. Allow one narrow extra gap anyway: a drop through it
			# can land near a floor gap, which a mid-fall gravity flip escapes.
			# It still stays out of the main gap's landing stretch, so only this
			# narrow gap can be a dangerous drop (it then glows red).
			for _try in range(20):
				var a = find_slot(occupied, hw, spacing)
				if a == null:
					break
				var ok = true
				for l in lands:
					if abs(angdiff(a, l[0])) < l[1] + hw:
						ok = false
				if ok:
					occupied.append([a, hw])
					r.gaps.append([a, hw])
					placed = true
					break
		if not placed:
			break
	r.gaps.sort_custom(self, "_sort_first")
	for l in lands:
		inner_occ.append([l[0], l[1], smax * 0.2])
	for g in r.gaps:
		inner_occ.append([g[0], g[1]])

	# spikes
	var ns = int(clamp(n / 2 + (1 if n < 2 else 0), 0, 5))
	var sh = SPIKE_HALF / r.radius
	for _i in range(ns):
		var a = find_slot(occupied, sh, spacing)
		if a == null:
			break
		occupied.append([a, sh])
		r.spikes.append(a)

	# inside spikes: you meet them on the inside floor and hanging from the inside
	# ceiling. They share the spacing rules with gaps, so every stretch inside
	# can be hopped too.
	var nis = 0 if n < 1 else int(clamp(2 + (n - 1) / 3, 2, 6))
	for _i in range(nis):
		var a = find_slot(inner_occ, sh, max(0.36, smax * 0.3))
		if a == null:
			break
		inner_occ.append([a, sh])
		r.ispikes.append(a)

	# floating spikes: you hit them by jumping into them. A hazard you must hop
	# (gap or ground spike) never has one arriving overhead during that hop.
	var nm = 0
	if n >= 3 and randf() < 0.55:
		nm = 1
	if n >= 8 and randf() < 0.45:
		nm += 1
	for _i in range(nm):
		var a = find_mine_slot(r, occupied, smax)
		if a == null:
			break
		occupied.append([a, (MINE_R + FOOT) / r.radius + 0.05])
		r.mines.append({"a": a, "h": MINE_H, "alive": true})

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
	# inside coins: a bonus for whoever drops in (they don't count towards the
	# ring's coin share, so skipping the inside never costs you)
	for sp in r.ispikes:
		if randf() < 0.7:
			r.orbs.append({"a": sp, "h": -40.0, "kind": "coin", "taken": false})
	for _i in range(2 + randi() % 2):
		var a = rand_range(-PI, PI)
		var clash = false
		for sp in r.ispikes:
			if abs(angdiff(a, sp)) < 0.3:
				clash = true
		if not clash:
			r.orbs.append({"a": a, "h": -12.0 if randf() < 0.5 else -40.0, "kind": "coin", "taken": false})
	# power orbs
	if n >= 3 and randf() < 0.22 and r.mines.empty():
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

func inside_fall_time(radius):
	# time to drop from the top of the ring to the inside floor
	var hh = 0.0
	var vv = -20.0
	var t = 0.0
	var dt = 1.0 / 120.0
	while hh > -2.0 * radius + 3.0:
		vv -= GRAVITY * gravity_scale(vv) * dt
		vv = max(vv, -INSIDE_MAX_V)
		hh += vv * dt
		t += dt
	return t

func gap_danger(r, g):
	# Would dropping through this gap right now land you on an inside spike or
	# straight into another gap? (Shown as a red glow over the gap.)
	if not r.has_meta("t_fall"):
		r.set_meta("t_fall", inside_fall_time(r.radius))
	var t_fall = r.get_meta("t_fall")
	var land = g[0] + PI - r.cur_spin() * t_fall
	var reach = g[1] + FOOT / r.radius + abs(r.cur_spin()) * 0.06
	for sp in r.ispikes:
		if abs(angdiff(land, sp)) < reach + SPIKE_HALF / r.radius:
			return true
	for g2 in r.gaps:
		if g2 != g and abs(angdiff(land, g2[0])) < reach + g2[1]:
			return true
	return false

func pick_power():
	# float and shield are a little rarer than the rest
	var weights = {"slow": 3.0, "magnet": 3.0, "double": 3.0, "float": 2.0, "shield": 2.5}
	var total = 0.0
	for k in weights:
		total += weights[k]
	var roll = randf() * total
	for k in weights:
		roll -= weights[k]
		if roll <= 0.0:
			return k
	return "slow"

func find_mine_slot(r, occupied, smax):
	var half = (MINE_R + FOOT) / r.radius
	var dir = sign(r.spin)
	var hazards = []
	for g in r.gaps:
		hazards.append([g[0], g[1]])
	for sp in r.spikes:
		hazards.append([sp, SPIKE_HALF / r.radius])
	for _try in range(60):
		var a = rand_range(-PI, PI)
		var ok = true
		for o in occupied:
			if abs(angdiff(a, o[0])) < o[1] + half + 0.05:
				ok = false
				break
		if ok:
			for hz in hazards:
				var d = angdiff(a, hz[0])
				# features pass under the player in order of decreasing local
				# angle when spin > 0, so d * dir < 0 means "arrives after"
				var after = d * dir < 0.0
				var need = hz[1] + half + smax * (HOP_AIR if after else 0.25)
				if abs(d) < need:
					ok = false
					break
		if ok:
			return a
	return null

func _sort_first(a, b):
	return a[0] < b[0]

func find_slot(occupied, half, spacing):
	for _try in range(120):
		var a = rand_range(-PI, PI)
		var ok = true
		for o in occupied:
			# an entry can carry its own spacing (landing spots only need a margin)
			var sp = o[2] if o.size() > 2 else spacing
			if abs(angdiff(a, o[0])) < o[1] + half + sp:
				ok = false
				break
		if ok:
			return a
	return null

static func angdiff(a, b):
	return wrapf(a - b, -PI, PI)

func is_solid(r, world_angle, use_float = true):
	if r.broken:
		return false
	if r.form < 1.0 and r != cur:
		return true
	if r == cur and use_float and active.has("float"):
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
	screen_flash = max(0.0, screen_flash - real)
	banner_t = max(0.0, banner_t - real)
	if hitstop > 0.0:
		# freeze the game for a few frames on big moments; camera and drawing go on
		hitstop -= real
		update_camera(real)
		update()
		return
	if playing:
		update_powers(real)
	var target_scale = SLOW_SCALE if active.has("slow") else 1.0
	power_scale = lerp(power_scale, target_scale, 1.0 - exp(-10.0 * real))
	time_scale = power_scale
	if playing and settle > 0.0:
		settle = max(0.0, settle - real)
		time_scale = min(time_scale, settle_scale())
		if settle == 0.0:
			sfx.play("ready")
	delta *= time_scale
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

func toggle_mute():
	muted = not muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	save_best()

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

func coin_tally(r):
	# [collected, total] coins on a ring
	var got = 0
	var total = 0
	for o in r.orbs:
		if o.kind == "coin":
			total += 1
			if o.taken:
				got += 1
	return [got, total]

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

func settle_scale():
	# slowest straight after landing, then eases back up to full speed
	var t = 1.0 - settle / SETTLE_TIME
	if t < SETTLE_HOLD:
		return SETTLE_MIN_SCALE
	var k = (t - SETTLE_HOLD) / (1.0 - SETTLE_HOLD)
	return lerp(SETTLE_MIN_SCALE, 1.0, k * k * (3.0 - 2.0 * k))

func update_timer(delta):
	if cur.broken:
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
	combo_t = max(0.0, combo_t - delta)
	if combo_t == 0.0:
		coin_combo = 0
	deny_t = max(0.0, deny_t - delta)
	if cur.broken and inside and (p_state == P.GROUND or p_state == P.AIR):
		if gdir == -1:
			# gravity already points at the next ring: fall up into it
			exit_up()
			p_state = P.AIR
			v = max(v, 30.0)
			hop_time = 1.0
		else:
			start_fall()
	match p_state:
		P.GROUND:
			h = surface_h()
			v = 0.0
			# float bridges hold you up, but never block the way out through the ceiling
			if is_solid(cur, surface_angle(), not on_ceiling()):
				coyote = 0.0
				if hop_buffer > 0.0:
					hop_buffer = 0.0
					do_hop()
			else:
				coyote += delta
				if coyote > COYOTE_TIME:
					drop()
		P.AIR:
			hop_time += delta
			var h0 = h
			v -= gdir * GRAVITY * gravity_scale(v * gdir) * delta
			if inside:
				v = clamp(v, -INSIDE_MAX_V, INSIDE_MAX_V)
			h += v * delta
			if not inside:
				# Only while moving away from this ring: straight after a transfer the
				# player is falling towards the new ring, and the new gap can be
				# shorter than the old one, which used to trigger a second transfer.
				if v > 0.0 and h > gap_dist * 0.5:
					transfer()
				elif gdir == 1 and h <= 0.0 and v < 0.0 and h0 > 0.0:
					if is_solid(cur, TOP):
						land()
					elif cur.broken:
						start_fall()
					else:
						fall_in()
			else:
				var fl = floor_h()
				if v < 0.0 and h <= fl and h0 > fl:
					if not is_solid(cur, BOTTOM):
						start_fall()
					elif gdir == 1:
						land()
					else:
						h = fl
						v = -v * 0.3
				elif v > 0.0 and h >= CEIL_H and h0 < CEIL_H:
					if not is_solid(cur, TOP, false):
						exit_up()
					elif gdir == -1:
						land()
					else:
						h = CEIL_H
						v = -v * 0.3
		P.FALLING:
			fall_step(delta)
			return
		P.DEAD:
			return
	check_spikes()
	if p_state != P.DEAD:
		check_mines()
	check_orbs()

func floor_h():
	return -2.0 * cur.radius + 3.0

func on_ceiling():
	return inside and gdir == -1

func surface_h():
	if not inside:
		return 0.0
	return floor_h() if gdir == 1 else CEIL_H

func surface_angle():
	return BOTTOM if inside and gdir == 1 else TOP

func body_pos():
	return player_pos() + Vector2(0, -PLAYER_H * 0.5 * gdir)

func drop():
	# the surface under your feet has gone (a gap, or the ring crumbled)
	if cur.broken:
		start_fall()
	elif not inside:
		fall_in()
		p_state = P.AIR
		v = -20.0
		hop_time = 1.0
	elif gdir == 1:
		start_fall()
	else:
		exit_up()
		p_state = P.AIR
		v = 30.0
		hop_time = 1.0

func fall_in():
	inside = true
	leaped = false
	close_set.clear()
	sfx.play("hop", 0.6)
	if inside_hints < 2:
		inside_hints += 1
		popup(player_pos() + Vector2(0, -30), "INSIDE! SWIPE UP TO FLIP", Color(0.75, 0.85, 1))

func exit_up():
	# falling "up" out through a gap in the ceiling: on to the next ring
	inside = false
	leaped = true
	trail.clear()
	sfx.play("leap")

func flip_gravity():
	gdir = -gdir
	if p_state == P.GROUND:
		p_state = P.AIR
		hop_time = 1.0
		v = -gdir * FLIP_PUSH
	else:
		v *= 0.5
	hop_buffer = 0.0
	leaped = true
	squash = -0.3
	close_set.clear()
	sfx.play("twist")
	burst(body_pos(), Color(0.75, 0.85, 1), 8)

func gravity_scale(vel):
	if abs(vel) < APEX_BAND:
		return APEX_GRAVITY
	return FALL_GRAVITY if vel < 0.0 else 1.0

func fall_step(delta):
	v -= GRAVITY * 0.6 * delta
	h += v * delta
	player.rotation += delta * 6.0
	var limit = floor_h() - 60.0 if inside else -cur.radius * 0.85
	if h < limit:
		h = limit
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
		gdir = 1
		h = (floor_h() if inside else 0.0) + 0.01
		v = HOP_V * 1.05
		hop_time = 1.0
		leaped = true
		squash = -0.3
		return
	p_state = P.FALLING
	gdir = 1
	v = min(v, 0.0)
	if death_reason == "":
		death_reason = "Fell out of the ring" if inside else "Fell through a gap"
	sfx.play("fall")

func do_hop():
	p_state = P.AIR
	v = HOP_V * gdir
	hop_time = 0.0
	leaped = false
	squash = -0.25
	dust_burst(player_pos(), 2)
	sfx.play_varied("hop")

func do_leap():
	p_state = P.AIR
	v = LEAP_V
	hop_time = 0.0
	leaped = true
	squash = -0.4
	trail.clear()
	dust_burst(player_pos(), 5)
	cam_kick = Vector2(0, -3)
	sfx.play("leap")

func land():
	p_state = P.GROUND
	h = surface_h()
	v = 0.0
	coyote = 0.0
	squash = 0.3
	close_set.clear()
	sfx.play_varied("land", 0.08)
	dust_burst(player_pos(), 6 if leaped else 3)
	if fresh_ring:
		fresh_ring = false
		settle = SETTLE_TIME
		squash = 0.45
		shake = max(shake, 1.5)
		cam_kick = Vector2(0, 5)
		waves.append({"p": player_pos(), "r": 4.0, "life": 1.0, "col": Color(0.6, 0.95, 1.0)})
	if hop_buffer > 0.0:
		hop_buffer = 0.0
		do_hop()

func check_spikes():
	if cur.broken or inv_t > 0.0:
		return
	if not inside:
		if gdir == 1:
			spike_set(cur.spikes, TOP, h, 1.0, "o")
	else:
		spike_set(cur.ispikes, BOTTOM, h - floor_h(), 1.0, "f")
		if p_state != P.DEAD:
			spike_set(cur.ispikes, TOP, CEIL_H - h, -1.0, "c")

func spike_set(list, angle, hh, away, key):
	# hh: feet distance from the surface the spikes stand on; away: which way
	# along h is "away from that surface" (for the shield bounce)
	if hh > SPIKE_H + 7.0 or p_state == P.DEAD:
		return
	var local = angle - cur.phase
	var foot = FOOT * 0.8
	for i in range(list.size()):
		var s = list[i]
		var d = abs(angdiff(local, s)) * cur.radius
		if d < SPIKE_HALF + foot:
			var top = SPIKE_H * clamp(1.0 - max(0.0, d - foot) / SPIKE_HALF, 0.0, 1.0)
			# near miss: cleared the tip of a spike by a few pixels
			var ck = key + str(i)
			if p_state == P.AIR and d < foot and hh >= top - 1.0 and hh < top + 6.0 and not close_set.has(ck):
				close_set[ck] = true
				add_score(10, body_pos() + Vector2(0, -20), Color(1, 1, 1))
				popup(body_pos() + Vector2(0, -30), "CLOSE!", Color(1, 0.6, 0.7))
				sfx.play("close")
			if hh < top - 1.0:
				if shield:
					hitstop = 0.08
					use_shield(player_pos())
					p_state = P.AIR
					v = away * HOP_V * 0.9
					hop_time = 1.0
					leaped = true
					return
				death_reason = "Spiked"
				kill()
				return

func check_mines():
	if inv_t > 0.0:
		return
	var body = body_pos()
	# floating spikes on the ring you're on and on the ring above both count
	for r in [cur, nxt]:
		if r.form < 1.0 or r.broken:
			continue
		for m in r.mines:
			if not m.alive:
				continue
			var pos = orb_world_pos(r, m)
			if abs(pos.x - body.x) < MINE_R + 5.0 and abs(pos.y - body.y) < MINE_R + PLAYER_H * 0.5 - 1.0:
				if shield:
					m.alive = false
					burst(pos, Color(1, 0.33, 0.43), 12)
					hitstop = 0.08
					use_shield(pos)
					return
				death_reason = "Hit a floating spike"
				kill()
				return

func check_orbs():
	# Pickups are collected by touching the runner's body, on the ring you are
	# on and on the ring above, so a hop can grab ones hanging from overhead.
	var body = body_pos()
	for r in [cur, nxt]:
		if r.form < 1.0:
			continue
		for o in r.orbs:
			if o.taken:
				continue
			var pos = orb_world_pos(r, o)
			var reach = ORB_R * (1.25 if o.kind != "coin" else 1.0)
			if abs(pos.x - body.x) < reach + 6.0 and abs(pos.y - body.y) < reach + PLAYER_H * 0.5:
				o.taken = true
				collect(r, o, pos)

func coin_get(pos, sparks_n):
	# coins in quick succession climb in pitch and add a growing bonus
	coins += 1
	coin_combo = coin_combo + 1 if combo_t > 0.0 else 1
	combo_t = 1.6
	var bonus = 5 * min(coin_combo - 1, 6)
	add_score(25 + bonus, pos, Color(1, 0.85, 0.3))
	sfx.play("coin", min(1.0 + 0.07 * (coin_combo - 1), 1.7))
	burst(pos, Color(1, 0.85, 0.3), sparks_n)
	if coin_combo >= 3:
		popup(pos + Vector2(0, -10), "STREAK x%d" % coin_combo, Color(1, 0.95, 0.6))

func check_ring_clear(r):
	var tally = coin_tally(r)
	if tally[1] > 0 and tally[0] == tally[1]:
		r.flash = 0.6
		for i in range(10):
			var a = TAU * i / 10.0 + rand_range(-0.2, 0.2)
			var d = Vector2(cos(a), sin(a))
			sparks.append({"p": r.center + d * r.radius, "v": d * rand_range(20, 40),
				"life": rand_range(0.3, 0.5), "col": Color(1, 0.85, 0.3)})
		popup(r.center + Vector2(0, -r.radius - 50), "CLEAR!", Color(1, 0.85, 0.3))
		sfx.play("clear")

func collect(r, o, pos):
	match o.kind:
		"coin":
			coin_get(pos, 8)
			check_ring_clear(r)
		"twist":
			r.spin = -r.spin
			r.osc_amp = -r.osc_amp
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
	fresh_ring = true
	settle = 0.0
	old.center = c
	old.phase = wrapf(old.phase + PI, -PI, PI)
	h = gap_dist - h
	v = -v
	gdir = 1
	inside = false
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
	for e in waves:
		e.p = c - e.p
	cam.position = c - cam.position
	flip_from = PI if cur.spin > 0 else -PI
	cam.rotation = flip_from
	flip_t = 0.0

	if not old.broken:
		shatter(old)
	level += 1
	# ring reward: 50 for clearing it, plus up to 100 for the share of its coins
	# you collected (coins on the ring above count towards that ring)
	var tally = coin_tally(old)
	var frac = 1.0 if tally[1] == 0 else float(tally[0]) / tally[1]
	var at = Vector2(0, -cur.radius - 34)
	add_score(50 + int(round(100.0 * frac)), at, Color(0.6, 0.95, 1))
	if tally[1] > 0 and tally[0] == tally[1]:
		popup(at + Vector2(0, -10), "ALL COINS!", Color(1, 0.85, 0.3))
		sfx.play("coin")
	elif tally[1] > 0:
		popup(at + Vector2(0, -10), "%d/%d COINS" % tally, Color(0.7, 0.7, 0.8))
	ring_time_max = ring_time_for(cur)
	ring_time = ring_time_max
	death_reason = ""
	place_next()
	sfx.play("flip")
	screen_flash = max(screen_flash, 0.06)
	if cur.bonus and not old.bonus:
		banner_text = "BONUS RING!"
		banner_t = 2.0
		sfx.play("fanfare")
	elif level % 10 == 0:
		banner_text = "RING %d!" % level
		banner_t = 2.0
		sfx.play("fanfare")

func kill():
	if p_state == P.DEAD:
		return
	p_state = P.DEAD
	player.visible = false
	burst(player_pos(), Color(1, 0.35, 0.45), 22)
	burst(player_pos(), Color(1, 1, 1), 10)
	shake = 7.0
	hitstop = 0.12
	screen_flash = 0.12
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
		sparks.append({"p": pos + Vector2(side * rand_range(2, 6), -gdir),
			"v": Vector2(side * rand_range(25, 60), rand_range(-25, -8) * gdir),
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
				coin_get(target + Vector2(0, -14), 5)
	for e in waves:
		e.r += 70.0 * delta
		e.life -= delta * 2.2
	waves = filter_alive(waves)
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
	if inside:
		target.y -= h * 0.35    # follow the runner down into the ring
	elif p_state == P.AIR:
		target.y -= h * 0.3     # drift with the jump so it feels connected
	cam.position = cam.position.linear_interpolate(target, 1.0 - exp(-6.0 * delta))
	if flip_t < 1.0:
		flip_t = min(1.0, flip_t + delta / FLIP_TIME)
		var k = 0.5 - 0.5 * cos(flip_t * PI)   # ease in and out
		cam.rotation = lerp(flip_from, 0.0, k)
	shake = max(0.0, shake - delta * 14.0)
	cam_kick = cam_kick.linear_interpolate(Vector2.ZERO, 1.0 - exp(-12.0 * delta))
	cam.offset = Vector2(rand_range(-1, 1), rand_range(-1, 1)) * shake + cam_kick

func player_pos():
	return cur.center + Vector2(0, -(cur.radius + h))

func update_player_sprite(delta):
	# Procedural run cycle on top of the sprite frames: faster frames, a bounce
	# per step, little feet, blinking and dust puffs.
	var feet_pos = player_pos()
	var eff_spin = abs(cur.cur_spin())
	var running = p_state == P.GROUND and state == St.PLAYING and eff_spin > 0.15
	var facing = -1.0 if cur.cur_spin() > 0 else 1.0
	if inside and gdir == 1:
		facing = -facing   # the inside floor moves the other way
	player.flip_h = facing < 0
	squash = lerp(squash, 0.0, 1.0 - exp(-12.0 * delta))

	var bob = 0.0
	var step_squash = 0.0
	if running:
		var rate = 14.0 + eff_spin * 3.0           # sprite frames per second
		anim_t += delta * rate
		run_phase += delta * rate * PI / 4.0      # a step every 4 frames, a stride every 8
		var step = abs(sin(run_phase))
		bob = step * 2.2
		step_squash = (1.0 - step) * 0.08
		dust_t -= delta
		if dust_t <= 0.0:
			dust_t = rand_range(0.08, 0.16)
			sparks.append({"p": feet_pos + Vector2(-facing * 4.0, -1.0 * gdir),
				"v": Vector2(-facing * rand_range(20, 45), rand_range(-18, -6) * gdir),
				"life": rand_range(0.25, 0.4), "col": Color(0.75, 0.8, 1.0, 0.6), "r": rand_range(1.0, 2.0)})
	elif p_state == P.GROUND:
		anim_t += delta * 6.0
		run_phase = lerp(run_phase, 0.0, 0.2)
		step_squash = sin(OS.get_ticks_msec() * 0.004) * 0.03   # idle breathing
	elif p_state == P.AIR:
		anim_t += delta * 10.0
		step_squash = -clamp(v * gdir / 900.0, -0.12, 0.22)            # stretch up, squash down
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
		if trail_tick % 1 == 0:
			trail.append({"p": player.position, "g": gdir, "frame": player.frame, "flip": player.flip_h,
				"rot": player.rotation, "sc": player.scale, "life": 1.0})
			if trail.size() > TRAIL_LEN:
				trail.pop_front()

	var base = 1.0
	var sq = squash + step_squash
	sq *= 0.6   # keep pixel distortion modest
	player.scale = Vector2(base * (1.0 + sq * 0.6), base * (1.0 - sq) * gdir)
	if p_state == P.FALLING:
		player.modulate.a = clamp(1.0 + h / cur.radius, 0.2, 1.0)
		player.position = feet_pos
	elif p_state != P.DEAD:
		player.modulate.a = 0.35 if inv_t > 0.0 and int(inv_t * 16.0) % 2 == 0 else 1.0
		var red = clamp(deny_t / 0.3, 0.0, 1.0)
		player.modulate.g = 1.0 - 0.6 * red
		player.modulate.b = 1.0 - 0.6 * red
		# no rotation: a rotated pixel sprite smears its pixels; snap to whole pixels
		player.rotation = 0.0
		player.position = (feet_pos + Vector2(0, -bob * gdir)).round()

func draw_feet():
	if not player.visible or p_state == P.FALLING or p_state == P.DEAD:
		return
	var base = player_pos()
	var facing = -1.0 if player.flip_h else 1.0
	var running = p_state == P.GROUND and state == St.PLAYING and abs(cur.cur_spin()) > 0.15
	for i in range(2):
		var off = Vector2(-3.0 + 6.0 * i, -1.0)
		if running:
			var ph = run_phase + i * PI
			off = Vector2(cos(ph) * 4.5 * facing, -max(0.0, sin(ph)) * 3.0 - 1.0)
		elif p_state == P.AIR:
			off = Vector2((-2.0 + 4.0 * i) * 0.8, -2.0 + (2.0 if v < 0 else 0.0))
		off.y *= gdir
		var p = (base + off).round()
		draw_rect(Rect2(p + Vector2(-2, -1), Vector2(5, 3)), Color(0.086, 0.094, 0.19))
		draw_rect(Rect2(p + Vector2(-1, 0), Vector2(3, 1)), Color(0.86, 0.89, 1.0))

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
	if e is InputEventKey and e.pressed and not e.echo and e.scancode == KEY_M:
		toggle_mute()
	elif e.is_action_pressed("pause"):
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
			if inside and (p_state == P.GROUND or p_state == P.AIR):
				flip_gravity()
			elif gdir == -1:
				pass   # on the way out of a ring: nothing to do
			elif settle > 0.0:
				# not charged yet: hop instead, and show it
				deny()
				if p_state == P.GROUND:
					do_hop()
			elif p_state == P.GROUND:
				do_leap()
			elif p_state == P.AIR and not leaped:
				# leap from mid-air: always enough to carry you past the midpoint
				v = max(v + LEAP_V - HOP_V, LEAP_V * 0.9)
				cam_kick = Vector2(0, -3)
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
	settle = SETTLE_TIME          # the first ring starts in slow motion too, like every other ring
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
		muted = bool(cfg.get_value("settings", "muted", false))
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)

func save_best():
	var cfg = ConfigFile.new()
	cfg.set_value("score", "best", best)
	cfg.set_value("score", "best_rings", best_rings)
	cfg.set_value("settings", "muted", muted)
	cfg.save(SAVE_PATH)

# ------------------------------------------------------------------ drawing

func _draw():
	draw_ring(nxt, false)
	draw_ring(cur, true)
	for e in waves:
		var wc = e.col
		wc.a = clamp(e.life, 0, 1) * 0.8
		draw_arc(e.p, e.r, 0, TAU, 24, wc, 1.0)
	draw_trail()
	draw_power_auras()
	draw_feet()
	for e in flyers:
		draw_circle(e.p, ORB_R * 0.8, Color(1, 0.85, 0.3))
	for e in shards:
		var d = Vector2(cos(e.a), sin(e.a)) * e.len * 0.5
		var c = e.col
		c.a = clamp(e.life, 0, 1)
		draw_line(e.p - d, e.p + d, c, 3.0)
	for e in sparks:
		var c = e.col
		c.a = clamp(e.life * 1.5, 0, 1)
		draw_circle(e.p, e.get("r", 1.6), c)
	for e in popups:
		var c = e.col
		c.a = clamp(e.life * 1.5, 0, 1)
		var w = font_small.get_string_size(e.text).x
		draw_string(font_small, (e.p - Vector2(w * 0.5, 0)).round(), e.text, c)

func draw_trail():
	# pixel speed trail behind a leap: small bright squares that shrink and fade
	for i in range(trail.size()):
		var e = trail[i]
		var k = e.life * float(i + 1) / trail.size()
		var sz = 1.0 + round(2.0 * k)
		var c = Color(0.6, 0.95, 1.0, 0.25 + 0.6 * k)
		var centre = (e.p + Vector2(0, -11 * e.get("g", 1))).round()
		draw_rect(Rect2(centre - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), c)
		draw_rect(Rect2(centre + Vector2(-6, -2) - Vector2(1, 1) * 0.5, Vector2(1, 1)), Color(c.r, c.g, c.b, c.a * 0.6))
		draw_rect(Rect2(centre + Vector2(6, 3) - Vector2(1, 1) * 0.5, Vector2(1, 1)), Color(c.r, c.g, c.b, c.a * 0.6))

func draw_power_auras():
	if not player.visible or p_state == P.DEAD:
		return
	var t = OS.get_ticks_msec() * 0.001
	var body = body_pos()
	if active.has("magnet"):
		var mc = POWERS["magnet"].col
		for i in range(6):
			var a0 = t * 1.5 + i * TAU / 6.0
			draw_arc(body, MAGNET_RANGE, a0, a0 + 0.5, 6, Color(mc.r, mc.g, mc.b, 0.25), 1.0)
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
		draw_arc(body, rr, 0, TAU, 32, Color(sc.r, sc.g, sc.b, 0.7), 1.0)
		draw_arc(body, rr - 4.0, -2.4, -1.6, 6, Color(1, 1, 1, 0.6), 1.0)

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
			draw_arc(p, ORB_R * 0.75, 0, TAU, 14, dark, 1.0)
			draw_circle(p + Vector2(-1.2, -1.2), 1.0, white)
		"magnet":
			draw_arc(p + Vector2(0, 0.4), 2.6, 0, PI, 8, dark, 1.0)
			draw_line(p + Vector2(-2.6, 0.4), p + Vector2(-2.6, -2.8), dark, 1.0)
			draw_line(p + Vector2(2.6, 0.4), p + Vector2(2.6, -2.8), dark, 1.0)
		"double":
			draw_string(font_small, (p + Vector2(-2, 4)).round(), "2", dark)
		"float":
			for yy in [-1.6, 1.4]:
				draw_line(p + Vector2(-2.6, yy + 1.4), p + Vector2(0, yy - 1.2), dark, 1.0)
				draw_line(p + Vector2(0, yy - 1.2), p + Vector2(2.6, yy + 1.4), dark, 1.0)

func draw_ring(r, is_cur):
	if r.broken:
		return
	var k = r.form
	var ease_k = 1.0 - pow(1.0 - k, 3)
	var R = r.radius * (0.4 + 0.6 * ease_k)
	var c = r.center
	var col = Color.from_hsv(r.hue, 0.55, 1.0, k)
	if r.flash > 0.0:
		col = col.linear_interpolate(Color(1, 0.9, 0.45, k), r.flash)
	# running out of time: the current ring turns red and flickers
	if is_cur and state == St.PLAYING and ring_time < 2.0:
		var warn = 1.0 - ring_time / 2.0
		col = col.linear_interpolate(Color(1, 0.3, 0.35, k), warn)
		if int(ring_time * 6.0) % 2 == 0:
			col = col.linear_interpolate(Color(1, 1, 1, k), 0.5)
	var faint = Color(col.r, col.g, col.b, 0.16 * k)
	var glow = Color(col.r, col.g, col.b, 0.18 * k)

	# hub and spokes make the spin readable
	draw_circle(c, 4.0, faint)
	for i in range(3):
		var a = r.phase + i * TAU / 3.0
		var d = Vector2(cos(a), sin(a))
		draw_line(c + d * 7.0, c + d * (R * 0.45), faint, 2.0)

	# solid arcs between gaps
	if r.gaps.empty():
		draw_arc(c, R, 0, TAU, 72, glow, 8.0)
		draw_arc(c, R, 0, TAU, 72, col, 3.0)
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
			draw_arc(c, R, a0 + r.phase, a1 + r.phase, pts, glow, 8.0)
			draw_arc(c, R, a0 + r.phase, a1 + r.phase, pts, col, 3.0)
			for a in [a0, a1]:
				draw_circle(c + Vector2(cos(a + r.phase), sin(a + r.phase)) * R, 2.2, col)

	# red glow over gaps that would drop you onto a spike or another gap inside
	if k >= 1.0 and not (r == cur and inside):
		var pulse = 0.5 + 0.5 * sin(r.t * 7.0)
		for g in r.gaps:
			if gap_danger(r, g):
				# a faint red light shining down into the hole, and red ends,
				# so it still reads as an opening and not as solid ring
				var a0 = g[0] - g[1] + r.phase
				var a1 = g[0] + g[1] + r.phase
				var d0 = Vector2(cos(a0), sin(a0))
				var d1 = Vector2(cos(a1), sin(a1))
				var dm = Vector2(cos(g[0] + r.phase), sin(g[0] + r.phase))
				var glow_pts = PoolVector2Array([c + d0 * (R + 6.0), c + d1 * (R + 6.0),
					c + dm * (R - 26.0)])
				draw_colored_polygon(glow_pts, Color(1, 0.15, 0.2, 0.12 + 0.12 * pulse))
				var red = Color(1, 0.3, 0.35, 0.75 + 0.25 * pulse)
				for e in [d0, d1]:
					draw_circle(c + e * R, 3.5, Color(1, 0.15, 0.2, 0.3))
					draw_circle(c + e * R, 2.4, red)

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
	for s in r.ispikes:
		var a = s + r.phase
		var d = Vector2(cos(a), sin(a))
		var tn = Vector2(-d.y, d.x)
		var pts = PoolVector2Array([
			c + d * (R + 1) + tn * SPIKE_HALF,
			c + d * (R - SPIKE_H * ease_k),
			c + d * (R + 1) - tn * SPIKE_HALF])
		draw_colored_polygon(pts, spike_col)

	# floating spikes: a red spiky ball with a dark core, slowly turning
	for m in r.mines:
		if not m.alive:
			continue
		var a = m.a + r.phase
		var mp = (c + Vector2(cos(a), sin(a)) * (R + m.h * ease_k)).round()
		var spin_a = r.t * 2.0
		var outline = PoolVector2Array()
		var pts = PoolVector2Array()
		for i in range(16):
			var spike = i % 2 == 0
			var aa = spin_a + i * TAU / 16.0
			var dir = Vector2(cos(aa), sin(aa))
			outline.append(mp + dir * ((10.5 if spike else 5.5) * ease_k))
			pts.append(mp + dir * ((9.0 if spike else 4.0) * ease_k))
		draw_circle(mp, 12.0, Color(1, 0.1, 0.15, 0.14 * k))
		draw_colored_polygon(outline, Color(0.35, 0.02, 0.06, k))
		draw_colored_polygon(pts, Color(1, 0.16, 0.2, k))
		draw_circle(mp, 3.0, Color(0.6, 0.04, 0.1, k))
		draw_rect(Rect2(mp + Vector2(-2, -3), Vector2(1, 1)), Color(1, 0.8, 0.8, k))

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
				draw_arc(p, ORB_R * 0.55, r.t * 4.0, r.t * 4.0 + PI * 1.4, 10, Color(1, 1, 1, k), 1.0)
			"time":
				draw_circle(p, ORB_R * 1.9 * pulse, Color(0.4, 1, 0.6, 0.18 * k))
				draw_circle(p, ORB_R, Color(0.4, 1, 0.6, k))
				draw_line(p, p + Vector2(0, -3), Color(0.05, 0.2, 0.1, k), 1.0)
				draw_line(p, p + Vector2(2.2, 0), Color(0.05, 0.2, 0.1, k), 1.0)
			_:
				draw_power_icon(o.kind, p, k, r.t)

