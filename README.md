# Shardbound: The Ten Guilds

An open-world **creature-taming survival game** in Godot 4. You play a *Riftwalker*,
a hero who walks between planes, in a city-world split into **ten guild
districts**. Some are dense cityscapes, others are vast jungles, swamps and
volcanic badlands.

* **Early game:** gather, craft, build a base (thatch → wood → stone → metal → aethersteel), knock out and tame creatures, breed them for better stats and mutations.
* **Side quests:** 101 residents ask a favour of their own once they trust you (a pale blue `!`): carry a letter, sit up with somebody, choose. People talk about it afterward.
* **Gear and engrams:** 20 armor sets (ten of them made for a guild), 11 kinds of weapon and tool in five materials, a weapon and a charm or shield for every guild, arrows and bolts, all shown on your character. Every level gives engram points to spend on recipes and spells.
* **Crafting skills:** Weaponsmith, Armorer, Toolwright and Enchanter grow with use. Every piece you make is rolled: a quality, and a modifier on each of its numbers from a range your skill sets. Fine pieces carry bonuses of their own. Take apart what you don't want.
* **World rules:** 24 sliders in the settings (F2) for how the game plays: length of day and night, hunger, taming, breeding, healing, how many and how strong the wild ones are, experience, harvest, prices and more. In `data/world_rules.json`; co-op uses the host's.
* **Food from the wild:** 51 plants to pick and 58 dishes to cook from them: healing, damage, spell power, mana, stamina, armor, protection from fire, gloom and aether, feed for taming. The best dishes need what grows in the hardest country; herbivores eat the plants too ([docs/FOOD.md](docs/FOOD.md)).
* **Veins:** any rock gives stone; rust-streaked ones near home hide some metal. Iron wants a stone pick, rich veins, drake fossils and storm geodes an iron one, Moonsilver an elemental one, fallen stars an aethersteel one (or magic: Stonebreak grows with you, Deepcall opens anything). Aethersteel needs Moonsilver; Starmetal makes finished gear finer (T). All in `data/mining.json`.
* **Magic is earned:** 5 cantrips from the start, 12 spells for engram points, 16 from quests, 10 from the guardians, one from the explorers' notes, 20 more from friendship with the guilds.
* **Weapons in motion:** 15 families of movements, 34 swings. A sword cuts, a dagger stabs, a hammer is brought down with both hands; all of it in one data file, with a studio to tune it ([docs/WEAPON_MOVES.md](docs/WEAPON_MOVES.md)).
* **Money and shops:** 71 shops in the ten towns, each with its keeper, a shelf that changes daily and a purse that empties. Inns let you sleep till morning.
* **Sworn blades:** a beaten bandit may give up and change sides for pay, or for good under *Subdue*.
* **Magic:** 43 spells in six schools. Cantrips light fires, bring water, break rock and fell trees; sorceries take time and hit hard (Bolt, Fireball, Fly, enchanted weapons); high magic slows time, subdues creatures and drains the life out of them.
* **Mid game:** WoW-style quest givers in every guild, reputation, riding and flying mounts.
* **Late game:** earn each guild's sigil and summon its guardian at the altar for a three-phase boss fight.
* **Elemental mana:** the land itself radiates power - Verdance in the jungles, Gloom in the mire, Ember under the mountains, Aether in the guild cities. Mana fuels your spells, summons spirit allies of the local element, charges **ward stones** that shield your base, and is deepened at glowing **ley springs**. Guardians guard **relics** that bend your magic.
* **Danger & mystery:** red-eyed night hunters stalk the wilds after dark, wild incursions storm the cities and their citizens need defending, and ancient ruins hold the memories of the broken Accord. Gather all ten relics, every element and every memory to perform **the Rebinding**.

| | |
|---|---|
| ![title](docs/showcase/title.jpg) | ![plaza](docs/showcase/plaza.jpg) |
| ![jungle](docs/showcase/jungle_thornwild.jpg) | ![river](docs/showcase/river.jpg) |
| ![city](docs/showcase/city_quickgene.jpg) | ![night](docs/showcase/city_night.jpg) |
| ![ley spring](docs/showcase/ley_spring.jpg) | ![vent](docs/showcase/vent.jpg) |
| ![citizens and ward](docs/showcase/citizens.jpg) | ![creatures](docs/showcase/creature_closeup.jpg) |

### What's new (session 38: the bestiary)
- **83 creatures** (was 33), each designed in `docs/BESTIARY.md`: guild beasts, roaming Wilds (wolves, bears, elk, goblin-like Snatchkin, trolls, a heath drake), and the Glassfallen that walk at night (the Faded, Hollow Walkers, glass hounds, shard golems)
- Creatures keep hours: night hunters come out after dark, grazers by day
- Every body is one smooth skinned surface with its own animal proportions, real horns, tusks and antlers, clawed paws, hooves or talons, clawed hands, fangs, fierce brows and eyes that shine in the dark
- Hair-like fur that carries each coat's pattern, baked shading (darker backs, shadowed creases), feathered bird wings, and guardians rebuilt (two true dragons, a walking forest)

