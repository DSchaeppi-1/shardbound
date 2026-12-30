#!/usr/bin/env python3
"""Shardbound art pipeline worker: one process per GPU, one or more stages.

Stages (each saves per chunk, so a cut-off loses only the chunk in progress):
  embed  T5 + CLIP prompt embeddings (bf16 on GPU if it works, else fp32 on CPU;
         FLUX's text encoders degrade in fp16). Kept locally under work/emb.
  img    FLUX.1-schnell (Apache-2.0), 4-bit NF4 transformer, fp32 VAE:
         N concept images per item -> chunks/<id>/img/ on the store.
  mesh   background removal -> transparent icon for every item; then, for items
         with mesh=true, TripoSR (MIT) image -> mesh, decimation, CPU texture
         bake, GLB + preview; contact sheet -> chunks/<id>/mesh/.

A stage is done for a chunk when its DONE.json (uploaded LAST, listing the
chunk's item ids) is on the store. Reruns skip finished chunks.

Store: --store hf:<user>/<dataset>  (needs HF_TOKEN)  or  --store local:<dir> (tests).
--fake replaces every model with a CPU stand-in to test the plumbing.
"""
from __future__ import annotations

import argparse
import gc
import json
import os
import shutil
import sys
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

FLUX = "black-forest-labs/FLUX.1-schnell"
TRIPOSR = "stabilityai/TripoSR"
FACES = {"weapon": 6000, "tool": 5000, "ammo": 4000, "offhand": 7000, "armor": 9000, "saddle": 9000}


def log(stage: str, msg: str) -> None:
    print("%s [%s] %s" % (time.strftime("%H:%M:%S"), stage, msg), flush=True)


def retry(fn, tries: int = 4, what: str = "call"):
    for k in range(tries):
        try:
            return fn()
        except Exception as e:  # network hiccups on Kaggle are common
            if k == tries - 1:
                raise
            log("store", "%s failed (%s), retrying" % (what, e))
            time.sleep(5 * (k + 1))


# ------------------------------------------------------------------ stores

class LocalStore:
    """Directory standing in for the HF dataset (tests, or Colab + Drive)."""

    def __init__(self, root: str, work: Path):
        self.root = Path(root)
        self.root.mkdir(parents=True, exist_ok=True)
        self.work = work

    def marker(self, cid: str, stage: str):
        p = self.root / "chunks" / cid / stage / "DONE.json"
        return json.loads(p.read_text()) if p.exists() else None

    def fetch(self, cid: str, stage: str) -> None:
        src = self.root / "chunks" / cid / stage
        dst = self.work / "chunks" / cid / stage
        if src.exists() and src != dst:
            shutil.copytree(src, dst, dirs_exist_ok=True)

    def publish(self, cid: str, stage: str, marker: dict) -> None:
        src = self.work / "chunks" / cid / stage
        dst = self.root / "chunks" / cid / stage
        if src != dst:
            shutil.copytree(src, dst, dirs_exist_ok=True, ignore=shutil.ignore_patterns("DONE.json"))
        (dst / "DONE.json").write_text(json.dumps(marker, indent=1))


