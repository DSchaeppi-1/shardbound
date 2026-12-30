# Art pipeline: equipment concept art and 3D models (Kaggle, free 2x T4)

Makes painterly concept images and textured, game-ready 3D models (GLB) for
every item in `data/equipment.json`: 60 weapons, 12 tools, 75 armor pieces,
8 ammo bundles, 10 guild offhands and 25 saddles (190 items). Each item gets
2 candidates; you pick one per item from the contact sheets.

## How it works

```
data/equipment.json ──build_roster.py──┐ (edit the design tables, rerun)
                                       ▼
                     make_chunks.py → chunks/chunk_000..031.json (6 items each)
                                       ▼
Kaggle notebook ─ run_kaggle.py ─┬─ GPU 1: embed (T5 + CLIP prompts) → mesh (TripoSR)
                                 └─ GPU 0: img  (FLUX.1-schnell, 2 per item)
                                       ▼
            private Hugging Face dataset: chunks/<id>/img/, chunks/<id>/mesh/
```

* **Chunks are the save unit.** A stage's results go to Hugging Face as soon as
  the chunk is done, with a `DONE.json` marker uploaded last. Running the
  notebook again skips every chunk with a marker, so a quota cut-off loses only
  the chunk in progress (about 6-10 minutes of work).
* **GPU 0** runs FLUX.1-schnell with a 4-bit (NF4) transformer, 4 steps at
  768 px. The fp32 VAE avoids fp16 overflow on the T4.
* **GPU 1** first encodes all prompts (T5 in bf16 if the GPU supports it,
  otherwise fp32 on the CPU; fp16 text encoders degrade FLUX images). It then
  builds the meshes with TripoSR: background removal, marching cubes at 256,
  quadric decimation (4-9k triangles by item type), xatlas UV unwrap, and a
  **CPU texture bake** at 1024 px with no OpenGL. TripoSR's own `--bake-texture`
  needs an EGL context, which hosted notebooks often can't create.
* Every model is centred and scaled to fit 1 unit (longest side). The import
  step fixes the orientation and scales each item type.

## Art direction (set before generating)

Prompts are built as **subject, craftsmanship, materials, style**. Subject and
craftsmanship come first because FLUX's CLIP encoder reads only the first ~77
tokens, and schnell ignores negative prompts, so "plain" has to be said in
positive words.

* **Craftsmanship ladder** (`CRAFT` in `build_roster.py`): one rung per tier,
  from *"crude and purely functional, the simplest possible form, made by an
  unskilled hand"* (Primitive) up to *"transcendent masterpiece, divinely
  inspired work that only the greatest artisans could achieve"* (Aethersteel).
  Guild gear uses a prouder rung (`GUILD_CRAFT`).
* **Plain archetypes** (`PLAIN`): Primitive items are described as the
  bare-minimum object. The Wooden Club is *"one thick length of hardwood, wider
  and heavier at the striking end"*; a primitive sword is a hardwood paddle with
  flint chips.
* **Detail follows the ladder**: about 3k triangles and a 512 px texture at
  Primitive, up to about 9.6k triangles and 1024 px at Aethersteel.
* **Per-item overrides** in `art_overrides.json`: `subject`, `craft`,
  `materials`, `detail`, `tex`, or a full `prompt`. No code changes needed.
* **Review before spending GPU**: `prompt_review.md` lists every prompt by tier.
* **Matches the game**: the style ending asks for a stylized, chunky, toy-like
  look with smooth surfaces and soft hand-painted colours, like the existing
  characters and icons. Chunky shapes also rebuild much better in TripoSR than
  thin, realistic ones. Objects are described as "floating in empty space":
  "displayed alone" invited display stands, and FLUX has no negative prompt.
* **Meshes only where they're used** (`MESH_KINDS`): weapons, tools, ammo and
  offhands get a 3D model. Armor and saddles are worn, and the game builds them
  fitted to the rig, so they get concept art and icons only. Override per item
  with `"mesh": true` in `art_overrides.json`.
