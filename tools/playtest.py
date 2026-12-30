#!/usr/bin/env python3
"""Run the Shardbound playtest bots and keep their shared chat board.

    python tools/playtest.py run                 # all ten bots, one iteration
    python tools/playtest.py run --iterations 3  # three in a row, each learning from the last
    python tools/playtest.py run --bots Fang,Pip # just some of them
    python tools/playtest.py board               # watch the chat board live in a browser

Godot 4.7.2 is found through --godot, the GODOT environment variable or PATH.
Everything persistent lives in playtest/ (board.jsonl, bugs.json, REPORT.md).
Bots save into playtest/runs/<run>/home/, never into your own save folder.
"""
import argparse
import http.server
import json
import os
import re
import shutil
import subprocess
import sys
import time
from functools import partial
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "playtest"
BOARD = DATA / "board.jsonl"
BUGS = DATA / "bugs.json"
REPORT = DATA / "REPORT.md"
RUNS = DATA / "runs"
PAGE = ROOT / "tools" / "playtest_board.html"
ON_BOARD = {"chat", "bug", "tip", "warn", "result", "summary", "plan"}
SEVERITY = {"crash": 0, "high": 1, "medium": 2, "low": 3}


def bots():
    return json.loads((ROOT / "tests" / "playtest" / "bots.json").read_text(encoding="utf-8"))["bots"]


def read_lines(path):
    if not path.exists():
        return []
    out = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        try:
            out.append(json.loads(line))
        except json.JSONDecodeError:
            pass
    return out


def post(msg):
    with BOARD.open("a", encoding="utf-8") as f:
        f.write(json.dumps(msg, ensure_ascii=False) + "\n")


def find_godot(given):
    for c in [given, os.environ.get("GODOT"), "godot", "godot4", "Godot"]:
        if c and (shutil.which(c) or Path(c).is_file()):
            return shutil.which(c) or str(Path(c).resolve())
    sys.exit("Godot not found. Pass --godot <path to Godot 4.7.2> or set GODOT.")


