#!/usr/bin/env python3
"""Splits data/equipment.json into small chunk files for the Kaggle art pipeline.

Each chunk is the unit of saving: the notebook uploads a chunk's results to
Hugging Face as soon as it is finished, so running out of GPU quota loses at
most the chunk in progress. Chunk files record their item ids; the notebook
re-checks them, so editing the roster and re-chunking never mixes up results.

    python3 tools/art_pipeline/make_chunks.py [--size 6]
"""
import argparse
import hashlib
import json
import os
import shutil

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "chunks")

# Most visible gear first, so a short GPU session still produces the useful part.
ORDER = {"weapon": 0, "tool": 1, "offhand": 2, "armor": 3, "ammo": 4, "saddle": 5}


def seed_for(item_id: str) -> int:
    return int(hashlib.sha1(item_id.encode()).hexdigest()[:8], 16)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--size", type=int, default=6, help="items per chunk (default 6)")
    args = ap.parse_args()
    roster = json.load(open(os.path.join(ROOT, "data", "equipment.json")))["items"]
    ids = sorted(roster, key=lambda i: (ORDER.get(roster[i]["type"], 9), roster[i].get("guild", ""), i))
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    os.makedirs(OUT)
    index = []
    for n in range(0, len(ids), args.size):
        cid = "chunk_%03d" % (n // args.size)
        items = [{"id": i, "name": roster[i]["name"], "kind": roster[i]["art"]["kind"],
                  "prompt": roster[i]["art"]["prompt"], "seed": seed_for(i)} for i in ids[n:n + args.size]]
        with open(os.path.join(OUT, cid + ".json"), "w") as f:
            json.dump({"chunk": cid, "items": items}, f, indent=1)
            f.write("\n")
        index.append({"chunk": cid, "items": [it["id"] for it in items]})
    with open(os.path.join(OUT, "index.json"), "w") as f:
        json.dump({"size": args.size, "total_items": len(ids), "chunks": index}, f, indent=1)
        f.write("\n")
    print("wrote %d chunks of up to %d items (%d items) to %s" % (len(index), args.size, len(ids), os.path.relpath(OUT, ROOT)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
