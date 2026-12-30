#!/usr/bin/env python3
"""Builds data/equipment.json: the full weapon / armor / tool / ammo / guild-gear
roster plus art-only entries for items that already exist (tools, saddles).

Every entry carries game stats (tier, slot, damage or armor, weight, recipe
cost, unlock level) and an `art` block with the prompt the AI art pipeline
uses. The design tables below are the single source of truth: edit them and
rerun, then rerun make_chunks.py.

    python3 tools/art_pipeline/build_roster.py

Names and designs are original (see CLAUDE.md).
"""
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

STYLE = ("painterly fantasy game prop, hand-painted texture, {desc}, single object, "
         "centered, whole object in frame with margin, three-quarter view, soft even studio light, "
         "plain light grey background, no text, no hands, no character")

# ------------------------------------------------------------------ tiers
TIERS = [
    {"id": "primitive", "name": "Primitive", "level": 1, "mult": 1.0, "armor": 10, "boss": 0,
     "look": "rough-hewn wood, knapped flint and twine wraps",
     "cost": {"wood": 4, "flint": 3, "fiber": 6}},
    {"id": "hunter", "name": "Hunter", "level": 8, "mult": 1.5, "armor": 20, "boss": 0,
     "look": "carved bone, cured hide straps, chitin plates and thorn barbs",
     "cost": {"hide": 6, "chitin": 4, "thorn": 4, "fiber": 4}},
    {"id": "iron", "name": "Iron", "level": 15, "mult": 2.2, "armor": 35, "boss": 0, "station": "forge",
     "look": "forged dark iron with rivets and a worn leather grip",
     "cost": {"metal_ingot": 6, "hide": 3, "wood": 2}},
    {"id": "elemental", "name": "Elemental", "level": 22, "mult": 3.0, "armor": 55, "boss": 0, "station": "forge",
     "look": "dark iron inlaid with glowing orange ember scales and cracked blue storm crystals",
     "cost": {"metal_ingot": 8, "ember_scale": 4, "storm_crystal": 2}},
    {"id": "aethersteel", "name": "Aethersteel", "level": 30, "mult": 4.0, "armor": 80, "boss": 1, "station": "forge",
     "look": "pale luminous blue aethersteel with glowing rune channels and small floating shards",
     "cost": {"aethersteel": 8, "aether_shard": 6, "hide": 2}},
]

# ------------------------------------------------------------------ weapons
# base damage at tier 1, weight, cost multiplier, held pose used by the game
WEAPONS = [
    {"id": "dagger",   "name": "Dagger",    "dmg": 14, "weight": 1.0, "cost": 0.5, "held": "blade",
     "desc": "short dagger"},
    {"id": "sword",    "name": "Sword",     "dmg": 22, "weight": 2.5, "cost": 1.0, "held": "blade",
     "desc": "one-handed straight sword"},
    {"id": "axe",      "name": "War Axe",   "dmg": 24, "weight": 3.0, "cost": 1.0, "held": "hatchet",
     "desc": "one-handed bearded war axe"},
    {"id": "mace",     "name": "Mace",      "dmg": 26, "weight": 3.5, "cost": 1.1, "held": "club",
     "desc": "flanged mace"},
    {"id": "hammer",   "name": "Warhammer", "dmg": 32, "weight": 6.0, "cost": 1.6, "held": "club",
     "desc": "heavy two-handed warhammer"},
    {"id": "spear",    "name": "Spear",     "dmg": 24, "weight": 2.5, "cost": 0.9, "held": "spear",
     "desc": "long hunting spear"},
    {"id": "bow",      "name": "Bow",       "dmg": 20, "weight": 1.5, "cost": 0.9, "held": "bow", "ranged": True,
     "desc": "recurve bow, unstrung arrow not included"},
    {"id": "crossbow", "name": "Crossbow",  "dmg": 26, "weight": 3.5, "cost": 1.3, "held": "crossbow", "ranged": True,
     "desc": "heavy crossbow"},
    {"id": "staff",    "name": "Rift Staff", "dmg": 16, "weight": 2.0, "cost": 1.0, "held": "staff", "spell": 0.10,
     "desc": "spellcaster staff topped with a focus crystal"},
    {"id": "shield",   "name": "Shield",    "dmg": 6,  "weight": 4.0, "cost": 1.2, "held": "shield", "block": 0.25,
     "desc": "round shield, front face visible"},
]

TOOLS = [
    {"id": "pick",    "name": "Pick",    "dmg": 10, "weight": 2.0, "cost": 0.8, "held": "pick", "gather": "stone",
     "desc": "mining pickaxe"},
    {"id": "hatchet", "name": "Hatchet", "dmg": 10, "weight": 2.0, "cost": 0.8, "held": "hatchet", "gather": "wood",
     "desc": "wood-cutting hatchet"},
]

