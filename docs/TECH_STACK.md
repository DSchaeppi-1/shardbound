# Tech stack

| Library | How it is used | Status |
|---|---|---|
| **Godot 4.7.2** | engine | pinned — newest version all five libraries ship builds for |
| **Jolt Physics** | built into Godot (`3d/physics_engine="Jolt Physics"`) | ✅ active |
| **Recast Navigation** | Godot's NavigationServer3D bakes navmeshes with Recast | ⏳ M2 (creatures currently steer on the analytic heightfield) |
| **Terrain3D** v1.1.0 | GDExtension terrain; will replace the fallback chunk mesh | ⏳ M2 — fallback streamer active |
| **Effekseer** 1.80.5.1 | `FX.play()` uses `EffekseerEmitter3D` when installed + `assets/fx/<name>.efkefc` exists | ✅ hook, GPU-particle fallback |
| **Voxel Tools** v1.7 | custom editor build; planned diggable undercity | ⏳ M2 |

Why fallbacks: every native addon is optional and guarded by
`ClassDB.class_exists`, so the project always opens and the headless test
always runs (CI, cloud sessions, new contributors).

Upgrading to Godot 4.8: wait until Voxel Tools and Effekseer publish 4.8 builds.

Asset pipeline and recommended repos: see `docs/research/Godot survival game GitHub repos.md`.
