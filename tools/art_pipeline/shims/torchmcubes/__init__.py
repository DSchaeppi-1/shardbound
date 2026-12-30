"""Drop-in stand-in for torchmcubes (TripoSR's marching cubes), using
scikit-image (BSD-3, preinstalled on Kaggle/Colab) or PyMCubes (BSD-3).

torchmcubes often fails to compile on hosted notebooks. Same call as the
original: marching_cubes(volume (D,H,W) tensor, threshold) -> (verts (N,3)
float, faces (M,3) long), verts in torchmcubes order (x, y, z) = reversed
array index order, which TripoSR swaps back. CPU only; about 1-2 s at 256^3.
"""
import numpy as np


def mc_numpy(vol: np.ndarray, threshold: float):
    try:
        from skimage.measure import marching_cubes as sk_mc
        v, f, _n, _vals = sk_mc(vol, level=threshold)
    except ImportError:
        import mcubes
        v, f = mcubes.marching_cubes(vol, threshold)
    return np.ascontiguousarray(v[:, ::-1]).astype(np.float32), np.asarray(f, dtype=np.int64)


def marching_cubes(vol, threshold=0.0):
    import torch
    v, f = mc_numpy(vol.detach().float().cpu().numpy(), float(threshold))
    return torch.from_numpy(v), torch.from_numpy(f)