def isolated_env(home):
    """A private user:// per bot so parallel bots and your real saves never mix."""
    home.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    for key in ("XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "APPDATA", "LOCALAPPDATA"):
        env[key] = str(home)
    if os.name != "nt":
        env["HOME"] = str(home)
    return env


def next_run():
    seen = [int(m.get("run", 0)) for m in read_lines(BOARD)]
    seen += [int(p.name.split("_")[1]) for p in RUNS.glob("run_*")]
    return max(seen, default=0) + 1


class Bot:
    def __init__(self, index, cfg, run, run_dir):
        self.index, self.name, self.run = index, cfg["name"], run
        self.out = run_dir / f"{self.name.lower()}.jsonl"
        self.log = run_dir / f"{self.name.lower()}.log"
        self.home = run_dir / "home" / self.name.lower()
        self.proc = None
        self.offset = 0
        self.messages = []
        self.started = 0.0
        self.alive_at = 0.0
        self.ended_by = ""
        self.cfg = cfg
        self.restarts = 0
        self.crashed_in = {}

    def start(self, godot, run_dir, goals):
        cmd = [godot, "--headless", "--fixed-fps", "60", "--path", str(ROOT), "--",
               "--playtest", str(self.index), str(self.run), str(run_dir), str(BOARD)]
        if goals:
            cmd.append(goals)
        self.log_file = self.log.open("wb")
        self.proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=self.log_file,
                                     stderr=subprocess.STDOUT, env=isolated_env(self.home))
        self.started = self.alive_at = time.time()
        print(f"  > {self.name} started")

    def pump(self):
        """Move new posts from this bot's outbox onto the shared board."""
        if not self.out.exists():
            return
        with self.out.open("rb") as f:
            f.seek(self.offset)
            chunk = f.read()
        end = chunk.rfind(b"\n")
        if end < 0:
            return
        self.offset += end + 1
        self.alive_at = time.time()
        for raw in chunk[: end + 1].splitlines():
            try:
                msg = json.loads(raw)
            except json.JSONDecodeError:
                continue
            self.messages.append(msg)
            if msg.get("type") in ON_BOARD:
                post(msg)
                if msg["type"] in ("chat", "bug", "tip", "warn", "summary"):
                    print(f"  [{self.name}] {msg.get('text', '')[:200]}")

    def restart(self, godot, run_dir):
        """After a crash, start again past what is already tested. A goal that
        crashes the game twice is left out, so the rest still gets played."""
        done = [m["data"]["goal"] for m in self.messages if m.get("type") == "result" and m["data"]["goal"] != "meet_envoy"]
        plan = ["meet_envoy", "questline", "guardian", *self.cfg.get("goals", []), "help_others", "save_and_continue"]
        at = next((g for g in plan if g not in done and g != "meet_envoy"), None) or "meet_envoy"
        if self.restarts >= 4:
            return False
        self.crashed_in[at] = self.crashed_in.get(at, 0) + 1
        skip = sorted(set(done) | {g for g, n in self.crashed_in.items() if n >= 2})
        self.restarts += 1
        for path in (self.out, self.log):
            if path.exists():
                path.replace(path.with_name(f"{self.name.lower()}.{self.restarts}{path.suffix}"))
        self.offset, self.ended_by = 0, ""
        self.start(godot, run_dir, "skip:" + ",".join(skip or ["none"]))
        return True

    def finished_cleanly(self):
        return any(m.get("type") == "summary" for m in self.messages)

    def died(self):
        """Post a bug for a crash or hang: the bot could not do it itself."""
        if self.finished_cleanly():
            return
        log = self.log.read_text(encoding="utf-8", errors="replace")
        if "PLAYTEST HARNESS BROKEN" in log or re.search(r"Parse Error.*\n.*res://tests/playtest/", log):
            sys.exit(f"The bot scripts themselves failed to load; no game bug filed. See {self.log}")
        tail = [clean(line) for line in log.splitlines()
                if not re.match(r"\[\d+\] [0-9a-f]+ \(", line)][-40:]   # drop raw C++ frames
        goal = next((m.get("goal") for m in reversed(self.messages) if m.get("goal")), "boot")
        how = self.ended_by or f"exited with code {self.proc.returncode}"
        kind = "hang" if self.ended_by else "crash"
        cause = last_game_frame(log)
        if cause:   # group by where it died, not by what the bot happened to be doing
            title = f"Game {'hung' if self.ended_by else 'crashed'} in {cause[0]}:{cause[2]} ({cause[1]})"
            sig = f"{kind}-{cause[0]}-{cause[1]}"
            trace = "\n".join(f"{f}:{n} in {fn}" for f, fn, n in cause[3])
            tail = ["Game script stack at the last error:", trace]
        else:
            title = f"Game {'hung' if self.ended_by else 'crashed'} during '{goal}'"
            sig = f"{kind}-{goal}"
        msg = {"type": "bug", "bot": self.name, "run": self.run, "t": int(time.time()), "goal": goal,
               "text": f"{title} ({how})",
               "data": {"sig": sig, "severity": "crash", "title": title, "goal": goal,
                        "detail": how + "\n" + "\n".join(tail)}}
        self.messages.append(msg)
        post(msg)
        print(f"  [{self.name}] {msg['text']}")


def clean(text):
    """Take this machine's folder names out of anything that goes on the board."""
    for path, short in ((str(ROOT), "."), (str(Path.home()), "~")):
        text = text.replace(path, short)
    return re.sub(r"\S*/(Godot_v[\w.\-]+)", r"\1", text)


def last_game_frame(log):
    """(file, function, line, stack) of the last GDScript backtrace that was in game code."""
    last, block = [], []
    for line in log.splitlines() + [""]:
        m = re.match(r"\s*\[\d+\] (.+?) \(res://(\S+):(\d+)\)", line)
        if m:
            if m[2].startswith("scripts/"):
                block.append((m[2], m[1], m[3]))
            continue
        if block:
            last, block = block, []
    return (last[0][0], last[0][1], last[0][2], last) if last else None