class HFStore:
    """Private Hugging Face dataset repo. DONE.json is uploaded after the files."""

    def __init__(self, repo: str, work: Path):
        from huggingface_hub import HfApi
        self.repo = repo
        self.work = work
        self.token = os.environ.get("HF_TOKEN")
        if not self.token:
            raise SystemExit("HF_TOKEN is not set (add it as a Kaggle secret)")
        self.api = HfApi(token=self.token)
        retry(lambda: self.api.create_repo(repo, repo_type="dataset", private=True, exist_ok=True), what="create_repo")
        self._files: set = set()
        self._t = 0.0

    def _list(self) -> set:
        if time.time() - self._t > 45:
            self._files = set(retry(lambda: self.api.list_repo_files(self.repo, repo_type="dataset"), what="list"))
            self._t = time.time()
        return self._files

    def marker(self, cid: str, stage: str):
        rp = "chunks/%s/%s/DONE.json" % (cid, stage)
        if rp not in self._list():
            return None
        from huggingface_hub import hf_hub_download
        p = retry(lambda: hf_hub_download(self.repo, rp, repo_type="dataset", token=self.token,
                                          local_dir=str(self.work / "_store")), what="download marker")
        return json.loads(Path(p).read_text())

    def fetch(self, cid: str, stage: str) -> None:
        from huggingface_hub import snapshot_download
        retry(lambda: snapshot_download(self.repo, repo_type="dataset", token=self.token, local_dir=str(self.work),
                                        allow_patterns=["chunks/%s/%s/*" % (cid, stage)]), what="fetch")

    def publish(self, cid: str, stage: str, marker: dict) -> None:
        d = self.work / "chunks" / cid / stage
        retry(lambda: self.api.upload_folder(repo_id=self.repo, repo_type="dataset", folder_path=str(d),
                                             path_in_repo="chunks/%s/%s" % (cid, stage), ignore_patterns=["DONE.json"],
                                             commit_message="%s %s" % (cid, stage)), what="upload")
        tmp = d / "DONE.json.tmp"
        tmp.write_text(json.dumps(marker, indent=1))
        retry(lambda: self.api.upload_file(path_or_fileobj=str(tmp), path_in_repo="chunks/%s/%s/DONE.json" % (cid, stage),
                                           repo_id=self.repo, repo_type="dataset",
                                           commit_message="%s %s done" % (cid, stage)), what="upload marker")
        tmp.rename(d / "DONE.json")
        self._files.add("chunks/%s/%s/DONE.json" % (cid, stage))


# ------------------------------------------------------------------ helpers

class Ctx:
    def __init__(self, args):
        self.args = args
        self.work = Path(args.work)
        self.work.mkdir(parents=True, exist_ok=True)
        (self.work / "state").mkdir(exist_ok=True)
        if args.store.startswith("hf:"):
            self.store = HFStore(args.store[3:], self.work)
        elif args.store.startswith("local:"):
            self.store = LocalStore(args.store[6:], self.work)
        else:
            raise SystemExit("--store must be hf:<repo> or local:<dir>")
        cdir = Path(args.chunks)
        index = json.loads((cdir / "index.json").read_text())
        names = [c["chunk"] for c in index["probes" if args.probe else "chunks"]]
        if args.only:
            names = [n for n in names if n in args.only.split(",")]
        if args.limit:
            names = names[:args.limit]
        self.chunks = [json.loads((cdir / (n + ".json")).read_text()) for n in names]

    def ids(self, chunk) -> list:
        return [it["id"] for it in chunk["items"]]

    def _ok(self, m, chunk) -> bool:
        return (bool(m) and m.get("items") == self.ids(chunk) and m.get("candidates", 0) >= self.args.candidates
                and m.get("sha") == chunk.get("sha"))

    def done(self, chunk, stage: str) -> bool:
        """Finished with the CURRENT prompts (a changed prompt fingerprint means redo)."""
        local = self.work / "chunks" / chunk["chunk"] / stage / "DONE.json"
        if local.exists() and self._ok(json.loads(local.read_text()), chunk):
            return True
        return self._ok(self.store.marker(chunk["chunk"], stage), chunk)

    def stage_dir(self, chunk, stage: str) -> Path:
        """Output folder; wiped first if it holds results made from older prompts."""
        d = self.work / "chunks" / chunk["chunk"] / stage
        tag = d / "SHA"
        if d.exists() and (not tag.exists() or tag.read_text().strip() != chunk.get("sha", "")):
            shutil.rmtree(d)
        d.mkdir(parents=True, exist_ok=True)
        tag.write_text(chunk.get("sha", ""))
        return d

    def flag(self, name: str) -> Path:
        return self.work / "state" / name

    def finish(self, chunk, stage: str, started: float, extra: dict | None = None) -> None:
        marker = {"chunk": chunk["chunk"], "stage": stage, "items": self.ids(chunk), "sha": chunk.get("sha"),
                  "candidates": self.args.candidates, "seconds": round(time.time() - started, 1),
                  "finished": time.strftime("%Y-%m-%d %H:%M:%S")}
        marker.update(extra or {})
        self.store.publish(chunk["chunk"], stage, marker)
        local = self.work / "chunks" / chunk["chunk"] / stage / "DONE.json"
        if not local.exists():
            local.write_text(json.dumps(marker, indent=1))


