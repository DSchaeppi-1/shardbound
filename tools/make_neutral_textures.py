#!/usr/bin/env python3
"""Pale grey versions of our CC0 textures (assets/CREDITS.md), so furniture can tint them any colour.
Writes assets/textures/neutral/<name>.jpg, 512 px, average brightness about 0.8."""
import os
import numpy as np
from PIL import Image
T = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures"); os.makedirs(f"{T}/neutral", exist_ok=True)
for name, src, strength in [("wood", "props/weathered_brown_planks", .75), ("stone", "building/castle_brick_07", .7), ("plaster", "props/plastered_wall_04", .8), ("plate", "building/metal_plate", .8), ("bark", "props/bark_brown_02", .8), ("straw", "building/thatch_roof_angled", .9)]:
    a = np.asarray(Image.open(f"{T}/{src}_diff_1k.jpg").convert("L").resize((512, 512), Image.LANCZOS), float) / 255
    a = np.clip(.8 + (a - a.mean()) / max(a.std(), .02) * .13 * strength, .15, 1)
    Image.fromarray((a * 255).astype("uint8")).convert("RGB").save(f"{T}/neutral/{name}.jpg", quality=88)
# dressed floor slabs in broken courses, drawn (nothing to photograph)
rs = np.random.RandomState(4); a = np.zeros((512, 512))
grain = np.asarray(Image.fromarray((rs.rand(64, 64) * 255).astype("uint8")).resize((512, 512), Image.BICUBIC), float) / 255; fine = rs.rand(512, 512)
for r in range(4):
    cuts = np.cumsum([0] + [[150, 210, 152], [190, 130, 192], [128, 222, 162], [200, 160, 152]][r]); off = r * 71
    for i in range(3):
        xs = (np.arange(cuts[i], cuts[i + 1]) + off) % 512; tone = rs.uniform(.76, .92); y0 = r * 128
        for y in range(128):
            edge = np.minimum(np.arange(len(xs)), len(xs) - 1 - np.arange(len(xs))); e = np.minimum(edge, min(y, 127 - y)); a[y0 + y, xs] = tone * np.clip(.45 + e / 7, 0, 1)
a = np.clip(a + (grain - .5) * .12 + (fine - .5) * .05, 0, 1); Image.fromarray((a * 255).astype("uint8")).convert("RGB").save(f"{T}/neutral/slab.jpg", quality=90)
