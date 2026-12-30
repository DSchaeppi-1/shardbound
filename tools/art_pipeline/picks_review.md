# First-pass picks: review notes (Claude, 2026-12-30)

All 190 items have a pick in `picks.json`, made by looking at the 32 contact
sheets on Hugging Face (`Chonqueee/shardbound-art`, `chunks/<id>/mesh/contact_sheet.png`).
Change any pick by editing the number (0 or 1).

## Overall
* **Concept art and icons are strong almost everywhere.** All 100 armor and
  saddle icons are usable, and the craftsmanship ladder reads clearly from
  Primitive to Aethersteel.
* **3D models:** 67 of 90 meshed items have a usable model. Thin weapons
  (swords, spears, daggers, axes, picks, staves) came out best.
* **23 items keep the game's own code-built model** (`"model": -1`), but still
  use the AI icon. Both of their TripoSR models were blobs or hollow rings:
  * Shields (flat, seen head-on): elemental, iron, primitive shields, and the
    Concord, Cinder and Skyforge offhand shields.
  * Crossbows (lots of thin parts): aethersteel, elemental, iron, primitive,
    and the Tranq Crossbow.
  * Chunky heads: aethersteel hammer, Skyforge Piston Maul.
  * Round or hanging offhands: Spore Lantern, Pack Totem, Seedheart Talisman.
  * Iron bow, hunter sword, and 4 bolt/arrow bundles (elemental and hunter
    bolts, iron arrows, iron bolts).

## Worth regenerating later (concept problems, not just 3D)
* `primitive_bow`: both concepts show a **spear**, not a bow. The plain-form
  prompt ("a simple bent stave of wood with a plain cord string") needs to
  say "bow" first.
* `stone_hatchet`: both concepts read as a **knife** (flint blade on a short
  handle). The prompt needs "small axe" wording.
* `primitive_helm`: the concepts look like a basket or bowl; acceptable for a
  crude bark cap, but could be clearer.
* Saddles: all 25 look alike (brown leather), because the prompts no longer
  name the beast. They are fine as icons. Colour or trim per species could be
  added later (a prompt-only change).

To redo just these, edit their prompts in `art_overrides.json`, run
`build_roster.py` and `make_chunks.py`, push, and rerun the notebook: only the
chunks whose prompts changed are regenerated.