def wait_for(cond, give_up, what: str, stage: str, poll: float = 20.0) -> bool:
    """Poll until cond() is true; False if give_up() becomes true first."""
    said = False
    while not cond():
        if give_up():
            return cond()
        if not said:
            log(stage, "waiting for %s" % what)
            said = True
        time.sleep(poll)
    return True


# ------------------------------------------------------------------ stage: embed

def stage_embed(ctx: Ctx) -> None:
    import numpy as np
    emb = ctx.work / "emb"
    emb.mkdir(exist_ok=True)
    def fresh(c):
        f = emb / (c["chunk"] + ".npz")
        return f.exists() and str(np.load(f)["sha"]) == c.get("sha", "")
    todo = [c for c in ctx.chunks if not fresh(c) and not ctx.done(c, "img")]
    log("embed", "%d chunks need prompt embeddings" % len(todo))
    if todo and not ctx.args.fake:
        import torch
        from diffusers import FluxPipeline
        mode = ctx.args.te
        if mode == "auto":
            mode = "fp32cpu"
            if torch.cuda.is_available():
                try:
                    a = torch.randn(64, 64, device="cuda", dtype=torch.bfloat16)
                    torch.cuda.synchronize()
                    if torch.isfinite((a @ a).float()).all():
                        mode = "bf16"
                except Exception as e:
                    log("embed", "bf16 unavailable on this GPU (%s)" % e)
        dtype = {"bf16": torch.bfloat16, "fp16": torch.float16, "fp32cpu": torch.float32}[mode]
        dev = "cpu" if mode == "fp32cpu" else "cuda"
        log("embed", "loading FLUX text encoders (%s on %s)" % (mode, dev))
        te = FluxPipeline.from_pretrained(FLUX, transformer=None, vae=None, torch_dtype=dtype)
        te.text_encoder.to(dev)
        te.text_encoder_2.to(dev)
    for c in todo:
        t0 = time.time()
        prompts = [it["prompt"] for it in c["items"]]
        if ctx.args.fake:
            pe, pp = np.zeros((len(prompts), 4, 8), np.float32), np.zeros((len(prompts), 8), np.float32)
        else:
            with torch.no_grad():
                pe, pp, _ = te.encode_prompt(prompt=prompts, prompt_2=None, device=dev, num_images_per_prompt=1,
                                             max_sequence_length=ctx.args.max_seq)
            pe, pp = pe.float().cpu().numpy(), pp.float().cpu().numpy()
        tmp = emb / (c["chunk"] + ".tmp.npz")
        np.savez(tmp, items=np.array(ctx.ids(c)), sha=np.array(c.get("sha", "")), pe=pe, pp=pp)
        tmp.rename(emb / (c["chunk"] + ".npz"))
        log("embed", "%s embedded in %.0fs" % (c["chunk"], time.time() - t0))
    if todo and not ctx.args.fake:
        del te
        gc.collect()
        torch.cuda.empty_cache()


# ------------------------------------------------------------------ stage: img

def load_flux(ctx: Ctx):
    import torch
    from diffusers import AutoencoderKL, BitsAndBytesConfig, FluxPipeline, FluxTransformer2DModel
    log("img", "loading FLUX.1-schnell transformer (NF4) + fp32 VAE")
    q = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_compute_dtype=torch.float16)
    tr = FluxTransformer2DModel.from_pretrained(FLUX, subfolder="transformer", quantization_config=q,
                                                torch_dtype=torch.float16)
    vae = AutoencoderKL.from_pretrained(FLUX, subfolder="vae", torch_dtype=torch.float32).to("cuda")
    pipe = FluxPipeline.from_pretrained(FLUX, transformer=tr, vae=vae, text_encoder=None, text_encoder_2=None,
                                        tokenizer=None, tokenizer_2=None, torch_dtype=torch.float16)
    pipe.set_progress_bar_config(disable=True)
    return pipe


