#!/usr/bin/env python3
"""Draws assets/textures/sign_icons.png: 16 shop-sign symbols, white on clear, 4 x 4 (order: ICONS in scripts/world/interiors.gd)."""
import math, os
from PIL import Image, ImageDraw
S = 512; im = Image.new("RGBA", (S * 4, S * 4), (255, 255, 255, 0)); n = -1
def cell():
    global n; n += 1; t = Image.new("L", (S, S), 0); return t, ImageDraw.Draw(t)
def done(t): im.paste(Image.merge("RGBA", [Image.new("L", (S, S), 255)] * 3 + [t]), ((n % 4) * S, (n // 4) * S))
P = lambda *a: [(x * S, y * S) for x, y in a]
def poly(d, *a, f=255): d.polygon(P(*a), fill=f)
def disc(d, x, y, r, ry=None, f=255): ry = ry or r; d.ellipse([(x - r) * S, (y - ry) * S, (x + r) * S, (y + ry) * S], fill=f)
def rect(d, a, b, c, e, f=255): d.rectangle([a * S, b * S, c * S, e * S], fill=f)
def line(d, *a, w=.05, f=255):
    d.line(P(*a), fill=f, width=int(w * S), joint="curve")
    for x, y in a: disc(d, x, y, w / 2, f=f)
t, d = cell(); poly(d, (.5, .1), (.92, .48), (.08, .48)); rect(d, .18, .46, .82, .88); rect(d, .42, .58, .58, .88, 0); done(t)                      # home
t, d = cell(); poly(d, (.5, .1), (.92, .32), (.08, .32)); [rect(d, x, .38, x + .1, .76) for x in (.14, .35, .55, .76)]; rect(d, .08, .8, .92, .9); done(t)   # council
t, d = cell(); poly(d, (.5, .25), (.92, .16), (.92, .74), (.5, .84), (.08, .74), (.08, .16)); rect(d, .48, .26, .52, .84, 0); [line(d, (a, y), (b, y + s), w=.022, f=0) for y in (.34, .46, .58) for a, b, s in ((.17, .41, .04), (.59, .83, -.04))]; done(t)   # school
t, d = cell(); d.pieslice(P((.12, .2), (.88, .96)), 0, 180, fill=255); rect(d, .06, .5, .94, .6); [line(d, *[(x + .035 * math.sin(k / 3), .42 - k * .016) for k in range(18)], w=.03) for x in (.34, .5, .66)]; done(t)   # cook
t, d = cell(); rect(d, .08, .3, .15, .85); rect(d, .08, .6, .92, .74); rect(d, .85, .52, .92, .85); disc(d, .27, .51, .085); d.pieslice(P((.34, .42), (1.1, .8)), 180, 270, fill=255); rect(d, .4, .5, .85, .6); d.pieslice(P((.6, .06), (.86, .32)), 40, 260, fill=255); done(t)   # inn
t, d = cell(); poly(d, (.5, .05), (.58, .16), (.56, .62), (.44, .62), (.42, .16)); rect(d, .28, .62, .72, .69); rect(d, .46, .69, .54, .86); disc(d, .5, .89, .06); done(t)   # smith
t, d = cell(); rect(d, .42, .1, .58, .4); rect(d, .37, .08, .63, .15); disc(d, .5, .64, .27); disc(d, .42, .62, .05, f=0); disc(d, .58, .7, .035, f=0); disc(d, .53, .54, .025, f=0); done(t)   # magic
t, d = cell()
for a, x in ((-.35, .33), (0, .5), (.35, .67)):
    q = [(x + (u * math.cos(a) - v * math.sin(a)), .52 + (u * math.sin(a) + v * math.cos(a))) for u, v in ((-.15, -.3), (.15, -.3), (.15, .3), (-.15, .3))]; poly(d, *q); d.line(P(*q, q[0]), fill=0, width=9)
poly(d, (.5, .38), (.58, .52), (.5, .66), (.42, .52), f=0); done(t)   # cards
t, d = cell(); poly(d, (.5, .06), (.86, .18), (.84, .55), (.5, .94), (.16, .55), (.14, .18)); poly(d, (.5, .15), (.5, .84), (.24, .52), (.22, .24), f=0); done(t)   # armor
t, d = cell(); poly(d, (.34, .14), (.44, .2), (.56, .2), (.66, .14), (.95, .36), (.83, .52), (.72, .44), (.72, .88), (.28, .88), (.28, .44), (.17, .52), (.05, .36)); done(t)   # tailor
t, d = cell(); poly(d, (.08, .62), (.92, .62), (.76, .86), (.24, .86)); poly(d, (.48, .1), (.48, .56), (.14, .56)); poly(d, (.54, .18), (.82, .56), (.54, .56)); done(t)   # dock
t, d = cell(); d.arc(P((.16, .1), (.84, .86)), 125, 55, fill=255, width=int(.17 * S)); [disc(d, .5 + .255 * math.cos(a), .48 + .295 * math.sin(a), .028, f=0) for a in (2.6, 3.3, 4.0, 5.4, 6.1, 6.8)]; rect(d, .14, .8, .34, .88); rect(d, .66, .8, .86, .88); done(t)   # stable
t, d = cell(); poly(d, (.12, .5), (.88, .5), (.78, .88), (.22, .88)); rect(d, .06, .46, .94, .54); [disc(d, x, y, r) for x, y, r in ((.3, .36, .09), (.48, .3, .12), (.68, .36, .09), (.6, .16, .055))]; done(t)   # laundry
t, d = cell(); disc(d, .34, .36, .23); disc(d, .66, .36, .23); poly(d, (.135, .46), (.865, .46), (.5, .92)); rect(d, .44, .3, .56, .66, 0); rect(d, .32, .42, .68, .54, 0); done(t)   # infirmary
t, d = cell(); poly(d, (.04, .5), (.26, .28), (.5, .2), (.74, .28), (.96, .5), (.74, .72), (.5, .8), (.26, .72)); disc(d, .5, .5, .21, f=0); disc(d, .5, .5, .11); done(t)   # lookout
t, d = cell(); rect(d, .22, .14, .78, .82); disc(d, .22, .2, .075); disc(d, .78, .82, .075); [line(d, (.32, y), (.68, y), w=.03, f=0) for y in (.3, .42, .54, .66)]; done(t)   # archive
im.resize((1024, 1024), Image.LANCZOS).save(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures", "sign_icons.png"))
