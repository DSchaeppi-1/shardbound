# Shardbound playtest: round 13

3 testers, 5.0 in-game day(s) each, 126.1 real minutes. Clean rounds in a row: **0 of 3**.

## Bugs found this round (7)

### [low] I can't see my own character: something is between it and the camera

id `841389be94`. NOT CHECKED YET, open. Seen by Mike, Lauren during `army` (Day 1, 23:00 in game).

```
picture shots/mike/017.png, near The Thousand Isles during 'army'
```

### [medium] Cannot target an unconscious creature to feed it

id `664ff03683`. NOT CHECKED YET, open. Seen by Mike during `sigil` (Day 1, 23:41 in game).

```
marble_newt; E would act on <null>
```

### [medium] Cannot target a Ward Stone you just placed

id `5afcbcf4ee`. NOT CHECKED YET, open. Seen by Rook, Fang, Gale, Mason, Mike during `questline` (Day 1, 23:49 in game).

E takes the nearest thing whatever you face, and a tame gets a head start by size. Reproduced: a tame 2.5 m behind you wins over what you are looking at.

```
E would act on <null>
```

### [medium] Player hangs in mid-air for 10 s

id `cf303b74b0`. NOT CHECKED YET, open. Seen by Mike during `sigil` (Day 2, 00:09 in game).

```
pos (-1321.14, 15.99306, -405.278), ground -14.1
```

### [high] Killed again and again right after waking up

id `3b0db7944e`. NOT CHECKED YET, open. Seen by Mike, Lauren during `sigil` (Day 3, 15:04 in game).

```
3 deaths within 90 s of game time
```

### [medium] Hitting a harvestable yields nothing of what it lists

id `d458bd7eed`. NOT CHECKED YET, open. Seen by Lauren during `breed` (Day 3, 12:38 in game).

```
berry_bush lists { "berries": 3, "fiber": 1 }; stood 2.2 m away, holding 'primitive_crossbow'
```

### [medium] B does not close build mode

id `7ebf10def2`. NOT CHECKED YET, open. Seen by Jared during `craft` (Day 5, 04:00 in game).

## Mike

120.0 in-game hours, 0 crash(es), finished. Looked at the screen 28 time(s).
Memory held by the game: 2943 MB early on, 3588 MB at the last count, 3630 MB at most.

**Goal:** Grow strong enough, with captured creatures strong enough, to beat every guild guardian.

- guardians beaten 0 of 10
- level 8
- team: Glidewing lv 16
- sigils held 0
- guardian fights 0
- 0 babies born (0 mutated), 0 tames starved

