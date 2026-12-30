#!/usr/bin/env python3
"""M23 balance report: each species' moveset damage output relative to the
old single-bite attack (1.0 = same damage per second), simulated with the AI's
move-picking rule (heavy moves 45 % when ready), the creature's wind-up, the
strike gap (Creature.ATTACK_GAP) and damage-over-time (Creature.DOT_FRAC).
Also lists the hardest-hitting wild combat abilities before the walker caps.
Run from the repo root: python3 tools/creature_balance.py"""
import json, random, statistics

GAP, DOT = 1.25, {"bleed": 0.1, "poison": 0.1, "burn": 0.1}
sp = json.load(open("data/creatures.json"))["species"]
C = json.load(open("data/creature_combat.json"))
M, A = C["moves"], C["abilities"]


def ratio(s, T=600.0):
    random.seed(1)
    bw = min(max(0.3 + s["size"] * 0.08, 0.3), 0.75)
    t, cd, dmg = 0.0, {}, 0.0
    while t < T:
        avail = [m for m in s["moves"] if cd.get(m, 0) <= t]
        heavy = [m for m in avail if M[m]["cd"] >= 3]
        basic = [m for m in avail if M[m]["cd"] < 3]
        if heavy and (not basic or random.random() < 0.45):
            m = random.choice(heavy)
        elif basic:
            m = basic[0]
        else:
            t = min(cd.values())
            continue
        mv = M[m]
        t += bw * mv.get("windup", 1)
        cd[m] = t + mv["cd"]
        dmg += mv["dmg"] * (1 + sum(f * mv[k] for k, f in DOT.items() if k in mv))
        t += GAP
    return dmg / (T / (bw + 1.4))


r = {k: ratio(s) for k, s in sp.items()}
order = sorted(r, key=r.get)
print("moveset dps vs old bite: median %.2f" % statistics.median(r.values()))
for k in order[:5] + order[-8:]:
    print("  %-20s %.2f  %s" % (k, r[k], sp[k]["moves"]))
print("wild combat abilities (level 1, before the 0.5x / 40%-of-health walker cap):")
rows = []
for k, s in sp.items():
    a = A[s["ability"]]
    if a.get("combat") and "dmg" in a:
        rows.append((a["dmg"] * s["damage"] * (1 + sum(0.1 * a[e] for e in ("burn", "poison") if e in a)), k, s["ability"]))
for v, k, ab in sorted(rows, reverse=True)[:8]:
    print("  %-20s %-14s %.0f" % (k, ab, v))
