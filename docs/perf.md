# Performance notes

Budget: **60 fps = 16.7 ms per frame** on the target PC. GPU cost can't be measured in the
cloud (headless uses the dummy renderer, and llvmpipe is a software rasteriser), so these numbers
cover what the game's own code controls: scripts, physics, streaming.

Reproduce: `godot --headless --path . -- --bench /tmp/bench.json` (about 5 minutes).

## Steady state (S19, 2026-12-26, cloud Xeon 2.6 GHz, headless)

Measured after 420 settle frames, averaged over 240 frames:

| Spot | process ms (avg / worst) | physics ms | nodes | creatures | grass blades |
|---|---|---|---|---|---|
| Plaza | 1.15 / 2.07 | 1.18 | 4,885 | 4 | 3,430 |
| Azure Concord (city) | 1.73 / 1.77 | 1.72 | 6,605 | 10 | 1,436 |
| Thornwild (jungle) | 1.75 / 1.91 | 2.31 | 8,078 | 14 | 19,514 |
| Cinderhorde (volcanic) | 1.55 / 1.66 | 1.71 | 5,179 | 9 | 944 |

## Walking (hitches)

The walk run sprints 300 m through a city at 10 m/s, in fixed 1/60 s steps (1,800 frames).

| Change | avg ms | worst ms | frames over 16.7 ms |
|---|---|---|---|
| Before S19 (max 2 chunk builds per frame) | 6.94 | 25.5 | 7 |
| Chunk building under a 6 ms time budget | 6.90 | 18.4 | 1 |
| + two-stage chunks (ground, then scatter) + prop-texture warm-up (S25) | 6.91 | 15.7 | **0** |
| Re-measured after rivers, the Riftwalker rig, hit reactions, menus (S28, two runs) | 6.92 / 6.91 | 16.5 / 15.6 | **0** / **0** |

S26 saw a single 21.9 ms frame right after rivers landed; two S28 runs show none, so river
lookups are not cached per chunk (the 40 m `_river_grid` already limits each query to a few
segments). Worst frame is within 0.2 ms of budget: the next heavy feature added to chunk
building should get its own stage.

Measured stage costs for a city chunk (S25): ground mesh + collider ~4 ms, scatter + buildings
~1.7 ms. The first city chunk's scatter took ~107 ms, because the plaster and roof textures were
decoded the first time they were used. They now load during startup instead. Each chunk's second
stage (scatter + fluid) runs in a later budget slot, so ground and buildings never land in the same
frame.

## Teleports

A teleport rebuilds the 49-patch grass ring. Building all of it at once caused a **427 ms** frame
in the jungle. Now only the 3x3 patches under the player build at once (about 50 ms) and the rest
streams in over the following frames.

## GPU-side settings (data/lod.json)

These need a real GPU to measure:

- Every scatter batch has a visibility range: trees 320 m, rocks 150 m, bushes 130 m.
- Bushes, rocks and crystals don't cast sun shadows.
- Building window strips fade out at 240 m, water and lava at 420 m.
- Creature name tags fade out at 45 m.
- Grass already fades out at its ring edge, about 42 m.

## S29 re-measure (after the graphics pass, mana, citizens, far terrain, skyline)

| Spot | process ms avg (worst) | physics ms | nodes |
|---|---|---|---|
| plaza (first spot: includes start-up streaming) | 9.63 (26.2) | 0.91 | 6398 |
| city_azure | 2.38 | 1.39 | 8882 |
| jungle_thornwild | 2.29 | 1.69 | 9733 |
| volcanic_cinder | 1.83 | 1.32 | 6769 |
| city walk (1800 frames) | 6.92 avg, 20.8 worst, **1** frame over 16.7 ms | | |

A frame-by-frame trace at the plaza shows the heavy frames (15-48 ms) are all in the first
~3.5 s (initial chunk + denser grass streaming, behind the title screen in a real start); after
that process time is 1-3 ms. The far terrain + skyline worker finishes in under a second. The
bench's 420-frame settle is now too short for the plaza spot - raise it before comparing again.

### S29 end of session (plaza settle doubled in tests/bench.gd; NPC rigs animate only within 70 m, far ley springs skip their pulse)

