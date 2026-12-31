#!/usr/bin/env python3
"""Imports the picked art-pipeline results into the game.

For every roster item in data/equipment.json, using picks.json:
  * icon  -> assets/icons/equipment/<game id>.png (128 px, transparent)
  * model -> assets/models/equipment/<game id>.glb, fitted to the code-built
    model it replaces (scripts/items/armory.gd picks it up by itself): same
    grip (fist at the origin), same length, long axis and head end matched.
    `"model": -1` (or kinds without meshes: armor, saddles) removes any model.
<game id> is the item's `same_as` when it has one.

Needs the code-model bounds first:
    godot --headless --path . --script tools/equipment_fit.gd -- /tmp/fit.json
    HF_TOKEN=... python3 tools/art_pipeline/import_art.py /tmp/fit.json
(pip install huggingface_hub trimesh numpy pillow; in Claude cloud sessions
HF_TOKEN=proxy-injected). Afterwards run `godot --headless --path . --import`.
"""
import io
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
REPO = os.environ.get("SHARDBOUND_ART", "Chonqueee/shardbound-art")
ICON_DIR = os.path.join(ROOT, "assets", "icons", "equipment")
MODEL_DIR = os.path.join(ROOT, "assets", "models", "equipment")
ICON_SIZE = 128


def fetch(path: str) -> str:
    from huggingface_hub import hf_hub_download
    return hf_hub_download(REPO, path, repo_type="dataset", token=os.environ.get("HF_TOKEN") or "proxy-injected")


def pick_of(picks: dict, rid: str):
    p = picks.get(rid, 0)
    if isinstance(p, dict):
        return int(p.get("model", 0)), int(p.get("icon", 0))
    return int(p), int(p)


def fit_mesh(mesh, pos, size):
    """Rotate/scale/move mesh (trimesh) onto the code model's box (pos, size: xyz)."""
    v = np.asarray(mesh.vertices, dtype=np.float64)
    c = v.mean(0)
    # principal axes of the AI model: major, middle, minor
    _, _, vt = np.linalg.svd(v - c, full_matrices=False)
    axes = vt                                        # rows: unit vectors, largest spread first
    proj = (v - c) @ axes.T
    ext = proj.max(0) - proj.min(0)
    # target: code box axes sorted by size
    size = np.asarray(size, dtype=np.float64)
    pos = np.asarray(pos, dtype=np.float64)
    order = np.argsort(-size)                        # code axis index for major, middle, minor
    # head end of the AI model: the half with more surface (blade, axe head, crystal) -
    # the very tip of a blade is narrow, so comparing the ends alone gets swords backwards
    f = np.asarray(mesh.faces)
    tri = v[f]
    area = 0.5 * np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
    fu = (tri.mean(1) - c) @ axes[0]
    mid = (proj[:, 0].min() + proj[:, 0].max()) * 0.5
    wide_hi = area[fu > mid].sum() >= area[fu <= mid].sum()
    # head end of the code model: the end farther from the fist (origin)
    k = order[0]
    code_head_pos = (pos[k] + size[k]) >= -pos[k]
    sym = abs((pos[k] + size[k]) + pos[k]) < 0.1 * size[k]   # centred on the fist: bows, staves held mid
    sign0 = 1.0 if (wide_hi == code_head_pos or sym) else -1.0
    R = np.zeros((3, 3))
    R[order[0]] = axes[0] * sign0
    R[order[1]] = axes[1]
    R[order[2]] = axes[2]
    if np.linalg.det(R) < 0:                         # keep it a rotation (no mirror, no inside-out)
        R[order[2]] = -R[order[2]]
    s = size[k] / max(ext[0], 1e-6)
    v2 = (v - c) @ R.T * s
    # centre the fitted model on the code model's box centre
    v2 += (pos + size * 0.5) - (v2.min(0) + v2.max(0)) * 0.5
    mesh.vertices = v2
    return mesh


TEX_MAX = 512   # a held item is small on screen: 512 px JPEG keeps the repo light


def shrink_texture(mesh) -> None:
    mat = getattr(mesh.visual, "material", None)
    img = getattr(mat, "baseColorTexture", None)
    if img is None:
        return
    img = img.convert("RGB")
    if max(img.size) > TEX_MAX:
        img = img.resize((TEX_MAX, TEX_MAX), Image.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=86, optimize=True)
    buf.seek(0)
    mat.baseColorTexture = Image.open(buf)       # .format == "JPEG": glTF embeds it as image/jpeg


def main(fit_path: str) -> int:
    import trimesh
    roster = json.load(open(os.path.join(ROOT, "data", "equipment.json")))["items"]
    picks = json.load(open(os.path.join(HERE, "picks.json")))
    fit = json.load(open(fit_path))
    index = json.load(open(os.path.join(HERE, "chunks", "index.json")))
    chunk_of = {i: c["chunk"] for c in index["chunks"] for i in c["items"]}
    os.makedirs(ICON_DIR, exist_ok=True)
    os.makedirs(MODEL_DIR, exist_ok=True)
    n_icon = n_model = n_code = 0
    for rid, e in roster.items():
        gid = str(e.get("same_as", rid))
        cid = chunk_of[rid]
        m_pick, i_pick = pick_of(picks, rid)
        # icon
        im = Image.open(fetch("chunks/%s/mesh/%s_c%d_icon.png" % (cid, rid, i_pick))).convert("RGBA")
        im.resize((ICON_SIZE, ICON_SIZE), Image.LANCZOS).save(os.path.join(ICON_DIR, gid + ".png"), optimize=True)
        n_icon += 1
        # model
        out = os.path.join(MODEL_DIR, gid + ".glb")
        wants = e["art"].get("mesh", True) and m_pick >= 0 and "size" in fit.get(rid, {})
        if not wants:
            if os.path.exists(out):
                os.remove(out)
            n_code += 1
            continue
        mesh = trimesh.load(fetch("chunks/%s/mesh/%s_c%d.glb" % (cid, rid, m_pick)), force="mesh")
        mesh = fit_mesh(mesh, fit[rid]["pos"], fit[rid]["size"])
        shrink_texture(mesh)
        mesh.export(out)
        n_model += 1
    print("icons: %d, models: %d, code-built kept: %d" % (n_icon, n_model, n_code))
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        raise SystemExit(1)
    raise SystemExit(main(sys.argv[1]))
