# Shardbound — notes for Claude sessions

**Start every session by reading `PROGRESS.md`.** It is the save point: what is
done, what is next, and the exact commands to verify the build. Update it and
commit before a session ends (or tokens run out).

- Engine: Godot **4.7.2** (pinned). Physics = built-in Jolt. Navmesh = built-in Recast.
- Run tests headless: `godot --headless --path . -- --smoke` → must end `0 failed`.
- Screenshots: `xvfb-run -a godot --path . --rendering-driver opengl3 -- --shots docs/screenshots`
  - "Illegal instruction" from llvmpipe on cloud containers: prefix `GALLIUM_OVERRIDE_CPU_CAPS=avx` (stops Mesa's JIT from using CPU features the VM refuses).
- All content is data-driven in `data/*.json`; prefer adding data over code.
- Names are ORIGINAL (no Magic: The Gathering names, characters or art) — keep it that way.
- **Creature types are not owned by any IP and may always be used** (owner rule): zombies, ghouls, goblins, trolls, elves, dragons, demons, angels, vampires, merfolk, elementals, plant monsters, any real or mythical animal. Never restrict a creature by its type. What stays off-limits is copying a specific card's design, name, art or text.
- The owner's `ravnica-art-library` (and any MTG lore repo) is mood reference only: broad palette / material / silhouette / place feel. Never copy its art, names, character designs, card text or lore text into the game (see M19 in PROGRESS.md).
- Optional addons (Terrain3D, Effekseer, Voxel Tools) must stay optional: guard with `ClassDB.class_exists`.
- Keep commits small; one milestone task per commit; push after each.
- No Godot in a fresh container? `curl -sL -o g.zip https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip && unzip g.zip` (into the scratchpad, never the repo).
- Added a new `class_name`? Run `godot --headless --path . --import` once, or reference it with `preload()` — otherwise headless runs fail with "Identifier not declared".
- Heightmap for Terrain3D: `godot --headless --path . --script tools/bake_heightmap.gd` (output is git-ignored, deterministic).
