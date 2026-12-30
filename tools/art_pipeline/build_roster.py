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

# ------------------------------------------------------------------ art direction
# Prompt order matters: FLUX's CLIP encoder only reads the first ~77 tokens and
# schnell ignores negative prompts, so subject + craftsmanship come first and
# plainness is described in positive words.
#   prompt = <STYLE_HEAD>: <subject>, <craftsmanship>, made of <materials>, <STYLE_TAIL>
# Style goes FIRST: FLUX's CLIP encoder (which drives style most) reads only the
# first ~77 tokens, so a style ending is invisible to it. No photo words
# ("studio light", "three-quarter view") - they pull FLUX towards realism.
STYLE_HEAD = "cartoon RPG game item art, stylized chunky toy-like 3D render"
STYLE_TAIL = ("bold simple shapes, thick exaggerated proportions, smooth rounded surfaces, simple hand-painted "
              "colours, clean cel-shaded look, low detail, isolated single object floating in empty space, "
              "centered, whole object in frame, plain light grey background")

# Craftsmanship ladder, one rung per tier. detail scales the mesh triangle budget,
# tex is the baked texture size: plain items get simple meshes, masterworks the most.
CRAFT = {
    "primitive": {"detail": 0.5, "tex": 512, "text":
        "crude and purely functional, the simplest possible form, made by an unskilled hand from raw "
        "natural materials, no decoration at all, rough uneven surfaces, muted natural colours"},
    "hunter": {"detail": 0.7, "tex": 768, "text":
        "simple practical hunter's craft, sturdy and functional, almost no decoration, only a few "
        "lashings and carved notches, earthy colours"},
    "iron": {"detail": 0.9, "tex": 1024, "text":
        "solid honest blacksmith work, clean functional forging, modest details such as rivets and a plain "
        "fuller, no gems, no engraving, utilitarian"},
    "elemental": {"detail": 1.2, "tex": 1024, "text":
        "fine master-smith craftsmanship, elegant balanced proportions, tasteful engraved patterns, "
        "softly glowing elemental inlays, rich colours"},
    "aethersteel": {"detail": 1.6, "tex": 1024, "text":
        "transcendent masterpiece, divinely inspired work that only the greatest artisans could achieve, "
        "flawless graceful proportions, intricate filigree and luminous rune engravings, radiant soft glow, "
        "awe-inspiring, sacred and ceremonial"},
}
# Guild gear is commissioned work: prouder than common gear of the same tier.
GUILD_CRAFT = {
    "iron": "skilled guild armorer's work, clean and proud, bearing the guild's emblems, restrained ornament",
    "elemental": CRAFT["elemental"]["text"] + ", bearing the guild's emblems",
    "aethersteel": CRAFT["aethersteel"]["text"] + ", bearing the guild's emblems",
}
BASE_FACES = {"weapon": 6000, "tool": 5000, "ammo": 4000, "offhand": 7000, "armor": 8000, "saddle": 8000}
# Which kinds get a TripoSR mesh. Armor and saddles are worn: the game builds them
# fitted to the character / creature rig (scripts/items/armory.gd), and TripoSR
# turns hollow shapes into blobs, so they get concept art + icons only.
# Every kind gets a transparent icon. Flip to True to mesh them anyway.
MESH_KINDS = {"weapon": True, "tool": True, "ammo": True, "offhand": True, "armor": False, "saddle": False}

