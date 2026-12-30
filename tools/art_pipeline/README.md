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

## Running it

Open `shardbound_art_kaggle.ipynb` on Kaggle and follow the first cell. In short:
GPU T4 x2, internet on, an `HF_TOKEN` (write) secret, and the FLUX.1-schnell
terms accepted on Hugging Face. Test with `LIMIT = 1`, then run everything.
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
| `chunks/<id>/mesh/contact_sheet.png` | all candidates of the chunk side by side |
| `chunks/<id>/<stage>/DONE.json` | marker: item ids, timing, failed candidates |

## Picking and import

Write your choices into `picks.json` (`{"item_id": candidate}`); unlisted
items use candidate 0. The import step is milestone M25 in PROGRESS.md: the
builder downloads the picks into `assets/models/equipment/`, renders the
inventory icons in Godot with the game's own lighting, and records credits.

Until then every item has a model built in code (`scripts/items/armory.gd`, `data/makes.json`) and a
picture of it (`tools/bake_item_icons.gd`). `scripts/items/armory.gd` picks up
`assets/models/equipment/<item id>.glb` by itself when it is there. Entries with `same_as` are drawn
for the item named there (`data/equipment.json`).

## Licenses

| component | license |
|---|---|
| FLUX.1-schnell (weights) | Apache-2.0 (gated: accept terms on Hugging Face) |
| TripoSR (code + weights) | MIT |
| diffusers, transformers, accelerate | Apache-2.0 |
| bitsandbytes | MIT |
| rembg | MIT; its U2-Net model is Apache-2.0 |
| torchmcubes | MIT |
| xatlas-python, trimesh, fast-simplification | MIT |

TripoSR's optional moderngl texture baker is not used.
