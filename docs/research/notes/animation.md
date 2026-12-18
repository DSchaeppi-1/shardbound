# Character & Creature Animation Repos for a Godot 4 3D Game (MTG/Ravnica × ARK)

How I checked: star counts, SPDX license, last push date and archived status all come from the GitHub REST search API (`gh api search/repositories -f q="repo:owner/name ..."`), run on **2026-12-18**. Per-repo `gh api repos/...` and GraphQL are blocked in this session, so I used the search endpoint. "NOASSERTION" means GitHub could not detect a standard license, which usually points to a custom or non-commercial license. Where I read the license text myself, it is noted.

**License flags:** ✅ = permissive/commercial OK · ⚠️ = conditional (copyleft, registration, territory limits, or weights licensed differently from the code) · ⛔ = non-commercial / research-only

Pipeline reminder: Godot 4 imports glTF 2.0 (.glb/.gltf) natively and FBX (via ufbx in 4.3+ / FBX2glTF). Most tools below export FBX/BVH/SMPL. The usual route into Godot is: tool → Blender (glTF-Blender-IO exporter) → .glb → Godot import with a BoneMap/SkeletonProfileHumanoid retarget.

## Auto-rigging tools (humanoid and non-humanoid/quadruped/dragon)

### Takeaway
**Mesh2Motion** (3,929★, code MIT / animations CC0) is the only repo over 3,000★ that does full Mixamo-style auto-rig plus an animation library for both humans and non-humanoids (fox/quadruped, bird, dragon, and reportedly spider/snake rigs), with GLB export. That makes it the best fit for this game's tameable creatures. **UniRig** (2,666★, MIT code) is the strongest ML auto-rigger for arbitrary meshes (humans, animals, dragons) but sits just under 3,000★. Blender (23,948★) plus Rigify (bundled) and glTF-Blender-IO remain the backbone.