def flux_image(ctx: Ctx, pipe, pe, pp, seed: int):
    import torch
    pe, pp = torch.from_numpy(pe), torch.from_numpy(pp)
    h = w = ctx.args.res
    g = torch.Generator("cuda").manual_seed(seed)
    with torch.no_grad():
        lat = pipe(prompt_embeds=pe.to("cuda", torch.float16), pooled_prompt_embeds=pp.to("cuda", torch.float16),
                   num_inference_steps=ctx.args.steps, guidance_scale=0.0, height=h, width=w, generator=g,
                   output_type="latent").images
        lat = pipe._unpack_latents(lat, h, w, pipe.vae_scale_factor)
        lat = lat / pipe.vae.config.scaling_factor + pipe.vae.config.shift_factor
        img = pipe.vae.decode(lat.float(), return_dict=False)[0]
    if not torch.isfinite(img).all():
        raise RuntimeError("non-finite image (fp16 overflow)")
    return pipe.image_processor.postprocess(img, output_type="pil")[0]


def fake_image(item, k: int):
    from PIL import Image, ImageDraw
    im = Image.new("RGB", (512, 512), (205, 205, 208))
    d = ImageDraw.Draw(im)
    hue = (item["seed"] >> (k * 3)) & 0xFFFFFF
    d.ellipse((120, 80, 392, 432), fill=((hue >> 16) & 255, (hue >> 8) & 255, hue & 255))
    d.text((20, 20), "%s c%d" % (item["name"], k), fill=(20, 20, 20))
    return im


def stage_img(ctx: Ctx) -> None:
    import numpy as np
    pipe = None
    emb = ctx.work / "emb"
    for c in ctx.chunks:
        if ctx.done(c, "img"):
            log("img", "%s already done" % c["chunk"])
            continue
        f = emb / (c["chunk"] + ".npz")

        def fresh() -> bool:   # exists AND made from the current prompts
            try:
                z = np.load(f)
                return list(z["items"]) == ctx.ids(c) and str(z["sha"]) == c.get("sha", "")
            except Exception:
                return False
        if not wait_for(fresh, ctx.flag("embed.finished").exists, "%s embeddings" % c["chunk"], "img", poll=5.0):
            log("img", "%s has no up-to-date embeddings, skipping" % c["chunk"])
            continue
        e = dict(np.load(f))
        if pipe is None and not ctx.args.fake:
            pipe = load_flux(ctx)
        t0 = time.time()
        out = ctx.stage_dir(c, "img")
        for i, it in enumerate(c["items"]):
            for k in range(ctx.args.candidates):
                p = out / ("%s_c%d.png" % (it["id"], k))
                if p.exists():
                    continue
                seed = (it["seed"] + 7919 * k) % (2 ** 31)
                im = fake_image(it, k) if ctx.args.fake else flux_image(ctx, pipe, e["pe"][i:i + 1], e["pp"][i:i + 1], seed)
                im.save(p)
        ctx.finish(c, "img", t0, {"res": ctx.args.res, "steps": ctx.args.steps})
        log("img", "%s saved (%d items, %.0fs)" % (c["chunk"], len(c["items"]), time.time() - t0))


# ------------------------------------------------------------------ stage: mesh

def signed_volume(v, f) -> float:
    """Positive when faces wind counter-clockwise seen from outside."""
    import numpy as np
    t = v[f]
    return float(np.einsum("ij,ij->i", t[:, 0], np.cross(t[:, 1], t[:, 2])).sum() / 6.0)


