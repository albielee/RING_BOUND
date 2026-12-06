# Run from the repository root: python3 tools/build_runner_sprite.py
# Turn the 128px Runner.ase frames into a native pixel-art sheet:
# 8 frames x 2 rows (open eyes / blink), 26x26 cells, 1px outline, flat shading.
import sys, os; sys.path.insert(0, os.path.dirname(__file__))
from ase import parse
from PIL import Image
w, h, depth, frames, pal, layers = parse('Player/Runner.ase')
S = 128; N = 24; CELL = 26
OUT = (22, 24, 48, 255); WHITE = (255, 255, 255, 255); SH1 = (206, 214, 244, 255); SH2 = (150, 162, 214, 255)
EYE = (22, 24, 48, 255); SHINE = (255, 255, 255, 255); PINK = (255, 140, 178, 255); EAR = (255, 170, 200, 255)
def layer(cel):
    li, x, y, cw, ch, px = cel
    im = Image.new('RGBA', (S, S)); im.alpha_composite(Image.frombytes('RGBA', (cw, ch), bytes(px[:cw*ch*4])), (x, y)); return im
def down(mask_img):
    # area-average a 128 mask to 24x24 and threshold
    m = mask_img.resize((N, N), Image.BOX)
    return [[m.getpixel((x, y)) > 110 for x in range(N)] for y in range(N)]
def build(cels, blink):
    L = {c[0]: layer(c) for c in cels}
    sil = Image.new('RGBA', (S, S))
    for li in (2, 1):
        sil.alpha_composite(L[li])
    body = down(sil.split()[3].point(lambda a: 255 if a > 100 else 0))
    eyes_full = L[3].split()[3].point(lambda a: 255 if a > 100 else 0)
    eb = eyes_full.getbbox()
    im = Image.new('RGBA', (CELL, CELL))
    inside = lambda x, y: 0 <= x < N and 0 <= y < N and body[y][x]
    ys = [y for y in range(N) if any(body[y])]; top, bot = ys[0], ys[-1]
    for y in range(N):
        for x in range(N):
            if inside(x, y):
                c = WHITE
                rel = (y - top) / max(1, bot - top)
                if not inside(x - 1, y + 1) or not inside(x, y + 1) or rel > 0.82:
                    c = SH1
                if (not inside(x, y + 1) and rel > 0.6) or (not inside(x - 1, y) and rel > 0.55):
                    c = SH2
                im.putpixel((x + 1, y + 1), c)
            elif any(inside(x + dx, y + dy) for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))):
                im.putpixel((x + 1, y + 1), OUT)
    # outline also around the 24x24 border (pixels just outside the mask grid)
    for y in range(-1, N + 1):
        for x in range(-1, N + 1):
            if (x < 0 or y < 0 or x >= N or y >= N) and any(inside(x+dx, y+dy) for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))):
                im.putpixel((x + 1, y + 1), OUT)
    # inner ears: the highest body pixel in each half
    xs = [x for x in range(N) if any(body[y][x] for y in range(N))]
    mid = (xs[0] + xs[-1]) // 2
    for half in (range(xs[0], mid - 1), range(mid + 2, xs[-1] + 1)):
        best = min(((next(y for y in range(N) if body[y][x]), x) for x in half if any(body[y][x] for y in range(N))), default=None)
        if best:
            ty, tx = best
            for yy in (ty + 1, ty + 2):
                if inside(tx, yy) and inside(tx, yy + 2):
                    im.putpixel((tx + 1, yy + 1), EAR)
    # eyes: map each eye's 128px box to the grid
    sc = N / S
    cols = [any(eyes_full.getpixel((x, y)) for y in range(eb[1], eb[3])) for x in range(S)]
    boxes = []; start = None
    for x in range(S + 1):
        c = cols[x] if x < S else False
        if c and start is None: start = x
        if not c and start is not None: boxes.append((start, x)); start = None
    ey = int(round((eb[1] + eb[3]) / 2 * sc)) - 1
    for x0, x1 in boxes:
        ex = int(round((x0 + x1) / 2 * sc)) - 1
        if blink:
            im.putpixel((ex + 1, ey + 2), EYE); im.putpixel((ex + 2, ey + 2), EYE)
        else:
            for yy in range(3):
                for xx in range(2):
                    im.putpixel((ex + 1 + xx, ey + 1 + yy), EYE)
            im.putpixel((ex + 1, ey + 1), SHINE)
        im.putpixel((ex + 1, ey + 5), PINK); im.putpixel((ex + 2, ey + 5), PINK)
    return im
sheet = Image.new('RGBA', (CELL * 8, CELL * 2))
for fi, (dur, cels) in enumerate(frames):
    for row, blink in enumerate((False, True)):
        sheet.paste(build(cels, blink), (fi * CELL, row * CELL))
sheet.save('Player/runner.png')