| Spot | process ms avg (worst) |
|---|---|
| plaza | 2.29 (3.18) |
| city_azure | 3.29 (3.61) |
| jungle_thornwild | 2.84 (2.87) |
| volcanic_cinder | 2.46 (2.48) |
| city walk | 6.94 avg, 20.4 worst, **2** frames over 16.7 ms (chunk streaming; was 0-1) |

Citizens now spawn one rig per 0.15 s (was up to 4 in a frame); a following run still showed 3
frames over (27 ms worst), so the walk spikes vary 1-3 per run and are not (only) citizens.
Frame-by-frame profiling (bench now prints streamer / grass / citizens time for every frame
over budget) showed two causes: (1) a chunk build and a grass patch build landing in the same
frame (~7 + ~7 ms) and (2) frames where several far chunks were freed at once (thousands of nodes,
outside every system's own timer). Fixes: grass yields its patch slot when the streamer already
spent > 4 ms, grass colour is computed per patch instead of per blade, and the streamer frees at
most one far chunk per frame and never on a frame that built one.
**Result: city walk 6.92 ms avg, 15-18 ms worst, 0-1 frames over 16.7 ms per run** (grass may yield at most 3 frames in a row, so it can't starve; the occasional forced patch build (~7.6 ms) can still meet a chunk build - now fixed: grass patches sample a 7x7 height/water grid on the terrain's 2 m vertex spacing and interpolate per blade (~100 lookups per patch instead of ~4 per blade; exact water check kept for shore cells). **Latest run: 0 frames over, worst 15.6 ms.**)

### Azure Concord architecture (2026-12-28, headless, old and new versions run alternately, 2 runs each)

| | city walk avg | worst | frames over 16.7 ms | nodes at city_azure |
|---|---|---|---|---|
| before | 6.97 / 7.00 ms | 21.0 / 26.1 | 10 / 10 | ~9950 |
| after | 6.94 / 6.96 ms | 19.3 / 24.0 | 4 / 7 | ~10920 |

Slowest Concord chunk's buildings: 2.8 ms. Headless measures script + streaming only; GPU cost is not measured.

### S31 re-measure (after M13-M17: shafts, water caustics, faces, fur, motes, footprints, idle life, lock-on, loot pillars; plus M15 Azure architecture)

One headless run, nothing else running in the container:

| Spot | process ms avg (worst) | physics ms | nodes |
|---|---|---|---|
| plaza | 3.85 (14.94) | 1.11 | 7259 |
| city_azure | 4.10 (4.28) | 3.61 | 10948 |
| jungle_thornwild | 3.02 (3.09) | 2.28 | 11689 |
| volcanic_cinder | 2.94 (12.99) | 1.59 | 7742 |
| city walk | 6.94 avg, 23.1 worst, **2** frames over 16.7 ms | | |

Both over-budget walk frames are the chunk streamer alone (13.3 and 15.3 ms; grass 0, citizens
< 1 ms): one city chunk's build now costs more than the 6 ms budget, and the streamer always
builds at least one. Next step: give city buildings (incl. the new architecture pieces) their
own stage after scatter, so a chunk spreads over three budget slots. Steady-state process time is
~0.5-1.5 ms higher than S29's end; fur shells, motes, caustics and pillars are GPU-side and not
measured here.

### Skyforge architecture (2026-12-28, headless, old and new versions run alternately, 2 runs each)

| | city_skyforge process avg | nodes | city walk avg | frames over 16.7 ms |
|---|---|---|---|---|
| before | 3.84 / 4.67 ms | ~10620 | 6.96 / 6.99 ms | 6 / 8 |
| after | 4.30 / 3.77 ms | ~10890 | 6.91 / 6.93 ms | 1 / 2 |

No difference beyond run-to-run noise (the city walk does not cross Skyforge). GPU cost is not measured.

### S33: city buildings in their own chunk slot

City chunks now build in three budget slots (ground -> buildings + guild architecture -> trees,
rocks, props, fluid; the RNG state is carried over, so the layout is unchanged), and the streamer
starts another chunk only while under half its 6 ms budget. Two runs:

| | city walk avg | worst | frames over 16.7 ms | streamer share of the spikes |
|---|---|---|---|---|
| S31 | 6.94 | 23.1 | 2 | 13.3 / 15.3 ms |
| S33 run 1 | 6.93 | 26.9 | 2 | 0.1 / 0.1 ms |
| S33 run 2 | 6.93 | 16.6 | **0** | - |

The streamer no longer causes the walk spikes. Run 1's two remaining spikes (24-27 ms) are outside
the streamer, grass and citizens timers (physics 4 ms) - likely a creature spawn building its rig;
next suspect to profile. Steady state at skyforge / jungle / volcanic is unchanged (3.2-3.9 ms).
The plaza and city_azure averages (8-12 ms) come right after long teleports: with city chunks
spread over three slots the area is still streaming inside the bench's settle window, so those two
numbers are not comparable to S31's until the settle is lengthened.

### S33: ground mesh + collider data built on the worker

Per-phase timing (bench now prints `chunk phases worst ms` and per-system averages per spot) showed
the remaining walk spikes were the **ground** slot: up to 13 ms for one chunk's mesh (1,089 vertex
colour / layer lookups) and its 65 x 65 collider upsample, in GDScript on the main thread. Both are
pure data, so `_ground_data` now runs on the sampling worker; the main thread only commits the
arrays and the HeightMapShape3D.

