# Faster 3D model creation for a Godot 4 game (creatures, base pieces, city props, jungle vegetation, bosses)

Method note: I took all star counts, licenses (GitHub's SPDX key) and last-push dates from the GitHub search API (`gh search repos`) on 2026-12-18. Per-repo `gh api repos/...` was blocked in this session, so I used `repo:owner/name` search queries instead. "other" means GitHub could not classify the license, so read the LICENSE file before using the repo. Format is: stars | license | last push. Sources: the repo URLs (github.com/<name>). docs.godotengine.org was blocked by the network, so I read Godot docs from the godot-docs GitHub repo.

## Image-to-3D / text-to-3D open models: quality, GPU needs, license

### Takeaway
TRELLIS / TRELLIS.2 (MIT, Microsoft) and Pixal3D (MIT, TencentARC, SIGGRAPH 2026) are the cleanest choices for commercial use and output textured PBR GLB directly. Hunyuan3D-2/2.1 has the highest star count, but its license is NOT usable in the EU, UK or South Korea and needs a separate deal above 1M MAU. Stable Fast 3D is free only under $1M annual revenue. Most of these models want 16–24 GB of NVIDIA VRAM. TripoSR and SF3D run on about 6 GB.

### Cited Findings
**Qualifying repos (≥3,000 stars)**
- **Tencent-Hunyuan/Hunyuan3D-2**: 15,947 | other (Tencent Hunyuan community license) | 2025-10-28. Shape and texture diffusion for high-res 3D assets. — [repo](https://github.com/Tencent-Hunyuan/Hunyuan3D-2)
- **microsoft/TRELLIS**: 14,609 | MIT | 2026-10-27. Structured 3D latents (CVPR'25), text/image→3D. — [repo](https://github.com/microsoft/TRELLIS)
- **microsoft/TRELLIS.2**: 13,787 | MIT | 2026-07-10. 4B-parameter model, output 512³–1536³. Needs an NVIDIA GPU with at least 24 GB; tested on A100/H100; Linux only; CUDA 12.4. Outputs GLB with PBR (base color, roughness, metallic, opacity) and optional WebP textures. Has a separate texturing-only script for re-texturing existing meshes. H100 timings: about 3 s at 512³, 17 s at 1024³, 60 s at 1536³. Code and model are MIT, but the nvdiffrast/nvdiffrec dependencies are under their own NVlabs license terms. — [repo](https://github.com/microsoft/TRELLIS.2)
- **TRELLIS.2 caveat**: its DINOv3 image encoder carries Meta's DINOv3 License, which allows commercial use but bans some uses (military/weapons), per a downstream pipeline's license notes. — [image-to-3dlab](https://github.com/Bingeljell/image-to-3dlab)
- **ashawkey/stable-dreamfusion**: 8,889 | Apache-2.0 | 2023-12-10 (stale). NeRF+diffusion text/image-to-3D with mesh export. Slow per asset (optimization-based). — [repo](https://github.com/ashawkey/stable-dreamfusion)
- **facebookresearch/sam-3d-objects**: 7,871 | other ("SAM License") | 2026-06-02. Reconstructs shape, texture and layout from one image, including occluded or cluttered objects. The quick-start exports a Gaussian splat .ply; the README does not show mesh export. — [repo](https://github.com/facebookresearch/sam-3d-objects)
- **VAST-AI-Research/TripoSR**: 7,717 | MIT | 2026-06-04. Under 0.5 s on an A100, about 6 GB VRAM. Default output is vertex colors; `--bake-texture` produces a UV texture. Code and weights are MIT. — [repo](https://github.com/VAST-AI-Research/TripoSR)
- **threestudio-project/threestudio**: 7,072 | Apache-2.0 | 2024-12-16. Unified framework for SDS-style text-to-3D (DreamFusion, Magic3D, ProlificDreamer, etc.). — [repo](https://github.com/threestudio-project/threestudio)
- **openai/point-e**: 6,902 | MIT | 2024-07-04. **openai/shap-e**: 12,292 | MIT | 2024-06-22. Both are old and low quality by 2026 standards. — [point-e](https://github.com/openai/point-e), [shap-e](https://github.com/openai/shap-e)
- **xxlong0/Wonder3D**: 5,469 | MIT | 2025-03-14. Single image→3D via cross-domain diffusion. — [repo](https://github.com/xxlong0/Wonder3D)
- **TencentARC/InstantMesh**: 4,669 | Apache-2.0 | 2025-01-03. Sparse-view LRM mesh from a single image. — [repo](https://github.com/TencentARC/InstantMesh)
- **Tencent-Hunyuan/Hunyuan3D-2.1**: 4,787 | other | 2025-10-17. Image→3D with production-ready PBR. VRAM: 10 GB for shape, 21 GB for texture, 29 GB for both. — [repo](https://github.com/Tencent-Hunyuan/Hunyuan3D-2.1)
- **Hunyuan3D 2.1 license**: "TENCENT HUNYUAN 3D 2.1 COMMUNITY LICENSE AGREEMENT". Territory is "worldwide … excluding the territory of the European Union, United Kingdom and South Korea". Royalty-free, but products with more than 1 million MAU "must request a license from Tencent". — [LICENSE](https://github.com/Tencent-Hunyuan/Hunyuan3D-2.1/blob/main/LICENSE)
- **dreamgaussian/dreamgaussian**: 4,365 | MIT | 2024-01-02. Generative Gaussian splatting with mesh extraction. — [repo](https://github.com/dreamgaussian/dreamgaussian)
- **AiuniAI/Unique3D**: 3,598 | MIT | 2025-07-17. Single image→mesh (NeurIPS 2024). — [repo](https://github.com/AiuniAI/Unique3D)
- **Tencent-Hunyuan/Hunyuan3D-1**: 3,512 | other | 2026-11-02. — [repo](https://github.com/Tencent-Hunyuan/Hunyuan3D-1)
- **cvlab-columbia/zero123**: 3,068 | MIT | 2023-12-05. **deepseek-ai/DreamCraft3D**: 3,045 | MIT | 2025-04-22. — [zero123](https://github.com/cvlab-columbia/zero123), [DreamCraft3D](https://github.com/deepseek-ai/DreamCraft3D)
- **Tencent-Hunyuan/HunyuanWorld-1.0**: 3,028 | other | 2026-04-15. Explorable 3D worlds from text or image. Under the Tencent license; useful for skyboxes or backdrops rather than props. — [repo](https://github.com/Tencent-Hunyuan/HunyuanWorld-1.0)
- **img2threejs/img2threejs**: 23,390 | Apache-2.0 | 2026-12-16. A Claude Code/Codex/OpenCode skill. An LLM agent rebuilds the object in one reference image as procedural Three.js TypeScript (pivots, sockets, colliders), working in staged passes against rendered comparisons. The procedural output is TS code plus a JSON spec, not GLB. GLB appears only in its optional Hyper3D/Tripo (paid credit) workflows. — [repo](https://github.com/img2threejs/img2threejs)

**Runners-up (<3,000 stars) worth knowing**
- **TencentARC/Pixal3D**: 2,832 | MIT | 2026-09-01. SIGGRAPH 2026. Pixel-aligned back-projection image→3D. The main branch uses a TRELLIS.2 backbone (May 2026); multi-view input added Sep 2026. Outputs GLB. Has a low-VRAM mode (1024 resolution vs 1536 default). Code is MIT; third-party parts (DINOv3) keep their own terms. — [repo](https://github.com/TencentARC/Pixal3D)
- Pixal3D is described as the top recommendation in an all-in-one pipeline, and its authors reportedly run it on 16 GB. — [image-to-3dlab](https://github.com/Bingeljell/image-to-3dlab)
- **wgsxm/PartCrafter**: 2,557 | MIT | 2026-04-16. Part-level compositional mesh generation (NeurIPS 2025). Useful for buildable base pieces or separable boss armor. — [repo](https://github.com/wgsxm/PartCrafter)
- **buaacyw/MeshAnything**: 2,333 | other | 2025-04-28, and **MeshAnythingV2**: 1,076 | other. Generate "artist-created" low-poly topology from any mesh or point cloud. — [MeshAnything](https://github.com/buaacyw/MeshAnything)
- **VAST-AI-Research/TripoSG**: 2,021 | MIT | 2025-04-18. Rectified-flow high-fidelity shape (geometry only). — [repo](https://github.com/VAST-AI-Research/TripoSG)
- **Stability-AI/stable-fast-3d (SF3D)**: 2,009 | Stability AI Community License | 2025-01-22. About 6 GB VRAM. Outputs GLB with UV unwrapping, material parameters and delighting. Commercial use is allowed until the business makes more than USD $1,000,000 annual revenue, then an enterprise license is required. — [repo](https://github.com/Stability-AI/stable-fast-3d), [LICENSE](https://github.com/Stability-AI/stable-fast-3d/blob/main/LICENSE.md)
- **Stability-AI/stable-point-aware-3d (SPAR3D)**: 1,100 | other | 2025-05-05. — [repo](https://github.com/Stability-AI/stable-point-aware-3d)
- **3DTopia/LGM**: 2,127 MIT. **SUDO-AI-3D/zero123plus**: 2,108 Apache-2.0. **DreamTechAI/Direct3D-S2**: 1,320 MIT (NeurIPS 2025, sparse-attention gigascale). **3DTopia/3DTopia-XL**: 1,049 Apache-2.0 (PBR primitives). **stepfun-ai/Step1X-3D**: 917 Apache-2.0. **NVlabs/PartPacker**: 828 other. **Tencent-Hunyuan/Hunyuan3D-Omni**: 676 other (controllable via skeleton/bbox/point cloud). **Tencent-Hunyuan/Hunyuan3D-Part**: 572 other. **nv-tlabs/LLaMA-Mesh**: 1,186 other. — [LGM](https://github.com/3DTopia/LGM), [zero123plus](https://github.com/SUDO-AI-3D/zero123plus), [Direct3D-S2](https://github.com/DreamTechAI/Direct3D-S2), [3DTopia-XL](https://github.com/3DTopia/3DTopia-XL), [Step1X-3D](https://github.com/stepfun-ai/Step1X-3D), [PartPacker](https://github.com/NVlabs/PartPacker), [Hunyuan3D-Omni](https://github.com/Tencent-Hunyuan/Hunyuan3D-Omni), [Hunyuan3D-Part](https://github.com/Tencent-Hunyuan/Hunyuan3D-Part), [LLaMA-Mesh](https://github.com/nv-tlabs/LLaMA-Mesh)
- **Bingeljell/image-to-3dlab ("AssetFurnace")**: 1,476 | Apache-2.0 | 2026-12-16. A wrapper pipeline: prompt (FLUX.2 klein / Qwen-Image) → background removal → Pixal3D / TRELLIS.2 / Hunyuan3D-2.1 / SF3D → SkinTokens auto-rig → rigged, animated, compressed GLB "for Godot, Unity…". Writes a provenance.json listing licenses. Hardware: NVIDIA 24 GB on Linux tested; Apple Silicon 32 GB; AMD ROCm runs only Pixal3D. TRELLIS.2 and Hunyuan are not yet on Windows. Weights take 8–20 GB of disk per backend. — [repo](https://github.com/Bingeljell/image-to-3dlab)

**Auto-rigging, so generated creatures can be animated**
- **VAST-AI-Research/UniRig**: 2,666 | MIT | 2026-06-04 (SIGGRAPH 2025). Autoregressive skeleton prediction plus skin weights. Takes OBJ/FBX/GLB/VRM in and merges to a rigged GLB. Needs at least 8 GB VRAM for inference. Only the Articulation-XL2.0 checkpoint is released; full Rig-XL/VRoid checkpoints are "planned". The README points to the successor project "SkinTokens". — [repo](https://github.com/VAST-AI-Research/UniRig)
- **zhan-xu/RigNet**: 1,553 | GPL-3.0 | 2024-11-04 (older neural rigging). — [repo](https://github.com/zhan-xu/RigNet)

### Inferences
- **Recommended stack for a commercial MTG/ARK-style game (the user should confirm MTG IP terms separately):** TRELLIS.2 or Pixal3D → UniRig/SkinTokens → Blender cleanup → glTF → Godot. All of these are MIT at the code/weights level, apart from the DINOv3 and nvdiffrast dependency terms.
- **Treat Hunyuan3D (2, 2.1, Omni, Part, World) as off-limits** if the developer or players are in the EU/UK/South Korea. Elsewhere it is usable royalty-free below 1M MAU.
- **Hardware:** a 24 GB card (RTX 3090/4090/5090) is the practical floor for TRELLIS.2 or Hunyuan texture. With 8–12 GB, use TripoSR, SF3D, Pixal3D low-VRAM mode, or Hunyuan shape-only (10 GB) plus TRELLIS.2 texturing on a rented GPU.
- **Output quality:** generated meshes are dense, triangulated and often 100k+ triangles, so every generated asset needs the decimate/retopo/LOD stage below before it ships as a Godot asset. This matters most for bosses and creatures that need deformation-friendly topology.
- **Use case:** image-to-3D suits props, creatures, statues and boss "hero" sculpts. Modular base-building pieces are better done procedurally or by hand-built kits, because snapping needs exact dimensions.

### Gaps
- I could not confirm the license text of facebookresearch/sam-3d-objects ("SAM License") for commercial terms, or its GPU needs.
- I could not open the nvdiffrast LICENSE. Its NVIDIA source license has historically been research/non-commercial. Check whether TRELLIS.2 needs it at inference time for GLB export.
- MeshAnything/LLaMA-Mesh/PartPacker show license "other" and I did not read them; they are likely research-only, so check before use.
- TRELLIS (v1) VRAM figure was not fetched (TRELLIS.2 is ≥24 GB).
- I found no star-verified 2026 open model that does Hunyuan3D 3.x-class quality with a permissive license, other than Pixal3D/TRELLIS.2. Tencent-Hunyuan/Hunyuan3D-3 did not resolve in search.
- img2threejs (23k stars) and several 2026 "agent skill" repos below have very fast star growth that I could not explain from independent sources. Their counts are real per the API, but treat quality claims as unverified.

## Procedural modeling: geometry-node libraries, building/city generators, vegetation, modular kits

### Takeaway
No ≥3k-star repo is a ready-made procedural building or city kit for Godot. The best ≥3k options are Infinigen (BSD-3; procedural nature and indoor scenes in Blender, exports OBJ/USD), Sverchok-style Blender node tools, the SpaceshipGenerator-style Blender script pattern, and Material Maker (Godot-based procedural textures). Buildings and trees come from sub-3k Blender add-ons (building_tools, modular_tree, ez-tree).

### Cited Findings
- **princeton-vl/infinigen**: 7,603 | BSD-3-Clause | 2026-12-09. "Infinite Photorealistic Worlds using Procedural Generation". Covers nature scenes, indoor rooms and articulated sim assets. Export guides cover OBJ and OpenUSD; the README does not mention glTF. Some code is CC-0. — [repo](https://github.com/princeton-vl/infinigen)
- **a1studmuffin/SpaceshipGenerator**: 7,881 | other | 2024-05-25. A Blender script that procedurally generates spaceships. It shows the bmesh-scripting pattern you could adapt for guild buildings. — [repo](https://github.com/a1studmuffin/SpaceshipGenerator)
- **agmmnn/awesome-blender**: 8,076 | CC0 | 2026-12-17. Curated list of Blender add-ons, AI/MCP tools and resources, good for finding geometry-node asset packs. — [repo](https://github.com/agmmnn/awesome-blender)
- **mxgmn/WaveFunctionCollapse**: 25,620 | other | 2026-10-15, and **mxgmn/MarkovJunior**: 8,673 | MIT | 2026-03-20. Tile/voxel constraint generation, useful for laying out city blocks from a modular kit. — [WFC](https://github.com/mxgmn/WaveFunctionCollapse), [MarkovJunior](https://github.com/mxgmn/MarkovJunior)
- **RodZill4/material-maker**: 6,571 | MIT | 2026-12-05. Procedural texture authoring and 3D model painting, built on Godot. — [repo](https://github.com/RodZill4/material-maker)
- **JannisX11/blockbench**: 6,372 | GPL-3.0 | 2026-12-12. Low-poly model editor with glTF export. Fast for stylized creatures and props. — [repo](https://github.com/JannisX11/blockbench)
- **huxingyi/dust3d**: 3,775 | MIT | 2026-12-08. Quick low-poly modeling for games. — [repo](https://github.com/huxingyi/dust3d)
- **FreeCAD/FreeCAD**: 36,693 | LGPL-2.1, and **blender/blender**: 23,948 | other (GPL) | 2026-12-18. These are the host tools. — [FreeCAD](https://github.com/FreeCAD/FreeCAD), [Blender](https://github.com/blender/blender)
- **wrong-nebula/sculta**: 32,198 | GPL-3.0 | 2026-12-14. A pure-Rust B-rep/polyhedral modeling engine for AI agents, built around a pipe language (`box | bevel | shell | cut`). Exports .glb (glTF 2.0), OBJ, STL, STEP. Ships an MCP server (`sculta-mcp`: eval/inspect/tx/export). No GPU needed, about 6–14 MB RAM, prebuilt for Linux/macOS/Windows. Benchmarks are self-reported, and PRs are disabled. — [repo](https://github.com/wrong-nebula/sculta)
- **domlysz/BlenderGIS**: 9,884 | GPL-3.0 | 2025-12-20. Imports real-world terrain and OSM buildings into Blender, which could serve as reference for city layouts. — [repo](https://github.com/domlysz/BlenderGIS)
- **DLR-RM/BlenderProc**: 3,872 | GPL-3.0. A procedural Blender pipeline, but aimed at synthetic training images, not game assets. — [repo](https://github.com/DLR-RM/BlenderProc)
- **Not relevant:** amagine-ai/Amagine3D (5,943 stars) is CAD for 3D-printable hardware enclosures (STEP/STL/3MF), not game assets. — [repo](https://github.com/amagine-ai/Amagine3D)

**Runners-up (<3,000 stars)**
- **nortikin/sverchok**: 2,613 | GPL-3.0 | 2026-12-16. Node-based parametric modeling in Blender. — [repo](https://github.com/nortikin/sverchok)
- **Syomus/ProceduralToolkit**: 2,932 MIT. This is Unity-only; useful as algorithm reference. — [repo](https://github.com/Syomus/ProceduralToolkit)
- **watabou/TownGeneratorOS**: 2,007 | GPL-3.0 | 2021. Medieval fantasy city generator (2D layout), useful for district layout ideas. — [repo](https://github.com/watabou/TownGeneratorOS)
- **fogleman/sdf**: 2,034 | MIT. Generates meshes from Python SDFs, which suits organic boss armor and rocks. — [repo](https://github.com/fogleman/sdf)
- **dgreenheck/ez-tree**: 1,849 | MIT | 2026-07-16. Procedural tree generator in Three.js with GLB export, for jungle trees. — [repo](https://github.com/dgreenheck/ez-tree)
- **ranjian0/building_tools**: 1,560 | MIT | 2026-09-24. Blender building-generation add-on (floors, windows, doors, roofs). — [repo](https://github.com/ranjian0/building_tools)
- **MaximeHerpin/modular_tree**: 1,293 | GPL-3.0 | 2024-09-03. Node-based tree add-on for Blender. — [repo](https://github.com/MaximeHerpin/modular_tree)
- **animate1978/MB-Lab**: 2,035 | other. Humanoid character creator for Blender, useful for NPC/planeswalker base bodies. — [repo](https://github.com/animate1978/MB-Lab)
- **azakhary/humanoit**: 2,077 | MIT | 2026-12-18. 3D character editor with body/face sculpting, hair and garments. — [repo](https://github.com/azakhary/humanoit)

### Inferences
- **City guilds** (Azorius, Orzhov, etc.): use building_tools or Blender geometry nodes to make a modular kit of walls, roofs and arches per guild style. Then assemble districts with WFC/MarkovJunior in Godot (GDScript port) or in Blender.
- **Jungle guilds** (Selesnya, Golgari, Gruul, Simic): ez-tree / modular_tree for trees. Infinigen can generate plant and rock meshes, but export goes via OBJ/USD into Blender, then glTF to Godot.
- Base-building pieces need exact grid dimensions. Code-driven tools (sculta, Blender Python via MCP) fit better than diffusion models.
- Licenses: GPL on Blender add-ons does not apply to the meshes you export with them. Code-side GPL (Sverchok, modular_tree) matters only if you ship the add-on code.

### Gaps
- No ≥3k-star Blender geometry-nodes asset library or procedural city generator turned up in topic or keyword searches ("procedural building", "city generator", "geometry nodes" returned nothing at ≥1,500 stars).
- I did not test whether Infinigen assets can be decimated to game budgets in practice.

## Mesh optimization / LOD / retopology

### Takeaway
meshoptimizer (MIT, 9.5k stars) is the core tool, and Godot 4 already uses it internally to auto-generate LODs on glTF import. gltfpack is useful for pre-shipping compression. For generated meshes, decimate (meshoptimizer, MeshLab) or quad-remesh (Instant Meshes, autoremesher, QRemeshify) before rigging.

### Cited Findings
- **zeux/meshoptimizer**: 9,552 | MIT | 2026-12-13. Mesh optimization library. Includes gltfpack (a CLI that optimizes glTF files) and the meshopt compression extensions EXT_/KHR_meshopt_compression. `clusterlod.h` gives continuous LOD via clustered simplification. `meshopt_simplifySloppy` trades quality for aggressive reduction. — [repo](https://github.com/zeux/meshoptimizer)
- **Godot 4 LOD on import:** "By default, mesh LOD generation happens automatically for imported 3D scenes (glTF, .blend, Collada, FBX)". OBJ meshes are not covered. Godot uses meshoptimizer "for LOD mesh generation behind the scenes". It warns of possible issues "especially in skinned meshes". LOD bias is set per GeometryInstance3D. — [godot-docs mesh_lod.rst](https://github.com/godotengine/godot-docs/blob/master/tutorials/3d/mesh_lod.rst)
- **wjakob/instant-meshes**: 6,362 | other (BSD-style) | 2022-01-03 (unmaintained, still standard). Interactive field-aligned quad remesher. — [repo](https://github.com/wjakob/instant-meshes)
- **cnr-isti-vclab/meshlab**: 5,978 | GPL-3.0 | 2026-11-02. Mesh processing system (quadric decimation, cleanup). **PyMeshLab**: 1,008 GPL-3.0 is the scriptable version. — [MeshLab](https://github.com/cnr-isti-vclab/meshlab), [PyMeshLab](https://github.com/cnr-isti-vclab/PyMeshLab)
- **huxingyi/autoremesher**: 3,803 | MIT | 2026-12-07. Automatic quad remeshing. — [repo](https://github.com/huxingyi/autoremesher)
- **CGCookie/retopoflow**: 3,411 | no SPDX | 2026-12-16. Manual retopology suite for Blender. — [repo](https://github.com/CGCookie/retopoflow)
- **mikedh/trimesh**: 3,776 | MIT | 2026-12-18. Python mesh load, repair and export (GLB) for batch scripts. — [repo](https://github.com/mikedh/trimesh)
- **isl-org/Open3D**: 14,359 | other(MIT) | 2026-12-13, **CGAL/cgal**: 6,165, **pyvista/pyvista**: 3,922 MIT. General mesh processing. — [Open3D](https://github.com/isl-org/Open3D), [CGAL](https://github.com/CGAL/cgal), [pyvista](https://github.com/pyvista/pyvista)
- **assimp/assimp**: 13,393 | other(BSD) | 2026-12-18. Converts 40+ formats. — [repo](https://github.com/assimp/assimp)
- **Runners-up:** ksami/QRemeshify 1,312 GPL-3.0 (Blender quad remesher). sp4cerat/Fast-Quadric-Mesh-Simplification 1,778 MIT. donmccurdy/glTF-Transform 2,184 MIT (glTF CLI/SDK: dedup, resize textures, KTX2, meshopt). CesiumGS/gltf-pipeline 2,139 Apache-2.0. KhronosGroup/glTF-Blender-IO 1,720 Apache-2.0 (Blender's glTF exporter). godotengine/godot-blender-exporter 1,235 GPL-2.0. — [QRemeshify](https://github.com/ksami/QRemeshify), [FQMS](https://github.com/sp4cerat/Fast-Quadric-Mesh-Simplification), [glTF-Transform](https://github.com/donmccurdy/glTF-Transform), [gltf-pipeline](https://github.com/CesiumGS/gltf-pipeline), [glTF-Blender-IO](https://github.com/KhronosGroup/glTF-Blender-IO), [godot-blender-exporter](https://github.com/godotengine/godot-blender-exporter)

### Inferences
- **Pipeline:**
  1. Generated GLB → PyMeshLab/meshoptimizer decimate to a budget (e.g., 5–15k tris for creatures, 30–60k for bosses).
  2. Optionally quad-remesh (Instant Meshes / QRemeshify) before rigging, and bake the high-poly detail to normal maps in Blender.
  3. Export glTF → Godot.
  4. Let Godot auto-LOD static meshes, and consider disabling auto-LOD for skinned creatures per the docs warning.
- **gltfpack / meshopt-compressed GLBs:** Godot's importer may not decode EXT_meshopt_compression. Use glTF-Transform/gltfpack mainly for texture resizing and cleanup, and verify import (inference, not confirmed).

### Gaps
- I did not confirm whether Godot 4.x's glTF importer supports EXT_meshopt_compression or KHR_texture_basisu (the docs host was blocked).

## Blender automation / Blender MCP servers for an AI agent

### Takeaway
ahujasid/mcp-for-blender (formerly blender-mcp; about 39.9k stars, GPL-3.0) is the standard. It lets Claude Code drive Blender and pull CC0 Poly Haven assets and Hunyuan3D/Rodin/Tripo/Meshy generations. Skill packs built on it (arjun988/blender-skills, EL4CTEO/blender-skills) add retopo, LOD, rigging and Godot-export workflows.

### Cited Findings
- **ahujasid/mcp-for-blender**: 39,895 | GPL-3.0 | 2026-12-16. Blender add-on (socket server) plus a Python MCP server.
  - Capabilities: create, modify and delete objects; set materials; run arbitrary bpy code; take multi-angle viewport screenshots so the agent can check its work.
  - Asset sources: Poly Haven (CC0, no key), Sketchfab (optional key), Poly Pizza (free key).
  - 3D generation: Hyper3D Rodin, Hunyuan3D (Tencent Cloud), Meshy, Tripo, World Labs Atlas.
  - Requirements: Blender ≥3.0, Python ≥3.10, uv.
  - Clients: Claude Code, Claude Desktop, Cursor, Codex, VS Code and others.
  - Caveat: the socket has no authentication, so keep it on localhost. A `BLENDER_MCP_SAFE_MODE=1` option checks scripts before running them.
  - [repo](https://github.com/ahujasid/mcp-for-blender)
- **arjun988/blender-skills**: 8,538 | MIT | 2026-12-10. About 94–95 Blender agent skills, including retopology, rigging, lod-pipeline, export-pipeline and a dedicated godot-export skill. Requires the ahujasid BlenderMCP add-on plus uv. — [repo](https://github.com/arjun988/blender-skills)
- **EL4CTEO/blender-skills**: 6,714 | MIT | 2026-12-16. "Professional Blender 5.3 workflows as Agent Skills" (modeling, UVs, PBR, baking…). — [repo](https://github.com/EL4CTEO/blender-skills)
- **carson-katri/dream-textures**: 8,303 | GPL-3.0 | 2026-09-17. Stable Diffusion inside Blender for texture projection. — [repo](https://github.com/carson-katri/dream-textures)
- **EpicGames/BlenderTools**: 3,469 MIT. Unreal-focused, so mainly reference here. — [repo](https://github.com/EpicGames/BlenderTools)
- **wrong-nebula/sculta**: 32k (see above). A headless-Blender alternative with its own MCP server and GLB export. — [repo](https://github.com/wrong-nebula/sculta)
- **Runners-up:**
  - scenario-labs/blender-plugin: 2,029 GPL-3.0. AI images, 3D and PBR in the viewport, plus a local MCP server; Scenario is a paid service.
  - EL4CTEO/rust-blender-mcp: 1,599 Apache-2.0. Claims "20x faster tool calls".
  - AIGODLIKE/ComfyUI-BlenderAI-node: 1,617 GPL-3.0.
  - huggingface/meshgen: 957 MIT. AI agents inside Blender.
  - nutti/fake-bpy-module: 1,840 MIT. bpy autocompletion for writing scripts.
  - [scenario](https://github.com/scenario-labs/blender-plugin), [rust-blender-mcp](https://github.com/EL4CTEO/rust-blender-mcp), [ComfyUI-BlenderAI-node](https://github.com/AIGODLIKE/ComfyUI-BlenderAI-node), [meshgen](https://github.com/huggingface/meshgen), [fake-bpy-module](https://github.com/nutti/fake-bpy-module)

### Inferences
- **Working agent loop for this project:** Claude Code → mcp-for-blender. The loop is:
  1. Pull CC0 Poly Haven jungle and rock assets.
  2. Import local TRELLIS.2/Pixal3D GLBs.
  3. Decimate, then auto-rig (UniRig) and apply materials.
  4. Export glTF into the Godot project folder, where Godot auto-imports and generates LODs.
- Cloud generators inside the MCP (Rodin, Tripo, Meshy, Hunyuan cloud) are paid services with their own terms. Local MIT models avoid per-asset cost on a $20 plan.

### Gaps
- I did not inspect the quality of the godot-export skill in arjun988/blender-skills.
- The 2026 skill-pack repos (arjun988, EL4CTEO) and sculta/img2threejs have star counts I could not cross-check against independent coverage.
