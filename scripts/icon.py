"""Draws the app icon: the orange record light on the recorder's dot display. Needs Pillow; run: icon.py assets/Light. The result is committed."""
import os, random, subprocess, sys
from PIL import Image, ImageDraw
S = 2048; f = lambda *v: tuple(int(S * x) for x in v)
LINE, HOLE = (29, 66, 37), (212, 172, 120)
def grad(a, b, y0, y1):
    im = Image.new("RGB", (1, S)); p = im.load()
    for y in range(S):
        t = min(1, max(0, (y / S - y0) / (y1 - y0))); p[0, y] = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
    return im.resize((S, S))
def mask(box, r):
    m = Image.new("L", (S, S)); ImageDraw.Draw(m).rounded_rectangle(f(*box), int(S * r), fill=255); return m
HOT = grad((242, 122, 50), (208, 84, 28), .22, .78)
random.seed(5); G = S // 4; grain = Image.new("L", (G, G)); p = grain.load()
for _ in range(G * G // 8):                            # print grain, heavier towards the shaded lower edge
    y = int(G * random.random() ** .62); p[random.randrange(G), min(G - 1, y)] = random.randint(16, 50 + int(90 * y / G))
grain = grain.resize((S, S), Image.BICUBIC)

def plate(e, w, r):
    im = Image.new("RGB", (S, S)); im.paste(grad((254, 226, 186), (240, 203, 152), .1, .9), (0, 0)); box = lambda k: (k, k, 1 - k, 1 - k)
    im.paste(LINE, (0, 0), mask(box(e), r)); im.paste(grad((252, 224, 182), (226, 185, 132), .16, .85), (0, 0), mask(box(e + w), r - w)); im.paste((52, 44, 14), (0, 0), grain); return im
def done(im): im = im.convert("RGBA"); im.putalpha(mask((.098, .098, .902, .902), .18)); return im

def circle():
    """The record light in dots, 14 across, on the recorder's 24 x 24 display."""
    im = plate(.152, .017, .132); d = ImageDraw.Draw(im); q, n = .0238, 24; o = .5 - (n - 1) / 2 * q
    for r in range(n):
        for c in range(n):
            if min(c, n - 1 - c) + min(r, n - 1 - r) < 3: continue               # the frame's round corners
            lit = (c - 11.5) ** 2 + (r - 11.5) ** 2 <= 51; x, y, s = o + c * q, o + r * q, .0108 if lit else .0052; b = f(x - s, y - s, x + s, y + s)
            if lit: m = Image.new("L", (b[2] - b[0], b[3] - b[1])); ImageDraw.Draw(m).ellipse((0, 0, m.size[0] - 1, m.size[1] - 1), fill=255); im.paste(HOT.crop(b), b[:2], m)
            else: d.ellipse(b, fill=tuple(int(v * (1 - .2 * r / n)) for v in HOLE))
    return done(im)
def light():
    """At 16 and 32 pixels the dots would melt together, so the light is solid."""
    im = plate(.14, .034, .14); m = Image.new("L", (S, S)); ImageDraw.Draw(m).ellipse(f(.5 - .19, .5 - .19, .5 + .19, .5 + .19), fill=255); im.paste(HOT, (0, 0), m); return done(im)

big, small = circle(), light(); out = sys.argv[1]; tmp = out + ".iconset"; os.makedirs(tmp, exist_ok=True)
for s in (16, 32, 128, 256, 512):
    for x in (1, 2): (small if s * x <= 32 else big).resize((s * x, s * x), Image.LANCZOS).save(f"{tmp}/icon_{s}x{s}{'@2x' if x == 2 else ''}.png")
subprocess.run(["iconutil", "-c", "icns", tmp, "-o", out + ".icns"], check=True); big.resize((512, 512), Image.LANCZOS).save(out + ".png")
if len(sys.argv) > 2: small.resize((512, 512), Image.LANCZOS).save(sys.argv[2])
for n in os.listdir(tmp): os.remove(f"{tmp}/{n}")
os.rmdir(tmp)