| | worst ground slot | city walk worst | frames over 16.7 ms |
|---|---|---|---|
| before | 13.2 ms | 15.5-35.5 ms | 0-3 per run |
| after (3 runs) | 0.8-0.9 ms | 12.2 / 16.7 / 11.6 ms | **0 / 0 / 0** |

Remaining worst slots: a whole non-city chunk's scatter ("all", 6.7-8.3 ms), city buildings 4.3-4.8 ms,
the rest 2.9-3.0 ms. The plaza spot's high average was start-up streaming still settling (an A/B
with envoys, ley springs, creatures or the HUD switched off reads 3.2-3.5 ms a minute later),
so its settle is now 4x SETTLE.

## S34 (2026-12-29): CC0 ground plants
Poly Haven fern / reed / flower beds (`scripts/world/ground_plants.gd`). First version pushed the worst
"all" scatter slot from ~8 to 13.7-14.5 ms: ~800 analytic `GameData.height` / `fluid_at` calls per jungle
chunk. Now: fluid + slope checked once per bed, plant heights read bilinearly from the chunk's sampled grid
(`streamer.grid_height`), tinted meshes built at start. Result over 4 runs: "all" 7.8 ms, plants worst 2.4 ms,
city walk 0 / 0 / 1 / 0 frames over 16.7 ms (the one was 16.9 ms; worst otherwise 12.8-16.0 ms).
Plants cast no shadows, use runtime LODs (ImporterMesh.generate_lods) and a 75 m range; 1 draw per kind per chunk.

## 2026-12-30: gear, magic, varied people, shops
Compared with commit 3b63765 (before all of it), same machine, headless, median of 200 frames, two runs each:
Cinderhorde 6.88 / 6.91 -> 6.89 / 6.90 ms, Azure Concord 6.95 / 6.96 -> 6.92 / 6.90 ms; city walk average 7.4-7.5 ms before and
after. (`TIME_PROCESS`, which `--bench` averages, jumps between 9 and 30 ms from run to run: compare medians.)
Draw calls in four views of Thornwild: 683 / 236 / 525 / 525 -> 685 / 242 / 508 / 528. Hard armor parts are joined to one mesh a
bone (`skinned_body.gd` `_joined`), weapons are one shared mesh each (`armory.gd`). Not measured on a real graphics card:
`frame_keeper.gd` eases the graphics below 42 frames a second, and Settings > Graphics has a test.

## S51 (2026-12-31): first-use loads and herds
The city walk bench had grown to **192 ms** worst, 55 frames over 16.7 ms (chunk slots: "all" 179 ms, "city" 82 ms).
Each temple's first build read its stained glass and the wall textures in one frame (40-114 ms; the same temple
built again: 2-13 ms), and the first camp town compiled its builder script (~100 ms). Now `Civic.prefetch()` asks
the loader threads for those ~45 textures when the world opens, and `Village.warm()` loads every town builder
at start. Herds arrived all at once (a creature costs 3-15 ms to put together, a herd of three 30 ms); they now
join one a frame (`creature_spawner.gd` `herd_queue`).

| | chunk slot worst (all / city) | city walk worst | avg | frames over 16.7 ms |
|---|---|---|---|---|
| before | 179 / 82 ms | 192 ms | 9.3 ms | 55 |
| textures + builders | 27-30 / 17-21 ms | 25-35 ms | 8.9 ms | 48-61 |
| + herds one a frame | 36 / 17 ms | 22 ms | 7.6 ms | 16 |

