#!/usr/bin/env python3
"""Keeps logs, screenshots and data sheets on Hugging Face instead of in git.

Dataset: Chonqueee/shardbound-logs (private). Layout:
  screenshots/<date>/*.png        screenshot tours
  reviews/<reviewer>/<date>.md    full code-review logs
  sheets/review_findings.csv      one row per review finding (all reviewers)
  sheets/session_log.csv          the builder's session log (PROGRESS.md keeps the last few)
  archive/                        snapshots of trimmed files

Needs `pip install huggingface_hub` and a token: HF_TOKEN, or in Claude cloud
sessions whose network proxy injects the token, HF_TOKEN=proxy-injected.

    python3 tools/hf_logs.py screenshots docs/screenshots
    python3 tools/hf_logs.py review haiku review.md findings.csv   # findings: date,reviewer,severity,area,file,line,title,suggestion,commit
    python3 tools/hf_logs.py session-log                           # copy new PROGRESS.md session-log entries to the sheet
    python3 tools/hf_logs.py get sheets/review_findings.csv out.csv
"""
import csv
import datetime
import io
import os
import re
import sys

REPO = os.environ.get("SHARDBOUND_LOGS", "Chonqueee/shardbound-logs")
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
FINDING_COLS = ["date", "reviewer", "severity", "area", "file", "line", "title", "suggestion", "commit"]
LOG_COLS = ["entry", "date", "summary"]


def api():
    from huggingface_hub import HfApi
    return HfApi(token=os.environ.get("HF_TOKEN") or "proxy-injected")


def today() -> str:
    return datetime.datetime.utcnow().strftime("%Y-%m-%d")


def read_sheet(a, path: str) -> list:
    from huggingface_hub import hf_hub_download
    try:
        p = hf_hub_download(REPO, path, repo_type="dataset", token=a.token, force_download=True)
    except Exception:
        return []
    with open(p, newline="") as f:
        return list(csv.DictReader(f))


def write_sheet(a, path: str, rows: list, cols: list, msg: str) -> None:
    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=cols, extrasaction="ignore")
    w.writeheader()
    w.writerows(rows)
    a.upload_file(path_or_fileobj=buf.getvalue().encode(), path_in_repo=path, repo_id=REPO,
                  repo_type="dataset", commit_message=msg)


def cmd_screenshots(folder: str) -> None:
    a = api()
    a.upload_folder(repo_id=REPO, repo_type="dataset", folder_path=folder, path_in_repo="screenshots/" + today(),
                    allow_patterns=["*.png", "*.jpg"], commit_message="screenshots " + today())
    print("uploaded %s -> screenshots/%s" % (folder, today()))


def cmd_review(reviewer: str, md: str, findings: str = "") -> None:
    a = api()
    dest = "reviews/%s/%s.md" % (reviewer, today())
    a.upload_file(path_or_fileobj=md, path_in_repo=dest, repo_id=REPO, repo_type="dataset",
                  commit_message="review %s %s" % (reviewer, today()))
    n = 0
    if findings:
        with open(findings, newline="") as f:
            new = list(csv.DictReader(f))
        for r in new:
            r.setdefault("date", today())
            r.setdefault("reviewer", reviewer)
        rows = read_sheet(a, "sheets/review_findings.csv") + new
        write_sheet(a, "sheets/review_findings.csv", rows, FINDING_COLS, "findings +%d (%s)" % (len(new), reviewer))
        n = len(new)
    print("uploaded %s, %d findings" % (dest, n))


def cmd_session_log() -> None:
    a = api()
    text = open(os.path.join(ROOT, "PROGRESS.md")).read()
    if "## Session log" not in text:
        print("no session log section")
        return
    have = read_sheet(a, "sheets/session_log.csv")
    seen = {r["entry"] for r in have}
    added = []
    for line in text[text.index("## Session log"):].splitlines():
        m = re.match(r"- \*\*(.+?)\*\*\s*(.*)", line)
        if not m:
            continue
        head = m.group(1).rstrip(":")
        if head in seen or head.lower().startswith("next session"):
            continue
        d = re.search(r"(20\d\d-\d\d-\d\d)", head)
        added.append({"entry": head, "date": d.group(1) if d else today(), "summary": m.group(2)})
        seen.add(head)
    if added:
        write_sheet(a, "sheets/session_log.csv", have + added, LOG_COLS, "session log +%d" % len(added))
    print("session log: %d new entries (%d total)" % (len(added), len(have) + len(added)))


def cmd_get(path: str, out: str) -> None:
    from huggingface_hub import hf_hub_download
    p = hf_hub_download(REPO, path, repo_type="dataset", token=api().token, force_download=True)
    with open(p, "rb") as f, open(out, "wb") as g:
        g.write(f.read())
    print("wrote", out)


def main(argv: list) -> int:
    if len(argv) < 2:
        print(__doc__)
        return 1
    cmds = {"screenshots": cmd_screenshots, "review": cmd_review, "session-log": cmd_session_log, "get": cmd_get}
    if argv[1] not in cmds:
        print(__doc__)
        return 1
    cmds[argv[1]](*argv[2:])
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