class MeshMaker:
    def __init__(self, ctx: Ctx):
        self.ctx = ctx
        if ctx.args.fake:
            return
        import torch
        sys.path.insert(0, ctx.args.triposr)
        try:
            import torchmcubes  # noqa: F401  (compiled original, if it built)
        except ImportError:
            sys.path.insert(0, str(HERE / "shims"))   # scikit-image stand-in
            log("mesh", "torchmcubes not installed - using the scikit-image marching cubes shim")
        from tsr.system import TSR
        from tsr.utils import remove_background, resize_foreground
        import rembg
        self.torch = torch
        self._rb, self._rf = remove_background, resize_foreground
        log("mesh", "loading TripoSR")
        self.model = TSR.from_pretrained(TRIPOSR, config_name="config.yaml", weight_name="model.ckpt")
        self.model.renderer.set_chunk_size(8192)
        self.model.to("cuda")
        self.rembg = rembg.new_session()

    def cutout(self, img):
        """Concept image -> RGBA with the background removed (shared by icon and mesh)."""
        import numpy as np
        from PIL import Image
        if self.ctx.args.fake:   # stand-in: anything far from the grey background is "object"
            a = np.asarray(img.convert("RGB")).astype(np.int16)
            alpha = (np.abs(a - a[4, 4]).sum(2) > 40).astype(np.uint8) * 255
            return Image.fromarray(np.dstack([a.astype(np.uint8), alpha]), "RGBA")
        return self._rb(img, self.rembg).convert("RGBA")

    def make(self, cut, kind: str):
        """RGBA cutout -> (verts, faces, color_fn) in TripoSR's native coordinates."""
        import numpy as np
        if self.ctx.args.fake:
            import trimesh
            m = trimesh.creation.icosphere(subdivisions=3)
            m.vertices *= [0.5, 1.0, 0.3]
            return np.asarray(m.vertices), np.asarray(m.faces), lambda p: np.abs(p) / (np.abs(p).max(1, keepdims=True) + 1e-6)
        from PIL import Image
        torch = self.torch
        im = self._rf(cut, 0.85)
        a = np.asarray(im).astype(np.float32) / 255.0
        a = a[:, :, :3] * a[:, :, 3:4] + (1 - a[:, :, 3:4]) * 0.5
        im = Image.fromarray((a * 255.0).astype(np.uint8))
        with torch.no_grad():
            codes = self.model([im], device="cuda")
            try:
                meshes = self.model.extract_mesh(codes, False, resolution=self.ctx.args.mc_res)
            except TypeError:      # older TripoSR: extract_mesh(codes, resolution=...)
                meshes = self.model.extract_mesh(codes, resolution=self.ctx.args.mc_res)
        m = meshes[0]
        code = codes[0]
        v = np.asarray(m.vertices, dtype=np.float32)
        f = np.asarray(m.faces)
        if signed_volume(v, f) < 0:      # inside-out winding (marching-cubes flavours differ)
            f = f[:, ::-1].copy()

        def color_fn(pts):
            with torch.no_grad():
                q = self.model.renderer.query_triplane(self.model.decoder,
                                                       torch.as_tensor(pts, dtype=torch.float32, device="cuda"), code)
            return q["color"].float().cpu().numpy()
        return v, f, color_fn


