Reviewed up to 18b4a8f9ff85d1a035a8463a312433246fab0604 on 2026-12-30

Data audit (recipes, 53 main quests, 58 dishes, stations, gates) found no broken data. Findings:

1. BUG scripts/creatures/creature.gd:622 (+ data/foods.json:112,119): the `veil_detect` meal buff (Moonpetal Tea, Gloomcap Elixir) only applies inside `if ... GameState.veil_t > 0.0`, so unveiled the dish does nothing. Fix: divide `dd` by `meal_bonus("veil_detect")` outside the veil branch, or reword the dishes.
2. RISK PROGRESS.md M28: the `--audit` mode does not exist yet. Port the data checks (inputs obtainable, quest targets, `requires` chain) into a headless mode and call it from the smoke test.
3. RISK tests/smoke_test.gd:190,407-430: only 2 of 53 main quests run to their reward. Loop over GameData.quests per kind (deliver/tell/ward/channel/summon/defend, `gives` items) and turn each in, as `_side_quests` does (line 3108).
4. RISK tests/smoke_test.gd:2664-2677,741,2795,4261,34-36: wall-clock sleeps/budgets (1.2+1.3 s front, 3.3 s fog, 2.6 s VFX, 12 s loading card; streamer wait at 34-36 has no check after 10 s). Wait on frames/state instead.
5. RISK tests/smoke_test.gd:141-153: asserts height() < 40 us wall time; flakes on shared CPUs. Use a calibrated or loose budget.
6. RISK tests/gear_magic_test.gd:675: cooking yield is random (game_state.gd craft(): `randf()` extra output) but the test asserts `>= 1`; seed the RNG where yields are asserted.
7. SUGGESTION scripts/world/forage.gd:117-125: after 6 steep attempts the patch keeps a steep centre and mostly yields nothing; skip or count empty patches.
8. SUGGESTION scripts/npc/trade.gd (shelf "fresh" stock): implicit integer division; use floori / warning_ignore.
