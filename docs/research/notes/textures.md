# Textures & Materials tooling for a Godot 4 3D game (GitHub repos, 3,000+ stars + key runners-up)

Method note: All star counts, SPDX licenses and last-push dates below were pulled live from the GitHub Search API (`gh api search/repositories -f q="repo:owner/name"`) on 2026-12-18. (`gh api repos/...` was blocked in this session, so the search endpoint was used; it returns the same `stargazers_count`, `license`, `pushed_at` fields.) Format: **owner/repo — ★stars — license — last push**. "NOASSERTION" = GitHub could not detect a standard license; read the LICENSE file before commercial use. Source URL for every repo is `https://github.com/<owner/repo>`.

## Q1. Which open-source tools generate PBR textures/materials (procedural generators, AI generation, upscalers, seamless tools, material editors)?

### Takeaway
The strongest Godot-native choice is **Material Maker** (★6,571, MIT, built *in* Godot, CLI export targeting Godot). For AI texture generation the ecosystem is dominated by diffusion front-ends (ComfyUI ★151,925, A1111 ★165,427, InvokeAI ★29,382, diffusers ★35,136) plus image-to-3D models that output PBR-textured meshes (Hunyuan3D-2 ★15,947, TRELLIS ★14,609 / TRELLIS.2 ★13,787). Upscaling is covered by Real-ESRGAN (★38,240) and Upscayl (★54,529). Pure "seamless/tileable" and "photo→PBR maps" tools are mostly *under* 3,000 stars.

### Cited Findings

