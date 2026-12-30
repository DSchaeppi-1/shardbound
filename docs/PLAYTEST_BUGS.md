# Playtest bugs

Found by the ten playtest bots (2026-12-30, two rounds) and then checked. None
are fixed yet. Each spot in the code has a `# BUG` comment pointing here.
Full records: `playtest/bugs.json`; bot chat: `playtest/board.jsonl`.

## Confirmed

1. **The game crashes from menus** (`scripts/ui/hud.gd`: `_clear_panel`,
   `_title_header`, `_fill_pause`). `free()` destroys a button while its click is
   still running. Reproduced from Craft (3 of 3) and the Esc menu (2 of 3); bots
   also crashed in Settings. Also leaves used Accept / Turn in buttons on screen,
   and a second Accept resets quest progress.
   Fix: `parent.remove_child(c)` then `c.queue_free()`. Tried in a scratch copy
   for `_clear_panel` / `_title_header`: the Craft crash stopped. Not tried for
   `_fill_pause`.
2. **Eight creatures cannot be fed their favourite food** (`creature.gd`
   `feed` / `best_food`): Cogbeetle, Crane Spider, Slag Tortoise, Shard Golem,
   Cinderling, Rainwalker, Galeling, Sky Eel. While you carry it, E offers only
   that, so they cannot be tamed.
3. **N (tame ability) and Scent of the Pack fail after a kill**
   (`player.gd` `creature_ability`, `guild_spells.gd` rally): `combat_target`
   keeps a freed creature.
4. **Dust puffs and footprints break after Quit to title, then Continue**
   (`fx.gd` `puff`, `footprint`): pooled nodes were freed with the old scene.
5. **The wooden club can be locked off the hotbar**: six tools, five tool keys.
6. **E picks the nearest thing, not the one you face** (`player.gd`
   `interact_target`): a tame behind you beats the Ward Stone in front.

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

This work is on the branch `claude/playtest-bots`, not on `main`. Switch to it,
then rerun with `python tools/playtest.py run --godot <Godot 4.7.2>`.
Next step: fix bug 1.