## What's new (session 34: art pass)
- The Riftwalker is a skinned, animated character (CC0 Kenney model, idle / walk / run / jump / attack / cast clips) with an original skin per walker
- Trees have leaf-card crowns with an original leaf texture; jungles and swamps grow CC0 fern, reed and flower beds; boulders are scanned CC0 stones
- Thornwild has its own warm colour grade, and the game camera softly blurs the far background

## What's new (sessions 31-33)

* **Every guild has its own look:** creature skins (stripes, plates, glowing cracks and veins...), guild outfits on the envoys (and on you, once a guild trusts you), district props, and per-district light and fog.
* **33 creatures**, 20 of them new: tall wading herons, towering crane spiders, a legless eel, shelled tortoises, fungus-capped toads - plus five new mounts.
* **20 guild spells** learned from reputation (R to cast, K to cycle), each with its own coloured effects.
* **Feel:** lock-on, attack wind-ups you can dodge, creatures that topple when they fall, footprints, harvest sway and leaf fall, speed lines, blinking faces, fur.
* **World:** a world map that fills in as you explore, moon phases, sunlit dust in the jungle, murky marshes, sleeping and grazing herds.
* **Presentation:** photo mode (P), loading screen, framed HUD with a damage trail, interaction prompts, a first-visit fly-over for each district, weather fronts you can see coming.
* **Depth & access:** a bestiary with live 3D portraits (J), recipe cards, combat health bars, first-hour hints, and accessibility options (subtitles for key sounds, colour-blind-safe colours, HUD scale) in Settings (F2).

