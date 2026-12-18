# Shardbound: The Ten Guilds

An open-world **creature-taming survival game** in Godot 4. You play a *Riftwalker*,
a hero who walks between planes, in a city-world split into **ten guild
districts**. Some are dense cityscapes, others are vast jungles, swamps and
volcanic badlands.

* **Early game:** gather, craft, build a base (thatch → wood → stone → metal → aethersteel), knock out and tame creatures, breed them for better stats and mutations.
* **Mid game:** WoW-style quest givers in every guild, reputation, riding and flying mounts.
* **Late game:** earn each guild's sigil and summon its guardian at the altar for a three-phase boss fight.

| | |
|---|---|
| ![jungle](docs/screenshots/jungle_thornwild.png) | ![boss](docs/screenshots/boss_cinder_tyrant.png) |
| ![city](docs/screenshots/city_azure.png) | ![plaza](docs/screenshots/plaza.png) |

*Placeholder primitives; real assets arrive in milestone M3.*

## Run it
1. Install **Godot 4.7.2** (standard build): https://godotengine.org/download/archive/4.7.2-stable/
2. Open `project.godot`, press **F5**.
3. Optional native addons (Terrain3D, Effekseer, Voxel Tools): `bash tools/fetch_addons.sh`.
   The game runs without them.

Headless test: `godot --headless --path . -- --smoke`

## Controls
| Key | Action |
|---|---|
| WASD / Shift / Space | move / sprint / jump (fly up when riding a flyer, Ctrl down) |
| Mouse, LMB | look, attack / harvest |
| E | talk to NPC, feed unconscious creature, ride / dismount tame |
| Q / F | Riftwalker spell / ultimate |
| 1–6, X | equip tool, eat |
| G / H | nearest tame: follow↔stay / breeding on↔off |
| B | build mode — `[` `]` piece, T tier, R rotate, LMB place, X demolish |
| C / J / F1 | crafting & inventory / quest log / controls |
| F5 / F9 / Tab | save / load / free the mouse |

## Taming & breeding
1. Hit a creature with fists, a **Wooden Club** or **Tranq Crossbow** (torpor) — or Seren's *Lull* — until it is unconscious.
2. Press **E** to feed it. Favourite food ×2, **Guild Kibble** ×3. Narcoberries keep it asleep.
3. Tamed: G follow/stay, E to ride (rideable species).
4. Breeding: a male + female of the same species, **H** on both, keep them within 12 m. Babies inherit each stat from either parent (55% chance of the better one) with a **7.3% mutation** chance (+2 points, colour shift).

## Layout
```
data/          all content (guilds, creatures, bosses, items, recipes, quests, heroes) - edit freely
scripts/autoload  GameData (content + world math), GameState (progress + save), Events, FX
scripts/world  main scene, terrain streaming + scatter, harvestables
scripts/player player, build system, build pieces
scripts/creatures  creature AI / taming / breeding, procedural bodies, spawner
scripts/npc, boss, ui  quest givers, altars + bosses, HUD
tests/         headless smoke test, screenshot tour
docs/research  deep-research report on 3k★+ GitHub repos for the asset pipeline
PROGRESS.md    the save point / roadmap
```

## About the setting
Guilds, characters and creatures are **original** and live in `data/*.json`.
The design borrows the *shape* of a ten-guild city world and of plane-walking
heroes without using Magic: The Gathering names, characters or art — that IP
belongs to Wizards of the Coast. See the report's licensing section.
