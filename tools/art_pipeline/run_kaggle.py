#!/usr/bin/env python3
"""Runs the art pipeline on every visible GPU and streams the logs.

2+ GPUs (Kaggle "GPU T4 x2"):  GPU 1 = embed then mesh,  GPU 0 = img.
1 GPU (Colab / Kaggle P100):  one process runs embed, img, mesh in turn.

Every stage saves per chunk; just run this again after a cut-off.
Extra arguments are passed to worker.py, e.g. --limit 1 for a first test.

    python3 run_kaggle.py --store hf:<user>/shardbound-art [--limit 1] [--fake]
"""
from __future__ import annotations

import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def gpu_count() -> int:
    if "--fake" in sys.argv:
        return int(os.environ.get("FAKE_GPUS", "2"))
    try:
        out = subprocess.run(["nvidia-smi", "-L"], capture_output=True, text=True, check=True).stdout
        return len([l for l in out.splitlines() if l.startswith("GPU ")])
    except Exception:
        return 0


def arg(name: str, default: str) -> str:
    a = sys.argv
    return a[a.index(name) + 1] if name in a else default


def launch(gpu: int, stages: str, extra: list, logdir: Path):
    env = dict(os.environ, CUDA_VISIBLE_DEVICES=str(gpu), PYTHONUNBUFFERED="1",
               PYTORCH_CUDA_ALLOC_CONF="expandable_segments:True")
    logf = open(logdir / ("gpu%d_%s.log" % (gpu, stages.replace(",", "+"))), "w")
    p = subprocess.Popen([sys.executable, str(HERE / "worker.py"), "--stages", stages] + extra,
                         env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)

    def pump():
        for line in p.stdout:
            sys.stdout.write("gpu%d | %s" % (gpu, line))
            sys.stdout.flush()
            logf.write(line)
            logf.flush()
    t = threading.Thread(target=pump, daemon=True)
    t.start()
    return p, t


def main() -> int:
    extra = sys.argv[1:]
    if "--store" not in extra:
        raise SystemExit("usage: run_kaggle.py --store hf:<user>/<dataset> [worker options]")
    work = Path(arg("--work", "/kaggle/working/art"))
    state = work / "state"
    if state.exists():
        shutil.rmtree(state)          # flags from an earlier run in this session
    state.mkdir(parents=True)
    logdir = work / "logs"
    logdir.mkdir(parents=True, exist_ok=True)
    n = gpu_count()
    print("GPUs visible: %d" % n, flush=True)
    t0 = time.time()
    if n >= 2:
        p1, t1 = launch(1, "embed,mesh", extra, logdir)
        p0, t0_ = launch(0, "img", extra, logdir)
        procs = {p0: "img", p1: "embed,mesh"}
        while procs:
            for p in list(procs):
                if p.poll() is not None:
                    stages = procs.pop(p)
                    print("== %s exited with code %d" % (stages, p.returncode), flush=True)
                    # Never leave the other GPU waiting on a dead process.
                    for s in stages.split(","):
                        (state / (s + ".finished")).write_text("exit %d" % p.returncode)
            time.sleep(2)
        t1.join(5)
        t0_.join(5)
        codes = [p0.returncode, p1.returncode]
    else:
        if n == 0:
            print("WARNING: no GPU found - only --fake runs will work", flush=True)
        p, t = launch(0, "embed,img,mesh", extra, logdir)
        p.wait()
        t.join(5)
        codes = [p.returncode]
    print("== all done in %.1f min, exit codes %s; logs in %s" % ((time.time() - t0) / 60, codes, logdir), flush=True)
    return 0 if all(c == 0 for c in codes) else 1


if __name__ == "__main__":
    raise SystemExit(main())