* **Cartoon finish on the 3D models**: TripoSR's colours come out darker,
  greyer and noisier than the concept, and its surfaces are lumpy. Each mesh
  gets Taubin smoothing (`--smooth 10`), and its texture gets a colour pass built
  from its own concept image (`bake.Toon`): colours matched to the concept,
  noise removed, then pulled towards an 8-colour palette from the concept for
  a soft cel look (`--no-toon` turns it off).
* **Icons for everything**: the mesh stage cuts each concept image out of its
  background into a 256 px transparent `<item>_c<k>_icon.png`.
* **Style probe**: `PROBE = True` in the notebook renders 3 chunks (about 10 GPU
  minutes): the club and a sword at every tier, a helm at every tier, and the
  hard cases (bow, shield, hanging lantern, pick, staff, saddle).

After any change: `python3 tools/art_pipeline/build_roster.py && python3 tools/art_pipeline/make_chunks.py`,
then commit and push. Each item carries a fingerprint of its prompt and
settings, so the next run regenerates only the chunks whose prompts changed.
Everything else is skipped.

## Running it

Open `shardbound_art_kaggle.ipynb` on Kaggle and follow the first cell. In short:
GPU T4 x2, internet on, an `HF_TOKEN` (write) secret, and the FLUX.1-schnell
terms accepted on Hugging Face. Start with the style probe (`PROBE = True`), then run everything.
The same notebook also runs on Colab with one GPU: the stages then run one
after another.

Expected time on 2x T4: roughly 3-4 hours for all 190 items at 2 candidates.
That fits one 12-hour Kaggle session. The free tier has about 30 GPU-hours a week.

Local plumbing test (no GPU, no models, no network):

```bash
python3 tools/art_pipeline/run_kaggle.py --store local:/tmp/art-store --work /tmp/art-work --limit 2 --fake
```

## Outputs (per chunk, on Hugging Face)

| path | what |
|---|---|
| `chunks/<id>/img/<item>_c<k>.png` | concept image, candidate k |
| `chunks/<id>/mesh/<item>_c<k>.glb` | textured model (1024 px baked texture) |
| `chunks/<id>/mesh/<item>_c<k>_preview.png` | quick render of the model |
| `chunks/<id>/mesh/<item>_c<k>_icon.png` | 256 px transparent icon cut from the concept |
| `chunks/<id>/mesh/contact_sheet.png` | all candidates of the chunk side by side |
| `chunks/<id>/<stage>/DONE.json` | marker: item ids, timing, failed candidates |

## Picking and import

Write your choices into `picks.json` (`{"item_id": candidate}`); unlisted
items use candidate 0. Use `-1` to keep the game's own code-built model for an item
(the icon still comes from candidate 0, or `{"item_id": {"model": -1, "icon": 1}}`). The import step is milestone M25 in PROGRESS.md: the
builder downloads the picks into `assets/models/equipment/`, renders the
inventory icons in Godot with the game's own lighting, and records credits.

Until then every item has a model built in code (`scripts/items/armory.gd`, `data/makes.json`) and a
picture of it (`tools/bake_item_icons.gd`). `scripts/items/armory.gd` picks up
`assets/models/equipment/<item id>.glb` by itself when it is there. Entries with `same_as` are drawn
for the item named there (`data/equipment.json`).

**Which way round:** longest side along +Z with the blade or head at the +Z end, cutting edge towards +X. The game brings a
model to the length of its kind and lays it in the fist; if one lies wrong, a line in `data/weapon_moves.json` turns it. See
`docs/WEAPON_MOVES.md`.

## Licenses

| component | license |
|---|---|
| FLUX.1-schnell (weights) | Apache-2.0 (gated: accept terms on Hugging Face) |
| TripoSR (code + weights) | MIT |
| diffusers, transformers, accelerate | Apache-2.0 |
| bitsandbytes | MIT |
| rembg | MIT; its U2-Net model is Apache-2.0 |
| scikit-image (marching cubes, replaces torchmcubes) | BSD-3 |
| xatlas-python, trimesh, fast-simplification | MIT |

TripoSR's optional moderngl texture baker is not used.