### Cited Findings
- **Mesh2Motion/mesh2motion-app**: 3,929★, GitHub reports NOASSERTION, pushed 2026-11-29. Described as "Import a 3D Model and automatically assign and export animations." Its README says "The code and platform are all licensed under the very permissive MIT license" and the art assets (models, rigs, animations) are "all licensed under CC0." Import and export are GLB/GLTF only; there is no FBX. ✅ — [GitHub](https://github.com/Mesh2Motion/mesh2motion-app)
- Mesh2Motion supports quadrupeds (fox, cat, horse) and birds as well as bipeds. Later updates added a dragon rig, and the quadruped rig was renamed "fox." The human animation library comes from Quaternius. — [GameFromScratch](https://gamefromscratch.com/mesh2motion-open-source-mixamo-alternative/); [Digital Production, Update 6](https://digitalproduction.com/2025/10/30/mesh2motion-update-6-adds-explore-library-and-rebuilt-rigs); spider and snake rigs: [80.lv](https://80.lv/articles/mesh2motion-animation-app-introduces-spider-and-snake-rigs/)
- Related repos: Mesh2Motion/mesh2motion-assets (117★, CC0-1.0, source art and animations); Mesh2Motion/mesh2motion-desktop (141★); Mesh2Motion/mesh2motion-godot (2★, MIT, "projects that utilize the Godot game engine"). — GitHub search API, 2026-12-18
- **VAST-AI-Research/UniRig**: 2,666★, MIT, pushed 2026-06-04 (SIGGRAPH 2025). It predicts the skeleton and skinning weights for "humans, animals, objects," with demos of a devil, dragon, rabbit and giraffe. Input: .obj/.fbx/.glb/.vrm. Output: FBX skeleton and skin, merged into a rigged GLB. Needs a CUDA GPU with at least 8 GB VRAM. The weights are on Hugging Face and the README gives no separate license for them. Bone attributes for physics (e.g., stiffness) are marked "Coming Soon." ✅ code / ⚠️ check weights — [GitHub](https://github.com/VAST-AI-Research/UniRig)
- VAST-AI-Research/SkinTokens: 850★, MIT, pushed 2026-05-12 (skinning research from the same group). VAST-AI-Research/AniGen: 631★, NOASSERTION, SIGGRAPH 2026, "Animatable 3D Asset Generation." — GitHub search API
- **Seed3D/Puppeteer** (482★, Apache-2.0, NeurIPS 2025, "Rig and Animate Your 3D Models") and **Seed3D/MagicArticulate** (423★, Apache-2.0, CVPR 2025): ByteDance Seed auto-riggers. ✅ code — GitHub search API
- **jasongzy/Make-It-Animatable**: 538★, MIT, pushed 2026-11-25, CVPR 2025 Highlight. ✅ — GitHub search API
- **zhan-xu/RigNet**: 1,553★, **GPL-3.0**, pushed 2024-11 (SIGGRAPH 2020 neural rigging). ⚠️ copyleft, but it is an offline tool, so its outputs are not covered by GPL. — GitHub search API
- Isabella98Liu/RigAnything: 182★, NOASSERTION. — GitHub search API
- **blender/blender** (official mirror): 23,948★, GPL (NOASSERTION in the API), active 2026-12-18. **KhronosGroup/glTF-Blender-IO**: 1,720★, Apache-2.0, active 2026-12-16; this is the exporter that produces Godot-ready .glb files. — GitHub search API
- **absolute-quantum/cats-blender-plugin**: 4,151★, MIT, last push 2024-05-28 (may be stale). A Blender add-on that fixes and optimizes humanoid avatar rigs (VRChat/MMD-oriented). ✅ — GitHub search API
- **Mwni/blender-animation-retargeting**: 761★, no license file, pushed 2026-08-09. A Blender add-on that transfers animations and poses between armatures. ⚠️ no license means all rights reserved. — GitHub search API
- An "AccuRIG alternative" search (`auto rigging stars:>500`, `topic:auto-rigging`) found **no** auto-rigging repo over 3,000★ besides Mesh2Motion. — GitHub search API

### Inferences
- Recommended creature pipeline: model the mesh (or generate it with Hunyuan3D/TRELLIS, covered elsewhere) → **UniRig** or **Mesh2Motion** for an auto skeleton → clean up in Blender → export .glb → Godot. Mesh2Motion's fox/dragon/bird rig templates line up with ARK-style creature classes (quadruped mounts, fliers, dragons). Its CC0 animation library can be shipped commercially.
- For hero planeswalkers and NPCs, a humanoid auto-rig (Mesh2Motion human, or a Mixamo-compatible skeleton) plus Godot's SkeletonProfileHumanoid retargeting gives access to large CC0 humanoid libraries (see section 3).
- Large bosses (Eldrazi-like, multi-limbed) are likely to need manual Rigify rigs. No auto-rigger in this list supports arbitrary tentacle or many-limb topology reliably, beyond UniRig's general-skeleton claims.

### Gaps
- I could not confirm the UniRig Hugging Face weight license, or the exact list of Mesh2Motion rig types in the current release. The README does not list them; the list above comes from news articles.
- Rigify has no standalone GitHub repo over 3,000★ (it ships inside Blender), so it is not listed separately.

## Motion capture from video, AI motion generation (text-to-motion), and retargeting

### Takeaway
Many repos qualify, but licenses vary widely. The clearest commercially usable options over 3,000★ are **toyxyz_RGBMocap** (MIT code, exports FBX/BVH, though some bundled model weights are non-commercial), **google-ai-edge/mediapipe** plus **kalidokit** (Apache/MIT, real-time pose to rig), **NVIDIA Kimodo** (Apache code; weights under the NVIDIA Open Model License), and **GuyTevet/motion-diffusion-model** (MIT code, but it relies on SMPL/HumanML3D assets that are non-commercial). Almost all human-motion ML relies on **SMPL** body models and the AMASS/HumanML3D data, which are research-only, so the clean commercial route is usually generating or capturing motion and then retargeting it to your own skeleton. Check each weight and dataset license separately.

### Cited Findings
**Video → mocap (3,000★+)**
- **google-ai-edge/mediapipe**: 38,233★, Apache-2.0, active 2026-12-18. Cross-platform live ML, including pose landmarks. ✅ — GitHub search API
- **CMU-Perceptual-Computing-Lab/openpose**: 34,668★, NOASSERTION, last push 2024-08-03. ⛔ OpenPose is under a CMU academic/non-commercial license; commercial use needs a paid license. (I did not re-read the license text this session; it is widely documented.) — GitHub search API
- **freemocap/freemocap**: 11,071★, **AGPL-3.0**, pushed 2026-12-02. The README says the maintainers are open to a different license for a fee. ⚠️ — [GitHub](https://github.com/freemocap/freemocap)
- **MVIG-SJTU/AlphaPose**: 8,638★, NOASSERTION, pushed 2024-05. ⛔ likely non-commercial (not re-verified). — GitHub search API
- **open-mmlab/mmpose**: 8,126★, Apache-2.0, pushed 2025-08-04. Includes 2D/3D human pose and animal pose. ✅ — GitHub search API
- **DeepLabCut/DeepLabCut**: 5,879★, **LGPL-3.0**, active 2026-12-18. Markerless pose estimation for animals. It could capture real-animal (dog/horse) motion from video as reference for creatures. ⚠️ LGPL, but it is an offline tool. — GitHub search API
- **yeemachine/kalidokit**: 5,742★, MIT, pushed 2025-08-18. "Blendshape and kinematics calculator for Mediapipe/Tensorflow.js Face, Eyes, Pose, and Finger tracking." ✅ — GitHub search API
- **toyxyz/toyxyz_RGBMocap**: 5,531★, NOASSERTION, pushed 2026-12-16. A native Windows video-to-mocap app with contact correction and humanoid retargeting. Exports **FBX and BVH**, VMD, Blender projects, and live streaming to Blender/Unreal. Original code is MIT. Third-party models keep their own licenses: per the README, the FlowHMR model card "allows commercial use of generated motion, including in games," but its pretrained weights are limited to "non-commercial educational, research and nonprofit purposes." ⚠️ — [GitHub](https://github.com/toyxyz/toyxyz_RGBMocap)
- **facebookresearch/sapiens**: 5,451★, NOASSERTION, pushed 2026-05-26. High-resolution human-task models (pose, segmentation, depth). ⚠️ custom license, not verified. — GitHub search API
- **zju3dv/EasyMocap**: 5,016★, pushed 2026-09-15. The LICENSE is the "Project Registration License (PRL) v1.0" (2026). Commercial use is **allowed free of charge if the project is registered** before use; no approval or fee is needed. ⚠️ — [LICENSE](https://github.com/zju3dv/EasyMocap/blob/master/LICENSE)
- **facebookresearch/sam-3d-body**: 3,851★, NOASSERTION, pushed 2026-02-19. Meta's SAM 3D Body (single-image human mesh recovery). ⚠️ license not verified. — GitHub search API
- **xianfei/SysMocap**: 3,286★, **MPL-2.0**, pushed 2026-12-01. "A real-time motion capture system for 3D virtual character animating." ✅/⚠️ weak copyleft — GitHub search API
- **mkocabas/VIBE**: 3,222★, NOASSERTION, last push 2023. ⛔ depends on SMPL (non-commercial). — GitHub search API
- **facebookresearch/VideoPose3D**: 4,068★, NOASSERTION, **archived**. — GitHub search API

**Video → mocap runners-up (under 3,000★)**
- IDEA-Research/DWPose 2,879★ (Apache-2.0); jyjblrd/Low-Cost-Mocap 2,716★ (MIT, multi-camera hardware mocap); zju3dv/GVHMR 2,407★ (NOASSERTION, active 2026-12-14); ViTAE-Transformer/ViTPose 2,236★ (Apache-2.0); vchoutas/smplify-x 2,195★ (⛔ SMPL-X); shubham-goel/4D-Humans 1,755★ (MIT code, SMPL dependency); jeffffffli/HybrIK 1,635★ (MIT); Arthur151/ROMP 1,545★ (Apache-2.0); Walter0807/MotionBERT 1,471★ (Apache-2.0); yohanshin/WHAM 1,186★ (MIT code); FORTH-ModelBasedTracker/MocapNET 957★ (outputs BVH directly); KevinLTT/video2bvh 660★ (MIT, stale since 2020); facebookresearch/frankmocap 2,291★ (archived). — GitHub search API

**Text-to-motion / AI motion generation**
- **nv-tlabs/kimodo**: 4,684★, Apache-2.0 (code), pushed 2026-10-15. A kinematic motion diffusion model driven by text plus keyframe, end-effector and 2D-path constraints, trained on 700 hours of optical mocap. Outputs NPZ (joint positions and rotations, foot contacts), SMPL-X AMASS NPZ, or robot CSV. Skeletons: SOMA 77-joint, Unitree G1, SMPL-X. Weights: SOMA/G1 models under the **NVIDIA Open Model License**; Kimodo-SMPLX-RP-v1 under the **NVIDIA R&D Model license** ⛔. No BVH or FBX output is mentioned, so a converter is needed. ⚠️ — [GitHub](https://github.com/nv-tlabs/kimodo)
- **GuyTevet/motion-diffusion-model** (MDM): 4,183★, MIT, pushed 2025-10-01. ⚠️ it is trained on HumanML3D/AMASS and uses SMPL, which are non-commercial. — GitHub search API
- **Tencent-Hunyuan/HY-Motion-1.0**: 2,774★ (under 3k), NOASSERTION, pushed 2026-11-13. A billion-parameter DiT/flow-matching text-to-motion model that "generate[s] skeleton-based 3D character animations." License is "tencent-hunyuan-community." A GitHub issue reports that it **excludes the EU, UK and South Korea**, and a Japanese article reports free commercial use except for services with over 100M MAU. ⚠️ territory-restricted — [GitHub](https://github.com/Tencent-Hunyuan/HY-Motion-1.0); [HF](https://huggingface.co/tencent/HY-Motion-1.0); [issue #49](https://github.com/Tencent-Hunyuan/HY-Motion-1.0/issues/49); [weel.co.jp](https://weel.co.jp/media/tech/hy-motion-1-0/); sibling license wording: [Hunyuan3D 2.0 CLA](https://open.windriver.com/info/uni-license-list/licenses/tencent-hunyuan-3d-2.0-cla.html)
- Under-3k text-to-motion: OpenMotionLab/MotionGPT 2,011★ (MIT); EricGuo5513/HumanML3D 1,585★ (MIT scripts, but the data derives from AMASS ⛔); EricGuo5513/momask-codes 1,362★ (MIT); IDEA-Research/Motion-X 908★; Mael-zys/T2M-GPT 786★ (Apache-2.0); ChenFengYe/motion-latent-diffusion 754★ (MIT); IDEA-Research/HumanTOMATO 365★. — GitHub search API
- Physics-based character control: **sebastianstarke/AI4Animation** 8,980★ (no license file; the README says it is "only for research or education purposes" and "not freely available for commercial use," and its mocap is CC BY-NC 4.0) ⛔. It includes "Mode-Adaptive Neural Networks for Quadruped Motion Control" (SIGGRAPH 2018) with mocap data, and DeepPhase (SIGGRAPH 2022). It is Unity-based, with a 2026 Python remake. — [GitHub](https://github.com/sebastianstarke/AI4Animation). Also NVlabs/ProtoMotions 2,534★ (Apache-2.0) and nv-tlabs/ASE 1,132★ (NOASSERTION). These are research and simulation tools, not for runtime in Godot.
- 2D-image animation (video generation, not rigged 3D): HumanAIGC/AnimateAnyone 14,782★ (Apache-2.0), facebookresearch/AnimatedDrawings 12,812★ (MIT, **archived**), MooreThreads/Moore-AnimateAnyone 3,521★, Tencent/MimicMotion 2,700★. These matter little for a 3D Godot game, except for drawn 2D-to-3D concept work. — GitHub search API

**Retargeting / format conversion**
- **assimp/assimp**: 13,393★, BSD-3-style (NOASSERTION in API), active. Loads 40+ formats, including FBX/BVH/glTF. ✅ — GitHub search API
- **guillaumeblanc/ozz-animation**: 3,426★, MIT-style (NOASSERTION in API), pushed 2026-08-01. A C++ skeletal animation runtime and toolset; offers a reference if a custom GDExtension animation runtime is ever needed. ✅ — GitHub search API
- **vrm-c/UniVRM**: 3,451★, MIT (Unity). Related: pixiv/three-vrm 2,372★ (MIT), saturday06/VRM-Addon-for-Blender 1,781★ (MIT, active 2026-12-18), V-Sekai/godot-vrm 493★ (Godot VRM import). Useful if humanoid NPCs adopt VRM. — GitHub search API
- facebookincubator/FBX2glTF 2,357★; godotengine/FBX2glTF 425★ (Godot's fork, pushed 2024-11). NVIDIA/soma-retargeter 784★ (Apache-2.0, SOMA BVH → robot; works with Kimodo SOMA output). softcat477/SMPL-to-FBX 384★ (MIT). — GitHub search API

### Inferences
- **The SMPL trap:** most video-mocap and text-to-motion research (VIBE, 4D-Humans, WHAM, MDM, MoMask, HumanML3D) depends on SMPL/SMPL-X body models and AMASS data, which are licensed for non-commercial research. For a commercial release, prefer pipelines whose *weights and data* allow commercial output: toyxyz_RGBMocap with commercial-safe model settings, mediapipe/kalidokit, Kimodo SOMA under the NVIDIA Open Model License (read its terms), HY-Motion outside the EU/UK/KR, or EasyMocap with registration.
- **None of the text-to-motion models generate quadruped or dragon motion.** They are all human-skeleton models. Creature motion has to come from Mesh2Motion's CC0 creature clips, hand keying, procedural animation in Godot (section 4), or AI4Animation's quadruped research (non-commercial, reference only).
- A practical hero/NPC loop: text-to-motion (Kimodo/HY-Motion) or video mocap (RGBMocap) → BVH/FBX → Blender retarget → .glb → Godot AnimationLibrary.

### Gaps
- I did not read the NVIDIA Open Model License text this session. I also did not re-verify the license texts for OpenPose, AlphaPose, sapiens or sam-3d-body (they show NOASSERTION). Check before shipping.
- HY-Motion's output format (SMPL vs FBX) is not stated on its README or HF page. The raw License.txt returned 404, so its terms come from secondary sources.
- mingyuan-zhang/MotionDiffuse and zcxu-eric/MagicAnimate returned no search hit (they may have been renamed or removed).

## Animation libraries and datasets with permissive licenses

### Takeaway
No dedicated animation-*data* repo over 3,000★ is cleanly permissive. The best Mixamo alternative for a commercial game is **Quaternius Universal Animation Library 1 & 2 (CC0, 120+ and 130 clips, Godot-compatible humanoid rig)**, which is distributed on itch/OpenGameArt/Godot Asset Store rather than GitHub. Mesh2Motion bundles Quaternius human clips and its own CC0 creature clips. The **Bandai Namco dataset (3,431★) is non-commercial**.

### Cited Findings
- **BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset**: 3,431★, last push 2023-07-04. Datasets are **CC BY-NC 4.0** ⛔; the Blender scripts are MIT. BVH format. Dataset-1 has 36,673 frames, 17 content types (daily, fighting, dance) and 15 styles. Dataset-2 has 384,931 frames, mainly locomotion, with 7 styles. — [GitHub](https://github.com/BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset)
- **ubisoft/ubisoft-laforge-animation-dataset** (LaFAN1): 1,684★, NOASSERTION (CC BY-NC-ND per Ubisoft, not re-verified) ⛔. — GitHub search API
- **Quaternius Universal Animation Library**: CC0, "free to use for personal, educational, and commercial projects." 120+ animations on a universal humanoid rig "compatible with Unreal Engine, Godot and Unity, ready for retargeting." UAL2 (January 2026) is also CC0, with about 70% of it free. ✅ — [itch.io](https://quaternius.itch.io/universal-animation-library); [Godot Asset Store](https://store.godotengine.org/asset/quaternius/universal-animation-library/); [UAL2](https://quaternius.com/packs/universalanimationlibrary2.html)
- Caveat: one Godot forum user reports that Quaternius clips use curve modifiers, and that mixing them with other retargeted libraries can cause pose glitches. — [Godot Forum](https://forum.godotengine.org/t/bone-poses-getting-messed-up-when-going-from-one-retargeted-animation-to-another/130611)
- **catprisbrey/Godot4-OpenAnimationLibraries**: 349★, **no license file**, pushed 2025-07. Ready-made Godot AnimationLibrary resources plus BoneMaps for retargeting via the Humanoid profile in the advanced import dialog. Its README does not state the animations' license or source. ⚠️ — [GitHub](https://github.com/catprisbrey/Godot4-OpenAnimationLibraries)
- Mesh2Motion/mesh2motion-assets: 117★, **CC0-1.0**. Rigs and animations, including creatures. ✅ — GitHub search API
- CMU mocap: no CMU-tooling repo over 3,000★ turned up in search.

### Inferences
- Commercial-safe humanoid base set: Quaternius UAL1+UAL2 (CC0) plus Mesh2Motion human clips. Creature base set: Mesh2Motion fox/bird/dragon clips (CC0). Fill the gaps with custom mocap (RGBMocap/EasyMocap) and hand keying.
- Use Bandai Namco, LaFAN1 and AI4Animation data only as internal reference or for training experiments, never in shipped assets.

### Gaps
- I did not verify the CMU Graphics Lab mocap terms (the site is outside GitHub). The CMU database has historically been free to use, but confirm.
- I found no permissive animal or quadruped mocap dataset on GitHub.

## Godot-side animation tooling (IK, procedural multi-leg locomotion, animation tree, motion matching)

### Takeaway
Godot itself (122,441★, MIT) now covers much of this natively. **Godot 4.6 reintroduced IK** through `IKModifier3D` (TwoBoneIK3D, FABRIK3D, CCDIK3D, JacobianIK3D, SplineIK3D), along with BoneConstraint3D and SkeletonModifier3D. Add-on repos are all under 3,000★; the most useful are GodotIK, godot-motion-matching, jigglebones and the Godot4-OpenAnimationLibraries. No Godot multi-legged procedural locomotion repo has meaningful traction (the best is 143★), so spider/quadruped/dragon foot placement will likely be custom code on top of the 4.6 IK nodes.

### Cited Findings
- **godotengine/godot**: 122,441★, MIT, active 2026-12-18. ✅ — GitHub search API
- Godot 4.6 IK class hierarchy: `IKModifier3D` → `TwoBoneIK3D`, `ChainIK3D` → (`SplineIK3D`, `IterateIK3D` → `FABRIK3D`, `CCDIK3D`, `JacobianIK3D`). TwoBoneIK3D is deterministic with a pole target (suits legs and arms). FABRIK3D is position-based and can zig-zag when the target is near the root. BoneConstraint3D can reference Node3D objects in 4.6. — [Godot docs: TwoBoneIK3D (4.6)](https://docs.godotengine.org/en/4.6/classes/class_twoboneik3d.html); [IKModifier3D docs](https://docs.godotengine.org/uk/4.x/classes/class_ikmodifier3d.html); [GameFromScratch](https://gamefromscratch.com/inverse-kinematics-ik-return-to-godot/); [Godot forum solver comparison](https://forum.godotengine.org/t/which-godot-4-6-ik-solver-is-best-for-player-pose-tracking-fabrik-vs-twobone-vs-ccd/129191). The official announcement is "Inverse kinematics returns to Godot 4.6" (godotengine.org/article/inverse-kinematics-returns-to-godot-4-6/); godotengine.org was not reachable from this session.
- **monxa/GodotIK**: 262★, MIT, pushed 2025-06-09. "3D Inverse Kinematics (IK) for Godot 4.3+! Supports scriptable constraints and multiple chains." Partly superseded by the 4.6 built-ins. ✅ — GitHub search API
- **GuilhermeGSousa/godot-motion-matching**: 272★, MIT, pushed 2026-11-10. A motion matching plugin for Godot 4. ✅ — GitHub search API
- **Bauxitedev/godot-jigglebones**: 276★, MIT, last push 2022 (written for Godot 3.0; Godot 4.4+ has a built-in SpringBoneSimulator3D, see Gaps). Use it for tails, wings and ears. — GitHub search API
- **CBerry22/Godot-4.0-Procedural-Animation**: 143★, MIT, pushed 2023-03. Neurotremolo/Gecko: 106★, no license, 2020. These are the only procedural-locomotion hits, and both are small and stale. — GitHub search API
- **gdquest-demos/godot-4-3d-third-person-controller**: 1,058★, NOASSERTION (GDQuest code is usually MIT and assets CC-BY; not verified), pushed 2026-08-15. Shows an AnimationTree-driven TPS character. — GitHub search API
- Snaiel/Godot4ThirdPersonCombatPrototype: 246★, MIT, 2024. Shows combat animation with AnimationTree. — GitHub search API
- Retargeting in Godot: in Advanced Import, add a BoneMap with a Humanoid profile so imported libraries share bone names; then add libraries via AnimationPlayer → Manage Animations. — [Godot4-OpenAnimationLibraries README](https://github.com/catprisbrey/Godot4-OpenAnimationLibraries)

### Inferences
- **Creatures:** use TwoBoneIK3D per leg, with raycast foot targets and a gait phase script, for quadruped mounts. Use ChainIK3D/FABRIK3D for dragon necks and tails, and spring bones for wings and tails. This is custom work because no mature Godot multi-leg locomotion add-on exists.
- **Bosses:** large multi-limb bosses can combine authored attack clips (AnimationTree state machines and blend spaces) with IK for ground contact and look-at.
- Motion matching (godot-motion-matching) is optional polish for player planeswalkers. AnimationTree blend spaces are enough for an early build.
- Physics-based ragdoll and hit reactions fit naturally with Jolt (the user's chosen physics engine), via PhysicalBoneSimulator3D.

### Gaps
- I could not fetch the official Godot 4.6 IK blog post (godotengine.org is blocked in this session's network), and the class docs found include dev-branch pages. Confirm exact property names against the stable 4.6/4.7 reference.
- I could not source-verify the claim that Godot 4.4 added SpringBoneSimulator3D/LookAtModifier3D this session. It comes from training-time memory, so treat it as unverified.
- No Godot add-on over 3,000★ exists for animation specifically. Every Godot-side runner-up above is under 300★ except the GDQuest demo (1,058★).
