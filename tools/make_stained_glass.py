#!/usr/bin/env python3
"""Draws the temples' stained glass: three windows a guild, all original, from code.

  1  the story the guild tells about itself
  2  its guardian (data/lore.json "guardian_truths")
  3  the truth: the tenth chair, as this guild would rather not show it

Usage: python3 tools/make_stained_glass.py [guild ...]   -> assets/textures/glass/<guild>_<n>.jpg
A picture is a stack of flat shapes. Each shape is then cut into panes and set in
lead, thick round the shapes and thin between panes. Units: x 0..1, y 0..2 down.
"""
import colorsys, math, os, random, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.spatial import cKDTree
W, H = 640, 1280
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "glass")
def hexc(c): return tuple(int(c[i:i + 2], 16) / 255 for i in (1, 3, 5))
def mix(a, b, t): a, b = hexc(a), hexc(b); return "#%02x%02x%02x" % tuple(int(255 * (x + (y - x) * t)) for x, y in zip(a, b))

class Glass:
    def __init__(s, seed):
        s.lab = Image.new("I", (W, H), 0); s.d = ImageDraw.Draw(s.lab); s.col = ["#101018"]; s.rnd = random.Random(seed); s.fine = {}
    def new(s, c, fine=1.0): s.col.append(c); s.fine[len(s.col) - 1] = fine; return len(s.col) - 1
    def P(s, pts): return [(x * W, y * W) for x, y in pts]
    def poly(s, pts, c, fine=1.0): s.d.polygon(s.P(pts), fill=s.new(c, fine))
    def disc(s, x, y, r, c, ry=None, fine=1.0): ry = ry or r; s.d.ellipse([(x - r) * W, (y - ry) * W, (x + r) * W, (y + ry) * W], fill=s.new(c, fine))
    def ring(s, x, y, r, w, c, n=16):
        for i in range(n):
            a, b = math.tau * i / n, math.tau * (i + 1) / n
            s.poly([(x + math.cos(t) * q, y + math.sin(t) * q) for t, q in ((a, r), (b, r), (b, r - w), (a, r - w))], c if i % 2 else mix(c, "#ffffff", .25))
    def line(s, pts, w, c, w2=None):
        w2 = w if w2 is None else w2; n = len(pts); L, R = [], []
        for i, (x, y) in enumerate(pts):
            (ax, ay), (bx, by) = pts[max(i - 1, 0)], pts[min(i + 1, n - 1)]; l = math.hypot(bx - ax, by - ay) or 1; h = (w + (w2 - w) * i / max(n - 1, 1)) / 2
            L.append((x - (by - ay) / l * h, y + (bx - ax) / l * h)); R.append((x + (by - ay) / l * h, y - (bx - ax) / l * h))
        s.poly(L + R[::-1], c)
    def curve(s, f, w, c, w2=None, n=24, parts=1):
        for k in range(parts): 
            t0, t1 = k / parts, (k + 1) / parts; a = w if w2 is None else w + (w2 - w) * t0; b = w if w2 is None else w + (w2 - w) * t1
            s.line([f(t0 + (t1 - t0) * i / n) for i in range(n + 1)], a, c if k % 2 == 0 else mix(c, "#ffffff", .18), b)
    # backgrounds
    def rays(s, x, y, inner, outer, n=20, rings=(.35, .75, 1.25, 2.4)):
        for k, r in list(enumerate(rings))[::-1]:
            for i in range(n):
                a, b = math.tau * (i + .5 * (k % 2)) / n, math.tau * (i + 1 + .5 * (k % 2)) / n; c = mix(inner, outer, k / (len(rings) - 1)); c = mix(c, "#ffffff" if i % 2 else "#000000", .09)
                s.poly([(x, y), (x + math.cos(a) * r, y + math.sin(a) * r), (x + math.cos((a + b) / 2) * r * 1.02, y + math.sin((a + b) / 2) * r * 1.02), (x + math.cos(b) * r, y + math.sin(b) * r)], c)
    def bands(s, cols, y0=0, y1=2, wav=.03, f=2):
        n = len(cols)
        for i, c in enumerate(cols):
            a = y0 + (y1 - y0) * i / n; s.poly([(x / 20, a + math.sin(x / 20 * math.pi * f + i * 1.3) * wav * (i > 0)) for x in range(21)] + [(1, 2), (0, 2)], c)
    def sun(s, x, y, r, c, n=14, c2="#ffffff"):
        for i in range(n):
            a = math.tau * i / n; q = math.tau / n * .32; e = r * (1.75 if i % 2 else 1.45)
            s.poly([(x + math.cos(a - q) * r, y + math.sin(a - q) * r), (x + math.cos(a) * e, y + math.sin(a) * e), (x + math.cos(a + q) * r, y + math.sin(a + q) * r)], c)
        s.disc(x, y, r, c); s.disc(x, y, r * .68, mix(c, c2, .5))
    def star(s, x, y, r, c, n=4): s.poly([(x + math.cos(math.pi * i / n - math.pi / 2) * (r if i % 2 == 0 else r * .3), y + math.sin(math.pi * i / n - math.pi / 2) * (r if i % 2 == 0 else r * .3)) for i in range(2 * n)], c)
    def stars(s, n, c, y1=.8):
        for _ in range(n): s.star(s.rnd.uniform(.08, .92), s.rnd.uniform(.06, y1), s.rnd.uniform(.012, .028), c)
    # things
    def chair(s, x, y, h, c, seat=None):          # feet at y
        w = h * .42; k = seat or mix(c, "#000000", .25)
        for q in (-1, 1): s.poly([(x + q * w * .5 - w * .07, y - h * .45), (x + q * w * .5 + w * .07, y - h * .45), (x + q * w * .5 + w * .07, y), (x + q * w * .5 - w * .07, y)], c)
        s.poly([(x - w * .5, y - h * .45), (x - w * .5, y - h * .85), (x, y - h * 1.02), (x + w * .5, y - h * .85), (x + w * .5, y - h * .45)], c); s.poly([(x - w * .32, y - h * .48), (x - w * .32, y - h * .8), (x, y - h * .92), (x + w * .32, y - h * .8), (x + w * .32, y - h * .48)], mix(c, "#ffffff", .3))
        s.poly([(x - w * .62, y - h * .46), (x + w * .62, y - h * .46), (x + w * .66, y - h * .36), (x - w * .66, y - h * .36)], k)
    def person(s, x, y, h, robe, skin="#d9a47c", hair="#4a2a1c", halo=None, arms=None, trim=None):   # feet at y
        if halo: s.disc(x, y - h * .87, h * .19, halo); s.disc(x, y - h * .87, h * .145, mix(halo, "#ffffff", .45))
        s.poly([(x - h * .09, y - h * .74), (x + h * .09, y - h * .74), (x + h * .15, y - h * .4), (x + h * .23, y), (x - h * .23, y), (x - h * .15, y - h * .4)], robe)
        s.poly([(x - h * .035, y - h * .74), (x + h * .035, y - h * .74), (x + h * .07, y), (x - h * .07, y)], trim or mix(robe, "#ffffff", .35))
        for q, (ax, ay) in zip((-1, 1), arms or ((-.2, -.42), (.2, -.42))): s.line([(x + q * h * .07, y - h * .69), (x + (ax * .55 + q * .05) * h, y + (ay - .6) * .5 * h), (x + ax * h, y + ay * h)], h * .085, mix(robe, "#000000", .12), h * .06); s.disc(x + ax * h, y + ay * h, h * .032, skin)
        s.disc(x, y - h * .875, h * .095, hair, h * .105); s.disc(x, y - h * .85, h * .072, skin, h * .085)
    def beast(s, x, y, r, c, eye): s.disc(x, y, r, c, r * .8); [s.disc(x + q * r * .38, y - r * .12, r * .13, eye) for q in (-1, 1)]
    def flame(s, x, y, h, c=("#c9341c", "#f08a24", "#ffe07a")):
        for k, q in zip(c, (1, .68, .38)): s.poly([(x + math.sin(t * math.pi) * h * .3 * q * (1 if a else -1) * (1 - t * .3) + math.sin(t * 5) * h * .05 * q, y - t * h * q) for a, ts in ((0, [i / 10 for i in range(11)]), (1, [1 - i / 10 for i in range(11)])) for t in ts], k)
    def mushroom(s, x, y, h, cap, stem="#efe3c8", lean=0.0):
        t = (x + lean * h, y - h * .6); s.poly([(x - h * .08, y), (x + h * .08, y), (t[0] + h * .06, t[1]), (t[0] - h * .06, t[1])], stem)
        s.poly([(t[0] + math.cos(a) * h * .42, t[1] - math.sin(a) * h * .42) for a in [math.pi * i / 12 for i in range(13)]], cap); s.poly([(t[0] - h * .42, t[1]), (t[0] + h * .42, t[1]), (t[0] + h * .2, t[1] + h * .1), (t[0] - h * .2, t[1] + h * .1)], mix(cap, "#ffffff", .5))
    def fork(s, x, y, l, a, w, c, depth):
        e = (x + math.cos(a) * l, y + math.sin(a) * l); s.line([(x, y), e], w, c, w * .72)
        if depth:
            for q in (-1, 1): s.fork(e[0], e[1], l * .74, a + q * s.rnd.uniform(.3, .55), w * .66, c, depth - 1)
        return e
    def tower(s, x, y, w, h, c, roof):
        s.poly([(x - w / 2, y), (x + w / 2, y), (x + w / 2, y - h), (x - w / 2, y - h)], c); s.poly([(x - w * .65, y - h), (x + w * .65, y - h), (x, y - h - w * 1.6)], roof); [s.poly([(x - w * .12, y - h * k), (x + w * .12, y - h * k), (x + w * .12, y - h * k - w * .5), (x - w * .12, y - h * k - w * .5)], "#ffe39a") for k in (.3, .62)]
    def gear(s, x, y, r, c, n=10, hole="#ffe0a0"): s.poly([(x + math.cos(math.tau * i / (n * 4)) * (r if i % 4 < 2 else r * .8), y + math.sin(math.tau * i / (n * 4)) * (r if i % 4 < 2 else r * .8)) for i in range(n * 4)], c); s.disc(x, y, r * .5, mix(c, "#ffffff", .25)); s.disc(x, y, r * .22, hole)
    def hexes(s, r, f):
        j = 0; y = 0
        while y < 2.1:
            for i in range(int(1 / (r * 1.732)) + 3):
                x = (i + (j % 2) / 2) * r * 1.732; c = f(x, y)
                if c: s.poly([(x + math.cos(math.pi / 6 + math.pi / 3 * k) * r * .985, y + math.sin(math.pi / 6 + math.pi / 3 * k) * r * .985) for k in range(6)], c)
            y += r * 1.5; j += 1
    def mask(s, x, y, r, c, half=False):
        pts = [(x + math.cos(a) * r, y + math.sin(a) * r * 1.25) for a in [math.tau * i / 40 for i in range(41)]]
        s.poly([(min(px, x), py) if half else (px, py) for px, py in pts], c)
        for q in ((-1,) if half else (-1, 1)): s.disc(x + q * r * .42, y - r * .15, r * .2, "#12121c", r * .11)
        s.line([(x - r * .35, y + r * .55), (x, y + r * .65)] + ([] if half else [(x + r * .35, y + r * .55)]), r * .08, "#12121c")
    def border(s, c1, c2, w=.055, n=16):
        for i in range(n):
            a, b = 2 * i / n, 2 * (i + 1) / n
            for x in (0, 1 - w): s.poly([(x, a), (x + w, a), (x + w, b), (x, b)], c1 if i % 2 else c2)
        for i in range(8):
            for y in (0, 2 - w): s.poly([(i / 8, y), ((i + 1) / 8, y), ((i + 1) / 8, y + w), (i / 8, y + w)], c2 if i % 2 else c1)
    # cut into panes, lead, light
    def render(s, seed, pane=.105):
        rs = np.random.RandomState(seed); lab = np.array(s.lab); out = np.zeros((H, W, 3)); full = np.zeros((H, W), np.int64)
        ys, xs = np.mgrid[0:H, 0:W]; warp = lambda: np.array(Image.fromarray((rs.rand(H // 40 + 2, W // 40 + 2) * 255).astype("uint8")).resize((W, H), Image.BICUBIC), float) / 255 - .5
        wx, wy = xs + warp() * 26, ys + warp() * 26; base = 0
        for k in np.unique(lab):
            m = lab == k; px = np.argwhere(m); n = max(1, int(round(len(px) / (pane * s.fine.get(k, 1) * W) ** 2))); seeds = px[rs.choice(len(px), min(n * 6, len(px)), False)]
            keep = [seeds[0]]
            for q in seeds[1:]:
                if len(keep) >= n: break
                if min((q[0] - a[0]) ** 2 + (q[1] - a[1]) ** 2 for a in keep) > (pane * W * .62) ** 2: keep.append(q)
            cell = cKDTree(np.array(keep)).query(np.c_[wy[m], wx[m]])[1]; full[m] = base + cell
            h, l, sa = colorsys.rgb_to_hls(*hexc(s.col[k])); tab = np.array([colorsys.hls_to_rgb((h + rs.normal(0, .012)) % 1, min(.95, max(.03, l * (1 + rs.normal(0, .13)))), min(1, sa * 1.12 + .03)) for _ in keep]); out[m] = tab[cell]; base += len(keep)
        def edges(a, r):
            e = np.zeros((H, W), bool); e[:, 1:] |= a[:, 1:] != a[:, :-1]; e[1:] |= a[1:] != a[:-1]
            return np.array(Image.fromarray((e * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(r)), float) / 255
        thick, thin = np.clip(edges(lab, 1.9) * 5.2 - .35, 0, 1), np.clip(edges(full, 1.2) * 4.2 - .5, 0, 1); lead = np.maximum(thick, thin * .92)[..., None]
        streak = np.array(Image.fromarray((rs.rand(H // 5, W // 60) * 255).astype("uint8")).resize((W, H), Image.BICUBIC), float) / 255; seedy = np.array(Image.fromarray((rs.rand(H, W) * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(2.2)), float) / 255 - .5
        shade = 1 - np.clip(edges(full, 9) * 1.6, 0, .3)
        out = np.clip(out * (.86 + .26 * streak + seedy * 1.2)[..., None] * shade[..., None], 0, 1) * (1 - lead) + np.array([.035, .035, .045]) * lead
        return Image.fromarray((out * 255).astype("uint8")).resize((512, 1024), Image.LANCZOS)

TEN = [(.5 + math.cos(math.pi * (1 + i / 9)) * .36, 1.52 + math.sin(math.pi * (1 + i / 9)) * .5) for i in range(10)]
GUILD = ["#e4e8f2", "#8c3b24", "#2f5d73", "#b07be0", "#ffd36b", "#ff7a2e", "#cfebff", "#5a5fae", "#7f9b62", "#2e7f78"]
def table(g, x, y, r, c): g.disc(x, y, r, c, r * .36); g.disc(x, y, r * .8, mix(c, "#ffffff", .25), r * .27)

def azure_concord(g, n):
    if n == 1:
        g.rays(.5, .5, "#dcecff", "#2f57a6"); g.sun(.5, .42, .13, "#ffe7a0"); [g.tower(x, 2, w, h, "#e4e8f2", "#3e5f9e") for x, w, h in ((.17, .13, .75), (.83, .13, .75), (.32, .11, .5), (.68, .11, .5))]
        g.line([(.5, .55), (.5, 1.2)], .014, "#c9a04a"); g.poly([(.44, 1.18), (.56, 1.18), (.5, 1.36)], "#e0b34e"); g.person(.5, 1.95, .62, "#3e5f9e", halo="#ffe7a0", arms=((-.33, -.72), (.33, -.72)), trim="#f2f4fa")
        for q in (-1, 1): g.line([(.5 + q * .2, 1.5), (.5 + q * .2, 1.62)], .008, "#e0b34e"); g.poly([(.5 + q * .2 - .07, 1.62), (.5 + q * .2 + .07, 1.62), (.5 + q * .2 + .04, 1.68), (.5 + q * .2 - .04, 1.68)], "#e0b34e")
    elif n == 2:
        g.rays(.5, .8, "#9cc4ff", "#14284f"); [g.poly([(.5, .75)] + [(.5 + q * (.12 + .33 * math.sin(t * 1.4)) , .55 + t * .42 - .25 * math.sin(t * 3)) for t in (k / 3, k / 3 + .33)], "#eef3ff" if k % 2 else "#b9cdf2") for q in (-1, 1) for k in range(5)]
        g.person(.5, 1.75, 1.15, "#e4e8f2", skin="#c9d8f5", hair="#3e5f9e", halo="#ffe7a0", arms=((-.24, -.5), (.24, -.62)), trim="#3e5f9e"); g.line([(.5 + .27, 1.03), (.5 + .27, 1.6)], .022, "#c9a04a"); g.poly([(.66, .9), (.9, .9), (.9, 1.05), (.66, 1.05)], "#a3752e"); g.line([(.78, .88), (.76, .97), (.79, 1.07)], .012, "#fff3c0"); g.poly([(0, 1.76), (1, 1.76), (1, 2), (0, 2)], "#26457f")
    else:
        g.rays(.5, 1.1, "#c9dcff", "#1f3b78"); [g.poly([(.04 + i * .092, .3), (.115 + i * .092, .3), (.115 + i * .092, .75), (.078 + i * .092, .86), (.04 + i * .092, .75)], "#f4f6ff" if i == 9 else GUILD[i]) for i in range(10)]
        [g.person(.078 + i * .092, .76, .3, mix("#e4e8f2", "#3e5f9e", .2 + .06 * (i % 3)), skin="#e4e8f2", hair="#aebbd8") for i in range(9)]; g.poly([(.2, 1.92), (.8, 1.92), (.74, 1.3), (.26, 1.3)], "#fbfbff"); g.poly([(.5, 1.92), (.8, 1.92), (.74, 1.3), (.5, 1.3)], "#e6ecfb"); g.chair(.5, 1.2, .28, "#c9a04a")
def thornwild_pact(g, n):
    if n == 1:
        g.rays(.5, .62, "#f3ee9a", "#3d5426"); g.sun(.5, .55, .11, "#ffd75a")
        for q in (-1, 1): [g.curve(lambda t, k=k: (.5 + q * (.46 - .4 * t ** 2.2) * (1 - k * .17), 2 - 1.72 * t * (1 - k * .16)), .075, ("#efe2bd", "#5d3a22", "#d9c79a")[k], .015, parts=6) for k in range(3)]
        g.person(.4, 1.85, .62, "#8c3b24", arms=((-.1, -.5), (.24, -.56)), hair="#1d1512"); g.person(.64, 1.85, .56, "#4e6b35", arms=((-.17, -.62), (.12, -.4)), hair="#8a4a20"); g.poly([(0, 1.85), (1, 1.85), (1, 2), (0, 2)], "#7a3a22")
    elif n == 2:
        g.rays(.5, 1.0, "#c7d86a", "#22351a"); g.disc(.5, 1.05, .36, "#3f5a2a", .42); [g.fork(.5 + q * .2, .74, .24, -math.pi / 2 + q * .45, .06, "#6b4a2a", 3) for q in (-1, 1)]; g.disc(.5, 1.0, .25, "#5f7f3a", .3)
        for q in (-1, 1): g.disc(.5 + q * .12, .93, .05, "#f6ff9a", .035); g.curve(lambda t: (.5 + q * (.3 - .27 * t ** 2), 1.12 + .42 * t), .06, "#efe2bd", .012, parts=3)
        [g.curve(lambda t, a=a: (.5 + a * t + math.sin(t * 6) * .03, 1.4 + .6 * t), .06, "#6b4a2a", .02, parts=3) for a in (-.5, -.28, -.08, .15, .35, .52)]; g.disc(.5, 1.3, .05, "#e8542a")
    else:
        g.rays(.5, 1.45, "#ffe58a", "#2c421d"); g.curve(lambda t: (.5 + math.sin(t * 5) * .03, 1.2 - 1.05 * t), .13, "#5d3a22", .05, parts=6); [g.disc(.5 + math.cos(a) * r, .42 + math.sin(a) * r * .8, .1, c) for i, (a, r, c) in enumerate([(math.tau * k / 9, .24 + .1 * (k % 2), ("#6f8f3a", "#4e6b35", "#a8b84a")[k % 3]) for k in range(9)])]; g.disc(.5, .4, .12, "#c9d86a")
        g.disc(.5, 1.5, .17, "#8c3b24", .22); g.disc(.5, 1.5, .11, "#ffb84a", .15); g.disc(.5, 1.5, .05, "#fff2b0", .08); [g.curve(lambda t, a=a: (.5 + a * t, 1.25 + .7 * t ** 1.4), .035, "#6b4a2a", .012, parts=3) for a in (-.42, -.25, .25, .42)]; g.chair(.5, 1.96, .2, "#efe2bd")
def skyforge(g, n):
    if n == 1:
        g.bands(["#20465a", "#2f6d86", "#5c9aa8", "#d98a45", "#f0a850"]); g.curve(lambda t: (.12 + .8 * t, .32), .035, "#a8683c", parts=8); g.poly([(.44, .32), (.56, .32), (.6, 2), (.4, 2)], "#8a5230"); [g.line([(.41 + .0 * k, 1.9 - k * .3), (.58, 1.65 - k * .3)], .018, "#d99a5a") for k in range(5)]
        g.line([(.2, .33), (.2, .95)], .012, "#2a1c14"); g.poly([(.08, .95), (.32, .95), (.32, 1.28), (.08, 1.28)], "#c97a40"); g.disc(.2, 1.12, .055, "#ffe07a"); g.line([(.84, .33), (.84, .8)], .012, "#2a1c14"); g.poly([(.75, .8), (.93, .8), (.96, 1.05), (.72, 1.05)], "#2b3a44"); g.person(.22, 1.93, .5, "#2f5d73", arms=((-.12, -.5), (.2, -.92)), hair="#8a3a1c"); g.person(.8, 1.93, .5, "#a8683c", arms=((-.2, -.92), (.12, -.5)))
    elif n == 2:
        g.rays(.5, .4, "#bfe8f5", "#173646"); g.line([(.5, 0), (.44, .14), (.56, .22), (.46, .36), (.53, .5)], .03, "#fdfbe0", .01); g.poly([(.3, .72), (.7, .72), (.78, 1.4), (.22, 1.4)], "#a8683c"); g.gear(.5, 1.04, .16, "#d9a05a"); g.poly([(.38, .5), (.62, .5), (.62, .72), (.38, .72)], "#c07a42"); [g.disc(.5 + q * .055, .61, .03, "#ffdf80") for q in (-1, 1)]
        for q in (-1, 1): g.line([(.5 + q * .22, .8), (.5 + q * .38, .62), (.5 + q * .3, .2)], .07, "#8a5230", .05); g.gear(.5 + q * .37, .64, .06, "#e0b070", 8); g.line([(.5 + q * .14, 1.4), (.5 + q * .2, 1.95)], .1, "#8a5230")
    else:
        g.rays(.5, .1, "#fff6c8", "#1d4256", rings=(.25, .6, 1.1, 2.4)); [g.line([(.5, 0), (.5 + x, .3), (.5 + x * .6 + .06, .52), (.5 + x * 1.7, .8)], .03, "#fdfbe0", .008) for x in (-.2, .03, .22)]; g.line([(.06, 1.9), (.44, .86)], .13, "#8a5230", .1); g.poly([(.36, .72), (.58, .82), (.5, 1.0), (.33, .92)], "#d9a05a"); g.gear(.2, 1.62, .16, "#a8683c"); g.gear(.44, 1.72, .11, "#2f5d73"); g.chair(.76, 1.92, .42, "#e8c890"); g.gear(.76, 1.28, .07, "#ffdf80", 8)
def rotbloom_circle(g, n):
    if n == 1:
        g.rays(.5, 1.25, "#d8b6f0", "#2c2f22"); [g.ring(.5, 1.3, r, .045, c, m) for r, c, m in ((.46, "#4a4a38", 26), (.34, "#7a6a8a", 20), (.22, "#b9a98c", 14))]; [g.mushroom(.5 + math.cos(a) * .4, 1.36 + math.sin(a) * .36, .15, ("#b07be0", "#e7d6b8", "#8d5fc0")[k % 3], lean=-math.cos(a) * .3) for k, a in enumerate([math.tau * k / 11 for k in range(11)])]
        g.person(.5, 1.5, .62, "#4a4a38", arms=((-.18, -.3), (.18, -.3)), trim="#b9a98c"); g.disc(.5, .95, .19, "#b9a98c", .05); g.disc(.5, .92, .08, "#8d7d60", .06)
    elif n == 2:
        g.rays(.5, .6, "#cfa0f0", "#1f2418"); g.poly([(.1, 2), (.24, 1.2), (.34, .85), (.66, .85), (.76, 1.2), (.9, 2)], "#4a4a38"); [g.curve(lambda t, a=a: (.5 + a * t * .9, .9 + 1.1 * t), .035, "#b9a98c", .05, parts=5) for a in (-.42, -.25, -.08, .08, .25, .42)]
        g.disc(.5, .7, .14, "#d9c8b0", .17); [g.disc(.5 + q * .05, .69, .024, "#5a2a80") for q in (-1, 1)]; [g.mushroom(.5 + (k - 3) * .085, .58 - .05 * (3 - abs(k - 3)), .16 + .02 * (3 - abs(k - 3)), "#b07be0" if k % 2 else "#e7d6b8", lean=(k - 3) * .12) for k in range(7)]
    else:
        g.bands(["#2a2c40", "#3a3a58", "#4d5a50", "#38452f", "#26301f"], wav=.02); g.disc(.5, .4, .16, "#efe6cf"); g.disc(.5, .4, .12, "#fffbe8"); [g.poly([(x, y), (x + .1, y - .02), (x + .11, y + .05), (x + .01, y + .07)], "#f2ead2" if (i + int(y * 9)) % 3 else "#d8c6a0") for i in range(8) for x, y in [(.07 + i * .11, .72 + .09 * ((i * 3) % 5))]]
        [g.mushroom(.12 + .095 * i, 1.55 + .12 * (i % 3), .15, "#b07be0" if i % 2 else "#d9c8b0", lean=(.5 - (.12 + .095 * i)) * .8) for i in range(9)]; g.chair(.5, 1.93, .36, "#b9a98c")
def gilded_accord(g, n):
    if n == 1:
        g.hexes(.085, lambda x, y: mix("#fff0b0", "#c77a10", min(1, math.hypot(x - .5, y - .75) * 1.0) * .9 + g.rnd.uniform(-.08, .08))); g.person(.28, 1.9, .72, "#23222a", arms=((-.12, -.5), (.29, -.6)), trim="#ffd36b"); g.person(.72, 1.9, .72, "#efe2c0", arms=((-.29, -.6), (.12, -.5)), trim="#23222a")
        g.curve(lambda t: (.12 + .76 * t, .7 + .5 * math.sin(t * math.pi) * .4), .03, "#a01c2c", parts=9); g.ring(.5, 1.12, .1, .035, "#d8404a", 12); g.ring(.5, 1.27, .07, .028, "#d8404a", 10)
    elif n == 2:
        g.hexes(.085, lambda x, y: mix("#ffdf8a", "#2a2430", min(1, math.hypot(x - .5, y - .7) * 1.15))); g.poly([(.5, .42), (.74, .72), (.8, 1.35), (.66, 1.9), (.55, 1.55), (.5, 1.95), (.44, 1.55), (.3, 1.9), (.2, 1.35), (.26, .72)], "#4a4658"); g.poly([(.5, .5), (.62, .74), (.5, 1.0), (.38, .74)], "#17161d"); [g.disc(.5 + q * .05, .74, .024, "#ffe9a0") for q in (-1, 1)]
        g.poly([(.2, 1.1), (.5, 1.2), (.5, 1.5), (.18, 1.4)], "#f6ead0"); g.poly([(.5, 1.2), (.8, 1.1), (.82, 1.4), (.5, 1.5)], "#ffd35a"); [g.line([(.24, 1.17 + .07 * k), (.46, 1.24 + .07 * k)], .012, "#23222a") for k in range(3)]
    else:
        g.hexes(.13, lambda x, y: mix("#ffd36b", "#a35d0c", g.rnd.random() * .8)); g.hexes(.13, lambda x, y: "#fffdf2" if math.hypot(x - .45, y - .975) < .07 else None); g.chair(.45, 1.05, .16, "#23222a"); [g.person(.16 + .17 * i, 1.94, .4, ("#23222a", "#8a5a14", "#efe2c0")[i % 3], arms=((-.1, -.4), (.02, -.9))) for i in range(5)]
def cinderhorde(g, n):
    if n == 1:
        g.rays(.5, 1.35, "#ffb45a", "#2a1a1c"); g.stars(9, "#ffe9c0", .6); g.poly([(0, 2), (0, 1.35), (.25, 1.1), (.4, .92), (.6, .92), (.75, 1.1), (1, 1.35), (1, 2)], "#3a302e"); g.poly([(.4, .92), (.6, .92), (.56, 1.05), (.44, 1.05)], "#ff7a2e"); [g.curve(lambda t, a=a: (.5 + a * t + math.sin(t * 7) * .02, 1.0 + .75 * t), .035, "#ff7a2e", .015, parts=4) for a in (-.3, .02, .28)]
        [g.person(.17 + .165 * i, 1.94, .42 + .05 * (i % 2), ("#a33a22", "#6d6460", "#3a302e")[i % 3], arms=((-.11, -.5), (.07, -.8)), hair="#17110f") for i in range(5)]; g.ring(.5, .5, .2, .035, "#ffcf7a", 18); g.ring(.5, .5, .12, .03, "#ff9a4a", 12)
    elif n == 2:
        g.rays(.5, .75, "#ffd070", "#4a1410"); g.flame(.5, 1.5, 1.15); [g.flame(.5 + q * .27, 1.6, .7) for q in (-1, 1)]; g.person(.5, 1.85, .95, "#3a302e", skin="#ffcf8a", hair="#ff7a2e", arms=((-.38, -.95), (.38, -.95)), trim="#ff7a2e"); g.disc(.5, 1.065, .03, "#5a1008", .04); [g.poly([(x, 0), (x + .05, .02), (x + .015, .2 + .1 * k)], "#dff2ff") for k, x in enumerate((.12, .3, .62, .82))]
    else:
        g.rays(.5, 0, "#eaf6ff", "#5a1c14", rings=(.3, .7, 1.2, 2.4)); [g.poly([(x, y), (x + .06, y + .03), (x + .02, y + .19)], "#dff2ff" if i % 2 else "#9ad0f0") for i, (x, y) in enumerate([(.08 + .1 * i, .15 + .13 * ((i * 4) % 5)) for i in range(9)])]; [g.tower(.12 + .19 * i, 1.55, .12, .22 + .08 * (i % 2), "#6d6460", "#a33a22") for i in range(5)]; g.curve(lambda t: (t, 1.18 - .16 * math.sin(t * math.pi)), .07, "#ffb45a", parts=9); g.poly([(0, 1.55), (1, 1.55), (1, 2), (0, 2)], "#2a2220"); g.chair(.7, 1.94, .3, "#ffb45a"); g.person(.36, 1.94, .36, "#a33a22", arms=((-.1, -.4), (.2, -.62)))
def stormroot(g, n):
    if n == 1:
        g.rays(.5, .5, "#ffffff", "#4f86a8"); g.fork(.5, 2, .5, -math.pi / 2, .12, "#d8c49a", 5); [g.person(x, y, .24, c, arms=((-.1, -.5), (.05, -.92))) for x, y, c in ((.14, 1.0, "#9a3f35"), (.86, 1.02, "#c8763a"), (.27, .74, "#e8dcc0"), (.72, .72, "#9a3f35"), (.33, 1.93, "#c8763a"), (.68, 1.93, "#e8dcc0"))]; g.line([(.5, .05), (.46, .2), (.54, .28), (.49, .45)], .03, "#fff6a0", .01)
    elif n == 2:
        g.rays(.5, .9, "#e8f8ff", "#25415c"); g.curve(lambda t: (.5 + .34 * math.sin(t * 9.5) * (1 - t * .25), 1.92 - 1.5 * t), .15, "#9a3f35", .07, 24, 14); g.disc(.5, .4, .1, "#b8503f", .08); [g.disc(.5 + q * .035, .38, .018, "#fff6a0") for q in (-1, 1)]; [g.fork(.5 + q * .07, .34, .1, -math.pi / 2 + q * .7, .025, "#e8c890", 2) for q in (-1, 1)]; [g.line([(x, y), (x + .05, y + .12), (x - .02, y + .16), (x + .04, y + .34)], .024, "#fff6a0", .008) for x, y in ((.1, .3), (.84, .55), (.12, 1.2), (.86, 1.35))]
    else:
        g.rays(.5, .3, "#fff8c0", "#7a3428"); g.ring(.5, .32, .21, .045, "#c8763a", 12); g.disc(.5, .32, .16, "#ffe9a8"); [g.line([(.5, .32), (.5 + math.cos(a) * r, .32 + math.sin(a) * r)], .02, "#5a2a20") for a, r in ((-math.pi / 2, .13), (.4, .09))]; [g.person(.1 + .1 * i, 1.35, .3, ("#9a3f35", "#d8cdb4", "#c8763a")[i % 3], arms=((-.05, -.4), (.03, -.95)) if i % 2 else ((-.1, -.4), (.1, -.4))) for i in range(9)]; g.poly([(.03, 1.35), (.97, 1.35), (.9, 1.45), (.1, 1.45)], "#d8c49a"); g.chair(.5, 1.93, .36, "#d8c49a"); g.line([(.2, 1.46), (.24, 1.62), (.16, 1.7), (.22, 1.95)], .03, "#fff6a0", .01)
def veilmind(g, n):
    if n == 1:
        g.rays(.5, .8, "#b7a6ff", "#15162c"); g.disc(.5, .4, .14, "#dfe3f5"); g.disc(.56, .37, .12, "#5a5fae"); [g.curve(lambda t, y=y: (t, y + .02 * math.sin(t * 14 + y * 9)), .05, c, parts=8) for y, c in ((1.62, "#3f4a8a"), (1.72, "#2b2d5a"), (1.82, "#4a56a0"), (1.92, "#23254a"))]
        g.person(.34, 1.62, .66, "#2b2d4a", arms=((-.1, -.4), (.24, -.72)), trim="#9a7bff"); g.person(.7, 1.62, .58, "#7c86a8", arms=((-.17, -.6), (.12, -.4)), hair="#d8d8e8"); g.disc(.52, 1.13, .055, "#fff0b0"); [g.poly([(.52, y), (.52 + q * .07, y - .05), (.52 + q * .05, y + .03)], "#e8dcff") for y in (.98, .82, .68) for q in (-1, 1)]
    elif n == 2:
        g.rays(.5, .85, "#9a7bff", "#0f1022"); g.mask(.5, .85, .3, "#dfe3f0"); [g.mask(x, y, .09, c) for x, y, c in ((.17, .35, "#7c86a8"), (.83, .35, "#5a5fae"), (.15, 1.35, "#9a7bff"), (.85, 1.35, "#7c86a8"), (.5, .28, "#b8bdd8"))]; g.poly([(.2, 2), (.32, 1.42), (.5, 1.28), (.68, 1.42), (.8, 2)], "#2b2d4a"); [g.disc(.5, 1.45 + .15 * k, .025, "#e8dcff") for k in range(4)]
    else:
        g.rays(.5, 1.0, "#8b90c8", "#14152a"); table(g, .5, 1.3, .36, "#7c86a8"); [g.chair(.5 + math.cos(a) * .42, 1.36 + math.sin(a) * .3 + .12, .24, GUILD[k]) for k, a in enumerate([math.tau * (k - 2) / 10 for k in range(9)])]; g.mask(.5, .52, .22, "#e6e8f4", True); g.poly([(.4, .78), (.62, .78), (.62, .98), (.4, .98)], "#0b0b14")
def verdant_wardens(g, n):
    if n == 1:
        g.bands(["#2b4460", "#48688a", "#7f9b9a", "#7f9b62", "#5d7a45"], wav=.04, f=1); g.disc(.5, .38, .11, "#fff6d0"); g.stars(10, "#fff6d0", .5); g.curve(lambda t: (.5 - .47 * math.cos(t * math.pi), 1.5 - 1.05 * math.sin(t * math.pi)), .07, "#d9ceae", parts=14); [g.poly([(x - .035, y), (x + .035, y), (x + .05, y + .08), (x - .05, y + .08)], "#f0d27a") for x, y in ((.27, .68), (.5, .52), (.73, .68))]
        g.person(.36, 1.92, .72, "#ede8d5", arms=((-.12, -.42), (.2, -.62)), trim="#7f9b62"); g.line([(.5, 1.92), (.5, 1.2), (.55, 1.12), (.6, 1.18)], .02, "#7a5a34"); [(g.disc(x, y, .085, "#fffaf0", .06), g.disc(x + .075, y - .02, .03, "#4a3a30")) for x, y in ((.7, 1.6), (.8, 1.75), (.64, 1.82))]
    elif n == 2:
        g.rays(.5, .7, "#e8ffb8", "#2a4222"); g.poly([(.2, 1.95), (.26, 1.1), (.38, .8), (.62, .8), (.74, 1.1), (.8, 1.95), (.6, 1.95), (.5, 1.5), (.4, 1.95)], "#6b4a2a"); [g.disc(x, y, r, c) for x, y, r, c in ((.32, .5, .16, "#7f9b62"), (.68, .5, .16, "#5d7a45"), (.5, .36, .19, "#a5bf78"), (.18, .72, .11, "#5d7a45"), (.82, .72, .11, "#7f9b62"))]; [g.disc(.5 + q * .07, .95, .035, "#f4ffb0") for q in (-1, 1)]; [g.poly([(.3, y), (.7, y), (.69, y + .05), (.31, y + .05)], "#a87a48") for y in (1.15, 1.28, 1.41)]
    else:
        g.rays(.5, 1.2, "#f4ffd0", "#3c5a30"); g.curve(lambda t: (.5 - .45 * math.cos(t * math.pi), 1.2 - .95 * math.sin(t * math.pi)), .1, "#5d7a45", parts=13); g.curve(lambda t: (.5 - .36 * math.cos(t * math.pi), 1.2 - .76 * math.sin(t * math.pi)), .07, "#a5bf78", parts=11); table(g, .5, 1.42, .34, "#a87a48"); [g.chair(.5 + math.cos(a) * .4, 1.5 + math.sin(a) * .28 + .12, .2, "#d9ceae") for a in [math.tau * k / 10 for k in range(10)]]; g.line([(.5, 1.4), (.5, .9)], .05, "#6b4a2a", .03); [g.disc(.5 + q * .08, .88 + abs(q) * .05, .08, "#c9e08a", .05) for q in (-1, 0, 1)]
def quickgene_lab(g, n):
    if n == 1:
        g.rays(.5, .9, "#eafff6", "#1f6a66"); g.disc(.5, .85, .36, "#2e7f78", .5); g.disc(.5, .85, .31, "#bff0e0", .44); g.disc(.5, .95, .13, "#ff9fce", .15); g.disc(.5, .84, .09, "#ffd0e6"); [g.disc(.5 + q * .035, .83, .015, "#4a1a38") for q in (-1, 1)]; [g.person(x, 1.94, .58, c, arms=a) for x, c, a in ((.24, "#f4f2ea", ((-.1, -.4), (.2, -.85))), (.76, "#5fa89c", ((-.2, -.85), (.1, -.4))))]; g.poly([(.42, 1.38), (.58, 1.38), (.62, 1.5), (.38, 1.5)], "#e08a78")
    elif n == 2:
        g.rays(.5, .8, "#ffc4e0", "#175450"); [g.curve(lambda t, a=a: (.5 + math.sin(a) * .42 * t, 1.25 - .85 * t * math.cos(a * .6)), .1, c, .06, parts=4) for a, c in ((-1.0, "#5fa89c"), (-.4, "#e08a78"), (.2, "#8ab86a"), (.9, "#7f8fd0"))]; [g.beast(.5 + math.sin(a) * .42, 1.25 - .85 * math.cos(a * .6), .11, c, "#fff6a0") for a, c in ((-1.0, "#5fa89c"), (-.4, "#e08a78"), (.2, "#8ab86a"), (.9, "#7f8fd0"))]; g.disc(.5, 1.45, .3, "#2e7f78", .36); g.disc(.5, 1.5, .18, "#d5ede6", .24); g.chair(.5, 1.66, .24, "#ff9fce")
    else:
        g.rays(.5, 1.1, "#d5ede6", "#2e7f78"); [(g.disc(.12 + .19 * (i % 5), .28 + .34 * (i // 5), .075, "#f4f2ea", .11), g.disc(.12 + .19 * (i % 5), .28 + .34 * (i // 5), .035, GUILD[i])) for i in range(10)]; g.person(.36, 1.93, .7, "#f4f2ea", arms=((-.12, -.42), (.26, -.52)), trim="#2e7f78", hair="#8a8a94"); g.chair(.74, 1.93, .5, "#e08a78"); g.disc(.74, 1.6, .06, "#fff6e0", .08)
SEEDS = {"azure_concord": ("#3e5f9e", "#e0b34e"), "thornwild_pact": ("#8c3b24", "#4e6b35"), "skyforge": ("#a8683c", "#2f5d73"), "rotbloom_circle": ("#5b4a78", "#4a4a38"), "gilded_accord": ("#23222a", "#ffd36b"), "cinderhorde": ("#a33a22", "#3a302e"), "stormroot": ("#9a3f35", "#d8cdb4"), "veilmind": ("#2b2d4a", "#7c86a8"), "verdant_wardens": ("#7f9b62", "#ede8d5"), "quickgene_lab": ("#2e7f78", "#e08a78")}
def job(a):
    gid, n = a; g = Glass(n * 7 + len(gid)); globals()[gid](g, n); g.border(*SEEDS[gid])
    g.render(n * 31 + len(gid)).save(f"{OUT}/{gid}_{n}.jpg", quality=88, optimize=True)
if __name__ == "__main__":
    from multiprocessing import Pool
    os.makedirs(OUT, exist_ok=True)
    with Pool(4) as p: p.map(job, [(g, n) for g in (sys.argv[1:] or SEEDS) for n in (1, 2, 3)])
