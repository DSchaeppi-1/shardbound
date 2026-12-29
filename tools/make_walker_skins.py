#!/usr/bin/env python3
"""Recolour mask for the Kenney CC0 character (S35; earlier it baked one skin per
walker): classifies the CC0
'adventurer' texture (assets/models/characters/kenney/adventurer.png) by
colour family - skin, hair, tunic (green), trousers (tan box) - keeping each
pixel's shading. Colours come from data/walker_looks.json + riftwalkers.json.
Deterministic: python3 tools/make_walker_skins.py"""
import colorsys, json
from PIL import Image

BASE = "assets/models/characters/kenney/adventurer.png"
OUT = "assets/models/characters/kenney/skins/%s.png"
looks = json.load(open("data/walker_looks.json"))
walkers = json.load(open("data/riftwalkers.json"))["riftwalkers"]

def hx(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

def lum(c):
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]

# reference colours of each family in the base texture (their mean value)
REF = {"skin": hx("#f58c6a"), "hair": hx("#915c49"), "tunic": hx("#788560"), "pants": hx("#c48f5c")}

def family(c, x, y, w, h):
    hh, ll, ss = colorsys.rgb_to_hls(*c)
    if ss < 0.08 or ll < 0.16:
        return None                       # blacks / greys: shoes, eyes, dirt
    deg = hh * 360.0
    if 60 <= deg <= 120 and ss < 0.5:
        return "tunic"
    if x > 0.59 * w and y > 0.74 * h:
        return "pants"                    # trouser box, bottom right
    if (deg <= 25 or deg >= 345) and ll > 0.55 and ss > 0.6:
        return "skin"
    if deg <= 30 and 0.25 < ll < 0.5 and 0.2 < ss < 0.45 and y < 0.5 * h:
        return "hair"
    return None

def shade(target, c, ref):
    k = lum(c) / max(lum(ref), 1e-3)
    return tuple(min(1.0, t * k) for t in target)

base = Image.open(BASE).convert("RGBA")
w, h = base.size
px = base.load()
# Family mask for the runtime recolour shader (assets/shaders/char_recolor.gdshader):
# R = skin, G = hair, B = tunic, A = trousers. Any NPC / citizen sets 4 colours.
CH = {"skin": 0, "hair": 1, "tunic": 2, "pants": 3}
mask = Image.new("RGBA", (w, h), (0, 0, 0, 0))
mp = mask.load()
for y in range(h):
    for x in range(w):
        r, g, b, a = px[x, y]
        f = family((r / 255.0, g / 255.0, b / 255.0), x, y, w, h)
        if f:
            v = [0, 0, 0, 0]
            v[CH[f]] = 255
            mp[x, y] = tuple(v)
mask.save("assets/models/characters/kenney/adventurer_mask.png")
print("wrote assets/models/characters/kenney/adventurer_mask.png")
if True:
    raise SystemExit(0)   # per-walker baked skins replaced by the shader (S35)
for wid, look in looks.items():
    if wid.startswith("_"):
        continue
    wc = walkers[wid]["color"]
    mix = float(look.get("tunic_mix", 0.75))
    # walker colour, desaturated a little toward charcoal: a dyed fabric, not a glow
    g = sum(wc) / 3.0
    tunic = tuple((c * 0.8 + g * 0.2) * mix + 0.1 * (1 - mix) for c in wc)
    tgt = {"skin": hx(look["skin"]), "hair": hx(look["hair"]), "tunic": tunic, "pants": hx(look["pants"])}
    out = base.copy()
    op = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            c = (r / 255.0, g / 255.0, b / 255.0)
            f = family(c, x, y, w, h)
            if f:
                n = shade(tgt[f], c, REF[f])
                op[x, y] = (int(n[0] * 255), int(n[1] * 255), int(n[2] * 255), a)
    out.convert("RGB").save(OUT % wid)
    print("wrote", OUT % wid)
