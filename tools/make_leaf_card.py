#!/usr/bin/env python3
"""Original leaf-cluster card for card-based tree crowns (no third-party art).
Draws a spray of pointed leaves on twigs into a 512x512 RGBA PNG: alpha = leaf
shape (alpha-scissored in the shader), RGB = green value variation + midrib.
The shader tints it per tree, so colour here is mostly brightness.
Deterministic: python3 tools/make_leaf_card.py -> assets/textures/foliage/leaf_card.png"""
import math, random
from PIL import Image, ImageDraw, ImageFilter

S = 512
SS = 2  # supersample
rng = random.Random(1337)
img = Image.new("RGBA", (S * SS, S * SS), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

def leaf(cx, cy, ang, length, width, shade):
    pts = []
    n = 24
    for i in range(n + 1):  # one side, tip to base
        t = i / n
        w = math.sin(math.pi * t) ** 0.85 * width * (1.0 - 0.25 * t)
        pts.append((t * length, w))
    outline = pts + [(x, -y) for (x, y) in reversed(pts)]
    ca, sa = math.cos(ang), math.sin(ang)
    poly = [(cx + (x * ca - y * sa) * SS, cy + (x * sa + y * ca) * SS) for (x, y) in outline]
    g = int(150 + shade * 90)
    d.polygon(poly, fill=(int(g * 0.62), g, int(g * 0.45), 255))
    # lighter half facing up-left for a little form
    half = [(cx + (x * ca - y * sa) * SS, cy + (x * sa + y * ca) * SS) for (x, y) in pts] + [(cx + length * ca * SS, cy + length * sa * SS)]
    g2 = min(255, g + 28)
    d.polygon(half, fill=(int(g2 * 0.64), g2, int(g2 * 0.47), 255))
    # midrib
    d.line([(cx, cy), (cx + length * 0.92 * ca * SS, cy + length * 0.92 * sa * SS)],
           fill=(int(g * 0.5), int(g * 0.8), int(g * 0.38), 255), width=max(1, SS))

# Twigs from the bottom centre fanning out; leaves along each twig.
base = (S * 0.5 * SS, S * 0.98 * SS)
for tw in range(7):
    a = -math.pi / 2 + (tw - 3) * 0.33 + rng.uniform(-0.08, 0.08)
    L = rng.uniform(300, 440)
    x0, y0 = base
    x1, y1 = x0 + math.cos(a) * L * SS, y0 + math.sin(a) * L * SS
    d.line([(x0, y0), (x1, y1)], fill=(70, 60, 40, 255), width=3 * SS)
    k = 7
    for i in range(k):
        t = 0.25 + 0.75 * i / (k - 1)
        px = (x0 + (x1 - x0) * t) / SS
        py = (y0 + (y1 - y0) * t) / SS
        for side in (-1, 1):
            la = a + side * rng.uniform(0.6, 1.0)
            leaf(px * SS / SS * SS, py * SS, la, rng.uniform(48, 74) * (1.1 - 0.35 * t), rng.uniform(14, 21), rng.random())
    leaf(x1, y1, a, 70, 19, rng.random())

img = img.resize((S, S), Image.LANCZOS)
# dilate colour under transparent texels so mip-mapped edges don't go black
rgb = img.convert("RGB").filter(ImageFilter.MaxFilter(5))
bg = Image.composite(img.convert("RGB"), rgb, img.getchannel("A"))
out = bg.copy()
out.putalpha(img.getchannel("A"))
out.save("assets/textures/foliage/leaf_card.png")
print("wrote assets/textures/foliage/leaf_card.png")