Left: the single creature spawn (3-15 ms, `creature.gd` `_build`) is most of the remaining spikes.

## S52 (2026-12-31): shared horn meshes
A warm creature spawn cost ~8.7 ms: body parts 5.4 ms (of which 2.7 ms were ~13 `horn_mesh` calls, SurfaceTool
in GDScript), extras 1.1 ms, smooth skin 1.2 ms. `horn_mesh` is a pure function of its inputs, so it is cached
(capped at 2,000 meshes): spawn 5.8 ms. City walk: avg 7.0 ms, worst 20.4 ms, **2 frames over 16.7 ms** (was 16).
Both left were citizens (a skinned rig, 7-13 ms).

## S53 (2026-12-31): townspeople
A citizen cost ~20 ms to build (headless, warm): the skinned body first built the whole primitive rig of
its parent class and freed it (~4 ms), and read its shader and two textures again whenever the last
townsperson had gone (~8 ms). The model scene was unloaded the same way, so `Wardrobe.shaped` (cached by
mesh RID) missed every time and its cache grew. Now `build_mats` only, and the shader, textures and model
scenes are held: **4.9 ms**. City walk (2 runs): avg 7.3 ms, worst 23 ms, 2 and 4 frames over 16.7 ms,
every one a single creature spawn (5-9 ms).

## S54 (2026-12-31): shared primitives, and a slower container
Creature capsules and spheres are shared by size (`creature_body.gd` `_prims`): a warm spawn of each of the 83
kinds 7.6 -> 6.2 ms. This run's container was slower: the same code with the change stashed read avg 10.8 ms,
worst 55.7 ms, 69 frames over (the last run's container: 7.3 ms, 2-4 over). Here frames hold at ~19 ms once
30 creatures are about (TIME_PHYSICS ~9 ms + TIME_PROCESS ~11 ms), so on slower CPUs the steady cost of the
wild creatures is the budget. Compare benches only A/B on one container.

## S55 (2027-01-01): far creatures at a lower rate
Wild creatures that wander with no target 40 m or more from the walker run their pose, hp bar, steps and walk
cycle every 3rd physics tick with the time summed, staggered per creature (`creature.gd` `_far_lod`); movement
and decisions stay every tick. A/B on one container: avg 7.12 -> 6.93 ms, worst 19.3 -> 15.9 ms, 4 -> 0 frames
over. Three more runs with it: 1 / 4 / 3 over (worst 19.9 / 28.7 / 19.8 ms). Left: city chunk stages in the
streamer (6-10 ms a slot) and the odd spawn.

## S56 (2027-01-01): city stage split, smooth skins read ahead; where this leaves the budget
The city chunk stage (street blocks + planned town buildings + civic in one slot, worst 14.7 ms) is now two:
street blocks (worst 5.0-6.5 ms), then the town houses, temple, hall and square (worst 11.7 ms), then the rest.
Each kind's baked smooth skin (93 meshes, 19 MB) was read in the frame of its first spawn (~30 ms); the loader
threads now read them when the world opens (`smooth_body.gd` `prefetch`).

Headless, the same code reads avg 7.0-9.8 ms and 0-25 frames over 16.7 ms from one container to the next, so
only A/B runs on one container mean anything. One-off hitches are gone from the walk (S51: 192 ms); what is left
over budget is steady load: ~30 wild creatures and their physics, near 17-20 ms a frame on the slower containers.

For the real-GPU test (owner's machine, Forward+, Windows build):
- sprint through a city with ~30 wild creatures about (the bench walk: `--bench`), note the frame graph;
- the first visit to a temple of each guild (glass and wall textures are read ahead; check no hitch);
- the first spawn of a new kind (smooth skins are read ahead; check no hitch);
- fast travel into a city and the first seconds after it;
- that `frame_keeper.gd` eases the graphics below 42 fps and recovers.

S57 correction: the smooth-skin read-ahead is taken back. Meshes made on a loader thread while the main thread
made others raced in the renderer's mesh store ("Initializing already initialized RID"; the voxel smoke run
failed to start). A kind's first spawn reads its smooth skin again (~30 ms). Temple textures are still read
ahead on loader threads in the game; headless runs read them on the main thread (~0.5 s at start).
