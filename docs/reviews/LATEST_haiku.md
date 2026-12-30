Reviewed up to 18b4a8f9ff85d1a035a8463a312433246fab0604 on 2026-12-30

Scope: last 30 commits (first review) + scripts/ui. Five findings survived checking; the full log is on Hugging Face (reviews/haiku/2026-12-30.md).

1. bug: scripts/ui/character_menu.gd:20, 1218-1222
   The Engrams "Food & drink" tab never shows food. Dishes are `found: true`, line 1222 filters them out, and lines 1220-1221 reset branch to "all" after the tabs are drawn. The tile lights up but the list shows the other engrams.
   Fix: remove the food entry from BRANCHES (line 20) and the reset at 1220-1221. Or, if food belongs there, show found recipes on that tab.

2. suggestion (test gap): tests/gear_magic_test.gd:760
   The test sets branch "food" but checks the cook page, not the Engrams page, so finding 1 passed.
   Fix: open the engrams tab for each BRANCHES id and assert the list matches the filter.

3. risk: scripts/ui/spell_hud.gd:138 and scripts/ui/character_menu.gd:458
   Meal countdown uses only over.values()[0][1]. When that entry ends, the time jumps. Latent: no dish has two `over` entries today.
   Fix: take the max over all over values, starting from 0.0.

4. risk (perf): scripts/ui/minimap.gd:86, 178-182
   queue_redraw runs every frame, and while the forage sense is on, forage.near() (scan, sort, Color.html per plant) runs every frame too.
   Fix: compute the nearby ripe plants in the background rebuild or throttle to about 0.25 s; cache colours.

5. suggestion (perf): scripts/ui/spell_hud.gd:115-151
   Meal and enchant icons are freed and recreated every 0.12 s.
   Fix: keep the nodes and update their text, or rebuild only when the active effect set changes.

Not yet covered: most of the 30-commit window (player, skinned_body, riftwalker_body, weapon_moves, wardrobe, spellcraft, smithing, trade, coop, bandit_camps, terrain_streamer, frame_keeper, waystone); hud.gd was only scanned for per-frame lookups. Recipe audit not run (it is in M28, not yet in the repo).
