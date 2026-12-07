# RING BOUND

A one-touch arcade climber made in Godot 3.5. You stand on top of a spinning
ring. Gaps and spikes come round beneath you, and the ring you are standing on
is slowly crumbling. Leap up to the next ring and the whole world flips over,
so the ring you just left becomes the next challenge above you. See how high
you can climb.

## How to play

| Action | Touch | Keyboard | Gamepad |
| --- | --- | --- | --- |
| Hop (clear gaps and spikes) | Tap | Space / Z | A |
| Leap to the next ring (also works mid-air, once per jump). Inside a ring: flip gravity | Swipe up | Up / W / X | B |
| Pause | | Esc / P | Start |
| Mute sound | | M | |

* **Gaps:** if one passes under you while you are on top, you drop inside the ring.
* **Inside the ring:** you land on the inside floor and keep running. Swipe up to
  flip gravity and run on the inside ceiling (swipe again to flip back). When a gap
  passes over you on the ceiling, you fall "up" out through it to the next ring, and
  that switches rings just like a leap. Hop on the ceiling to skip a gap if the
  landing above doesn't look safe.
  * The inside has its own spikes from ring 2, on the floor and hanging from the
    ceiling (each one meets you on both), and its own coins.
    Inside coins count towards the ring's coins too, so "ALL COINS!" means every
    coin, inside and out.
  * If a gap passes under you on the inside floor, you fall out of the ring and you're out.
  * If the ring runs out of time while your gravity points up (on the ceiling, or
    mid-flip towards it), you don't go down with it: you fall up into the next ring.
  * Dropping in usually lands you on clear floor. A gap that glows red would drop
    you onto an inside spike or another gap right now: avoid it, or flip gravity
    mid-fall to get away.
* **Spikes:** touch one and you're out.
* **Floating spikes** (red, spiky balls) hover at coin height, both above your
  ring and hanging down from the ring above. Hop or leap into one and you're out.
  The game checks every gap and spike you have to hop over: there is always a
  window of at least a tenth of a second to time the hop so it misses them.
* **Bonus rings** (gold): every 10 to 15 rings, a single slow gold ring turns up
  with no hazards at all, just a wave of 16 coins to sweep up. It gives you 2
  extra seconds.
* **Timer:** the countdown is in the top right. In its last two seconds the ring
  turns red and flickers. When it runs out the ring crumbles, so get off before then.
* **Landing:** the next ring spins too. Time your leap so you land on solid ground.
* **Landing slow-mo:** every time you land on a new ring (and at the start), the
  world drops into slow motion for a moment, then speeds back up to full speed
  over about a second. You can't leap again until full speed returns. A chime
  tells you when, and leaping before then just gives you a hop.
* **Coins** (gold) are worth 25 points. Some float above spikes, so you have to hop for them.
  You can also grab coins and power-ups hanging from the ring above you by hopping
  up into them.
* **Twist orbs** (purple) reverse the ring's spin.
* **Time orbs** (green) add 3 seconds to the ring's timer.

### Power-ups

From ring 3 onwards, power-ups appear on the rings. Some sit on the ground and
some float, so you have to hop to grab them. Timed power-ups show in the top
left with a bar that drains as they run down.

| Power-up | Looks like | Effect |
| --- | --- | --- |
| Slow-mo | Blue orb, hourglass | The whole world runs at half speed for 4 seconds, timer included |
| Shield | Cyan orb, ring | Saves you once from a spike, a floating spike or a fall out of the ring by bouncing you back. It lasts until it's used, but it can't save you from a crumbling ring |
| Magnet | Red orb, U-magnet | Pulls in nearby coins on both rings for 7 seconds |
| x2 Score | Orange orb, "x2" | Doubles every point you earn for 8 seconds |
| Float | Lilac orb, chevrons | Gaps can't drop you for 5 seconds. You walk across them on light bridges |

Scoring: each ring you leave is worth 50 points, plus up to 100 more for the share
of its coins you collected. Clear every coin for the full 150 and an "ALL COINS!"
callout. The counter in the top right shows the current ring's coins. Coins
(25 each) and orbs score on top of that.

Extra rewards:
* **Coin streaks:** coins grabbed in quick succession play rising notes and
  give up to 30 bonus points each.
* **Close calls:** clear a spike's tip by a hair for "CLOSE!" and 10 points.
* **Ring clear:** grabbing a ring's last coin gives the ring a brief gold flash and a soft chime.
* **Milestones:** a banner and fanfare every 10 rings. Your best score is saved between sessions.

Difficulty goes up with every ring: faster spin, more gaps and spikes, shorter
timers, and (from ring 6) rings whose speed surges and slows. Every ring is
generated so that it can always be cleared. Gaps are never wider than one hop
can clear at the ring's slowest speed, hazards are spaced far enough apart to
land between them, and each ring keeps one clear landing zone.

## Running it

1. Install [Godot 3.5.x](https://godotengine.org/download/3.x) (standard build, not Mono).
2. Open `project.godot` in Godot and press **F5**.

The game is pixel art: it renders at 260×426 and is scaled up with hard pixel edges
(no smoothing or antialiasing) to fit the window.

### Web build

`export_presets.cfg` includes an HTML5 preset. With the 3.5 export templates
installed:

```bash
godot --path . --export "HTML5" build/web/index.html
```

Then serve `build/web/` with any static web server.

## Project layout

```
Main/Main.tscn      Main scene: game, camera, player sprite, background, HUD
Main/Game.gd        Rings, player physics, the world flip, scoring, drawing
Main/Hud.gd         Score, timer, title, pause and game-over screens
Main/Starfield.gd   Background that turns with the camera
Main/Sfx.gd         Sound effects, synthesized at startup (no audio files)
Player/runner.png   Pixel runner sheet (8 frames + blink row, 26px cells), drawn from Runner.ase
Player/Runner.ase   Original Aseprite source for the runner
Fonts/              Original 5x7 pixel font (pixel5x7.png) and PixelFont.gd, which loads it
tools/              Python scripts that generate the assets (see below)
```

### Regenerating assets

The pixel font and runner sprite are generated by scripts in `tools/`.
Run them from the repository root. They need Python 3 with Pillow:

```bash
python3 tools/build_pixel_font.py
```

```bash
python3 tools/build_runner_sprite.py
```

### How the world flip works

The world is always kept in a fixed frame of reference. The current ring sits
at the origin, the player sits on its top, and the next ring floats straight
above. Once a leap carries the player past the halfway point between the two
rings, every position is mirrored through the next ring's centre (`p' = c - p`).
That turns the next ring's underside into its top. At the same moment the
camera gets the same transform plus a half turn, so nothing visibly jumps. The
camera then eases back upright, and that is the flip you see on screen.

## History

This started out as an unfinished "Loop Runner" prototype built around
physics bodies, with segmented ring colliders, a world-rotation item and a
grid-snapping camera. The finished game keeps those ideas (spinning loops,
hop and high jump, gaps, spikes, rotating the world by 180°, the rotate item
which is now the twist orb). It replaces the physics-body setup with a small
custom radial physics model, which is what makes the ring-to-ring flip
reliable. The original prototype is still in the git history.
