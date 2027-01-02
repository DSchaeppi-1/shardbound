# Shardbound — notes for Claude sessions

**Start every session by reading `PROGRESS.md`.** It is the save point: what is
done, what is next, and the exact commands to verify the build. Update it and
commit before a session ends (or tokens run out).

**FEATURE FREEZE (owner, 2026-12-30).** No new features, systems, content
types or milestones. Work is polish only: make existing systems correct, clear
and pleasant: crafting works end to end, every quest is clear and achievable,
bugs and review findings fixed, performance, feel. See M28 in PROGRESS.md. If a
fix seems to need a new system, write it under "Ideas after the freeze" in
PROGRESS.md instead of building it.

**Code reviews.** Two reviewer sessions (Haiku and Sonnet) read the code daily
and write their top findings to `docs/reviews/LATEST_<reviewer>.md`; full logs
and a findings sheet are on Hugging Face (Chonqueee/shardbound-logs). Read both
LATEST files at the start of each run and fix what is right; note anything you
reject, and why, in your session-log line.

**Keep the repo light.** Never commit screenshots (`docs/screenshots/` is
git-ignored), bench/test logs or other generated output. README images live in
`docs/showcase/` as small JPEGs. Keep only the last 8 session-log entries in
PROGRESS.md; older ones are archived on Hugging Face (`tools/hf_logs.py`).
Finished milestones live in `docs/MILESTONES_DONE.md`.

- Engine: Godot **4.7.2** (pinned). Physics = built-in Jolt. Navmesh = built-in Recast.
- Run tests headless: `godot --headless --path . -- --smoke` → must end `0 failed`.
- **Also run `--play` on a RELEASE build** (see PROGRESS.md "How to verify"): the owner plays release builds, where freeing a node in the middle of its own signal crashes; editor builds hide that. Never `free()` a page's buttons when redrawing it: use `UITheme.clear(box)`.
- Screenshots (local only, git-ignored; see docs/SCREENSHOTS.md): `xvfb-run -a godot --path . --rendering-driver opengl3 -- --shots docs/screenshots`
  - "Illegal instruction" from llvmpipe on cloud containers: prefix `GALLIUM_OVERRIDE_CPU_CAPS=avx` (stops Mesa's JIT from using CPU features the VM refuses).
- All content is data-driven in `data/*.json`; prefer adding data over code.
- Names are ORIGINAL (no Magic: The Gathering names, characters or art) — keep it that way.
- **Creature types are not owned by any IP and may always be used** (owner rule): zombies, ghouls, goblins, trolls, elves, dragons, demons, angels, vampires, merfolk, elementals, plant monsters, any real or mythical animal. Never restrict a creature by its type. What stays off-limits is copying a specific card's design, name, art or text.
- The owner's `ravnica-art-library` (and any MTG lore repo) is mood reference only: broad palette / material / silhouette / place feel. Never copy its art, names, character designs, card text or lore text into the game (see M19 in PROGRESS.md).
- Optional addons (Terrain3D, Effekseer, Voxel Tools) must stay optional: guard with `ClassDB.class_exists`.
- Keep commits small; one milestone task per commit; push after each.
- Windows build: export templates go in `~/.local/share/godot/export_templates/4.7.2.stable/` (only the `windows_*_x86_64*.exe` files from the official 4.7.2 `.tpz`), then `godot --headless --path . --export-release "Windows Desktop" build/windows/Shardbound.exe` (`build/` is git-ignored). Test the pack on Linux: `godot --headless --main-pack build/windows/Shardbound.pck -- --smoke`. Files the game reads with FileAccess must match `include_filter` in export_presets.cfg. Builds are shared on Hugging Face (Chonqueee/shardbound-builds), never committed.
- No Godot in a fresh container? `curl -sL -o g.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip && unzip g.zip` (into the scratchpad, never the repo).
- Added a new `class_name`? Run `godot --headless --path . --import` once, or reference it with `preload()` — otherwise headless runs fail with "Identifier not declared".
- Heightmap for Terrain3D: `godot --headless --path . --script tools/bake_heightmap.gd` (output is git-ignored, deterministic).