def run_iteration(args, godot):
    DATA.mkdir(exist_ok=True)
    (DATA / ".gdignore").touch()
    BOARD.touch()
    run = next_run()
    run_dir = RUNS / f"run_{run:03d}"
    run_dir.mkdir(parents=True, exist_ok=True)
    roster = bots()
    wanted = [n.strip().lower() for n in args.bots.split(",")] if args.bots else None
    unknown = set(wanted or []) - {b["name"].lower() for b in roster}
    if unknown:
        sys.exit(f"No bot called {', '.join(sorted(unknown))}. Bots: {', '.join(b['name'] for b in roster)}")
    waiting = [Bot(i, b, run, run_dir) for i, b in enumerate(roster) if not wanted or b["name"].lower() in wanted]
    team = list(waiting)
    running = []
    print(f"\n=== Playtest run {run}: {len(team)} bot(s), {args.jobs} at a time ===")
    began = time.time()
    try:
        while waiting or running:
            while waiting and len(running) < args.jobs:
                b = waiting.pop(0)
                b.start(godot, run_dir, args.goals)
                running.append(b)
            time.sleep(0.5)
            for b in list(running):
                b.pump()
                if b.proc.poll() is None:
                    now = time.time()
                    if now - b.started > args.timeout:
                        b.ended_by = f"still running after {args.timeout} s"
                    elif now - b.alive_at > args.stall:
                        b.ended_by = f"silent for {args.stall} s"
                    if b.ended_by:
                        b.proc.kill()
                        b.proc.wait()
                if b.proc.poll() is not None:
                    b.pump()
                    b.log_file.close()
                    crashed = not b.finished_cleanly()
                    b.died()
                    if crashed and not args.goals and b.restart(godot, run_dir):
                        continue
                    running.remove(b)
                    print(f"  < {b.name} finished after {time.time() - b.started:.0f} s")
    finally:
        for b in running:
            b.proc.kill()
    registry = update_registry(run, team)
    write_report(run, team, registry, time.time() - began)
    if args.brain:
        import playtest_brain
        playtest_brain.discuss(run, team, registry, post)
    write_page(DATA / "board.html")
    print(f"\nReport: {REPORT}\nBoard:  {DATA / 'board.html'}")


def update_registry(run, team):
    """bugs.json remembers every bug across runs and whether it still shows up."""
    registry = json.loads(BUGS.read_text(encoding="utf-8")) if BUGS.exists() else {}
    seen = set()
    for b in team:
        counts = {m["data"]["sig"]: m["data"]["count"] for m in b.messages if m.get("type") == "bug_count"}
        for m in b.messages:
            if m.get("type") != "bug":
                continue
            d = m["data"]
            sig = d["sig"]
            r = registry.setdefault(sig, {"title": d["title"], "severity": d["severity"], "detail": d.get("detail", ""),
                                          "goal": d.get("goal", ""), "pos": d.get("pos", []), "first_run": run,
                                          "bots": [], "runs": [], "times": 0})
            seen.add(sig)
            if b.name not in r["bots"]:
                r["bots"].append(b.name)
            if run not in r["runs"]:
                r["runs"].append(run)
            r["times"] += counts.get(sig, 1)
            r["last_run"] = run
            r["status"] = "open"
    covered = {m["data"]["goal"] for b in team for m in b.messages
               if m.get("type") == "result" and m["data"].get("outcome") == "pass"}
    for sig, r in registry.items():
        if sig not in seen and r.get("status") == "open" and r.get("goal") in covered:
            r["status"] = "not seen last run"
    BUGS.write_text(json.dumps(registry, indent=1, ensure_ascii=False), encoding="utf-8")
    return registry