**A. Procedural material/texture editors**
- RodZill4/material-maker — ★6,571 — MIT — 2026-12-05. "A tool based on Godot Engine that can be used to create textures procedurally and paint 3D models"; node graph built on Godot's GraphEdit; installable via Scoop/Chocolatey/Homebrew, also on itch.io and Steam — [README](https://github.com/RodZill4/material-maker)
- Material Maker has a batch CLI: `material_maker --export-material --target <engine> -o <output_path> <input_files>` where engine = Blender, Godot, Unity or Unreal; wildcards accepted — [command_line.rst docs](https://github.com/RodZill4/material-maker/blob/master/material_maker/doc/command_line.rst)
- armory3d/armory — ★5,593 — NOASSERTION — 2026-12-18 — description "3D Graphics Creation Tools" (the armory3d org's ArmorPaint/ArmorTools line; the old engine is now armory3d/armory_legacy ★3,379, Zlib). Godot bridge armory3d/armorpaint_godot is ★13, last push 2023-09-06 — [GitHub search](https://github.com/armory3d)
- Runner-up: njbrown/texturelab — ★818 — GPLv3 (README) — 2026-12-14 — "Free, Cross-Platform, GPU-Accelerated Procedural Texture Generator", C++17/Qt6 — [README](https://github.com/njbrown/texturelab)
- Runner-up: BoundingBoxSoftware/Materialize — ★1,843 — GPL-3.0 — 2024-06-24 — "converting images to materials for use in video games" (photo → height/normal/AO/roughness) — [repo](https://github.com/BoundingBoxSoftware/Materialize)
- Runner-up: AcademySoftwareFoundation/MaterialX — ★2,335 — Apache-2.0 — 2026-12-14 (open material interchange standard) — [repo](https://github.com/AcademySoftwareFoundation/MaterialX)
- Runner-up: alla2001/material-painter — ★373 — GPL-3.0 — 2026-11-18 — "PBR texture painter: paint, bake mesh maps and design materials with a node graph" — [repo](https://github.com/alla2001/material-painter)

**B. Noise / procedural-generation libraries (feed heightmaps, masks, splat maps)**
- Auburn/FastNoiseLite — ★3,634 — MIT — 2026-10-17 (Godot 4's built-in `FastNoiseLite` resource is based on this library — see Inferences) — [repo](https://github.com/Auburn/FastNoiseLite)
- Runner-up: Auburn/FastNoise2 — ★1,688 — MIT — 2026-11-10 — "Modular node graph based noise generation library using SIMD" — [repo](https://github.com/Auburn/FastNoise2)
- mxgmn/WaveFunctionCollapse — ★25,620 — NOASSERTION (MIT text in repo per author, verify) — 2026-10-15 — bitmap/tile generation from example; mxgmn/MarkovJunior ★8,673 MIT 2026-03-20 — [WFC](https://github.com/mxgmn/WaveFunctionCollapse), [MarkovJunior](https://github.com/mxgmn/MarkovJunior)
- Runner-up: tuxalin/procedural-tileable-shaders — ★353 — MIT — 2022-06-10 — "tileable procedural textures such as: cellular noise, fbm, voronoi, perlin" (GLSL, portable to Godot shader language) — [repo](https://github.com/tuxalin/procedural-tileable-shaders)

**C. AI image/texture generation (diffusion)**
- Comfy-Org/ComfyUI — ★151,925 — GPL-3.0 — 2026-12-18 — "modular diffusion model GUI, api and backend with a graph/nodes interface" (note: old URL comfyanonymous/ComfyUI no longer resolves in search) — [repo](https://github.com/Comfy-Org/ComfyUI)
- Comfy-Org/ComfyUI-Manager — ★17,112 — GPL-3.0 — 2026-12-18 — [repo](https://github.com/Comfy-Org/ComfyUI-Manager)
- AUTOMATIC1111/stable-diffusion-webui — ★165,427 — AGPL-3.0 — last push 2026-03-02 (slowing) — [repo](https://github.com/AUTOMATIC1111/stable-diffusion-webui)
- lllyasviel/stable-diffusion-webui-forge — ★13,216 — AGPL-3.0 — 2025-07-31 — [repo](https://github.com/lllyasviel/stable-diffusion-webui-forge)
- lllyasviel/Fooocus — ★54,123 — GPL-3.0 — 2025-12-01 — [repo](https://github.com/lllyasviel/Fooocus)
- invoke-ai/InvokeAI — ★29,382 — Apache-2.0 — 2026-12-18 — [repo](https://github.com/invoke-ai/InvokeAI)
- mcmonkeyprojects/SwarmUI — ★4,906 — MIT — 2026-12-18 — [repo](https://github.com/mcmonkeyprojects/SwarmUI)
- huggingface/diffusers — ★35,136 — Apache-2.0 — 2026-12-18 (Python library; best for scripted pipelines) — [repo](https://github.com/huggingface/diffusers)
- lllyasviel/ControlNet — ★34,184 — Apache-2.0 — 2024-02-25 (structure-conditioned generation, e.g., keep a tile layout) — [repo](https://github.com/lllyasviel/ControlNet)
- Stability-AI/generative-models — ★27,376 — MIT (code) — 2025-12-16; CompVis/stable-diffusion ★73,621 NOASSERTION (CreativeML OpenRAIL-M) 2024-06-18 — [repo](https://github.com/Stability-AI/generative-models)
- black-forest-labs/flux — ★26,114 — Apache-2.0 (code) — 2025-07-31. **Weights differ:** FLUX.1 [schnell] = apache-2.0; FLUX.1 [dev], Fill/Canny/Depth/Redux/Kontext/Krea [dev] = **"FLUX.1-dev Non-Commercial License"** — [README model table](https://github.com/black-forest-labs/flux)
- carson-katri/dream-textures — ★8,303 — GPL-3.0 — 2026-09-17 — Stable Diffusion inside Blender (seamless textures, project onto mesh) — [repo](https://github.com/carson-katri/dream-textures)
- cubiq/ComfyUI_IPAdapter_plus — ★6,216 — GPL-3.0 — 2025-04-14 (style-reference conditioning — useful for keeping each Ravnica guild's look consistent) — [repo](https://github.com/cubiq/ComfyUI_IPAdapter_plus)
- Runner-up: spinagon/ComfyUI-seamless-tiling — ★297 — GPL-3.0 — 2026-02-12 — "Seamless tiling for ComfyUI" — [repo](https://github.com/spinagon/ComfyUI-seamless-tiling)
- Runner-up: scenario-labs/blender-plugin — ★2,029 — GPL-3.0 — 2026-12-18 — "AI images, video, 3D and PBR materials in the viewport" (front-end to a commercial service) — [repo](https://github.com/scenario-labs/blender-plugin)

**D. Image-to-3D / mesh texturing models that output PBR textures**
- Tencent-Hunyuan/Hunyuan3D-2 — ★15,947 — NOASSERTION (custom) — 2025-10-28. License: "TENCENT HUNYUAN 3D 2.0 COMMUNITY LICENSE… DOES NOT APPLY IN THE EUROPEAN UNION, UNITED KINGDOM AND SOUTH KOREA" — [LICENSE](https://github.com/Tencent-Hunyuan/Hunyuan3D-2/blob/main/LICENSE). Hunyuan3D-2.1 ★4,787 NOASSERTION 2025-10-17 — [repo](https://github.com/Tencent-Hunyuan/Hunyuan3D-2.1)
- microsoft/TRELLIS — ★14,609 — MIT — 2026-10-27; microsoft/TRELLIS.2 — ★13,787 — MIT — 2026-07-10 — 4B-param image-to-3D generating "fully textured assets… and full PBR materials"; roadmap lists "shape-conditioned texture generation inference code" released — [TRELLIS.2 README](https://github.com/microsoft/TRELLIS.2)
- VAST-AI-Research/TripoSR — ★7,717 — MIT — 2026-06-04 — [repo](https://github.com/VAST-AI-Research/TripoSR)
- TencentARC/InstantMesh — ★4,669 — Apache-2.0 — 2025-01-03 — [repo](https://github.com/TencentARC/InstantMesh)
- AiuniAI/Unique3D — ★3,598 — MIT — 2025-07-17 — [repo](https://github.com/AiuniAI/Unique3D)
- MrForExample/ComfyUI-3D-Pack — ★3,952 — MIT — 2025-12-29 — [repo](https://github.com/MrForExample/ComfyUI-3D-Pack)
- threestudio-project/threestudio ★7,072 Apache-2.0 2024-12-16; ashawkey/stable-dreamfusion ★8,889 Apache-2.0 2023-12-10 (research, slow) — [threestudio](https://github.com/threestudio-project/threestudio)
- Runners-up (texture-specific research): huanngzh/MV-Adapter ★1,307 Apache-2.0 2025-06-26; Supra-3D/SUPRA-Tex ★1,121 MIT 2026-12-18; daveredrum/Text2Tex ★625 NOASSERTION; 3DTopia/MaterialAnything ★373 MIT 2025-12-24 ("Generating Materials for Any 3D Object via Diffusion"); CVMI-Lab/TEXGen ★343 no license; OpenTexture/Paint3D ★817 Apache-2.0 — [GitHub search results](https://github.com/huanngzh/MV-Adapter)
- Stability-AI/stable-fast-3d — ★2,009 — NOASSERTION (Stability community license) — [repo](https://github.com/Stability-AI/stable-fast-3d)

**E. Upscalers / restoration (make 1K textures 4K, clean AI output)**
- upscayl/upscayl — ★54,529 — **AGPL-3.0** — 2026-12-18 — desktop GUI, v2.15 — [README](https://github.com/upscayl/upscayl)
- xinntao/Real-ESRGAN — ★38,240 — BSD-3-Clause — 2024-08-06 — [repo](https://github.com/xinntao/Real-ESRGAN)
- xinntao/Real-ESRGAN-ncnn-vulkan — ★2,340 — MIT per README badge (API: NOASSERTION) — 2024-05-10 — portable Vulkan CLI: `realesrgan-ncnn-vulkan -i input -o output -n realesrgan-x4plus -s 4`, `-i` accepts a directory, tile-size option to limit VRAM — [README](https://github.com/xinntao/Real-ESRGAN-ncnn-vulkan)
- nagadomi/waifu2x — ★28,236 — MIT — 2023-05-04; nihui/waifu2x-ncnn-vulkan ★3,529 MIT 2026-04-13 — [repo](https://github.com/nihui/waifu2x-ncnn-vulkan)
- chaiNNer-org/chaiNNer — ★6,245 — GPL-3.0 — 2026-11-13 — node-based image processing/upscaling GUI — [repo](https://github.com/chaiNNer-org/chaiNNer)
- JingyunLiang/SwinIR ★5,650 Apache-2.0; xinntao/ESRGAN ★6,566 Apache-2.0 (2022); runner-up XPixelGroup/HAT ★1,616 Apache-2.0 — [SwinIR](https://github.com/JingyunLiang/SwinIR)
- (Face-restoration, not useful for tileable textures: TencentARC/GFPGAN ★37,729 NOASSERTION; sczhou/CodeFormer ★18,296 NOASSERTION/non-commercial S-Lab license per repo.)

**F. Seamless / texture synthesis / normal-map generation**
- alexjc/neural-doodle — ★9,837 — AGPL-3.0 — last push 2020-10-01 (abandoned) — "generate seamless textures" — [repo](https://github.com/alexjc/neural-doodle)
- Runner-up: EmbarkStudios/texture-synthesis — ★1,818 — Apache-2.0 — 2023-01-22 — Rust example-based synthesis (has CLI) — [repo](https://github.com/EmbarkStudios/texture-synthesis)
- Runner-up: bootchk/resynthesizer — ★1,897 — GPL-3.0 — GIMP texture-synthesis plugins (makes tiles seamless) — [repo](https://github.com/bootchk/resynthesizer)
- Runner-up: HugoTini/DeepBump — ★1,444 — GPL-3.0 — "Normal & height maps generation from single pictures" — [repo](https://github.com/HugoTini/DeepBump)
- Runner-up: joeyballentine/Material-Map-Generator — ★315 — Apache-2.0 — AI normal/displacement/roughness maps — [repo](https://github.com/joeyballentine/Material-Map-Generator)
- Runner-up: cpetry/NormalMap-Online ★617 MIT; azagaya/laigter ★1,448 GPL-3.0 (2D sprites) — [NormalMap-Online](https://github.com/cpetry/NormalMap-Online)
- texturedesign/texturize — ★765 — AGPL-3.0 — 2023 — [repo](https://github.com/texturedesign/texturize)

**G. Image editors / painting**
- blender/blender — ★23,948 (GitHub mirror) — GPL — 2026-12-18 (texture painting, baking) — [repo](https://github.com/blender/blender)
- KDE/krita — ★10,984 — GPL-3.0 — 2026-12-18; Orama-Interactive/Pixelorama — ★11,472 — MIT — built with Godot; aseprite/aseprite ★41,659 (EULA, source-available, not OSS) — [Pixelorama](https://github.com/Orama-Interactive/Pixelorama)
- ImageMagick/ImageMagick — ★18,110 — ImageMagick license (Apache-style; API: NOASSERTION) — 2026-12-18 — scripted resizing/channel-packing (e.g., ORM packing) — [repo](https://github.com/ImageMagick/ImageMagick); python-pillow/Pillow ★14,097 (MIT-CMU/HPND) — [repo](https://github.com/python-pillow/Pillow)

**H. Texture compression / GPU formats**
- BinomialLLC/basis_universal — ★3,175 — Apache-2.0 — 2026-12-07 — universal GPU texture codec (.basis/.ktx2) — [repo](https://github.com/BinomialLLC/basis_universal)
- Runners-up: KhronosGroup/KTX-Software ★1,433; ARM-software/astc-encoder ★1,328 Apache-2.0; GPUOpen-Tools/compressonator ★1,472; RenderKit/oidn (Open Image Denoise, for bake denoising) ★2,145 Apache-2.0; AcademySoftwareFoundation/openexr ★1,901 BSD-3 — [astc-encoder](https://github.com/ARM-software/astc-encoder)

**I. Godot shader/material libraries (material look, not bitmaps)**
- lettier/3d-game-shaders-for-beginners — ★20,256 — no license detected — 2023-06-25 — [repo](https://github.com/lettier/3d-game-shaders-for-beginners)
- gdquest-demos/godot-shaders — ★4,267 — NOASSERTION — 2026-11-19 — "A large library of free and open-source shaders for the Godot game engine" — [repo](https://github.com/gdquest-demos/godot-shaders)
- nidorx/matcaps — ★3,427 — no license detected — 2025-10-13 — matcap texture library (stylized/preview shading) — [repo](https://github.com/nidorx/matcaps)
- riccardoscalco/textures — ★6,100 — MIT — SVG patterns for d3 (web, NOT game textures; low relevance) — [repo](https://github.com/riccardoscalco/textures)
- Godot-specific runners-up: MenacingMecha/godot-psx-style-demo ★747 MIT; Dimev/Realistic-Atmosphere-Godot-and-UE4 ★200 MIT; antzGames/Godot_Vertex_Animation_Textures_Plugin ★135 MIT (2026-12-11, crowds/creature herds via VAT); dip000/godot-landscaper ★76 MIT ("terrain texturer… grass colorer"); Calinou/kenney-prototype-textures ★70 (prototype greybox textures packaged for Godot) — [GitHub topic:godot search](https://github.com/topics/godot)
- Terrain texturing (overlaps terrain researcher): TokisanGames/Terrain3D ★5,379 MIT 2026-12-14 (uses albedo+height / normal+roughness packed texture arrays); Zylann/godot_heightmap_plugin ★2,318; Zylann/godot_voxel ★4,437 MIT — [Terrain3D](https://github.com/TokisanGames/Terrain3D)

### Inferences
- Material Maker is the single best fit: MIT, built on Godot, has a Godot export target and a headless-ish batch export CLI, so an agent can author `.ptex` graphs (they are JSON) and batch-export Godot materials for each guild biome.
- Recommended AI chain: ComfyUI (or diffusers for pure Python scripting) + a tiling node (ComfyUI-seamless-tiling) + IPAdapter style references per guild → DeepBump/Material-Map-Generator or Materialize for normal/height/roughness → Real-ESRGAN-ncnn-vulkan upscale → ImageMagick channel packing → Godot import (VRAM compressed; Godot 4 can use Basis Universal for compressed textures — from general knowledge, not re-verified here).
- TRELLIS/TRELLIS.2 (MIT) are the most commercially clean image-to-3D models with PBR output; Hunyuan3D is higher-profile but territorially restricted.
- Godot 4's `FastNoiseLite` resource derives from Auburn/FastNoiseLite (general knowledge), so noise authored with that library ports directly to runtime shaders/heightmaps.

### Gaps
- No standalone "seamless PBR texture generator" with ≥3,000 stars was found via search (queries "seamless texture", "tiling texture", "pbr texture", topic:pbr-materials) — this niche is all < 2,000 stars.
- Could not verify Material Maker's CLI works without a display (truly headless) — docs only show the command.
- Did not verify ArmorPaint's current repo name/license precisely: armory3d/armortools was not found by search; armory3d/armory ("3D Graphics Creation Tools") appears to be its successor but this is inferred.

## Q2. Which are permissively licensed (MIT/Apache/CC0) and usable for a commercial game?

### Takeaway
Tool licenses (GPL/AGPL) generally don't infect assets you *output*, but model-weight licenses do restrict use. Permissive & commercially safe: Material Maker (MIT), InvokeAI/diffusers/ControlNet (Apache-2.0), SwarmUI (MIT), Real-ESRGAN (BSD-3), waifu2x (MIT), TRELLIS/TRELLIS.2/TripoSR/Unique3D (MIT), InstantMesh (Apache-2.0), FastNoiseLite (MIT), basis_universal (Apache-2.0), Pixelorama (MIT). Flag: FLUX.1 [dev] family (non-commercial weights), Hunyuan3D (territory-excluded custom license), CodeFormer, Stable Diffusion OpenRAIL weights (use restrictions), Aseprite (EULA).

### Cited Findings
- FLUX.1 [schnell] weights apache-2.0; all FLUX.1 [dev] variants under "FLUX.1-dev Non-Commercial License"; autoencoder apache-2.0 — [flux README](https://github.com/black-forest-labs/flux)
- Hunyuan3D 2.0 Community License "DOES NOT APPLY IN THE EUROPEAN UNION, UNITED KINGDOM AND SOUTH KOREA" — [LICENSE](https://github.com/Tencent-Hunyuan/Hunyuan3D-2/blob/main/LICENSE)
- TRELLIS.2 carries an MIT license badge — [README](https://github.com/microsoft/TRELLIS.2)
- GitHub-detected licenses (search API, 2026-12-18): Material Maker MIT; ComfyUI GPL-3.0; A1111 AGPL-3.0; Upscayl AGPL-3.0; InvokeAI Apache-2.0; diffusers Apache-2.0; Real-ESRGAN BSD-3-Clause; chaiNNer GPL-3.0; dream-textures GPL-3.0; Materialize GPL-3.0; DeepBump GPL-3.0; TextureLab GPLv3 — [GitHub search API](https://docs.github.com/en/rest/search/search#search-repositories)
- Poly Haven API: "Free to use for any purpose, personal or commercial, forever. The assets themselves are CC0 and never require attribution — but building on the live API specifically requires a small 'Powered by Poly Haven' credit." — [Public-API README](https://github.com/Poly-Haven/Public-API)
- Upscayl is AGPL-3.0 — [repo](https://github.com/upscayl/upscayl)

### Inferences
- Using a GPL/AGPL *tool* (ComfyUI, Upscayl, Materialize) to produce images is normally fine for a commercial game because you don't ship the tool; what matters is the *model weights' license*. Don't embed GPL tools in the shipped game.
- Safest commercial model stack: SDXL/SD-family (OpenRAIL++, allows commercial with use-restrictions) or FLUX.1 [schnell] (Apache-2.0); avoid FLUX [dev] outputs unless a commercial license is bought.
- Note this is a Magic: The Gathering mashup — IP/trademark risk (Wizards of the Coast) dwarfs texture-tool licensing; AI-generated textures should avoid replicating MTG card art.
- Caution: search surfaced repos from throwaway-looking accounts (e.g., linknimiball1974/ai-texture-forge ★692, onuncapca1973/patchmind-free-api-for-blender ★717) with recent pushes and high stars — this pattern is common for malware-laden "free AI tool" repos; do not install without review.

### Gaps
- Did not individually read LICENSE files for NOASSERTION repos (WaveFunctionCollapse, gdquest-demos/godot-shaders, Hunyuan3D-2.1, stable-fast-3d, armory3d/armory); check before shipping.
- Real-ESRGAN pretrained-weights license (vs. BSD-3 code) not separately verified.

## Q3. Which work offline/CLI so an AI agent can script them in a build pipeline?

### Takeaway
Fully scriptable offline: Material Maker (`--export-material --target Godot`), realesrgan-ncnn-vulkan / waifu2x-ncnn-vulkan (single-binary Vulkan CLIs, directory input), diffusers (Python), ComfyUI (HTTP API with JSON workflows, GPL), InvokeAI (API), ImageMagick/Pillow (channel packing), basis_universal/astc-encoder (compression), EmbarkStudios/texture-synthesis (Rust CLI), polydown (CLI for Poly Haven).

### Cited Findings
- Material Maker batch export: `material_maker --export-material --target <engine> -o <output_path> <input_files>` — [docs](https://github.com/RodZill4/material-maker/blob/master/material_maker/doc/command_line.rst)
- Real-ESRGAN-ncnn-vulkan: `-i input-path (jpg/png/webp) or directory`, `-n` model (realesrgan-x4plus etc.), `-s` scale, tile-size and thread tuning — [README](https://github.com/xinntao/Real-ESRGAN-ncnn-vulkan)
- ComfyUI describes itself as "GUI, api and backend" — [repo](https://github.com/Comfy-Org/ComfyUI)
- diffusers (Apache-2.0) is a Python library, active 2026-12-18 — [repo](https://github.com/huggingface/diffusers)
- TRELLIS.2 is driven via Python API/`setup.sh`, needs CUDA (default PyTorch 2.6.0 + CUDA 12.4) — [README](https://github.com/microsoft/TRELLIS.2)
- TextureLab is a Qt6 GUI app (no CLI documented in README) — [README](https://github.com/njbrown/texturelab)

### Inferences
- A practical agent pipeline: Python script → diffusers/ComfyUI API (tileable albedo per guild) → DeepBump/Material-Map-Generator (normal/height/roughness) → realesrgan-ncnn-vulkan → ImageMagick packing into Terrain3D's expected albedo+height / normal+roughness layout → drop into Godot `res://` for import.
- All AI steps need a local NVIDIA GPU (CUDA) or Vulkan GPU; the cloud container running the agent likely lacks one, so heavy generation should run on the user's machine.

### Gaps
- Upscayl has a separate CLI backend (upscayl-ncnn) but search returned no result for `upscayl/upscayl-ncnn`; not verified.

## Q4. Which sources of CC0 textures (Poly Haven / ambientCG) have GitHub tooling?

### Takeaway
Poly Haven has official GitHub tooling (public API, Blender add-on) and a solid community CLI downloader (polydown); ambientCG's GitHub tooling is small/community-only. None exceed 3,000 stars — these are runners-up but very important as free CC0 sources for jungle/city surfaces.

### Cited Findings
- Poly-Haven/Public-API — ★65 — AGPL-3.0 (code) — 2026-12-17 — live at api.polyhaven.com; assets CC0; live-API use needs "Powered by Poly Haven" credit; expects a descriptive User-Agent — [README](https://github.com/Poly-Haven/Public-API)
- Poly-Haven/polyhavenassets — ★579 — GPL-3.0 — 2026-12-01 — Blender asset-browser add-on — [repo](https://github.com/Poly-Haven/polyhavenassets)
- Poly-Haven/polyhaven.com — ★94 — AGPL-3.0 — site source — [repo](https://github.com/Poly-Haven/polyhaven.com)
- agmmnn/polydown — ★113 — MIT — 2026-04-21 — batch downloader using Poly Haven API: `polydown textures`, `-tf png`, `--maps Diffuse Rough`, category filters — [README](https://github.com/agmmnn/polydown)
- ambientCG community tooling: struffel/PBR.ONE ★41 MIT 2026-12-12 (browser PBR previewer, originally built for ambientCG); alvarognnzz/ambientcg-downloader ★25 no license; VenitStudios/AmbientCG ★131 CC0 — [PBR.ONE](https://github.com/struffel/PBR.ONE)
- Godot-packaged prototype textures: Calinou/kenney-prototype-textures ★70 — [repo](https://github.com/Calinou/kenney-prototype-textures)
- Discovery lists: Calinou/awesome-godot ★11,117 CC-BY-4.0 2026-11-09; ellisonleao/magictools ★18,076 MIT 2026-12-11; Calinou/awesome-gamedev ★3,283 CC-BY-SA-4.0 2026-08-25 — [awesome-godot](https://github.com/Calinou/awesome-godot)

### Inferences
- For a jungle + cityscape map, Poly Haven (polydown CLI) plus ambientCG give enough CC0 ground/rock/bark/brick/cobble materials to greybox all ten guild districts before any custom/AI texturing; Material Maker can then stylize/tint per guild.
- Pull via the API at build time rather than committing gigabytes; cache locally and keep the "Powered by Poly Haven" credit if hitting the live API from tooling.

### Gaps
- ambientCG's own API/website repo was not found on GitHub via search (ambientCG/ambientCG-website not resolvable); its API terms not verified here.
- Star counts drift daily; values are a 2026-12-18 snapshot.