AMMO = [
    {"id": "arrows", "name": "Arrows", "dmg": 1.0, "weight": 0.05, "desc": "bundle of five arrows tied with cord"},
    {"id": "bolts",  "name": "Bolts",  "dmg": 1.2, "weight": 0.08, "desc": "bundle of five crossbow bolts tied with cord"},
]

# ------------------------------------------------------------------ armor
ARMOR = [
    {"id": "helm",   "name": "Helm",       "share": 0.15, "weight": 2.0, "cost": 0.6, "desc": "helmet, displayed alone, no head inside"},
    {"id": "chest",  "name": "Cuirass",    "share": 0.35, "weight": 6.0, "cost": 1.4, "desc": "chest armor, displayed alone on no body"},
    {"id": "gloves", "name": "Gauntlets",  "share": 0.10, "weight": 1.0, "cost": 0.4, "desc": "pair of gauntlets, displayed alone, no hands inside"},
    {"id": "legs",   "name": "Greaves",    "share": 0.25, "weight": 4.0, "cost": 1.0, "desc": "leg armor, displayed alone, no legs inside"},
    {"id": "boots",  "name": "Boots",      "share": 0.15, "weight": 2.0, "cost": 0.6, "desc": "pair of armored boots, displayed alone"},
]
SLOT_ADJ = {"helm": "Helm", "chest": "Cuirass", "gloves": "Gauntlets", "legs": "Greaves", "boots": "Boots"}

# ------------------------------------------------------------------ guild gear (original designs)
# tier: which material tier the set sits at; set_bonus is data for the equip system.
GUILDS = {
    "azure_concord": {"short": "Concord", "tier": 3,
        "look": "polished white plate with azure enamel, silver trim and small feathered wing crests",
        "weapon": ("Warden Halberd", "halberd with a crescent blade", "spear", 30, 5.0),
        "offhand": ("Bulwark of Verdicts", "tall tower shield with a winged scales emblem", "shield"),
        "set_bonus": {"stat": "boss_damage_taken", "value": -0.10, "text": "-10% damage from guardians"}},
    "thornwild_pact": {"short": "Thornwild", "tier": 3,
        "look": "living dark wood, curling thorns, beast-tooth studs and moss",
        "weapon": ("Thornmaw Greataxe", "two-handed greataxe with a jagged tooth-lined head", "hatchet", 34, 6.0),
        "offhand": ("Pack Totem", "carved bone totem wrapped in thorny vines", "staff"),
        "set_bonus": {"stat": "tame_damage", "value": 0.10, "text": "+10% damage dealt by your tames"}},
    "skyforge": {"short": "Skyforge", "tier": 3,
        "look": "riveted brass and copper plates with exposed gears and small steam vents",
        "weapon": ("Piston Maul", "two-handed maul with a brass piston head", "club", 36, 7.0),
        "offhand": ("Cogwheel Aegis", "round shield shaped like a large brass cogwheel", "shield"),
        "set_bonus": {"stat": "craft_speed", "value": 0.20, "text": "+20% crafting speed at stations"}},
    "rotbloom_circle": {"short": "Rotbloom", "tier": 3,
        "look": "dark chitin, pale bone, fungal caps and glowing green spore sacs",
        "weapon": ("Blight Scythe", "long war scythe with a curved bone blade and fungus growths", "spear", 32, 4.5),
        "offhand": ("Spore Lantern", "hanging lantern of bone and chitin holding glowing green spores", "staff"),
        "set_bonus": {"stat": "poison_resist", "value": 0.30, "text": "+30% resistance to hazard pools"}},
    "gilded_accord": {"short": "Tally", "tier": 4,
        "look": "black lacquered steel with gold filigree, coin inlays and ledger-line engravings",
        "weapon": ("Tallyman's Rapier", "slender rapier with an ornate gold basket hilt", "blade", 30, 2.0),
        "offhand": ("Ledger of Debts", "heavy closed tome bound in gold-cornered black leather with a lock", "staff"),
        "set_bonus": {"stat": "loot_bonus", "value": 0.15, "text": "+15% loot from guardian caches"}},
    "cinderhorde": {"short": "Cinder", "tier": 4,
        "look": "jagged black obsidian plates with molten orange cracks and ember spikes",
        "weapon": ("Cinder Cleaver", "huge jagged obsidian cleaver with glowing molten edge", "blade", 40, 6.5),
        "offhand": ("Ember Buckler", "small spiked buckler of obsidian with a molten core", "shield"),
        "set_bonus": {"stat": "fire_damage", "value": 0.15, "text": "+15% damage, burning foes"}},
    "stormroot": {"short": "Stormroot", "tier": 4,
        "look": "braided living vines around pale blue storm crystals crackling with small lightning arcs",
        "weapon": ("Thunder Javelin", "javelin with a storm-crystal tip and vine-wrapped shaft", "spear", 34, 2.5),
        "offhand": ("Storm Orb", "floating orb of storm crystal held in a cage of roots", "staff"),
        "set_bonus": {"stat": "move_speed", "value": 0.10, "text": "+10% movement speed"}},
    "veilmind": {"short": "Veil", "tier": 4,
        "look": "smoky violet glass, draped dark silk veils and small silver eye motifs",
        "weapon": ("Whisper Glaive", "elegant glaive with a violet glass blade", "spear", 32, 3.0),
        "offhand": ("Seer's Eye", "violet glass orb with a silver eye-shaped frame", "staff"),
        "set_bonus": {"stat": "ability_cooldown", "value": -0.15, "text": "-15% ability cooldowns"}},
    "verdant_wardens": {"short": "Warden", "tier": 3,
        "look": "leaf-shaped green steel plates, flowering vines and drops of golden sap",
        "weapon": ("Living Longbow", "tall longbow grown from a single bough with blossoms", "bow", 30, 2.0),
        "offhand": ("Seedheart Talisman", "large seed-shaped talisman of wood and gold leaf", "staff"),
        "set_bonus": {"stat": "health_regen", "value": 0.25, "text": "+25% health regeneration"}},
    "quickgene_lab": {"short": "Quickgene", "tier": 5,
        "look": "white ceramic and teal glass plates with glowing bio-luminescent tubes and grafted chitin",
        "weapon": ("Graft-Blade Claw", "forearm-mounted triple claw blade with teal fluid tubes", "blade", 38, 3.0),
        "offhand": ("Serum Censer", "glass censer full of glowing teal serum on a chain", "staff"),
        "set_bonus": {"stat": "breed_mutation", "value": 0.05, "text": "+5% mutation chance when breeding"}},
}

