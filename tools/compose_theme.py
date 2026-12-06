# Run from the repository root: python3 tools/compose_theme.py
# "Ring Bound" theme: an original chiptune loop, rendered to Music/theme.ogg.
import numpy as np, subprocess, wave, tempfile, os
WAV = os.path.join(tempfile.gettempdir(), 'ring_bound_theme.wav')
SR = 32000; BPM = 128
S16 = 60.0 / BPM / 4                 # one 16th note in seconds
BAR = 16
N_BARS = 16
total = int(round(N_BARS * BAR * S16 * SR))
mix = {k: np.zeros(total) for k in ("bass", "arp", "lead", "drum")}
NOTE = {'C':0,'C#':1,'D':2,'D#':3,'E':4,'F':5,'F#':6,'G':7,'G#':8,'A':9,'A#':10,'B':11}
def midi(n):
    name, octv = n[:-1], int(n[-1]); return 12 * (octv + 1) + NOTE[name]
def freq(m): return 440.0 * 2 ** ((m - 69) / 12.0)
def t_of(step): return int(round(step * S16 * SR))
def osc(kind, f, n, duty=0.5, vib=0.0):
    t = np.arange(n) / SR
    ph = np.cumsum(np.full(n, f) * (1 + vib * np.sin(2 * np.pi * 5.5 * t) * np.clip(t * 4 - 0.6, 0, 1)) / SR)
    x = ph % 1.0
    if kind == 'square': return np.where(x < duty, 1.0, -1.0)
    if kind == 'tri': return 4 * np.abs(x - 0.5) - 1
    return np.sin(2 * np.pi * ph)
def env(n, a=0.004, d=0.08, s=0.6, r=0.03):
    t = np.arange(n) / SR; T = n / SR
    e = np.where(t < a, t / a, s + (1 - s) * np.exp(-(t - a) / d))
    return e * np.clip((T - t) / r, 0, 1)
def add(track, step, length_steps, sig):
    i = t_of(step); n = len(sig); end = min(total, i + n)
    mix[track][i:end] += sig[:end - i]

chords = {'Am': ['A', 'C', 'E'], 'F': ['F', 'A', 'C'], 'C': ['C', 'E', 'G'], 'G': ['G', 'B', 'D']}
prog = ['Am', 'F', 'C', 'G'] * 4
roots = {'Am': 'A2', 'F': 'F2', 'C': 'C3', 'G': 'G2'}

# bass: driving eighths, root / octave
for b, ch in enumerate(prog):
    r = midi(roots[ch])
    for e in range(8):
        m = r + (12 if e % 2 == 1 else 0)
        n = t_of(2) - 40
        add('bass', b * BAR + e * 2, 2, osc('tri', freq(m), n) * env(n, d=0.12, s=0.7) * 0.55)

# arpeggio: 16ths over the chord, an octave up, quiet thin square
for b, ch in enumerate(prog):
    tones = [midi(c + '4') for c in chords[ch]]
    tones = sorted(t if t >= midi('A3') else t + 12 for t in tones)
    pat = tones + [tones[0] + 12]
    for s in range(16):
        m = pat[s % 4] + 12
        n = t_of(1) - 20
        add('arp', b * BAR + s, 1, osc('square', freq(m), n, duty=0.125) * env(n, d=0.03, s=0.25) * 0.12)

# lead melodies, eighth-note grids: note names, '-' hold, '.' rest
A = ["E5 . C5 D5 E5 - G5 E5", "F5 - E5 C5 A4 - . C5", "E5 . G5 E5 D5 C5 D5 E5", "D5 - B4 G4 B4 - D5 ."]
B = ["A5 - G5 E5 A5 - B5 C6", "C6 - A5 F5 C6 - A5 G5", "G5 - E5 C5 E5 G5 C6 -", "B5 - G5 D5 B5 - D6 ."]
A2 = A[:3] + ["D5 B4 D5 G5 A5 - - ."]
melody = [None] * 4 + A + B + A2
for b, line in enumerate(melody):
    if line is None: continue
    toks = line.split()
    i = 0
    while i < 8:
        tk = toks[i]
        if tk in ('-', '.'):
            i += 1; continue
        ln = 1
        while i + ln < 8 and toks[i + ln] == '-': ln += 1
        n = t_of(ln * 2) - 60
        sig = osc('square', freq(midi(tk)), n, duty=0.25, vib=0.006) * env(n, d=0.18, s=0.55, r=0.05) * 0.2
        add('lead', b * BAR + i * 2, ln * 2, sig)
        i += ln

# drums
rng = np.random.default_rng(7)
def kick():
    n = int(0.16 * SR); t = np.arange(n) / SR
    f = 45 + 110 * np.exp(-t * 40)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 18) * 0.8
def snare():
    n = int(0.14 * SR); t = np.arange(n) / SR
    nz = rng.uniform(-1, 1, n); nz = nz - np.concatenate(([0], nz[:-1])) * 0.6
    return (nz * 0.5 + np.sin(2 * np.pi * 190 * t) * 0.4) * np.exp(-t * 26) * 0.5
def hat(open_=False):
    n = int((0.09 if open_ else 0.03) * SR); t = np.arange(n) / SR
    nz = rng.uniform(-1, 1, n); nz = nz - np.concatenate(([0], nz[:-1]))
    return nz * np.exp(-t * (30 if open_ else 120)) * 0.16
for b in range(N_BARS):
    for e in range(8):
        add('drum', b * BAR + e * 2, 1, hat(open_=(e % 4 == 3)))
    if b >= 4:
        for s in (0, 6, 8, 10) if b % 4 != 3 else (0, 6, 8):
            add('drum', b * BAR + s, 1, kick())
        for s in (4, 12):
            add('drum', b * BAR + s, 1, snare())
        if b % 4 == 3:   # little fill into the next phrase
            for s in (13, 14, 15):
                add('drum', b * BAR + s, 1, snare() * 0.7)

out = mix['bass'] + mix['arp'] + mix['lead'] + mix['drum']
out = out / (np.max(np.abs(out)) + 1e-9) * 0.7
pcm = (out * 32767).astype(np.int16)
with wave.open(WAV, 'wb') as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', WAV,
                '-c:a', 'libvorbis', '-q:a', '3', 'Music/theme.ogg'], check=True)
print("seconds:", total / SR)