# The bare-minimum archetype of each thing, used for Primitive so low tiers read
# as "a proper shaped object", not fantasy props. FORMS gives other tiers a
# different shape where the plain one would be wrong.
PLAIN = {
    "dagger": "a sharpened flint flake lashed to a short stick handle with twine",
    "sword": "a long sharp rock blade tied to a wooden stick handle with twine",
    "axe": "a rough stone axe head tied into a split wooden handle with twine",
    "mace": "a round river stone bound to the end of a stout stick with twine",
    "hammer": "a heavy block of stone lashed across the end of a long thick branch",
    "spear": "a long straight stick with a sharpened fire-hardened point",
    "bow": "a simple bent stave of wood with a plain cord string, no arrow",
    "crossbow": "a crude crossbow: a wooden stock with a short bent stick bow tied across it",
    "staff": "a plain gnarled walking stick with a small dull crystal tied to the top",
    "shield": "a few rough planks lashed together into a round shield, tilted at an angle so its thickness shows",
    "pick": "a pointed stone tied crosswise to a short wooden handle",
    "hatchet": "a chipped flint blade wedged into a short wooden handle and bound with twine",
    "arrows": "bundle of five straight sticks with sharpened stone tips and a few feathers, tied with cord",
    "helm": "an empty simple cap of woven bark and hide, floating",
    "chest": "an empty plain vest of woven reeds and bark strips, floating",
    "gloves": "a pair of empty plain hand wrappings of hide and twine, floating",
    "legs": "a pair of empty plain leg wraps of bark and hide tied with twine, floating",
    "boots": "a pair of empty simple hide foot wraps tied with twine, floating",
}
FORMS = {("hunter", "sword"): "a long sword-shaped blade of sharpened bone with a hide-wrapped grip"}

# ------------------------------------------------------------------ tiers
TIERS = [
    {"id": "primitive", "name": "Primitive", "level": 1, "mult": 1.0, "armor": 14, "boss": 0,
     "look": "rough-hewn wood, knapped flint and twine wraps",
     "cost": {"wood": 4, "flint": 3, "fiber": 6}},
    {"id": "hunter", "name": "Hunter", "level": 8, "mult": 1.5, "armor": 31, "boss": 0,
     "look": "carved bone, cured hide straps, chitin plates and thorn barbs",
     "cost": {"hide": 6, "chitin": 4, "thorn": 4, "fiber": 4}},
    {"id": "iron", "name": "Iron", "level": 15, "mult": 2.0, "armor": 50, "boss": 0, "station": "forge",
     "look": "forged dark iron with rivets and a worn leather grip",
     "cost": {"metal_ingot": 6, "hide": 3, "wood": 2}},
    {"id": "elemental", "name": "Elemental", "level": 22, "mult": 2.7, "armor": 78, "boss": 0, "station": "forge",
     "look": "dark iron inlaid with glowing orange ember scales and cracked blue storm crystals",
     "cost": {"metal_ingot": 8, "ember_scale": 4, "storm_crystal": 2}},
    {"id": "aethersteel", "name": "Aethersteel", "level": 30, "mult": 3.6, "armor": 95, "boss": 1, "station": "forge",
     "look": "pale luminous blue aethersteel with glowing rune channels and small floating shards",
     "cost": {"aethersteel": 8, "aether_shard": 6, "hide": 2}},
]