def stage_mesh(ctx: Ctx) -> None:
    import numpy as np
    from PIL import Image
    import bake
    maker = None
    img_over = ctx.flag("img.finished").exists
    for c in ctx.chunks:
        if ctx.done(c, "mesh"):
            log("mesh", "%s already done" % c["chunk"])
            continue
        if not wait_for(lambda: ctx.done(c, "img"), img_over, "%s images" % c["chunk"], "mesh"):
            log("mesh", "%s has no images, skipping" % c["chunk"])
            continue
        src = ctx.work / "chunks" / c["chunk"] / "img"
        local_img = src / "DONE.json"
        if not (local_img.exists() and ctx._ok(json.loads(local_img.read_text()), c)):
            ctx.store.fetch(c["chunk"], "img")      # images from an earlier session
        if maker is None:
            maker = MeshMaker(ctx)
        t0 = time.time()
        out = ctx.stage_dir(c, "mesh")
        rows = []
        failed = []
        for it in c["items"]:
            ims = []
            want_mesh = bool(it.get("mesh", True))
            for k in range(ctx.args.candidates):
                concept = Image.open(src / ("%s_c%d.png" % (it["id"], k))).convert("RGB")
                glb = out / ("%s_c%d.glb" % (it["id"], k))
                prev = out / ("%s_c%d_preview.png" % (it["id"], k))
                icon = out / ("%s_c%d_icon.png" % (it["id"], k))
                try:
                    if not icon.exists() or (want_mesh and not (glb.exists() and prev.exists())):
                        cut = maker.cutout(concept)
                        bake.make_icon(cut).save(icon)
                        if want_mesh:
                            v, f, color_fn = maker.make(cut, it["kind"])
                            v, f = bake.decimate(v, f, int(it.get("faces") or FACES.get(it["kind"], 7000)))
                            v = bake.smooth(v, f, ctx.args.smooth)
                            verts, idx, uv, tex = bake.bake(v, f, color_fn, tex=ctx.args.tex or int(it.get("tex") or 1024))
                            vcol = np.clip(color_fn(v.astype(np.float32)), 0, 1)
                            if ctx.args.toon:
                                toon = bake.Toon(cut)
                                tex = toon.texture(tex)
                                vcol = toon.apply(vcol)
                            bake.export_glb(str(glb), verts, idx, uv, tex, name=it["id"])
                            bake.preview(v, f, vcol).save(prev)
                    ims += [concept, Image.open(prev) if want_mesh else Image.open(icon)]
                except Exception as e:
                    failed.append("%s_c%d" % (it["id"], k))
                    log("mesh", "%s c%d failed: %s" % (it["id"], k, e))
                    traceback.print_exc()
                    ims += [concept, None]
            rows.append(("%s\n%s\n(%s%s)" % (it["name"], it["id"], it["kind"], "" if want_mesh else ", icon only"), ims))
        bake.contact_sheet(rows).save(out / "contact_sheet.png")
        ctx.finish(c, "mesh", t0, {"failed": failed})
        log("mesh", "%s saved (%.0fs%s)" % (c["chunk"], time.time() - t0, ", failed: %s" % failed if failed else ""))


# ------------------------------------------------------------------ main

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--stages", required=True, help="comma list: embed,img,mesh")
    ap.add_argument("--store", required=True, help="hf:<user>/<dataset> or local:<dir>")
    ap.add_argument("--work", default="/kaggle/working/art")
    ap.add_argument("--chunks", default=str(HERE / "chunks"))
    ap.add_argument("--triposr", default="/kaggle/working/TripoSR")
    ap.add_argument("--candidates", type=int, default=2)
    ap.add_argument("--res", type=int, default=768, help="concept image size")
    ap.add_argument("--steps", type=int, default=4, help="FLUX schnell steps (4 is the model's design)")
    ap.add_argument("--max-seq", type=int, default=256)
    ap.add_argument("--te", default="auto", choices=["auto", "bf16", "fp16", "fp32cpu"], help="text encoder precision")
    ap.add_argument("--mc-res", type=int, default=256, help="TripoSR marching-cubes resolution")
    ap.add_argument("--tex", type=int, default=0, help="force one baked texture size (default: per item, 512-1024 by tier)")
    ap.add_argument("--smooth", type=int, default=10, help="Taubin smoothing passes on each mesh (0 = off)")
    ap.add_argument("--no-toon", dest="toon", action="store_false",
                    help="keep TripoSR's raw colours (default: cartoon colour pass from the concept image)")
    ap.add_argument("--limit", type=int, default=0, help="only the first N chunks (0 = all)")
    ap.add_argument("--only", default="", help="comma list of chunk ids")
    ap.add_argument("--probe", action="store_true", help="run the style probe chunks instead of the roster")
    ap.add_argument("--fake", action="store_true", help="CPU stand-ins for every model (plumbing test)")
    args = ap.parse_args()
    ctx = Ctx(args)
    stages = {"embed": stage_embed, "img": stage_img, "mesh": stage_mesh}
    for s in args.stages.split(","):
        log(s, "start: %d chunks, %d candidates per item" % (len(ctx.chunks), args.candidates))
        stages[s](ctx)
        ctx.flag(s + ".finished").write_text("ok")
        log(s, "finished")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