- Level 8, 42 death(s), stopped at Day 6, 00:00
- **NPCs interacted with: 1** (10 conversations): Magistrate Oriel
- Quests done: Hands in the Dirt, Roof Over Your Head, Drink of the Land, A Promise Against Harm, Call of the Land, Unruly Griffons, Memories in Stone, A Loyal Beast, Hold the Streets, Lanterns for the Court (2 still active)
- Favours done: none; under way: none
- Creatures tamed: glidewing x2, highland_elk x1, stilt_owl x1; in the party now: Glidewing lv 16; born: 0
- Creatures killed: bristle_boar x6, spire_griffon x5, dire_lynx x4, greycoat_wolf x4, scarline_boar x4, bandit_thug x2, the_faded x2, bandit_archer x1, bandit_cutthroat x1, bloomshroom x1, cinderling x1, galeling x1, glass_hound x1, glidewing x1, halfmask_fox x1, hollow_walker x1, marble_newt x1, mire_crawler x1, quill_lion x1, ridge_bear x1, vote_crow x1; guardians beaten: none
- Built: feeding_trough x2, foundation x2, ward_stone x2
- Engrams learned: Glowmote, Primitive War Axe, Primitive Boots, Primitive Bow, Primitive Cuirass, Primitive Gauntlets, Primitive Helm, Primitive Greaves, Primitive Mace, Primitive Sword, Hide Leggings, Rime Touch, Thorn Spear, Mana Draught, Gust, Round Shield, Primitive Warhammer, Sip, Metal Ingot, Feather Step, Hide Gloves, Set Right, Hide Hood, Scorching Ray, Drowse, Wooden Club, Primitive Spear, Gathering Wind, Hunter Shield, Primitive Crossbow
- Gear owned: Fiber Wraps, Primitive Boots, Primitive Gauntlets, Primitive Mace, Stone Hatchet, Stone Pick, Stone Pick, Wooden Club, Primitive Sword, Fiber Sandals, Primitive Bow, Hide Gloves, Torch, Primitive War Axe
- Gathered and acquired: wood x487, berries x268, fiber x237, thatch x185, stone x176, raw_meat x135, hide x127, flint x90, feather x70, spores x29, mushroom x26, glowdust x14, prime_meat x12, aether_shard x11, chitin x5, metal_ingot x5, thorn x4, cooked_meat x3, kibble x3, ember_scale x2, mana_draught x2, fiber_feet x1, fiber_hands x1, hide_hands x1, primitive_axe x1, primitive_boots x1, primitive_bow x1, primitive_gloves x1, primitive_mace x1, primitive_sword x1, stone_hatchet x1, stone_pick x1, stone_pick#2 x1, torch x1, wooden_club x1
- Carried at the end: fiber x123, thatch x103, hide x86, flint x52, feather x45, spores x16, aether_shard x11, chitin x5, metal_ingot x5, thorn x4, glowdust x3, ember_scale x2, adventurers_guide x1, crafting_manual x1, fiber_feet x1, fiber_hands x1, hide_hands x1, primitive_axe x1, primitive_boots x1, primitive_bow x1, primitive_gloves x1, primitive_mace x1, primitive_sword x1, stone_hatchet x1, stone_pick x1, stone_pick#2 x1, torch x1, wooden_club x1
- Places: The Tenth Plaza, The Greenwood, The Thousand Isles, The Long Grass, Azure Concord, The Spine Ranges, The Sinking Fen; waystones attuned 7; explorer notes read 0
- Walking shortcuts (stuck nudges): 106

