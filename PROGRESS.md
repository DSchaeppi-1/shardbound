# PROGRESS — save point

> Resume here. Each session: read this file, pick the first unchecked item of the
> current milestone, do it, run the smoke test, tick the box, commit, push.

**Last updated:** 2026-12-18 (session 1)
**Status:** M1 complete, M2 mostly complete (navmesh, heightmap bake, Terrain3D bridge, voxel Undercroft) — playable vertical slice, 38/38 smoke checks (43/43 on voxel build).

## How to verify
```bash
godot --headless --path . -- --smoke      # expect "38 passed, 0 failed" (43 on the voxel build) (watchdog quits with code 2 after 240 s)
```

## Milestones

### M0 — Research & engine choice ✅
- [x] Deep research: 3k★+ repos for textures, animation, models, terrain, engines → `docs/research/`
- [x] Engine decision: Godot 4.7.2 (only version all five chosen libs ship builds for)

### M1 — Vertical slice (core loops) ✅
- [x] Data-driven content: 10 guilds, 13 species, 10 bosses, 5 Riftwalkers, items, recipes, quests
- [x] World: 10 guild wedges around a central Plaza, analytic heightfield, city terraces, mountain rim
- [x] Streaming terrain chunks (threaded sampling, Jolt HeightMapShape3D colliders)
- [x] Scatter: trees per biome, bushes, rocks, ore, aether crystals; procedural city blocks
- [x] Harvesting with tool multipliers + respawn
- [x] Player: third-person controller, survival stats, Riftwalker Q/F abilities
- [x] Crafting (level-gated recipes) and inventory UI
- [x] Grid-snap building: 7 pieces x 5 tiers, storeys, demolish w/ refund
- [x] Creatures: procedural bodies + walk cycles, 4 temperaments, levels/stat points
- [x] Taming: torpor knockout → feeding (favourite food / kibble / Seren bonus)
- [x] Tame commands (follow/stay), defend player, riding (ground + flying)
- [x] Breeding: male+female, gestation, inheritance (55% best stat), 7.3% mutations, maturation
- [x] Quest givers per guild with !/? markers, quest chain → guild sigil
- [x] Boss altars per guild; 3-phase bosses (telegraphed slams, adds, enrage)
- [x] Save/load (structures + tames), autosave, F5/F9
- [x] FX layer: Effekseer if installed, GPU particle fallback
- [x] Headless smoke test + screenshot tour

### M2 — Native addons & navigation (NEXT)
- [ ] Run `tools/fetch_addons.sh` on a dev machine; confirm Terrain3D + Effekseer load in 4.7.2 (needs a normal internet connection - GitHub API is blocked in cloud sessions)
- [x] `tools/bake_heightmap.gd`: bakes GameData.height() to EXR (1400², 6 s) + preview PNG
- [x] `scripts/world/terrain3d_bridge.gd`: imports the EXR into Terrain3D when installed, disables built-in ground — **UNVERIFIED on a live Terrain3D install; first dev-machine run must confirm**
- [x] Navmesh: runtime Recast tile (160 m) around the player, threaded geometry + async bake, buildings & structures as obstacles, rebakes on move/build; creatures path via `nav_manager.path()` (`scripts/world/nav_manager.gd`)
- [ ] Author 6 Effekseer effects (fire_bolt, mind_wave, shadow_bolt, thorn_burst, light_bolt, boss_slam) → `assets/fx/` (needs the Effekseer desktop editor - human task)
- [x] Fallback FX upgrade: travelling spell projectiles with particle trails, hit light flashes, shockwave rings, camera shake
- [x] Voxel Tools: Rotbloom Undercroft pocket realm (VoxelTerrain + Transvoxel), rift portals, diggable with yields; 5 extra smoke checks when run on the voxel build
  - voxel build: `curl -sL -o v.zip https://github.com/Zylann/godot_voxel/releases/download/v1.7/godot.linuxbsd.editor.x86_64.zip` → expect "43 passed"

### M3 — Real assets (pipeline in docs/research report)
- [ ] Humanoid player/NPC: Quaternius CC0 characters + Universal Animation Library, retarget in Godot
- [ ] Creatures: Mesh2Motion (CC0) quadruped / bird / dragon rigs; replace `CreatureBody` keeping its API
- [ ] Textures: Poly Haven CC0 via polydown; Material Maker graphs per guild; Terrain3D texture arrays
- [ ] City kits: modular building pieces (Blender building_tools / mcp-for-blender), replace box buildings
- [x] Scatter perf: MultiMesh per mesh+material per chunk (1074 nodes → 273 draws, ~6x fewer); depleted nodes hide their instance

### M4 — Survival depth
- [ ] Tame hunger + feeding trough; tame inventory / carry weight
- [ ] Player carry weight; storage chests; crafting stations (campfire, forge, kibble mill)
- [ ] Doors, gates, structure snapping to terrain slopes (pillars)
- [ ] Wild raids on bases; structure decay timer
- [ ] Saddles (craftable) required to ride; stamina on mounts
- [ ] 3 quests per guild + Dialogue Manager integration

### M5 — Late game
- [ ] Unique mechanics for each of 10 bosses (data-driven attack list)
- [ ] Boss arenas (hand-authored), raid loot tables, aethersteel tier unlocks
- [ ] Phantom Camera boss framing

### M6 — Polish
- [ ] Audio (ambience per district, creature calls), settings menu, key rebinding
- [ ] LimboAI behaviour trees for creatures
- [ ] Optional co-op (Nakama or Godot high-level multiplayer)

## Session log
- **S1 (2026-12-18):** research (4 tracks + report), engine pinned, full M1 slice, 30/30 tests, screenshots (tour hero invulnerable; tweak lighting in main.gd `_build_environment`).
- **S1 cont.:** M2 navmesh (Recast) + detour test, heightmap bake, Terrain3D bridge (unverified), voxel Undercroft (38/38 on voxel build), shutdown race fix.
- **S1 cont. 2:** FX upgrade, MultiMesh scatter, Undercroft dark lighting. Asset hosts (Poly Haven, ambientCG, Kenney) were blocked by the environment network policy; an allow request was shown to the owner.
- **Next session starts at:** M3 first item (M2 leftovers need a human: run fetch_addons.sh on a dev PC, author Effekseer effects). Previously: M2 first unchecked item. If no Godot on PATH, download 4.7.2 linux zip from GitHub releases (see CLAUDE.md).
