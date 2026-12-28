# PROGRESS — save point

> Resume here. Each session: read this file, pick the first unchecked item of the
> current milestone, do it, run the smoke test, tick the box, commit, push.

**Last updated:** 2026-12-23 (session 8)
**Status:** M1, M4-M9 complete; M2 and M3 partly done (rest needs a dev PC or asset downloads) — playable slice, 273/273 smoke checks (279/279 on voxel build).

## How to verify
```bash
godot --headless --path . -- --smoke < /dev/null   # stdin closed: a parse error otherwise hangs in the debugger prompt; expect "273 passed, 0 failed" (279 on the voxel build) (watchdog quits with code 2 after 240 s)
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
  - voxel build: `curl -sL -o v.zip https://github.com/Zylann/godot_voxel/releases/download/v1.7/godot.linuxbsd.editor.x86_64.zip` → expect "279 passed"

### M3 — Real assets (pipeline in docs/research report)
- [ ] Humanoid player/NPC: Quaternius CC0 characters + Universal Animation Library, retarget in Godot
- [ ] Creatures: Mesh2Motion (CC0) quadruped / bird / dragon rigs; replace `CreatureBody` keeping its API
- [x] Textures (part 1): Poly Haven CC0 1K ground/rock/snow splat shader on streamed terrain (`assets/shaders/terrain_splat.gdshader`, biome tint via vertex colour, triplanar rock on slopes, snow above 120 m; falls back to noise material if textures missing)
- [x] Textures (part 2): Poly Haven CC0 triplanar materials for buildings (plaster, shared shade variants), roofs (tiles), rocks/ore/ash, tree bark (`terrain_streamer.textured_mat()`)
- [ ] Textures (part 3): Material Maker graphs per guild; Terrain3D texture arrays from the same sets (needs Terrain3D installed - see M2)
- [ ] City kits: modular building pieces (Blender building_tools / mcp-for-blender), replace box buildings
- [x] Scatter perf: MultiMesh per mesh+material per chunk (1074 nodes → 273 draws, ~6x fewer); depleted nodes hide their instance

