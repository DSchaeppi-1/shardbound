#!/usr/bin/env python3
"""M24 bandit balance report. For each camp size at a few distances: the
bandits' level (Creature.roll_level), a matched player (best weapon and armour
their level allows, no tames), the time to beat the crew and the damage the
player takes, as a share of their health. Assumptions (rough, on purpose):
the player lands 60 % of swings (0.55 s each), bandits land 45 % (dodges,
whiffs, telegraphs), at most 3 melee bandits fight at once (archers always),
damage taken falls as the crew thins (x0.55). Run: python3 tools/bandit_balance.py
Targets: small camp ~0.3-0.6 of your health, medium ~0.8-1.3 (eat / a tame),
large ~1.5-2.5 (tames, spells), keep garrison + King ~3-5 (a pack)."""
import json, math, sys

B = json.load(open("data/bandits.json"))
I = json.load(open("data/items.json"))["items"]
R = json.load(open("data/recipes.json"))["recipes"]
WR = 5600.0
GAP = 1.25

def weapon(lvl):
    best = 12
    for r in R:
        it = I.get(r["out"], {})
        if it.get("damage") and it.get("type") != "ranged" and r.get("level", 1) <= lvl and r["out"] not in ("tranq_bolt",):
            best = max(best, it["damage"])
    return best

def armour(lvl):
    tiers = [(1, 10), (3, 22), (12, 40), (20, 65), (30, 95)]
    return max(a for l, a in tiers if l <= lvl)

def top(r, road=False):
    t = 4 + 42 * (r / WR) ** 1.25
    return t * (0.75 if road else 1.0)

def stats(rid, lvl):
    ro = B["roles"][rid]
    sc = B.get("scaling", {})
    hp = ro["hp"] * (1 + float(ro.get("scale_hp", sc.get("hp", 0.05))) * (lvl - 1))
    dmg = ro["damage"] * (1 + float(sc.get("damage", 0.05)) * (lvl - 1))
    return hp, dmg, ro

def moves_dps(ro, dmg, size):
    w = min(max(0.3 + size * 0.08, 0.3), 0.75)
    if "ranged" in ro:
        rg = ro["ranged"]
        return dmg * rg["dmg"] / max(rg["cd"], rg["windup"] + 0.3)
    mv = [B["moves"].get(m) or json.load(open("data/creature_combat.json"))["moves"][m] for m in ro["moves"]]
    avg_dmg = sum(m["dmg"] * (1 + 0.1 * m.get("bleed", 0)) for m in mv) / len(mv)
    avg_wind = sum(m["windup"] for m in mv) / len(mv) * w
    return dmg * avg_dmg / (avg_wind + GAP)

def fight(size, r, hit=0.6, land=0.45):
    lvl = max(1, round(top(r) * 0.65))
    c = B["keep"] if size == "keep" else B["camps"][size]
    crew = list(c["crew"]) + (["bandit_king"] if size == "keep" else [])
    P = lvl
    php = 100 + 10 * P
    pdps = weapon(P) * (1 + 0.02 * P) / 0.55 * hit
    arm = 100 / (100 + armour(P))
    tot_hp = 0.0
    melee, ranged = [], []
    for rid in crew:
        hp, dmg, ro = stats(rid, lvl + (8 if rid == "bandit_king" else 0))
        tot_hp += hp
        d = moves_dps(ro, dmg, ro.get("size", 1.0)) * land * arm
        d = min(d, 0.55 * php / 2.0)          # the walker hit cap, spread over a swing cycle
        (ranged if "ranged" in ro else melee).append(d)
    melee.sort(reverse=True)
    in_dps = sum(melee[:3]) + sum(ranged)
    ttk = tot_hp / pdps
    taken = in_dps * ttk * 0.55
    return lvl, P, weapon(P), armour(P), len(crew), tot_hp, ttk, taken / php

if __name__ == "__main__":
    print("%-7s %5s %4s %4s %4s %4s %5s %8s %7s %7s" % ("size", "r", "bl", "pl", "wpn", "arm", "crew", "crew hp", "ttk s", "x hp"))
    for size in ["small", "medium", "large", "keep"]:
        mr = 0 if size == "keep" else B["camps"][size].get("min_r", 0)
        rs = [4300] if size == "keep" else [r for r in [900, 2000, 3000, 4000, 5000] if r >= mr]
        for r in rs:
            l, P, w, a, n, h, t, x = fight(size, r)
            print("%-7s %5d %4d %4d %4d %4d %5d %8.0f %7.0f %7.2f" % (size, r, l, P, w, a, n, h, t, x))