| | |
|---|---|
| ![inventory](docs/showcase/inventory.jpg) | ![spellbook](docs/showcase/spellbook.jpg) |
| ![crafting](docs/showcase/crafting.jpg) | ![a weaponsmith's shop](docs/showcase/shop.jpg) |
| ![weapons in hand: standing, running, striking](docs/showcase/weapons_in_hand.jpg) | |
| ![armor of the tiers and guilds](docs/showcase/armor_sets.jpg) | ![sworn blades, a partner and the classic model](docs/showcase/company.jpg) |
| ![townsfolk](docs/showcase/people.jpg) | ![high magic](docs/showcase/falling_star.jpg) |
| ![skins](docs/showcase/skins.jpg) | ![new creatures](docs/showcase/roster.jpg) |
| ![guild outfits](docs/showcase/outfits.jpg) | ![guild spells](docs/showcase/spells.jpg) |
| ![photo mode](docs/showcase/photo.jpg) | ![fur](docs/showcase/fur.jpg) |
| ![world map](docs/showcase/world_map.jpg) | ![moon](docs/showcase/moon.jpg) |
| ![grazing and sleeping](docs/showcase/idle_life.jpg) | ![build mode](docs/showcase/build_ghost.jpg) |

*Everything is procedural geometry + CC0 textures (Poly Haven), with item and spell icons from game-icons.net (CC BY 3.0, see [assets/CREDITS.md](assets/CREDITS.md)); screenshots are the Forward+ renderer.* Before / after the S29 graphics pass: [docs/screenshots/s29_before_after.jpg](docs/screenshots/s29_before_after.jpg)

## Run it
1. Install **Godot 4.7.2** (standard build): https://godotengine.org/download/archive/4.7.2-stable/
2. Open `project.godot`, press **F5**.
3. Optional native addons (Terrain3D, Effekseer, Voxel Tools): `bash tools/fetch_addons.sh`.
   The game runs without them.

Headless test: `godot --headless --path . -- --smoke` (or its two halves at the same time: `-- --smoke --core` and `-- --gear`)

Quick test of gear, crafting, shops and magic only: `godot --headless --path . -- --gear`

**Runs slowly?** Settings (F2) > Graphics is on Automatic and eases itself. *Test this computer* there tries every setting and picks the best that holds 60 frames a second.

## Controls
| Key | Action |
|---|---|
| WASD / Shift / Space | move / sprint / jump (fly up when riding a flyer, Ctrl down) |
| Mouse, LMB | look, attack / harvest |
| E | talk to NPC, feed unconscious creature, ride / dismount tame |
| Q / F | Riftwalker spell / ultimate (cost mana) |
| Z / Y / Alt | summon an elemental spirit / swap relic / dodge roll |
| 1–6, X | equip tool, eat (drinks a Mana Draught when mana is low) |
| G / H | nearest tame: follow↔stay / breeding on↔off |
| B | build mode — `[` `]` piece, T tier, R rotate, LMB place, X demolish |
| I / C / O / L | inventory and character / crafting / engrams / spellbook (tabs of one menu, with map and quests) |
| 7 8 9 0 | cast the four spells at hand; same key again or a dodge breaks off a casting |
| T, right mouse | hold T and point: spell wheel; right mouse button casts the spell it points at |
| X `,` `.` `/` | the four quick food slots |
| in the inventory | hover and press R repair, T temper with Starmetal, Z take apart, X drop, 1–4 food on a quick key, 2–6 weapon on a key |
| J / F1 | quest log + journal + bestiary / controls |
| F5 / F9 / Tab / Esc | save / load / free the mouse / pause menu |
| R / K | cast your equipped guild spell / cycle the ones you know (learned from guild reputation: 10 and 30) |
| Middle mouse | lock on to the creature ahead (camera frames it, you strafe around it); again to release |
| M | world map (explored areas, altars, envoys, ley springs, your builds and tames) |
| P | photo mode (free camera, depth of field, exposure, time of day; Enter / F12 saves a PNG) |
| Gamepad | sticks move + look, A jump, B dodge, X interact, Y summon, LB/RB spells, RT attack, LT sprint, R-stick click lock-on, Start pause |

## Taming & breeding
1. Hit a creature with fists, a **Wooden Club** or **Tranq Crossbow** (torpor) — or Seren's *Slumber Wave* — until it is unconscious.
2. Press **E** to feed it. Favourite food ×2 (for plant-eaters a plant of the wild, see [docs/FOOD.md](docs/FOOD.md)), cooked mash ×2 to ×3.5, **Guild Kibble** ×3. Narcoberries keep it asleep.
3. Tamed: G follow/stay, E to ride (rideable species).
4. Breeding: a male + female of the same species, **H** on both, keep them within 12 m. Babies inherit each stat from either parent (55% chance of the better one) with a **7.3% mutation** chance (+2 points, colour shift).

## Playtest bots

Three scripted testers start a new game and live in the world for five in-game
days (four hours of game time). Each has a goal:

| Tester | Goal | Script |
|---|---|---|
| Mike | beat every guild guardian, with creatures strong enough to help | `tests/playtest/mike.gd` |
| Lauren | capture, breed and chase mutations; keeps `playtest/mutations_log.md` | `tests/playtest/lauren.gd` |
| Jared | the best equipment and the most skill | `tests/playtest/jared.gd` |
| Chad (on call) | the most money | `tests/playtest/chad.gd` |
| Beth (on call) | a base, a farm and a massive creature army | `tests/playtest/beth.gd` |

They report what breaks on a chat board that carries over between rounds, with
the in-game time on every post, and say once a day how their goal is going.

```bash
python3 tools/playtest.py run --godot <path to Godot 4.7.2>   # one round
python3 tools/playtest.py run --testers Chad,Beth --days 4 --blind      # only these two, four days, no pictures
python3 tools/playtest.py resolve <id> fixed --note "..."      # or: resolve <id> false-alarm
python3 tools/playtest.py board                                # live board at http://127.0.0.1:8765
```

- The testers are never told how long the test lasts. A referee (`clock.gd`)
  stops them and records what each one did, made, gathered and who they met.
- Testing pauses until every bug is resolved and pushed. A round is clean when
  no bug was found; three clean rounds in a row is the goal (`rounds.json`).
- A tester whose game crashes is restarted from the last save. The third crash
  of any tester stops all of them until it is fixed.
- Output is in `playtest/`: `board.jsonl`, `bugs.json`, `rounds.json`,
  `REPORT.md`, `mutations_log.md` and `board.html` (the board without a server). Each tester saves
  into its own folder under `playtest/runs/`, never into your save.
- Goals and what each one likes to do besides: `tests/playtest/testers.json`.
- They use the real keys and clicks and are given no items, levels or health.
  A stuck tester may be moved a few metres (counted in the report). Physics
  runs at 30 steps a second to go faster, and the clock waits for the ground to
  load. They are scripts, not people: they find broken things, not whether the
  game is fun.

### What the testers see

With a screen (on a Linux machine without one, install `xvfb`) the testers take
pictures of what their walker sees: on arriving somewhere, after dying, in the
starter books and every few minutes. Each picture is checked for a character
you can't see, HUD text on top of other HUD, missing textures and a blank
screen. Pictures are in `playtest/runs/run_NNN/shots/<tester>/`, with
`shots.jsonl` saying when and where each was taken. `--blind` turns this off.

Describing what else looks wrong takes judgement:

```bash
python3 tools/playtest.py run --describe        # Claude looks through the pictures (pip install anthropic; billed)
python3 tools/playtest.py glitch <picture.png> "what you see"   # or file one yourself
```

## Layout
```
data/          all content (guilds, creatures, bosses, items, recipes, quests, heroes) - edit freely
scripts/autoload  GameData (content + world math), GameState (progress + save), Events, FX
scripts/world  main scene, terrain streaming + scatter, harvestables
scripts/player player, build system, build pieces
scripts/creatures  creature AI / taming / breeding, procedural bodies, spawner
scripts/npc, boss, ui  quest givers, altars + bosses, HUD
tests/         headless smoke test, screenshot tour
docs/WEAPON_MOVES.md  how weapons are held and swung; adding models and swings
docs/research  deep-research report on 3k★+ GitHub repos for the asset pipeline
PROGRESS.md    the save point / roadmap
```

## About the setting
Guilds, characters and creatures are **original** and live in `data/*.json`.
The design borrows the *shape* of a ten-guild city world and of plane-walking
heroes without using Magic: The Gathering names, characters or art — that IP
belongs to Wizards of the Coast. See the report's licensing section.