# ------------------------------------------------------------------ weapons
# base damage at tier 1, weight, cost multiplier, held pose used by the game
WEAPONS = [
    {"id": "dagger",   "name": "Dagger",    "dmg": 14, "speed": 1.55, "weight": 1.0, "cost": 0.5, "held": "blade",
     "desc": "short dagger"},
    {"id": "sword",    "name": "Sword",     "dmg": 22, "speed": 1.12, "weight": 2.5, "cost": 1.0, "held": "blade",
     "desc": "one-handed straight sword"},
    {"id": "axe",      "name": "War Axe",   "dmg": 27, "speed": 0.92, "weight": 3.0, "cost": 1.0, "held": "hatchet",
     "desc": "one-handed bearded war axe"},
    {"id": "mace",     "name": "Mace",      "dmg": 24, "speed": 0.95, "torpor": 0.7, "weight": 3.5, "cost": 1.1, "held": "club",
     "desc": "flanged mace"},
    {"id": "hammer",   "name": "Warhammer", "dmg": 35, "speed": 0.7, "torpor": 1.3, "weight": 6.0, "cost": 1.6, "held": "club",
     "desc": "heavy two-handed warhammer"},
    {"id": "spear",    "name": "Spear",     "dmg": 24, "speed": 1.05, "weight": 2.5, "cost": 0.9, "held": "spear",
     "desc": "long hunting spear"},
    {"id": "bow",      "name": "Bow",       "dmg": 20, "speed": 0.95, "weight": 1.5, "cost": 0.9, "held": "bow", "ranged": True,
     "desc": "recurve bow, unstrung arrow not included"},
    {"id": "crossbow", "name": "Crossbow",  "dmg": 34, "speed": 0.6, "weight": 3.5, "cost": 1.3, "held": "crossbow", "ranged": True,
     "desc": "heavy crossbow"},
    {"id": "staff",    "name": "Rift Staff", "dmg": 12, "speed": 0.9, "weight": 2.0, "cost": 1.0, "held": "staff", "spell": 0.10,
     "desc": "spellcaster staff topped with a focus crystal"},
    {"id": "shield",   "name": "Shield",    "dmg": 6,  "weight": 4.0, "cost": 1.2, "held": "shield", "block": 0.25,
     "desc": "round shield tilted at an angle so its thick rim and depth show"},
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
    {"id": "helm",   "name": "Helm",       "share": 0.15, "weight": 2.0, "cost": 0.6, "desc": "an empty helmet, floating"},
    {"id": "chest",  "name": "Cuirass",    "share": 0.35, "weight": 6.0, "cost": 1.4, "desc": "an empty breastplate cuirass, floating"},
    {"id": "gloves", "name": "Gauntlets",  "share": 0.10, "weight": 1.0, "cost": 0.4, "desc": "a pair of empty gauntlets, floating"},
    {"id": "legs",   "name": "Greaves",    "share": 0.25, "weight": 4.0, "cost": 1.0, "desc": "a pair of empty armored greaves, floating"},
    {"id": "boots",  "name": "Boots",      "share": 0.15, "weight": 2.0, "cost": 0.6, "desc": "a pair of empty armored boots, floating"},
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
        "set_bonus": {"stat": "craft_skill", "value": 10, "text": "+10 to every crafting skill"}},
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

# Attack speed (and torpor per damage) of the guild weapons; their damage above is
# for tier 1 and is multiplied by the guild's tier.
GUILD_WEAPON = {"azure_concord": {"class": "halberd", "dmg": 28, "speed": 0.9}, "thornwild_pact": {"class": "greataxe", "dmg": 38, "speed": 0.72},
    "skyforge": {"class": "maul", "dmg": 38, "speed": 0.68, "torpor": 1.4}, "rotbloom_circle": {"class": "scythe", "dmg": 30, "speed": 0.88},
    "gilded_accord": {"class": "rapier", "dmg": 19, "speed": 1.45}, "cinderhorde": {"class": "cleaver", "dmg": 40, "speed": 0.7},
    "stormroot": {"class": "javelin", "dmg": 25, "speed": 1.1}, "veilmind": {"class": "glaive", "dmg": 27, "speed": 1.0},
    "verdant_wardens": {"class": "longbow", "dmg": 24, "speed": 0.9}, "quickgene_lab": {"class": "claw", "dmg": 17, "speed": 1.65}}
GUILD_OFFHAND = {"azure_concord": "shield_tall", "thornwild_pact": "totem", "skyforge": "cogshield", "rotbloom_circle": "lantern",
    "gilded_accord": "tome", "cinderhorde": "buckler", "stormroot": "stormorb", "veilmind": "eye", "verdant_wardens": "talisman",
    "quickgene_lab": "censer"}

# Roster entries that are the same thing as an item already in the game under
# another id: the game uses that item (its stats and recipe are in items.json /
# recipes.json); the roster id stays for the art files.
SAME_AS = {"primitive_shield": "wooden_shield", "primitive_staff": "walking_staff", "hunter_bow": "hunting_bow", "iron_axe": "war_axe",
    "iron_hammer": "war_hammer", "elemental_staff": "storm_staff", "aethersteel_helm": "aethersteel_head",
    "aethersteel_gloves": "aethersteel_hands", "aethersteel_boots": "aethersteel_feet"}