# Existing items that keep their ids (art only, or mapped onto a roster slot).
EXISTING_MAP = {           # roster slot -> existing item id
    ("primitive", "pick"): "stone_pick",
    ("primitive", "hatchet"): "stone_hatchet",
    ("hunter", "spear"): "spear",
    ("aethersteel", "sword"): "aether_blade",
}
EXISTING_EXTRA = {
    "wooden_club": "heavy wooden club studded with flint shards",
    "tranq_bolt": "compact crossbow with a padded drugged bolt loaded, purple narcotic wrap",
}


def scale_cost(base, mult):
    return {k: max(1, round(v * mult)) for k, v in base.items()}


def art(kind, desc):
    return {"kind": kind, "prompt": STYLE.format(desc=desc)}


def build():
    items = json.load(open(os.path.join(ROOT, "data", "items.json")))["items"]
    species = json.load(open(os.path.join(ROOT, "data", "creatures.json")))["species"]
    guild_names = {g["id"]: g["name"] for g in json.load(open(os.path.join(ROOT, "data", "guilds.json")))["guilds"]}
    out = {}

    def add(iid, entry):
        assert iid not in out, iid
        out[iid] = entry

    for ti, t in enumerate(TIERS):
        for w in WEAPONS + TOOLS:
            iid = EXISTING_MAP.get((t["id"], w["id"]), "%s_%s" % (t["id"], w["id"]))
            e = {"name": "%s %s" % (t["name"], w["name"]), "type": "tool" if w in TOOLS else "weapon",
                 "slot": "hand", "held": w["held"], "tier": t["id"],
                 "damage": round(w["dmg"] * t["mult"]), "weight": w["weight"],
                 "level": t["level"] + (2 if w["cost"] > 1.2 else 0), "bosses": t["boss"],
                 "cost": scale_cost(t["cost"], w["cost"]),
                 "art": art("tool" if w in TOOLS else "weapon", "%s made of %s" % (w["desc"], t["look"]))}
            for k in ("ranged", "spell", "block", "gather"):
                if k in w:
                    e[k] = w[k]
            if "station" in t:
                e["station"] = t["station"]
            if iid in items:
                e["name"] = items[iid]["name"]
                e["existing"] = True
            add(iid, e)
        if ti >= 1:   # ammo from hunter tier up
            for a in AMMO:
                add("%s_%s" % (t["id"], a["id"]), {
                    "name": "%s %s" % (t["name"], a["name"]), "type": "ammo", "tier": t["id"],
                    "damage_mult": round(a["dmg"] * (1 + 0.15 * ti), 2), "weight": a["weight"], "stack": 50,
                    "level": t["level"], "bosses": t["boss"], "cost": scale_cost(t["cost"], 0.3), "count": 10,
                    "art": art("ammo", "%s with heads of %s" % (a["desc"], t["look"]))})
        for a in ARMOR:
            add("%s_%s" % (t["id"], a["id"]), {
                "name": "%s %s" % (t["name"], a["name"]), "type": "armor", "slot": a["id"], "tier": t["id"],
                "armor": round(t["armor"] * a["share"], 1), "weight": round(a["weight"] * (0.6 + 0.2 * ti), 1),
                "level": t["level"], "bosses": t["boss"], "cost": scale_cost(t["cost"], a["cost"]),
                **({"station": t["station"]} if "station" in t else {}),
                "art": art("armor", "%s made of %s" % (a["desc"], t["look"]))})

    for gid, g in GUILDS.items():
        t = TIERS[g["tier"] - 1]
        set_id = "%s_set" % gid
        for a in ARMOR:
            add("%s_%s" % (gid, a["id"]), {
                "name": "%s %s" % (g["short"], SLOT_ADJ[a["id"]]), "type": "armor", "slot": a["id"],
                "tier": t["id"], "guild": gid, "set": set_id,
                "armor": round(t["armor"] * a["share"] * 1.1, 1), "weight": round(a["weight"] * 0.9, 1),
                "level": t["level"] + 2, "bosses": t["boss"], "rep": 500, "station": "forge",
                "cost": scale_cost(t["cost"], a["cost"] * 1.2),
                "art": art("armor", "%s, %s guild armor of %s" % (a["desc"], guild_names[gid], g["look"]))})
        wname, wdesc, held, dmg, wt = g["weapon"]
        add("%s_weapon" % gid, {
            "name": wname, "type": "weapon", "slot": "hand", "held": held, "tier": t["id"], "guild": gid,
            "damage": dmg, "weight": wt, "level": t["level"] + 3, "bosses": max(1, t["boss"]), "rep": 1000,
            "station": "forge", "cost": scale_cost(t["cost"], 1.8),
            **({"ranged": True} if held == "bow" else {}),
            "art": art("weapon", "%s, made of %s" % (wdesc, g["look"]))})
        oname, odesc, oheld = g["offhand"]
        off = {"name": oname, "type": "offhand", "slot": "offhand", "held": oheld, "tier": t["id"], "guild": gid,
               "weight": 3.0, "level": t["level"] + 3, "bosses": max(1, t["boss"]), "rep": 1000,
               "station": "forge", "cost": scale_cost(t["cost"], 1.4),
               "art": art("offhand", "%s, made of %s" % (odesc, g["look"]))}
        off["block" if oheld == "shield" else "spell"] = 0.3 if oheld == "shield" else 0.15
        add("%s_offhand" % gid, off)
        out["_sets"] = out.get("_sets", {})
        out["_sets"][set_id] = {"guild": gid, "pieces": 5, "bonus": g["set_bonus"]}

    sets = out.pop("_sets")
    # Art-only entries for existing items not mapped above.
    for iid, desc in EXISTING_EXTRA.items():
        it = items[iid]
        add(iid, {"name": it["name"], "type": it["type"], "existing": True,
                  "art": art("weapon", desc + ", painterly primitive style")})
    for iid, it in items.items():
        if it.get("type") == "saddle":
            sp = species.get(it.get("species", ""), {})
            beast = sp.get("name", it.get("species", "beast").replace("_", " "))
            add(iid, {"name": it["name"], "type": "saddle", "existing": True, "species": it.get("species"),
                      "art": art("saddle", "riding saddle for a %s, leather, straps, buckles and a padded seat, "
                                 "displayed alone with no animal" % beast)})
    return out, sets


def main():
    roster, sets = build()
    path = os.path.join(ROOT, "data", "equipment.json")
    doc = {
        "_doc": "Equipment roster (generated by tools/art_pipeline/build_roster.py - edit the tables there). "
                "type: weapon/tool/ammo/armor/offhand/saddle. 'existing' entries already live in items.json and "
                "only need art. 'cost' is the recipe, 'station'/'level'/'bosses'/'rep' gate it. 'art.prompt' feeds "
                "the Kaggle art pipeline (tools/art_pipeline).",
        "sets": sets,
        "items": roster,
    }
    with open(path, "w") as f:
        json.dump(doc, f, indent=1)
        f.write("\n")
    kinds = {}
    for e in roster.values():
        kinds[e["type"]] = kinds.get(e["type"], 0) + 1
    print("wrote %s: %d items %s" % (os.path.relpath(path, ROOT), len(roster), kinds))
    return 0


if __name__ == "__main__":
    sys.exit(main())