Test-harness problems (not game bugs): Invalid access to property or key 'global_position' on a base object of type 'previously freed'. (res://tests/playtest/tester.gd:865); Invalid access to property or key 'global_position' on a base object of type 'previously freed'. (res://tests/playtest/tester.gd:871); Trying to assign invalid previously freed instance. (res://tests/playtest/keeper.gd:267)

## Lauren

120.0 in-game hours, 0 crash(es), finished. Looked at the screen 27 time(s).
Memory held by the game: 3087 MB early on, 3692 MB at the last count, 3719 MB at most.

**Goal:** Capture creatures and breed them, chase mutations, and write every one down in the mutations log.

- 0 births, 0 with a mutation
- most mutations in one creature: 0
- herd: none yet
- level 7
- 0 babies born (0 mutated), 0 tames starved

- Level 7, 48 death(s), stopped at Day 6, 00:00
- **NPCs interacted with: 1** (6 conversations): The Whisper
- Quests done: Hands in the Dirt, Roof Over Your Head, A Promise Against Harm, Glowing Secrets, A Loyal Beast, Drink of the Land (5 still active)
- Favours done: none; under way: none
- Creatures tamed: marble_newt x4, bloomshroom x2, galeling x1; in the party now: none; born: 0
- Creatures killed: greycoat_wolf x9, dire_lynx x7, glass_hound x5, bloomshroom x4, bellthroat_vulture x3, bristle_boar x3, marble_newt x3, brood_moa x2, cinderling x2, hill_wyvern x2, hollow_walker x2, the_faded x2, galeling x1, highland_elk x1, mire_crawler x1, sky_eel x1, thunder_strider x1, vault_hound x1, vote_crow x1, writ_heron x1; guardians beaten: none
- Built: foundation x6, campfire x3, forge x3, ward_stone x3, doorway x2, ceiling x1, door x1, feeding_trough x1, wall x1
- Engrams learned: Primitive Cuirass, Primitive Helm, Primitive Gauntlets, Primitive Greaves, Primitive Boots, Primitive Mace, Wooden Club, Primitive Bow, Primitive Dagger, Glowmote, Mana Draught, Drowse, Primitive War Axe, Mend, Hide Boots, Hide Leggings, Gathering Wind, Hide Jerkin, Primitive Crossbow, Thorn Spear, Primitive Spear, Hunting Bow, Gillback Saddle, Primitive Warhammer, Gatherer's Charm
- Gear owned: Primitive Boots, Primitive Cuirass, Primitive Greaves, Fiber Shirt, Primitive Gauntlets, Primitive Mace, Wooden Club, Stone Pick, Wooden Club, Hide Leggings, Primitive Crossbow, Stone Hatchet, Fiber Wraps, Hide Jerkin, Hunting Bow, Primitive Spear, Primitive Helm, Fiber Sandals
- Gathered and acquired: wood x2965, thatch x985, stone x421, berries x264, fiber x234, flint x191, raw_meat x145, metal_ore x94, hide x88, mushroom x44, feather x39, glowdust x32, spores x28, aether_shard x19, ember_scale x8, chitin x5, kibble x3, mana_draught x3, narcoberry x3, prime_meat x3, fiber_chest x1, fiber_feet x1, fiber_hands x1, hide_chest x1, hide_legs x1, hunting_bow x1, primitive_boots x1, primitive_chest x1, primitive_crossbow x1, primitive_gloves x1, primitive_helm x1, primitive_legs x1, primitive_mace x1, primitive_spear x1, stone_hatchet x1, stone_pick x1, storm_crystal x1, wooden_club x1, wooden_club#2 x1
- Carried at the end: flint x168, hide x64, fiber x59, wood x57, feather x39, spores x28, glowdust x20, raw_meat x17, aether_shard x12, ember_scale x8, chitin x5, narcoberry x3, adventurers_guide x1, crafting_manual x1, fiber_chest x1, fiber_feet x1, fiber_hands x1, hide_chest x1, hide_legs x1, hunting_bow x1, primitive_boots x1, primitive_chest x1, primitive_crossbow x1, primitive_gloves x1, primitive_helm x1, primitive_legs x1, primitive_mace x1, primitive_spear x1, stone_hatchet x1, stone_pick x1, storm_crystal x1, wooden_club x1, wooden_club#2 x1
- Places: The Tenth Plaza, The Greenwood, The Thousand Isles, The Sinking Fen, Veilmind Syndicate, The Long Grass, The Spine Ranges; waystones attuned 5; explorer notes read 0
- Walking shortcuts (stuck nudges): 120

Test-harness problems (not game bugs): Trying to assign invalid previously freed instance. (res://tests/playtest/keeper.gd:267)

## Jared

120.0 in-game hours, 0 crash(es), finished. Looked at the screen 28 time(s).
Memory held by the game: 2962 MB early on, 4013 MB at the last count, 4013 MB at most.

**Goal:** Get the best equipment there is and take your skills as far as they go.

- level 7
- best weapon or tool: Heavy-handed Primitive Warhammer
- wearing: Hide Hood, Stout Hide Jerkin, Stout Hide Gloves, Hide Leggings, Stout Primitive Boots, Round Shield
- 25 engrams learned
- crafting skills: Weaponsmith 7, Armorer 13, Toolwright 3, Enchanter 2
- 48 pieces made
- 0 babies born (0 mutated), 0 tames starved

- Level 7, 32 death(s), stopped at Day 6, 00:00
- **NPCs interacted with: 21** (55 conversations): Elder Thalen, Aldis Orrin, Robin Coll, Sorrel Coll, Alder Orrin, Marigold Bramley, Wynn Orrin, Selah Bramley, Reuben Bramley, Ezra Dunn, Edith Vale, Naomi Dunn, Jonty Bramley, Silvan Dunn, Jesse Dunn, Ruth Dunn, Clover Bramley, Pilgrim Vale, Hanna Bramley, Lotte Dunn, Barley Orrin
- Quests done: Call of the Land, Drink of the Land, Roof Over Your Head, Hands in the Dirt, Memories in Stone, A Promise Against Harm, A Loyal Beast, The Grove's Breath, Shepherd of Giants (2 still active)
- Favours done: none; under way: none
- Creatures tamed: mosshulk x1, snare_stag x1; in the party now: none; born: 0
- Creatures killed: thornback_hog x10, greycoat_wolf x6, bristle_boar x5, bloomshroom x4, dire_lynx x4, cinderling x3, snare_stag x3, glass_hound x2, rainwalker x2, stilt_owl x2, bellthroat_vulture x1, halfmask_fox x1, highland_elk x1, mosshulk x1, puddle_leaper x1, the_faded x1, thunder_strider x1, thunderhoof_bull x1; guardians beaten: none
- Built: campfire x15, foundation x6, ceiling x3, forge x3, wall x3, ward_stone x3, door x1, doorway x1
- Engrams learned: Hide Jerkin, Hide Boots, Hide Gloves, Hide Hood, Hide Leggings, Primitive War Axe, Primitive Boots, Primitive Cuirass, Primitive Crossbow, Primitive Dagger, Primitive Gauntlets, Primitive Warhammer, Primitive Helm, Primitive Greaves, Primitive Mace, Primitive Spear, Primitive Sword, Rime Touch, Wooden Club, Round Shield, Mana Draught, Set Right, Primitive Bow, Metal Ingot, Gathering Wind
- Gear owned: Fiber Shirt, Fiber Sandals, Fiber Sandals, Fiber Sandals, Fiber Wraps, Fiber Wraps, Fiber Wraps, Fiber Headband, Fiber Trousers, Hide Jerkin, Hide Gloves, Hide Hood, Hide Leggings, Primitive Boots, Primitive Boots, Primitive Boots, Primitive Cuirass, Primitive Crossbow, Primitive Dagger, Primitive Dagger, Primitive Dagger, Primitive Greaves, Primitive Spear, Primitive Sword, Stone Hatchet, Stone Pick, Wooden Club, Wooden Club, Round Shield, Primitive Mace, Torch, Primitive Gauntlets, Fiber Sandals, Fiber Sandals, Fiber Sandals, Primitive Helm, Primitive War Axe, Fiber Sandals, Fiber Sandals, Fiber Sandals, Primitive Warhammer, Primitive Crossbow, Fiber Sandals, Fiber Sandals, Fiber Sandals, Fiber Wraps, Fiber Wraps, Fiber Wraps, Primitive Bow, Primitive Dagger, Primitive Dagger, Primitive Dagger, Primitive Dagger, Primitive Dagger, Primitive Dagger, Round Shield, Hide Boots, Fiber Wraps, Fiber Wraps, Fiber Wraps, Hide Gloves, Fiber Sandals, Fiber Sandals, Fiber Sandals
- Gathered and acquired: wood x3796, thatch x1102, stone x382, fiber x373, metal_ore x306, berries x203, raw_meat x162, hide x120, flint x87, mushroom x69, thorn x56, spores x47, narcoberry x40, glowdust x19, feather x17, aether_shard x12, kibble x8, mana_draught x8, cooked_meat x7, ember_scale x6, prime_meat x5, storm_crystal x3, fiber_chest x1, fiber_feet x1, fiber_feet#10 x1, fiber_feet#11 x1, fiber_feet#12 x1, fiber_feet#13 x1, fiber_feet#14 x1, fiber_feet#15 x1, fiber_feet#2 x1, fiber_feet#3 x1, fiber_feet#4 x1, fiber_feet#5 x1, fiber_feet#6 x1, fiber_feet#7 x1, fiber_feet#8 x1, fiber_feet#9 x1, fiber_hands x1, fiber_hands#2 x1 ...
- Carried at the end: thorn x56, spores x47, narcoberry x40, raw_meat x32, flint x24, thatch x23, wood x21, glowdust x19, feather x17, kibble x7, mana_draught x7, aether_shard x6, ember_scale x6, mushroom x6, hide x4, storm_crystal x3, fiber x2, adventurers_guide x1, crafting_manual x1, fiber_chest x1, fiber_feet x1, fiber_feet#10 x1, fiber_feet#11 x1, fiber_feet#12 x1, fiber_feet#13 x1, fiber_feet#14 x1, fiber_feet#15 x1, fiber_feet#2 x1, fiber_feet#3 x1, fiber_feet#4 x1, fiber_feet#5 x1, fiber_feet#6 x1, fiber_feet#7 x1, fiber_feet#8 x1, fiber_feet#9 x1, fiber_hands x1, fiber_hands#2 x1, fiber_hands#3 x1, fiber_hands#4 x1, fiber_hands#5 x1 ...
- Places: The Tenth Plaza, The Greenwood, The Thousand Isles, The Long Grass, Verdant Wardens, The Sinking Fen, Veilmind Syndicate; waystones attuned 8; explorer notes read 0
- Walking shortcuts (stuck nudges): 70
