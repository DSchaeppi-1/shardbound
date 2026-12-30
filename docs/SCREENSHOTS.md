# Screenshots

Screenshots are **not committed** any more: 87 PNGs were 140 MB of the repo and
most of its 400 MB history. They live in the private Hugging Face dataset
**Chonqueee/shardbound-logs** under `screenshots/<date>/`.

* The tour still writes into `docs/screenshots/` (git-ignored), so the builder can
  look at them locally:
  `xvfb-run -a godot --path . --rendering-driver opengl3 -- --shots docs/screenshots`
* The README uses the compressed copies in `docs/showcase/` (JPEG, at most 1280 px).
  To refresh one, overwrite its JPEG there. Keep that folder small.
* Sessions with Hugging Face access (the owner's sessions, the code reviewers)
  upload fresh screenshots with `python3 tools/hf_logs.py screenshots docs/screenshots`.
