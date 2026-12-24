"""Makes ui/assets/grain.png, the print grain on the body of the recorder. Needs Pillow; the result is committed."""
import random
from PIL import Image
S = 512; random.seed(7); im = Image.new("LA", (S, S), (0, 0)); p = im.load()
for _ in range(int(S * S * .05)):
    x, y, a = random.randrange(S), random.randrange(S), int(40 + 150 * random.random() ** 2.2)
    for dx, dy in [(0, 0)] + ([(1, 0)] if random.random() < .35 else []) + ([(0, 1)] if random.random() < .35 else []):
        q = ((x + dx) % S, (y + dy) % S); p[q] = (0, max(p[q][1], a))
im.save("ui/assets/grain.png", optimize=True)