### M4 — Survival depth ✅
- [x] Tame hunger + feeding trough: tames drain food (size-scaled, babies x1.5), eat from a trough within 30 m below 60 %, starve (1 %/s HP) at 0; trough is a build piece, E deposits food; food + trough stock saved
- [x] Tame inventory / carry weight: V loads the player's resources into the nearest tame up to its carry stat (x maturity), U unloads; load slows the tame (half speed when full); saved with the tame
- [x] Player carry weight: max (150 + 5/level) x Riftwalker carry bonus; overloaded = 30 % walk speed, no sprint/jump; HUD weight bar (red when over)
- [x] Storage chests: build piece, capacity 400 weight x sqrt(tier hp mult); E deposits all resources that fit, E with nothing to deposit takes everything back; contents saved
- [x] Crafting stations: campfire / forge / kibble mill build pieces (fire + forge cast light); recipes with `"station"` need one within 6 m (cooked meat, ingots, kibble, aethersteel, aether blade); craft panel shows the requirement
- [x] Doors, gates, slope supports: Door leaf fits a doorway edge (`needs_doorway`), Pen Gate replaces a fence edge; both swing on a hinge with E (open state saved); level-0 foundations on slopes grow corner stilts with collision down to the terrain
- [x] Wild raids + structure decay (`scripts/world/base_keeper.gd`, tuning in building.json `raids` and tier `decay_hours`): every 15 min a pack of local creatures attacks a base of 6+ pieces near the player (not in the Plaza); pieces left >80 m unvisited crumble after 2/4/8/16/32 h by tier; idle time saved
- [x] Saddles + mount stamina: one craftable saddle per rideable species (hide/fiber/wood, metal for big ones; Lv6-26), consumed and equipped on first mount, riding refused without; mounts have their own stamina (sprint 12/s, jump 10, flight 3/s, regen 10/s), exhausted flyers glide down; HUD stamina bar shows the mount's while riding; saved
- [x] 3 quests per guild: 20 new chained guild quests (each requires the guild's previous one), new `craft` quest kind, rewards include saddles
- [x] Dialogue Manager integration: `scripts/npc/dialogue_bridge.gd` runs NPC greetings from `data/dialogue/greetings.dialogue` (reputation-gated lines) when addons/dialogue_manager (v4.3.0, MIT, fetched by `tools/fetch_addons.sh`, git-ignored) is present; identical built-in fallback otherwise. Verified both ways in the cloud

### M5 — Late game ✅
- [x] Unique mechanics for each of 10 bosses (data-driven attack list) — `bosses.<id>.attacks` in data/creatures.json; 9 telegraphed attack types in boss.gd (slam, charge, volley, nova, hazard, quake, pull/gust, shield, blink), phase-gated, 40 attacks total; player `apply_status()` for slow/knockback
- [x] Boss arenas (hand-authored), raid loot tables, aethersteel tier unlocks — `data/arenas.json` (10 layouts, 208 cover props, flattened floors, barrier seals the fight), `data/loot.json` + Guardian Cache (`scripts/boss/loot_cache.gd`, trophies on first kill), aethersteel tier + recipe need 1 guardian kill
- [x] Boss camera framing (`scripts/player/boss_camera.gd`): during a guardian fight the camera pulls back with distance + boss size (9-28 m), widens FOV to 78 and eases yaw toward the boss unless the player moved the mouse in the last 0.8 s; restores afterwards. With optional Phantom Camera (v0.12.1.1, MIT, fetched by `tools/fetch_addons.sh`, git-ignored) a group-follow PhantomCamera3D takes the view and is torn down after the fight. Verified both ways in the cloud

### M6 — Polish ✅
- [x] Settings menu + key rebinding: `Settings` autoload (user://settings.cfg) with Master/Music/SFX/Ambience bus volumes, mouse sensitivity, invert Y, FOV, sun shadows; F2 panel with sliders and click-to-rebind for 23 actions (a key moves off its old action), reset to defaults
- [x] Audio (`scripts/autoload/sound.gd`, all procedural - no CC0 audio host is reachable): 21 sounds synthesised at startup (hits, wood/stone harvest, build, UI, tame/level-up arpeggios, spell cast, nova, boss boom), creature calls by body type (growl / chirp / hoot) pitched by size with idle + aggro calls, 6 looping biome ambiences (wind + birds / frogs / rumble / hum + bells / cave drips) crossfading on district change; pooled 3D players on the SFX bus. Real recordings can replace any sound: drop `assets/audio/<name>.ogg|wav`
- [x] Behaviour trees for creatures: `data/behaviours.json` (tame + 4 wild temperaments; sel/seq/ok/not/ref + `bt_*` leaf methods on Creature) replaces the hard-coded state switch. Built-in runner (`scripts/creatures/creature_bt.gd`) by default; with LimboAI (v1.8.1 GDExtension, MIT, built for 4.6 and loading in 4.7.2, fetched by `tools/fetch_addons.sh`, git-ignored) the same JSON becomes a LimboAI BehaviorTree in a MANUAL BTPlayer. Verified both ways in the cloud
- [x] Optional co-op (`scripts/net/coop.gd`, Godot ENet high-level multiplayer, no addon): host / join from the F3 panel or `-- --host [port]` / `-- --join <addr> [port]`; joiner gets the host's seed, time of day and all structures; builds, demolitions and door states sync both ways; 15 Hz poses drive name-tagged avatars. Creatures, loot and quests stay per-player (see M7). Tested in-process with a second SceneMultiplayer branch over real ENet on localhost

### M7 — AAA look & feel (added S12) ✅
- [x] Sky + lighting pass: `assets/shaders/sky.gdshader` (day/night gradient, sunset glow on the sun side, sun disc + halo, drifting fbm clouds, twinkling stars) driven by the day cycle; AgX + SSAO + SSIL + glow + volumetric fog + light colour grading; per-biome fog / volumetric density / cloud cover in `data/lighting.json`, blended on district change (SSIL + volumetric fog need Forward+; Compatibility ignores them)
- [x] Water + lava: per-biome fluid levels in `data/water.json` (jungle lakes, swamp marsh, volcanic lava pools); a chunk gets a surface plane when its terrain dips below the level; `water.gdshader` (scrolling procedural normal maps, depth-faded shallow→deep colour via the depth texture with per-renderer NDC, thin shore foam, gentle vertex waves) and `lava.gdshader` (flowing emissive cracks over dark crust); wading = 55 % speed, no sprint/jump; lava burns (dps). Screenshot tour gained `lake_jungle` + `lava_cinder` shore shots
- [x] Foliage: `scripts/world/grass_field.gd` streams a 7x7 ring of 12 m grass patches (MultiMesh of tapered blades, district-tinted, skips water/lava/steep slopes, hidden in the Undercroft; walking queues new patches under a 5 ms/frame budget, ~1 patch per frame) with `grass.gdshader` (wind gusts, root-to-tip gradient, edge fade); canopies/bushes use `foliage_sway.gdshader` (per-instance phase + flutter). Densities and sway in `data/foliage.json`. verified in screenshots (S16), densities tuned + per-biome `grass_tint`
- [x] Creature animation polish (`creature_body.gd` `_animate_extras`): breathing (torso scale, faster when moving), head look-at toward target / nearby player (clamped yaw/pitch, smoothed), body pitch + roll lean from the terrain slope under the creature (sampled each frame), landing squash on impact, tail sway; fixed the walk bob that slowly drifted the torso upward. Per-leg IK foot planting not done (lean only)
- [x] Combat feel: `FX.damage_number()` floating billboard numbers (deal / crit >= 20 % max HP / hurt / torpor / structure), `FX.hit_stop()` freeze-frame on player hits (Engine.time_scale 0.05 for 40-100 ms, 180 ms cooldown, restored in FX._process), directional red hurt vignette (`hurt_vignette.gdshader`, strongest toward the attacker), death dissolve (`dissolve.gdshader` noise cut with glowing edge, replaces the shrink tween). verified in the new `combat` tour shot (S17); numbers show real damage (no overkill) and spread when stacked
- [x] UI polish (part 1): shared code-built Theme (`scripts/ui/ui_theme.gd`: gold-rimmed slate panels with shadow, hover/press buttons, inputs, sliders, scrollbars, rounded bars) on the HUD root + title screen; compass strip (`scripts/ui/compass.gd`) with ticks, cardinals and markers for quest givers (!/?), guardian altars, active boss and nearest structure. verified in the `ui` / `plaza` shots (S20); checkboxes got light styles (they had inherited the full button box)
- [x] UI polish (part 2): minimap (`scripts/ui/minimap.gd`, bottom-right, north-up 96 px / 220 m terrain image with water, lava, hill shading and snow, rebuilt on the WorkerThreadPool after 30 m; compass markers, tames, nearby wild creatures, heading arrow) + procedural item icons (`scripts/ui/item_icons.gd`: gem / fruit / tool / saddle / star silhouettes, outlined and shaded) in an inventory icon grid. Icon sheet + minimap image verified as CPU-rendered PNGs (`docs/screenshots/item_icons.png`); in-game layout verified (S20)
- [x] Performance pass: `data/lod.json` visibility ranges (self-fade) for every scatter batch, window strips, water/lava and creature name tags; no sun shadows for bushes/rocks/crystals; chunk building under a 6 ms/frame budget (walk-through-city frames over 16.7 ms: 7 -> 1); teleports build only the 3x3 grass patches at once (427 ms -> ~50 ms spike); `-- --bench <out.json>` CPU benchmark (4 districts + city walk); numbers and remaining hot spot (one city chunk ~18 ms) in `docs/perf.md`
- [x] Co-op depth: host-authoritative wild creatures + host tames - host assigns net ids and streams a 10 Hz snapshot (creatures within 220 m of any player, max 64); clients turn their spawner off and show puppets (no AI, glide to the host pose, animate); client hits are forwarded to the host; host deaths make puppets dissolve; stale puppets expire after 2 s. Client taming is blocked with a message (needs per-player ownership - M8)

### M8 — Living world & depth (added S20) ✅
- [x] Weather (`scripts/world/weather.gd`, `data/weather.json`): weighted per-biome kinds (clear / rain / storm / ash / spores / mist), timed spells with 8 s fades, re-rolled on district change; camera-following GPU particles (rain streaks, soft ash flakes, glowing spore motes), wind multiplier on grass + canopy sway, extra fog on top of the district fog (`main.fog_base`), ground wetness in the terrain splat shader, overcast sky (`sky.gdshader` `overcast`: grey sky, heavier clouds) + dimmer sun, lightning flashes with delayed thunder, procedural rain loop on the Ambience bus; off in the Undercroft; locked to clear in smoke/shots/bench runs. Verified in `weather_storm` / `weather_ash` / `weather_spores` shots
- [x] Ambient life (`scripts/world/ambient_life.gd`, `data/ambient.json`): per-biome additive soft particle sets around the player - fireflies on jungle/swamp nights, rising embers in the badlands, daytime dust on the Plaza, night motes in city streets - eased by `main.daylight()`, thinned by rain, off underground; a MultiMesh bird flock (`bird.gdshader` wing flap per instance) circling ~30-45 m up by day, sized per biome, roosting at night. Verified in `ambient_night` (fireflies) and `ambient_birds` shots
- [x] Footsteps + dust: `GameData.surface_at()` (water / snow / grass / stone / sand by fluid, height and district; own structures = wood via the floor collider); 6 procedural step sounds + landing thud in `sound.gd`; player steps in rhythm with ground speed (~0.55 s walking, ~0.32 s sprinting) with pooled dust/splash puffs (`FX.puff`); creatures of size >= 1.4 thud (pitch by size) within 35 m; landing from a fall = thud + big puff. Not heard / eyeballed yet (sounds are synthesised)
- [x] Co-op ownership: clients feed host creatures with their own food (`Creature.taming_value()` shared), the host applies torpor/taming and on success `become_tamed_by_peer()` - owner peer + avatar, the tame follows that avatar (`_player()` returns the owner), kept out of the host's own tame list; snapshots carry the owner so the client marks it "Yours" and gets the XP / tame-quest credit locally
- [x] Co-op tames (part 2): owner-checked orders (G follow/stay -> host `_command`), riding (client steers its puppet locally, host glues the tame under the rider's avatar via `rider_avatar`), others' tames are not interactable, `_nearest_tame` includes the client's own puppets; peer-owned tames are saved in the host world with `owner_name`, load as waiting (STAY) and are reclaimed when a Riftwalker with that name rejoins (`reclaim_tames`)
- [x] Streaming: chunks build in two budgeted stages (ground first, scatter + buildings + fluid in a later slot; stale stages skipped) and plaster/roof textures warm up at startup (first city chunk was 107 ms of texture decode). City walk: 0 frames over 16.7 ms, worst 15.7 ms (`docs/perf.md`)
- [x] Rivers (`data/rivers.json`, GameData `_build_rivers` / `river_at` / `_carve_river`): one meandering river per jungle/swamp district from r 240 to 880 m, off the district centre line; water level falls monotonically downstream; the shared height function carves a parabolic channel with eased banks (so colliders, grass, minimap, wading all follow); 40 m spatial grid keeps `height()` ~5 us/call; `river.gdshader` ribbon per chunk with ripples scrolling downstream and bank foam. Course verified on a CPU-rendered map (`docs/screenshots/river_map.png`); in-game `river` tour shot added but not yet rendered (llvmpipe crash)
- [x] Creature legs: per-leg ground probes in `creature_body._plant_feet()` - each single-segment leg stretches/shortens (0.6-1.55x) so its foot meets the terrain under it, foot sphere counter-scaled, smoothed; only for creatures within 50 m of the player (cost control), off while flying / knocked out / for insects
- [x] Boss intros (`boss_camera.play_intro`): 3.2 s fly-in camera circling down onto the guardian (boss + player hold still, Jump skips), centred name card (`hud.boss_title`, guild subtitle) and a procedural brass sting (`sound._sting`); auto-skipped in smoke/shots runs. Not yet eyeballed (llvmpipe crash)

### M9 — Feel & finish (added S27) ✅
- [x] Visual QA backlog: once screenshots work, shoot `river`, a creature on a slope (feet), the boss intro and the footstep puffs, and tune (S28: new tour shots `creatures_lineup`, `city_night`, `boss_intro`; river looks right; boss intro card moved below the boss bar and the tour now waits on intro time, not frames. Not yet eyeballed: footstep puffs, feet on a slope; ember drake wings read as a flat plank — revisit in Player/creature model work)
- [x] Day/night life: shared city window material glows 0.12 -> 2.4 with the night; 3 street lamps per city chunk on the edge street (emissive heads, one short-range distance-faded OmniLight each, on only at night); campfire/forge lights 1.2 by day -> 3.2 at night (`station_light` group); moonlight replaces the near-black night sun (cool blue, energy >= 0.14). Driven by `main._night_lights()` (group updates 2x/s). Not yet eyeballed (llvmpipe crash)
- [x] Creature variety: `extras` per species in creatures.json (horns, horn, antlers, frill, crest, mane, tail_club, tail_spikes, wing_tips) built by `creature_body.add_extras()` in the accent material - 12 distinct silhouettes over 13 species; mutated creatures' accents glow faintly (hue by mutation count, `mutation_glow`) on top of the existing hue shift. Not yet eyeballed (llvmpipe crash) - add to the visual QA backlog
- [x] Player model upgrade: articulated procedural Riftwalker (head, torso, arms, legs) with walk/run/jump/attack animation instead of the capsule (S28: `scripts/player/riftwalker_body.gd` - hips/spine/hooded head, two-segment arms and legs, cape, belt, boots, chest sigil; gait from ground speed, run lean, jump tuck, landing squash, overhead attack slash, two-hand cast, riding seat; equipped tool in the hand from items.json `held`; co-op avatars use the same rig in blue. 7 smoke checks, tour shot `player_model`)
- [x] Menus: animated title screen (slow camera over the Plaza), pause menu with resume/settings/save/quit, save slot picker (S28: title column over the live world - `main.start_title_camera()` orbits the Plaza and streams chunks around it; Continue (latest slot incl. autosave) / New game (slot picker + Riftwalker) / Load game (slot summaries: walker, level, guardians, date) / Settings / Quit; gameplay HUD hidden behind it. Esc = pause menu (`pause` action; Tab still frees the mouse): Resume / Save / Save to slot / Settings / Quit to title (save, `GameState.reset_state()`, `Sound.reclaim_pool()`, scene reload) / Quit game; tree pauses in single player only; Esc closes an open panel first. `GameState.current_slot`, `save_info`, `latest_slot`, `delete_save`. 14 smoke checks, tour shots `title`, `pause`. Quit to title not exercised in a test (scene reload ends the run))
- [x] Hit reactions: creatures stagger / knockback on heavy hits, flinch animation, armour-break sparks on bosses (S28: tuning in `data/hit_reactions.json`; `Creature._react()`: every hit flinches the body (rock back + head snap, `creature_body.flinch`), heavy hits (>= 12% max HP or >= 25) stagger 0.45 s with knockback away from the attacker (no AI/attacks meanwhile); guardians ignore single hits but 6% of max HP inside 4 s breaks their guard: 1.1 s stagger, no new attacks, `FX.sparks()` spray + shake + "guard breaks!", 8 s cooldown. Co-op puppets flinch locally, the host staggers. District banner moves below the boss bar. 8 smoke checks, tour shots `armour_break`, `sparks` (sparks verified in open ground; at the boss they are partly hidden by its wings))
- [x] Audio mix: music layer (procedural ambient pads per district that swell in combat), ducking under stings, reverb in the Undercroft (S28: `data/music.json` chord loops per biome, synthesised at 11 kHz on a WorkerThreadPool task the first time a biome is heard and crossfaded over 4 s on the Music bus; combat pulse layer (kick + saw bass + ticks) eased in by `main.combat_intensity()` - 1 in a guardian fight, 0.6 while a wild creature hunts the player within 40 m; `sting*` sounds duck Music + Ambience by 12 dB via AudioEffectAmplify; AudioEffectReverb on SFX enabled in the Undercroft. 7 smoke checks. Not listened to (no audio device in the cloud) - a human should check the levels)
- [x] Performance: re-measure the city walk after rivers (S26 saw one 21.9 ms frame) and cache river lookups per chunk if needed (S28: two bench runs, avg 6.9 ms, worst 16.5 / 15.6 ms, 0 frames over budget; no caching needed - see docs/perf.md)

### M10 — Living creatures & polish (added S28)
- [x] Creature rigs: two-segment (knee) legs and a neck joint for quads/bipeds in `creature_body.gd`, so gaits read like the Riftwalker's (stride from speed, run lean); keep `_plant_feet` working on the lower segment (S29: thigh + knee + shin + foot, knees fold on the swing; necks, chest and haunch volumes on quads, glossy eyes with pupils on every body plan; `_plant_feet` still stretches the whole leg. 2 smoke checks, tour shot `creature_closeup`)
- [~] Wing membranes (S29: two-segment flat triangular panels, outer panel lags the stroke and folds back over the body at rest - still no true membrane mesh): replace flat wing boxes (ember drake, glidewing, spire griffon - the "plank" seen in the S28 boss shot) with tapered multi-bone wings and a membrane mesh that folds on the ground
- [ ] Player hit feedback: Riftwalker flinch / stagger pose when hurt, a dodge-roll on a key (stamina, short i-frames) with its own animation
- [ ] Weather VFX polish: rain streaks that follow the camera, puddle sheen on wet ground, snow accumulation tint, lightning flashes with delayed thunder
- [ ] Footstep / slope QA: screenshot footstep puffs and creature feet on a slope (left over from M9 QA), fix what looks wrong
- [ ] Title music + menu sounds: a title pad and hover/confirm sounds on all menu buttons; music volume slider affects it
- [ ] Controller support: gamepad bindings for movement, camera, attack, abilities, interact and the menus (focus navigation)

### M11 — Elemental mana (added S29; the core fantasy: the land's own power fuels magic)
Danger + building + taming/breeding (the ARK half) meets elemental magic drawn from the world
itself to summon, cast and protect (the plane-of-guilds half). Original names only.
- [x] Mana pool: GameState mana (HUD bar), spells cost mana (`data/mana.json`), regen scales with the land: faster in the district whose element matches your Riftwalker (S29: `GameData.element_at`, `GameState.max_mana/mana_regen_at/spend_mana/walker_element`, mana + attunement saved; HUD mana bar takes the land's element colour and pulses on your own element; Q 12 / F 45 mana. 5 smoke checks)
- [ ] Ley springs: glowing elemental wells per district (Verdance / Gloom / Ember / Aether); channel with E for a surge of mana and attunement to that element
- [ ] Summoning: spend mana to call a spirit ally of the local element (glowing, temporary, fights for you)
- [ ] Ward stones: buildable piece that spends stored mana to shield nearby structures from raid damage (dome VFX)
- [ ] Artifacts: each guardian drops a relic for an artifact slot (mana capacity, regen, cheaper spells, element boosts)
- [ ] Citizens: city districts get walking citizens; incursions of wild creatures attack a city and the player defends them for guild reputation

### Graphics pass (S29, owner asked for top-of-the-line visuals)
Verified with **Forward+ screenshots** (lavapipe Vulkan): `apt-get install -y mesa-vulkan-drivers`, then
`VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json xvfb-run -a godot --path . --rendering-driver vulkan -- --shots <dir> <spots>`
(~1 min per shot; the OpenGL path hides SSAO/SSIL/SDFGI/volumetrics, so judge looks on Vulkan).
- [x] Lighting: richer sky (horizon band, Mie glow, self-shadowed clouds, cirrus), warm 2.1 sun, soft PCSS shadows, 4 cascades, SSAO/SSIL/SSR/glow/fog tuning, AgX grading; Settings `quality` 0-3 (ultra = SDFGI + TAA)
- [x] City facades shader (window bays, ledges, pilasters, shopfronts, glossy glass, random night windows)
- [x] Terrain: 4 CC0 ground layers per biome (grass, mud, stony ash, cobbles) + macro variation
- [x] Foliage: lumpy procedural crowns + leaf shading/backlight; 3-blade grass clumps; lumpy boulders
- [x] Character surface detail (scales / chitin / feathers / fabric / leather normal maps, rim, SSS)
- [x] Moonlight from the sky at night (was lighting from below the horizon), moon disc, calmer windows
- [x] Lens post (vignette, edge fringing, sharpen, split-tone); plaza dressing (fountain + shard, waystones with banners, market, lamps, benches)
- [x] Riftwalker model refinement: tapered chest/waist, pointed hood framing a face with eyes, linen tunic vs. coloured hood/cape/mantle, cross-body strap + sigil, buckle, pouch, bracers, gloves, tall boots, two-panel cape
- [x] Far terrain backdrop (`far_terrain.gd`): coarse whole-world mesh built off-thread, hidden within 230 m of the camera, rising into a snow-capped mountain ring past the world edge, own blue haze via shader FOG; camera far 4500 m
- [x] Far city skylines: ~3900 MultiMesh towers (one draw call) over every city chunk, simplified facade + night windows, drawn only beyond 240 m
- [x] Volcanic vents: cinder cones with glowing craters and lit smoke columns in half the volcanic chunks (tour shot `vent`)
- [ ] Next ideas: god rays through jungle canopy, swamp dressing (mangrove roots, hanging moss),  water foam/caustics, imported CC0 character models if a host allows them (kenney.nl returns 403 to scripted downloads)

## Session log
- **S1 (2026-12-18):** research (4 tracks + report), engine pinned, full M1 slice, 30/30 tests, screenshots (tour hero invulnerable; tweak lighting in main.gd `_build_environment`).
- **S1 cont.:** M2 navmesh (Recast) + detour test, heightmap bake, Terrain3D bridge (unverified), voxel Undercroft (38/38 on voxel build), shutdown race fix.
- **S1 cont. 2:** FX upgrade, MultiMesh scatter, Undercroft dark lighting. Asset hosts (Poly Haven, ambientCG, Kenney) were blocked by the environment network policy; an allow request was shown to the owner.
- **S2 (2026-12-20):** both builds green. M3 items 1-2 (rigged characters/creatures) blocked: quaternius.com not on the network allowlist and kenney.nl refuses automated downloads (403) - needs a human download or an allowlisted host. Did M3 textures part 1 (Poly Haven terrain splat) and part 2 (bark/rock/building/roof materials), screenshots refreshed.
- **S3 (2026-12-20):** both builds green; M4 tame hunger + feeding trough, tame inventory / carry weight (8 new smoke checks).
- **S4 (2026-12-21):** both builds green; M4 player carry weight, storage chests, crafting stations (11 new smoke checks).
- **S5 (2026-12-21):** both builds green; M4 doors, gates, slope supports, raids + decay (9 new smoke checks). Noted flaky voxel dig check.
- **S6 (2026-12-21):** both builds green; M4 saddles + mount stamina, 3 quests per guild, Dialogue Manager bridge (9 new smoke checks). M4 complete.
- **S7 (2026-12-21, parent session):** M5 item 2 done in parallel with the builder (who owns item 1). Fixed a shutdown deadlock: nav_manager built BoxMesh resources on a worker thread; now pure-math `box_faces()`. Spell smoke check made robust (counts added nodes). 87/87 (92/92 voxel), 5 clean runs.
- **S7 cont. (owner asked to build boss attacks now):** M5 item 1 done in the parent session: data-driven boss attacks + 12 smoke checks. 99/99 (104/104 voxel), 5 clean runs.
- **S8 (2026-12-23):** both builds green after pulling the parent session's M5 items 1-2; M5 boss camera framing + optional Phantom Camera bridge (6 new smoke checks). M5 complete.
- **S9 (2026-12-23):** fixed the flaky voxel dig check (waits up to 120 frames for the async edit; 3/3 clean runs). M6 settings menu + key rebinding (9 new smoke checks). Real dig-flake cause: Voxel Tools drops edits on blocks not yet editable - `undercroft.can_edit()` now gates dig (no loot for ignored edits), test waits for it (4/4 clean).
- **S10 (2026-12-24):** both builds green; M6 procedural audio (6 new smoke checks). Fixed a 21-AudioStreamWAV leak at exit on the voxel build (Sound.shutdown before quit). One unexplained single failure in 7 voxel runs (not captured; 6 later runs clean) - watch for it.
- **S11 (2026-12-24):** both builds green; M6 behaviour trees + LimboAI bridge (5 new smoke checks). Dig flake round 3: do_sphere pads its area, so `can_edit` margin is now radius+4 and the test retries the dig (5/5 voxel runs clean, no 'Area not editable').
- **S12 (2026-12-24):** both builds green; M6 co-op (8 new smoke checks). M6 complete; added M7 (AAA look & feel).
- **S13 (2026-12-24):** both builds green; M7 sky + lighting pass (5 new smoke checks), plaza/volcanic screenshots refreshed.
- **S14 (2026-12-25):** both builds green; M7 water + lava (4 new smoke checks), 2 new screenshots. Rivers not done (lakes/marsh/lava only) - could be a later item.
- **S15 (2026-12-25):** both builds green; M7 foliage (5 new smoke checks). Screenshot tour crashed with `Illegal instruction` inside Mesa llvmpipe on this container (also on the previous commit, so not caused by the change; LP_NATIVE_VECTOR_WIDTH=128 aborts, softpipe too slow) - grass not visually verified yet. One unreproduced exit-time leak warning (20 objects) in 1 of 5 runs.
- **S16 (2026-12-25):** both builds green; screenshots work again (llvmpipe crash was transient). Grass verified + tuned (jungle 400 / swamp 260 / plaza 70 blades per patch, plaza/city tint), tour spots now step off lakes/lava, all 8 screenshots refreshed. Full tour now exceeds 10 min - shoot in batches (`--shots <dir> a,b`). M7 creature animation polish (6 new smoke checks). Exit-leak warning (20 objects) traced with --verbose to AudioStreamPlaybackWAV/AudioStreamWAV still queued in the audio thread at quit; smoke test now waits 0.25 s after Sound.shutdown() (4/4 clean).
- **S17 (2026-12-25):** both builds green; M7 combat feel (7 new smoke checks); tour gained a `combat` shot (shaders verified on the GLES3 renderer).
- **S18 (2026-12-26):** both builds green; M7 UI polish part 1 (3 new smoke checks). Screenshot tour crashed again with `Illegal instruction` in llvmpipe (also with LP_NATIVE_VECTOR_WIDTH=256) - looks host-dependent; retried twice. UI polish part 2 (minimap + item icons, 4 new smoke checks).
- **S19 (2026-12-26):** both builds green; screenshots still crash (llvmpipe Illegal instruction; LP_NATIVE_VECTOR_WIDTH=128 aborts). M7 performance pass (3 new smoke checks), bench mode + docs/perf.md.
- **S20 (2026-12-26):** both builds green; screenshots work again - theme, compass and minimap verified; checkbox style fixed. Minor: unchecked CheckBox icon is low-contrast on dark panels. M7 co-op depth (4 new smoke checks) - M7 complete; added M8 (living world & depth).
- **S21 (2026-12-26):** both builds green; M8 weather (8 new smoke checks), 3 weather screenshots (overcast + soft particles tuned from the first shots).
- **S22 (2026-12-27):** both builds green; M8 ambient life (6 new smoke checks), 2 screenshots. One shot showed a district banner reading 'Veilmind Syndicate / city' that did not reproduce (banner text was correct on rerun) - keep an eye on it.
- **S23 (2026-12-27):** both builds green; M8 footsteps + dust (5 new smoke checks); fixed an exit leak from never-used pooled puff nodes. M8 co-op ownership (3 new smoke checks; follow-up item added for commands + saving).
- **S24 (2026-12-27):** both builds green; M8 co-op tames part 2 (6 new smoke checks). Owner matching is by display name (Riftwalker name) - two players with the same Riftwalker would share; a real account id would fix that later. M8 staged streaming (1 new smoke check): city walk now 0 frames over budget.
- **S26 (2026-12-27):** both builds green; M8 rivers (6 new smoke checks). Screenshots crashed again (llvmpipe Illegal instruction). City walk bench: 1 frame over budget (21.9 ms) vs 0 last run - re-measure; may be noise or the river lookup in height().
- **S27 (2026-12-27, owner-requested extra run):** both builds green; llvmpipe still crashes. M8 creature legs + boss intros (8 new smoke checks). M8 complete; added M9 (feel & finish). Hardened the boss hazard check (1 failure in 3 voxel runs: earlier attacks could drain the player to a respawn, which refills health). M9 day/night life (5 new smoke checks), creature variety (3 new smoke checks).
- **S28 (2026-12-28, scheduled):** both builds green (224 / 230); screenshots worked again. M9 Visual QA backlog: 3 new tour shots, boss name card placement fix, 4 screenshots added to docs/screenshots. M9 Player model upgrade (7 new smoke checks; 231 / 237). M9 Menus (14 new smoke checks; 245 / 251). M9 Hit reactions (8 new smoke checks; 253 / 259). M9 Performance re-measure: 0 frames over budget, docs/perf.md updated. Tour note: software GL frames are slow, so time-based FX shots slow `Engine.time_scale` briefly. M9 Audio mix (7 new smoke checks; 260 / 266). **M9 complete**; added M10 (living creatures & polish).
- **Next session starts at:** M10 first item "Creature rigs" (rest of M3 is blocked in the cloud: City kits need Blender, not installed; Textures part 3 needs Terrain3D/Material Maker on a dev PC; M3 items 1-2 still blocked on assets; M2 leftovers need a human: run fetch_addons.sh on a dev PC, author Effekseer effects). Previously: M2 first unchecked item. If no Godot on PATH, download 4.7.2 linux zip from GitHub releases (see CLAUDE.md).
