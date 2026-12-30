"""CPU texture baking, mesh export and preview rendering for the art pipeline.

No OpenGL: TripoSR's own --bake-texture needs a moderngl/EGL context, which
often fails on hosted notebooks. Here the UV atlas (xatlas) is rasterised in
numpy, the 3D point under every texel is sent to a colour function (TripoSR's
triplane decoder), and the result is dilated to hide seams.

Licenses: numpy (BSD), xatlas-python (MIT), trimesh (MIT),
fast-simplification (MIT), Pillow (MIT-CMU).
"""
from __future__ import annotations

import numpy as np
from PIL import Image, ImageDraw


def decimate(v: np.ndarray, f: np.ndarray, target_faces: int):
    """Quadric decimation to about target_faces triangles (no-op if already small)."""
    if len(f) <= target_faces:
        return v, f
    import fast_simplification
    v2, f2 = fast_simplification.simplify(v.astype(np.float32), f.astype(np.int64),
                                          target_reduction=1.0 - target_faces / float(len(f)))
    return v2, f2


def raster_uv(uv: np.ndarray, faces: np.ndarray, pos: np.ndarray, size: int):
    """For every texel covered by a UV triangle, the interpolated 3D position.

    uv: (N,2) in [0,1] (v up), faces: (F,3) indices into uv/pos, pos: (N,3).
    Returns (positions (size,size,3) float32, mask (size,size) bool).
    """
    out = np.zeros((size, size, 3), np.float32)
    mask = np.zeros((size, size), bool)
    px = uv[:, 0] * size - 0.5
    py = (1.0 - uv[:, 1]) * size - 0.5          # image rows go down
    for tri in faces:
        x = px[tri]
        y = py[tri]
        x0, x1 = int(max(np.floor(x.min()), 0)), int(min(np.ceil(x.max()), size - 1))
        y0, y1 = int(max(np.floor(y.min()), 0)), int(min(np.ceil(y.max()), size - 1))
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        d = (y[1] - y[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (y[0] - y[2])
        if abs(d) < 1e-12:
            continue
        a = ((y[1] - y[2]) * (gx - x[2]) + (x[2] - x[1]) * (gy - y[2])) / d
        b = ((y[2] - y[0]) * (gx - x[2]) + (x[0] - x[2]) * (gy - y[2])) / d
        c = 1.0 - a - b
        eps = -1e-3   # tiny overlap so neighbouring triangles leave no cracks
        inside = (a >= eps) & (b >= eps) & (c >= eps)
        if not inside.any():
            continue
        p = pos[tri]
        pts = a[inside, None] * p[0] + b[inside, None] * p[1] + c[inside, None] * p[2]
        out[gy[inside], gx[inside]] = pts
        mask[gy[inside], gx[inside]] = True
    return out, mask


def dilate(img: np.ndarray, mask: np.ndarray, steps: int = 6) -> np.ndarray:
    """Grow filled texels into empty ones (seam padding for mipmaps)."""
    img = img.copy()
    mask = mask.copy()
    for _ in range(steps):
        acc = np.zeros_like(img)
        cnt = np.zeros(mask.shape, np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)):
            m = np.roll(np.roll(mask, dy, 0), dx, 1)
            acc += np.roll(np.roll(img, dy, 0), dx, 1) * m[..., None]
            cnt += m
        grow = (~mask) & (cnt > 0)
        if not grow.any():
            break
        img[grow] = acc[grow] / cnt[grow, None]
        mask |= grow
    return img


def smooth(v: np.ndarray, f: np.ndarray, iterations: int = 10):
    """Taubin smoothing: removes TripoSR's lumpy surface noise without shrinking
    the shape, for the game's smooth rounded look."""
    if iterations <= 0:
        return v
    import trimesh
    m = trimesh.Trimesh(vertices=v.copy(), faces=f, process=False)
    trimesh.smoothing.filter_taubin(m, lamb=0.5, nu=-0.53, iterations=iterations)
    return np.asarray(m.vertices, dtype=np.float32)


class Toon:
    """Cartoon colour pass built from the concept image of the same item.

    TripoSR's colours come out darker, greyer and noisier than the concept
    art. This matches per-channel mean/spread to the concept's object pixels,
    then pulls every colour towards a small palette taken from the concept
    (soft cel shading: mostly flat colour, a little of the original shading).
    """

    def __init__(self, cutout: Image.Image, colors: int = 8, flat: float = 0.7):
        a = np.asarray(cutout.convert("RGBA")).astype(np.float32) / 255.0
        px = a[a[:, :, 3] > 0.5][:, :3]
        if len(px) < 50:
            px = a[:, :, :3].reshape(-1, 3)
        rng = np.random.default_rng(0)
        px = px[rng.choice(len(px), min(len(px), 20000), replace=False)]
        self.ref_mean, self.ref_std = px.mean(0), px.std(0) + 1e-3
        self.palette = self._kmeans(px, colors, rng)
        self.flat = flat

    @staticmethod
    def _kmeans(px: np.ndarray, k: int, rng, iters: int = 12) -> np.ndarray:
        c = px[rng.choice(len(px), k, replace=False)]
        for _ in range(iters):
            lab = ((px[:, None, :] - c[None]) ** 2).sum(2).argmin(1)
            for j in range(k):
                sel = px[lab == j]
                if len(sel):
                    c[j] = sel.mean(0)
        return c

    def apply(self, rgb: np.ndarray, sample: np.ndarray | None = None) -> np.ndarray:
        """rgb (N,3) in [0,1]. sample: the colours whose statistics get matched (default rgb)."""
        src = rgb if sample is None else sample
        m, sd = src.mean(0), src.std(0) + 1e-3
        x = np.clip((rgb - m) / sd * self.ref_std + self.ref_mean, 0, 1)
        out = np.empty_like(x)
        for s in range(0, len(x), 65536):   # nearest palette colour, in blocks
            b = x[s:s + 65536]
            near = self.palette[((b[:, None, :] - self.palette[None]) ** 2).sum(2).argmin(1)]
            out[s:s + 65536] = self.flat * near + (1 - self.flat) * b
        return out

    def texture(self, tex: np.ndarray, denoise: int = 5) -> np.ndarray:
        """uint8 (H,W,3) baked texture -> cartoon version (median denoise first)."""
        from PIL import ImageFilter
        img = Image.fromarray(tex).filter(ImageFilter.MedianFilter(denoise))
        rgb = np.asarray(img).astype(np.float32).reshape(-1, 3) / 255.0
        out = self.apply(rgb)
        img = Image.fromarray((out.reshape(tex.shape) * 255 + 0.5).astype(np.uint8))
        return np.asarray(img.filter(ImageFilter.SMOOTH))


def normalize(v: np.ndarray) -> np.ndarray:
    """Centre on the bounding box and scale the longest side to 1."""
    lo, hi = v.min(0), v.max(0)
    return (v - (lo + hi) * 0.5) / max(float((hi - lo).max()), 1e-6)


def bake(v, f, color_fn, tex: int = 1024, batch: int = 65536):
    """UV-unwrap and bake colours. color_fn(points (M,3) float32) -> (M,3) in [0,1].

    Returns (vertices, faces, uvs, texture uint8 (tex,tex,3)). Colours are
    queried at the ORIGINAL coordinates, so call before normalize().
    """
    import xatlas
    vmap, idx, uv = xatlas.parametrize(v.astype(np.float32), f.astype(np.uint32))
    verts = v[vmap]
    pos, mask = raster_uv(uv, idx, verts, tex)
    pts = pos[mask]
    cols = np.zeros((len(pts), 3), np.float32)
    for s in range(0, len(pts), batch):
        cols[s:s + batch] = np.clip(color_fn(pts[s:s + batch]), 0.0, 1.0)
    img = np.zeros((tex, tex, 3), np.float32)
    img[mask] = cols
    img = dilate(img, mask)
    return verts, idx, uv, (img * 255.0 + 0.5).astype(np.uint8)


def export_glb(path: str, verts, faces, uv, texture: np.ndarray, name: str = "item") -> None:
    import trimesh
    mat = trimesh.visual.material.PBRMaterial(name=name, baseColorTexture=Image.fromarray(texture),
                                              metallicFactor=0.0, roughnessFactor=0.85)
    mesh = trimesh.Trimesh(vertices=normalize(verts), faces=faces,
                           visual=trimesh.visual.TextureVisuals(uv=uv, material=mat), process=False)
    mesh.export(path)


def preview(verts, faces, vert_colors, size: int = 320, yaw: float = 0.6, pitch: float = -0.35,
            bg=(52, 54, 60)) -> Image.Image:
    """Quick software render (painter's algorithm, lambert) for contact sheets."""
    v = normalize(verts)
    cy, sy, cp, sp = np.cos(yaw), np.sin(yaw), np.cos(pitch), np.sin(pitch)
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    v = v @ ry.T @ rx.T
    tri = v[faces]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
    light = np.array([0.4, 0.7, 0.6])
    light /= np.linalg.norm(light)
    shade = 0.6 + 0.4 * np.abs(n @ light)     # soft, bright: closer to the game's lighting
    col = vert_colors[faces].mean(1) * shade[:, None]
    order = np.argsort(tri[:, :, 2].mean(1))          # far (low z) first
    ss = 2
    s = size * ss
    im = Image.new("RGB", (s, s), bg)
    dr = ImageDraw.Draw(im)
    xy = (tri[:, :, :2] * np.array([1, -1]) * 0.9 + 0.5) * s
    for i in order:
        c = tuple(int(x) for x in np.clip(col[i] * 255, 0, 255))
        dr.polygon([tuple(p) for p in xy[i]], fill=c)
    return im.resize((size, size), Image.LANCZOS)


def make_icon(cut: Image.Image, size: int = 256, margin: float = 0.08) -> Image.Image:
    """RGBA cutout -> square transparent icon, object centred with a small margin."""
    box = cut.getchannel("A").point(lambda a: 255 if a > 24 else 0).getbbox()
    obj = cut.crop(box) if box else cut
    side = int(max(obj.size) * (1.0 + 2.0 * margin))
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(obj, ((side - obj.size[0]) // 2, (side - obj.size[1]) // 2), obj)
    return canvas.resize((size, size), Image.LANCZOS)


def contact_sheet(rows, thumb: int = 192) -> Image.Image:
    """rows: list of (title, [PIL images...]). One row per item, labels on the left."""
    label_w = 230
    cols = max(len(r[1]) for r in rows) if rows else 1
    sheet = Image.new("RGB", (label_w + cols * (thumb + 8) + 8, len(rows) * (thumb + 8) + 8), (28, 29, 33))
    dr = ImageDraw.Draw(sheet)
    for r, (title, ims) in enumerate(rows):
        y = 8 + r * (thumb + 8)
        dr.multiline_text((8, y + 8), title, fill=(230, 230, 230), spacing=4)
        for c, im in enumerate(ims):
            if im is None:
                continue
            if im.mode == "RGBA":   # icons: show on a mid-grey tile
                tile = Image.new("RGB", im.size, (60, 62, 70))
                tile.paste(im, (0, 0), im)
                im = tile
            t = im.convert("RGB").resize((thumb, thumb), Image.LANCZOS)
            sheet.paste(t, (label_w + 8 + c * (thumb + 8), y))
    return sheet