def write_report(run, team, registry, seconds):
    out = [f"# Shardbound playtest report: run {run}", "",
           f"{len(team)} bot(s), {seconds / 60:.1f} minutes. Generated by `tools/playtest.py`; "
           "Bugs are what the bots observed. CONFIRMED / FALSE ALARM are verdicts added to bugs.json "
           "after checking; everything else is a lead.", ""]
    now = sorted((r for r in registry.values() if run in r["runs"] and r.get("verdict") != "false alarm"),
                 key=lambda r: (r.get("verdict") != "confirmed", SEVERITY.get(r["severity"], 9), -len(r["bots"])))
    out += [f"## Bugs seen in this run ({len(now)})", ""]
    for r in now:
        new = "NEW" if r["first_run"] == run else f"since run {r['first_run']}"
        verdict = r.get("verdict", "not checked yet").upper()
        out += [f"### [{r['severity']}] {r['title']}", "",
                f"{verdict}. {new}. Seen by {', '.join(r['bots'])} while doing `{r['goal']}`.", ""]
        if r.get("note"):
            out += [r["note"], ""]
        if r["detail"]:
            out += ["```", r["detail"][:1500], "```", ""]
    gone = [r for r in registry.values() if r.get("status") == "not seen last run" and run not in r["runs"]]
    if gone:
        out += ["## Earlier bugs that did not show up this time", ""]
        out += [f"- {r['title']} (last seen run {r['last_run']})" for r in gone] + [""]
    out += ["## What each bot did", "", "| Bot | Passed | Did not pass | Shortcuts taken |", "|---|---|---|---|"]
    harness = []
    for b in team:
        results = [m["data"] for m in b.messages if m.get("type") == "result"]
        summary = next((m for m in b.messages if m.get("type") == "summary"), None)
        assists = summary["data"].get("assists", {}) if summary else {}
        kinds = {}
        for what, n in assists.items():
            key = re.sub(r"^granted .*", "granted items", what)
            kinds[key] = kinds.get(key, 0) + n
        passed = ", ".join(dict.fromkeys(r["goal"] for r in results if r["outcome"] == "pass"))
        other = "; ".join(f"{r['goal']}: {r['note']}" for r in results if r["outcome"] != "pass").replace("|", "/")
        if not summary:
            other = (other + "; did not finish").strip("; ")
        if b.restarts:
            other = (other + f"; restarted {b.restarts}x after a crash").strip("; ")
        left_out = sorted(g for g, n in b.crashed_in.items() if n >= 2)
        if left_out:
            other = (other + "; left out after crashing twice: " + ", ".join(left_out)).strip("; ")
        short = ", ".join(f"{k} x{n}" for k, n in sorted(kinds.items()))
        out.append(f"| {b.name} | {passed} | {other or '-'} | {short or '-'} |")
        harness += [f"- {b.name} during `{m.get('goal')}`: {m.get('text')}" for m in b.messages if m.get("type") == "harness_error"]
    out += ["", "Shortcuts: the bots play through the real controls, but skip the grind (teleporting, "
            "granting materials, raising level, cutting boss health). Balance and pacing are not tested by this.", ""]
    if harness:
        out += ["## Problems in the test harness itself (not game bugs)", ""] + sorted(set(harness)) + [""]
    REPORT.write_text("\n".join(out), encoding="utf-8")


def board_data():
    board = read_lines(BOARD)
    bugs = json.loads(BUGS.read_text(encoding="utf-8")) if BUGS.exists() else {}
    for m in board:   # bugs.json is written when a run ends; show this run's finds straight away
        if m.get("type") != "bug":
            continue
        d, run = m["data"], m["run"]
        r = bugs.setdefault(d["sig"], {"title": d["title"], "severity": d["severity"], "detail": d.get("detail", ""),
                                       "goal": d.get("goal", ""), "first_run": run, "last_run": run,
                                       "bots": [], "status": "open"})
        if m["bot"] not in r["bots"]:
            r["bots"].append(m["bot"])
        if run > r["last_run"]:
            r["last_run"], r["status"] = run, "open"
    return {"board": board, "bugs": bugs}


def write_page(path):
    """A self-contained copy of the board: open it in any browser."""
    blob = json.dumps(board_data(), ensure_ascii=False).replace("<", "\\u003c")
    path.write_text(PAGE.read_text(encoding="utf-8").replace("/*EMBED*/null", blob), encoding="utf-8")


class BoardHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path.startswith("/data.json"):
            body, kind = json.dumps(board_data()).encode(), "application/json"
        elif self.path in ("/", "/index.html"):
            body, kind = PAGE.read_bytes(), "text/html; charset=utf-8"
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def main():
    sys.stdout.reconfigure(line_buffering=True)
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run", help="send the bots in")
    r.add_argument("--godot", help="path to the Godot 4.7.2 executable")
    r.add_argument("--bots", help="comma-separated names (default: all ten)")
    r.add_argument("--goals", help="comma-separated goals to run instead of each bot's plan (debugging)")
    r.add_argument("--jobs", type=int, default=max(1, min(10, os.cpu_count() or 1)), help="bots running at once")
    r.add_argument("--iterations", type=int, default=1)
    r.add_argument("--timeout", type=int, default=2400, help="wall seconds before a bot counts as hung")
    r.add_argument("--stall", type=int, default=300, help="wall seconds of silence before a bot counts as hung")
    r.add_argument("--brain", action="store_true", help="have Claude write each bot's board post and next plan (needs credentials; costs money)")
    s = sub.add_parser("board", help="serve the live chat board")
    s.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()
    if args.cmd == "board":
        server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), BoardHandler)
        print(f"Chat board: http://127.0.0.1:{args.port}  (Ctrl+C to stop)")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        return
    godot = find_godot(args.godot)
    print("Importing the project (first time only takes a while)...")
    subprocess.run([godot, "--headless", "--path", str(ROOT), "--import"], stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=900)
    for _ in range(args.iterations):
        run_iteration(args, godot)


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    main()