# Existing items that keep their ids (art only, or mapped onto a roster slot).
EXISTING_MAP = {           # roster slot -> existing item id
    ("primitive", "pick"): "stone_pick",
    ("primitive", "hatchet"): "stone_hatchet",
    ("hunter", "spear"): "spear",
    ("aethersteel", "sword"): "aether_blade",
}
EXISTING_EXTRA = {   # id -> (tier, subject)
    "wooden_club": ("primitive", "a club: one thick length of hardwood, wider and heavier at the striking end, "
                                 "bark stripped, a worn grip, nothing else"),
    "tranq_bolt": ("hunter", "compact hunter's crossbow with a padded bolt loaded, its tip wrapped in purple cloth"),
}

# Owner overrides, applied last: art_overrides.json {item_id: {subject|craft|materials|prompt|detail|tex}}
OVERRIDES_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "art_overrides.json")


def scale_cost(base, mult):
    return {k: max(1, round(v * mult)) for k, v in base.items()}


def art(kind, subject, tier, materials, craft=None):
    c = CRAFT[tier]
    return {"kind": kind, "tier": tier, "subject": subject, "craft": craft or c["text"], "materials": materials,
            "faces": int(BASE_FACES[kind] * c["detail"]), "tex": c["tex"], "mesh": MESH_KINDS[kind]}


def subject_for(thing_id: str, desc: str, tier: str) -> str:
    if tier == "primitive" and thing_id in PLAIN:
        return PLAIN[thing_id]
    return FORMS.get((tier, thing_id), desc)


def finish_art(a: dict, ov: dict) -> dict:
    a.update({k: v for k, v in ov.items() if k in ("subject", "craft", "materials", "tex", "faces", "mesh")})
    if "detail" in ov:
        a["faces"] = int(BASE_FACES[a["kind"]] * float(ov["detail"]))
    mats = ", made of %s" % a["materials"] if a.get("materials") else ""
    a["prompt"] = ov.get("prompt") or "%s: %s, %s%s, %s" % (STYLE_HEAD, a["subject"], a["craft"], mats, STYLE_TAIL)
    return a


