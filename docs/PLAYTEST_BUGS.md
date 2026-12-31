# Playtest bugs

Found by the playtest bots and then checked.
Full records: `playtest/bugs.json`; bot chat: `playtest/board.jsonl`.

## Fixed (2026-12-30)

1. Menus crashed the game: `hud.gd` now removes old controls and frees them
   after the click (`_discard`). Rechecked: 3 x 30 pause-menu clicks, no crash.
2. Eight creatures could not be fed their favourite food (`creature.gd` `feed`).
3. A freed `combat_target` broke N and Scent of the Pack (`player.gd`).
4. Dust puffs and footprints broke after Quit to title (`fx.gd`).
5. Wooden club locked off the hotbar: the new full menu (main) lets you wield
   any tool from the inventory, so no code change was needed. The hotbar still
   holds only five tools.
6. E took a tame behind you over what you faced (`player.gd` `interact_target`).

Found by the two-tester rounds, also fixed (2026-12-30):

7. Opening the inventory logged `!is_inside_tree()` errors (`skinned_body.gd`
   read bone positions before the model was in the scene).
8. Every breath ability logged an empty-name error (`ability_fx.gd` `_to_cpu`).

9. Casting Kindle after an earlier fire was gone raised a script error
   (`spellcraft.gd` `_kindle`).
10. "Lambda capture was freed" engine error: delayed effects now hold weak
    references. It had no backtrace, so the exact source is not proven.

11. The character could be pinned for good between a tree trunk and a steep
    bank: never "on the floor", so no jump, with fall speed climbing without
    limit (`player.gd`, `WEDGED_AFTER`). Checked at the spot from the save:
    jumping now gets out.

12. In build mode the "E Talk to ..." prompt still showed, but E did nothing
    (`player.gd` `interact_prompt`). Reproduced, then fixed.

13. Death loop at the spawn point: an animal that chased you into the plaza
    stayed there and killed you each time you woke (one tester died to the same
    dire lynx over 50 times). Waking now sends wild animals out of the plaza
    (`player.gd` `_clear_plaza`). The test clock now reports this as a bug.

14. A lamp post stood between the spawn point and its camera, so every new game
    and every respawn began with the walker hidden (`plaza_dressing.gd`).
15. Ground mushrooms were a cap with no stem: a pink disc hanging in the air
    (`terrain_streamer.gd`). Seen in a tester's screenshot.

16. On the OpenGL fallback renderer only about 256 buildings could have their
    own size, colour and wall style (a city has up to 433); the rest drew with
    defaults and logged "Too many instances using shader instance variables".
    Walls now get their own material there (`terrain_streamer.gd` `dress_wall`).
    Forward+ is unchanged.

17. Walking on air (a regression from fix 11): once counted as pinned, the
    character kept no gravity while moving sideways and could stroll kilometres
    30 m above the ground, out of reach of everything below. "Pinned" now
    means not moving in any direction (`player.gd`).

### Seen in the five-day round (run 13), not fixed

- The camera can end up inside big scenery or terrain: the screen is mostly
  black (pictures from two testers). Not reproduced.
- B did not close build mode once. Not reproduced.
- A bow or crossbow only shoots, so hitting a bush with one gathers nothing and
  says nothing. Works as coded.

### Round 14: Chad (money) and Beth (army), four days, version of 2026-12-30 with world rules

- Found while practising, fixed on `main`: a used-up berry bush still offered
  "Pick" and raised a script error (`forage.gd` `ripe`).
- No crash, no script error in 8 tester days. Both reports of the round were a
  tester habit (hatchet in hand at a vein).
- Balance, not bugs: Chad 931 tallies, 71 deaths, level 5. Beth tamed 21 and
  bred 3, kept 2; 5 starved, 63 deaths, level 5. Checked apart: a stocked
  trough feeds what is within 30 m and eats its food; three small plant-eaters
  take about 130 pieces a game day; a creature out of reach of food is dead 11
  minutes after its last full meal.
- Wished for by Beth: planting.

### Round 15: Chad and Beth again, with the easier start

- 32 deaths instead of 134 (9 within 850 m of the Plaza instead of 96). Other
  walker and guild than in round 14, so not an exact comparison.
- Chad 1350 tallies (931), Beth an army of 20 at its height (4), 20 births (3),
  5 of them mutants, 4 starved (5).
- Fixed: in a crowd of tames E and the command keys acted on the nearest one,
  not on what you look at (four reports by Beth).

## Unconfirmed (check before fixing)

- Cannot reach The Cinder Tyrant's loot cache
- Cannot reach or target the envoy of Cinderhorde
- Cannot reach or target the envoy of Rotbloom Circle
- Cannot reach or target the envoy of Skyforge Collective
- Cannot reach or target the envoy of Stormroot Assembly
- Cannot reach or target the envoy of Veilmind Syndicate
- Cannot reach or target the envoy of Verdant Wardens
- Cannot reach the guardian altar of Veilmind Syndicate
- Cannot target an unconscious bell_hare to feed it
- Cannot target an unconscious mourning_toad to feed it
- Cannot target an unconscious thunder_strider to feed it
- Cannot target your own hook_goat to mount it
- Door of veilmind/The Borrowed Spoon does not let you in
- Some doors showed no prompt at all
- Someone standing by a door takes the E key instead of the door

## Picking this up again

This work is on the branch `claude/playtest-bots`, not on `main`.