def saddle_tier(level: int) -> str:
    return "primitive" if level < 8 else "hunter" if level < 15 else "iron" if level < 22 else "elemental"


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
                 "art": art("tool" if w in TOOLS else "weapon", subject_for(w["id"], w["desc"], t["id"]), t["id"], t["look"])}
            if "torpor" in w:
                e["torpor"] = round(w["dmg"] * w["torpor"] * t["mult"])
            e["class"] = w["id"]
            for k in ("ranged", "spell", "block", "gather", "speed"):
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
                    "art": art("ammo", subject_for(a["id"], a["desc"], t["id"]), t["id"], "heads of " + t["look"])})
        for a in ARMOR:
            add("%s_%s" % (t["id"], a["id"]), {
                "name": "%s %s" % (t["name"], a["name"]), "type": "armor", "slot": a["id"], "tier": t["id"],
                "armor": round(t["armor"] * a["share"], 1), "weight": round(a["weight"] * (0.6 + 0.2 * ti), 1),
                "level": t["level"], "bosses": t["boss"], "cost": scale_cost(t["cost"], a["cost"]),
                **({"station": t["station"]} if "station" in t else {}),
                **({"existing": True} if "%s_%s" % (t["id"], a["id"]) in items else {}),
                "art": art("armor", subject_for(a["id"], a["desc"], t["id"]), t["id"], t["look"])})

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
                "art": art("armor", "%s, %s guild armor" % (a["desc"], guild_names[gid]), t["id"], g["look"],
                           GUILD_CRAFT.get(t["id"]))})
        wname, wdesc, held, dmg, wt = g["weapon"]
        add("%s_weapon" % gid, {
            "name": wname, "type": "weapon", "slot": "hand", "held": held, "tier": t["id"], "guild": gid,
            "class": GUILD_WEAPON[gid]["class"], "speed": GUILD_WEAPON[gid]["speed"],
            "damage": round(GUILD_WEAPON[gid]["dmg"] * t["mult"] * 1.12), "weight": wt, "level": t["level"] + 3, "bosses": max(1, t["boss"]), "rep": 1000,
            "station": "forge", "cost": scale_cost(t["cost"], 1.8),
            **({"ranged": True} if held == "bow" else {}),
            **({"torpor": round(GUILD_WEAPON[gid]["dmg"] * GUILD_WEAPON[gid]["torpor"] * t["mult"])} if "torpor" in GUILD_WEAPON[gid] else {}),
            "art": art("weapon", wdesc, t["id"], g["look"], GUILD_CRAFT.get(t["id"]))})
        oname, odesc, oheld = g["offhand"]
        off = {"name": oname, "type": "offhand", "slot": "offhand", "held": oheld, "class": GUILD_OFFHAND[gid], "tier": t["id"], "guild": gid,
               "weight": 3.0, "level": t["level"] + 3, "bosses": max(1, t["boss"]), "rep": 1000,
               "station": "forge", "cost": scale_cost(t["cost"], 1.4),
               "art": art("offhand", odesc + (", tilted at an angle so its depth shows" if oheld == "shield" else ""),
                          t["id"], g["look"], GUILD_CRAFT.get(t["id"]))}
        off["block" if oheld == "shield" else "spell"] = 0.3 if oheld == "shield" else 0.15
        add("%s_offhand" % gid, off)
        out["_sets"] = out.get("_sets", {})
        out["_sets"][set_id] = {"guild": gid, "pieces": 5, "bonus": g["set_bonus"]}

    for iid, other in SAME_AS.items():
        assert iid in out and other in items, iid
        out[iid]["same_as"] = other
    sets = out.pop("_sets")
    # Art-only entries for existing items not mapped above.
    for iid, (tier, subject) in EXISTING_EXTRA.items():
        it = items[iid]
        add(iid, {"name": it["name"], "type": it["type"], "existing": True,
                  "art": art("weapon", subject, tier, "")})
    levels = {r["out"]: int(r.get("level", 1)) for r in
              json.load(open(os.path.join(ROOT, "data", "recipes.json")))["recipes"]}
    for iid, it in items.items():
        if it.get("type") == "saddle":
            sp = species.get(it.get("species", ""), {})
            beast = sp.get("name", it.get("species", "beast").replace("_", " "))
            tier = saddle_tier(levels.get(iid, 10))
            add(iid, {"name": it["name"], "type": "saddle", "existing": True, "species": it.get("species"),
                      # No beast name: FLUX doesn't know invented species and draws an animal instead.
                      "art": art("saddle", "a large riding saddle on its own, with straps, buckles and a padded seat, "
                                 "saddle only", tier,
                                 "leather, rope and wood" if tier in ("primitive", "hunter")
                                 else "tooled leather with iron buckles")})
    overrides = json.load(open(OVERRIDES_FILE)) if os.path.exists(OVERRIDES_FILE) else {}
    unknown = [k for k in overrides if k not in out and not k.startswith("_")]
    if unknown:
        raise SystemExit("art_overrides.json: unknown item ids %s" % unknown)
    for iid, e in out.items():
        finish_art(e["art"], overrides.get(iid, {}))
    return out, sets


def main():
    roster, sets = build()
    path = os.path.join(ROOT, "data", "equipment.json")
    doc = {
        "_doc": "Equipment roster (generated by tools/art_pipeline/build_roster.py - edit the tables there). "
                "type: weapon/tool/ammo/armor/offhand/saddle. 'existing' entries already live in items.json and "
                "only need art, and 'same_as' ones are an existing item under another id. scripts/items/smithing.gd turns the rest into items and recipes when the game starts. 'cost' is the recipe, 'station'/'level'/'bosses'/'rep' gate it. 'art.prompt' feeds "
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
