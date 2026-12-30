#!/usr/bin/env python3
"""Playtest Shardbound: testers with their own goals play for days, then report.

    python tools/playtest.py run                  # one round
    python tools/playtest.py run --days 0.1       # a short trial round
    python tools/playtest.py resolve <id> fixed --note "..."     # or false-alarm
    python tools/playtest.py board                # read the chat board in a browser

A round ends when each tester has spent --days in-game days in the world (one
day is 48 minutes of game time; it runs faster than real time). The next round
is refused while a bug is still open or the fix has not been pushed.
Godot 4.7.2 is found through --godot, the GODOT environment variable or PATH.
The third crash of any tester stops everyone until it is fixed.
Everything persistent lives in playtest/ (board.jsonl, bugs.json, rounds.json,
REPORT.md, mutations_log.md). Testers save into playtest/runs/, never into your own save folder.
"""
import argparse
import hashlib
import http.server
import json
import os
import re
import shutil
import signal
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
ROUNDS = DATA / "rounds.json"
CLEAN_NEEDED = 3
CRASH_LIMIT = 3              # the third crash of any tester stops everyone
RUNS = DATA / "runs"
PAGE = ROOT / "tools" / "playtest_board.html"
ON_BOARD = {"chat", "bug", "tip", "warn", "summary"}
PROGRESS_KEYS = ("told", "status", "mutation", "level", "quest_done", "side", "side_done", "boss", "bossdown", "bosslost", "camp", "campfled", "guild")
WORLD_KEYS = ("books", "area", "made", "learned", "built", "resource", "species", "waystone", "noplace", "noenvoy", "sidestuck", "fragile", "stuck")
SEVERITY = {"crash": 0, "high": 1, "medium": 2, "low": 3}
SCREEN = "1280x720"          # what the testers' walker sees when they can look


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


def message_key(m):
    """What makes two posts "the same message"."""
    kind, data = m.get("type", ""), m.get("data") or {}
    text = re.sub(r"\d+(\.\d+)?", "#", m.get("text", ""))
    if kind == "bug":
        return f"bug|{data.get('sig')}"
    if kind == "summary":
        return f"summary|{m.get('bot')}|{m.get('run')}"
    for key in WORLD_KEYS:
        if key in data:
            what = "" if key == "stuck" else data[key]
            return f"{key}|{what}|{text if key == 'stuck' else ''}"
    for key in PROGRESS_KEYS:
        if key in data:     # news: once per round
            return f"{key}|{data[key]}|{m.get('run')}"
    return f"{kind}|{text}"


class Board:
    def __init__(self):
        self.keys = {message_key(m) for m in read_lines(BOARD)}

    def post(self, msg):
        key = message_key(msg)
        if key in self.keys:
            return False
        self.keys.add(key)
        with BOARD.open("a", encoding="utf-8") as f:
            f.write(json.dumps(msg, ensure_ascii=False) + "\n")
        return True


def compact_board():
    """Drop repeats and the old pass/fail lines from an existing board."""
    seen, keep = set(), []
    for m in read_lines(BOARD):
        key = message_key(m)
        if m.get("type") in ON_BOARD and key not in seen:
            seen.add(key)
            keep.append(m)
    BOARD.write_text("".join(json.dumps(m, ensure_ascii=False) + "\n" for m in keep), encoding="utf-8")
    return len(keep)


def load_json(path, default):
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else default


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


def screen_command():
    """How to give the game a screen: None when there is none to be had."""
    if os.name == "nt" or sys.platform == "darwin" or os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"):
        return []
    xvfb = shutil.which("xvfb-run")
    return [xvfb, "-a", "-s", f"-screen 0 {SCREEN}x24"] if xvfb else None


def stop(proc):
    """End a tester and everything it started (the virtual screen included)."""
    if os.name != "nt":
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except (ProcessLookupError, PermissionError):
            pass
    proc.kill()
    proc.wait()


def memory_mb(proc):
    """Memory the tester's game is holding (Linux; 0 elsewhere)."""
    most = 0
    for status in Path("/proc").glob("[0-9]*/status"):
        try:
            if os.getpgid(int(status.parent.name)) != proc.pid:
                continue
            m = re.search(r"VmRSS:\s+(\d+) kB", status.read_text())
        except (OSError, ProcessLookupError):
            continue
        if m:
            most = max(most, int(m[1]) // 1024)
    return most


def next_run():
    seen = [int(m.get("run", 0)) for m in read_lines(BOARD)]
    seen += [int(p.name.split("_")[1]) for p in RUNS.glob("run_*")]
    return max(seen, default=0) + 1


class Bot:
    def __init__(self, index, cfg, run, run_dir, board):
        self.index, self.name, self.run, self.board = index, cfg["name"], run, board
        self.out = run_dir / f"{self.name.lower()}.jsonl"
        self.log = run_dir / f"{self.name.lower()}.log"
        self.home = run_dir / "home" / self.name.lower()
        self.proc = None
        self.offset = 0
        self.messages = []
        self.started = 0.0
        self.alive_at = 0.0
        self.ended_by = ""
        self.restarts = 0
        self.crashes = 0
        self.memory = []             # MB, sampled every two minutes
        self.screen = None           # screen_command() when the tester can look at the game

    def start(self, godot, run_dir, days, resume=False):
        if self.screen is None:
            game = [godot, "--headless"]
        else:
            game = self.screen + [godot, "--rendering-driver", "opengl3", "--audio-driver", "Dummy", "--disable-vsync", "--resolution", SCREEN]
        cmd = game + ["--fixed-fps", "15", "--path", str(ROOT), "--",
               "--playtest", str(self.index), str(self.run), str(run_dir), str(BOARD), str(days)]
        if resume:
            cmd.append("resume")
        self.log_file = self.log.open("wb")
        self.proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=self.log_file,
                                     stderr=subprocess.STDOUT, env=isolated_env(self.home), start_new_session=os.name != "nt")
        self.alive_at = time.time()
        self.started = self.started or self.alive_at
        print(f"  > {self.name} {'restarted' if resume else 'started'}")

    def state(self, run_dir):
        return load_json(run_dir / f"{self.name.lower()}.state.json", {})

    def pump(self):
        """Move new posts from this tester's outbox onto the shared board."""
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
            if msg.get("type") in ON_BOARD and self.board.post(msg):
                print(f"  [{self.name} | {msg.get('at', '-')}] {msg.get('text', '')[:200]}")

    def restart(self, godot, run_dir, days):
        """After a crash, carry on from the save until the test is over."""
        if self.crashes >= CRASH_LIMIT:
            return False
        self.restarts += 1
        for path in (self.out, self.log):
            if path.exists():
                path.replace(path.with_name(f"{self.name.lower()}.{self.restarts}{path.suffix}"))
        self.offset, self.ended_by = 0, ""
        self.start(godot, run_dir, days, resume=True)
        return True

    def finished_cleanly(self):
        return any(m.get("type") == "summary" for m in self.messages)

    def died(self):
        """Post a bug for a crash or hang: the bot could not do it itself."""
        if self.finished_cleanly():
            return
        self.crashes += 1
        log = self.log.read_text(encoding="utf-8", errors="replace")
        if "PLAYTEST HARNESS BROKEN" in log or re.search(r"Parse Error.*\n.*res://tests/playtest/", log):
            sys.exit(f"The bot scripts themselves failed to load; no game bug filed. See {self.log}")
        tail = [clean(line) for line in log.splitlines()
                if not re.match(r"\[\d+\] [0-9a-f]+ \(", line)][-40:]   # drop raw C++ frames
        goal = next((m.get("goal") for m in reversed(self.messages) if m.get("goal")), "boot")
        how = self.ended_by or f"exited with code {self.proc.returncode}"
        killed = not self.ended_by and self.proc.returncode in (-9, 137)
        if killed:
            how += f", killed from outside, most likely out of memory (the game held {max(self.memory, default=0)} MB at last count)"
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
        if killed:
            title, sig = "Game was killed, most likely for running out of memory", "crash-killed"
        msg = {"type": "bug", "bot": self.name, "run": self.run, "t": int(time.time()), "goal": goal,
               "text": f"{title} ({how})",
               "data": {"sig": sig, "severity": "crash", "title": title, "goal": goal,
                        "detail": how + "\n" + "\n".join(tail)}}
        self.messages.append(msg)
        self.board.post(msg)
        print(f"  [{self.name}] {msg['text']}")
        if self.crashes == CRASH_LIMIT:
            flag = {"type": "warn", "bot": self.name, "run": self.run, "t": int(time.time()), "data": {},
                    "text": f"FLAG: {self.name}'s game has crashed {CRASH_LIMIT} times in round {self.run}. All testing stops until that is fixed."}
            self.board.post(flag)
            print("  " + flag["text"])


def clean(text):
    """Take this machine's folder names out of anything that goes on the board."""
    for path, short in ((str(ROOT), "."), (str(Path.home()), "~")):
        text = text.replace(path, short)
    return re.sub(r"\S*/(Godot_v[\w.\-]+)", r"\1", text)


def last_game_frame(log):
    """(file, function, line, stack) of the last error backtrace that was in game code."""
    last, block, warning = [], [], False
    for line in log.splitlines() + [""]:
        if re.match(r"(SCRIPT |USER |SHADER )?(ERROR|WARNING):", line):
            warning = "WARNING:" in line          # a warning's backtrace is not where it died
        m = re.match(r"\s*\[\d+\] (.+?) \(res://(\S+):(\d+)\)", line)
        if m and not warning:
            if m[2].startswith("scripts/"):
                block.append((m[2], m[1], m[3]))
            continue
        if block:
            last, block = block, []
    return (last[0][0], last[0][1], last[0][2], last) if last else None


def gate():
    """Testing pauses until every bug found has been dealt with and pushed."""
    waiting = [(sig, r) for sig, r in load_json(BUGS, {}).items()
               if r.get("status") == "open" and r.get("verdict") not in ("false alarm", "unconfirmed")]
    if waiting:
        lines = "\n".join(f"  {sig}  {r['title'][:110]}" for sig, r in waiting)
        sys.exit(f"Testing is paused: {len(waiting)} bug(s) wait for a fix.\n{lines}\n"
                 "Fix, push, then: python tools/playtest.py resolve <id> fixed")

    def git(*a):
        return subprocess.run(["git", *a], cwd=ROOT, capture_output=True, text=True, check=False)
    ahead = git("log", "--oneline", "@{u}..HEAD", "--", "scripts", "scenes", "data")
    dirty = git("status", "--porcelain", "--", "scripts", "scenes", "data")
    if ahead.returncode == 0 and (ahead.stdout.strip() or dirty.stdout.strip()):
        sys.exit("Testing is paused: there are game changes that are not pushed yet.")


def _quit(signum, _frame):
    sys.exit(f"Stopped by signal {signum}.")      # unwinds, so the testers are stopped too


def run_round(args, godot):
    signal.signal(signal.SIGTERM, _quit)
    signal.signal(signal.SIGINT, _quit)
    DATA.mkdir(exist_ok=True)
    (DATA / ".gdignore").touch()
    BOARD.touch()
    run = next_run()
    run_dir = RUNS / f"run_{run:03d}"
    run_dir.mkdir(parents=True, exist_ok=True)
    board = Board()
    roster = json.loads((ROOT / "tests" / "playtest" / "testers.json").read_text(encoding="utf-8"))["testers"]
    wanted = [n.strip().lower() for n in args.testers.split(",") if n.strip()]
    unknown = set(wanted) - {t["name"].lower() for t in roster}
    if unknown:
        sys.exit(f"No such tester: {', '.join(sorted(unknown))}. There are {', '.join(t['name'] for t in roster)}.")
    team = [Bot(i, t, run, run_dir, board) for i, t in enumerate(roster)
            if (t["name"].lower() in wanted if wanted else not t.get("on_call"))]
    screen = None if args.blind else screen_command()
    if screen is None:
        print("The testers cannot see the game this round (" + ("--blind" if args.blind else "no screen: install xvfb") + ").")
    for b in team:
        b.screen = screen
    print(f"\n=== Playtest round {run}: {', '.join(b.name for b in team)}, {args.days} in-game day(s) each ===")
    began = time.time()
    running = []
    halted = ""
    try:
        for b in team:
            b.start(godot, run_dir, args.days)
            running.append(b)
        progress = time.time()
        while running:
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
                        stop(b.proc)
                if b.proc.poll() is not None:
                    b.pump()
                    b.log_file.close()
                    crashed = not b.finished_cleanly()
                    over_time = "still running" in b.ended_by
                    b.died()
                    if crashed and not over_time and b.restart(godot, run_dir, args.days):
                        continue
                    running.remove(b)
                    print(f"  < {b.name} finished after {time.time() - b.started:.0f} s")
                    if b.crashes >= CRASH_LIMIT:
                        halted = b.name
                        for other in running:
                            stop(other.proc)
                            other.pump()
                        running.clear()
                        break
            if time.time() - progress > 120:
                progress = time.time()
                for b in running:
                    b.memory.append(memory_mb(b.proc))
                print("  ... " + ", ".join(f"{b.name} {b.state(run_dir).get('elapsed', 0) / 2880 * 24:.1f} h" for b in team)
                      + "; memory " + ", ".join(f"{b.memory[-1]} MB" for b in running if b.memory))
    finally:
        for b in running:
            stop(b.proc)
    if args.describe:
        describe(run_dir, run, board, team)
    finish_round(args, run, run_dir, team, time.time() - began, halted)
    write_mutations_log()
    write_page(DATA / "board.html")
    if halted:
        sys.exit(f"Testing STOPPED: {halted}'s game crashed {CRASH_LIMIT} times. Fix it, push, resolve, then run again.")


def write_mutations_log():
    """Every mutation on the board, round by round, in one readable file."""
    posts = [m for m in read_lines(BOARD) if (m.get("data") or {}).get("mutation")]
    out = ["# Mutations log", "", "Written by Lauren, the breeding tester. One line per mutated baby.", ""]
    for run in sorted({m["run"] for m in posts}):
        out += [f"## Round {run}", ""] + [f"- {m['data']['entry']}" for m in posts if m["run"] == run] + [""]
    if not posts:
        out += ["No mutations seen yet.", ""]
    (DATA / "mutations_log.md").write_text("\n".join(out), encoding="utf-8")


def finish_round(args, run, run_dir, team, seconds, halted=""):
    """Put the round's bugs in bugs.json, decide whether it was clean, write the report."""
    registry = load_json(BUGS, {})
    found = []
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
            if r.get("verdict") != "false alarm" and r.get("status") != "open":
                if r.get("status") == "fixed":
                    r["regressed"] = run
                    r.pop("verdict", None)
                r["status"] = "open"
                r["detail"] = d.get("detail", "")
            if sig not in found:
                found.append(sig)
            if b.name not in r["bots"]:
                r["bots"].append(b.name)
            if run not in r["runs"]:
                r["runs"].append(run)
            r["times"] += counts.get(sig, 1)
            r["last_run"] = run
            r.setdefault("seen_at", m.get("at", ""))
    BUGS.write_text(json.dumps(registry, indent=1, ensure_ascii=False), encoding="utf-8")

    bugs = [s for s in found if registry[s].get("verdict") != "false alarm"]
    testers = []
    for b in team:
        summary = next((m["data"] for m in b.messages if m.get("type") == "summary"), None)
        state = b.state(run_dir)
        testers.append({"name": b.name, "finished": summary is not None,
                        "hours": round(float(state.get("elapsed", 0)) / 2880 * 24, 1),
                        "crashes": b.crashes, "flagged": b.crashes >= CRASH_LIMIT, "memory_mb": b.memory,
                        "summary": summary["summary"] if summary else None,
                        "nudges": summary["assists"].get("unstuck nudge", 0) if summary else None,
                        "harness": sorted({m.get("text", "") for m in b.messages if m.get("type") == "harness_error"})})
    clean = not bugs and all(t["finished"] for t in testers) and args.days >= 2
    rounds = load_json(ROUNDS, [])
    streak = (rounds[-1]["streak"] if rounds else 0) + 1 if clean else 0
    if args.days < 2:
        streak = rounds[-1]["streak"] if rounds else 0      # a trial neither counts nor resets
    for t in testers:
        t["looks"] = len(read_lines(run_dir / "shots" / t["name"].lower() / "shots.jsonl"))
    rounds.append({"round": run, "halted": halted, "days": args.days, "minutes": round(seconds / 60, 1), "bugs": bugs,
                   "clean": clean, "streak": streak, "testers": testers})
    ROUNDS.write_text(json.dumps(rounds, indent=1, ensure_ascii=False), encoding="utf-8")
    write_report(rounds[-1], registry)
    print(f"\nRound {run}: {len(bugs)} bug(s). Clean rounds in a row: {streak} of {CLEAN_NEEDED}. Report: {REPORT}")


def shots_of(run_dir):
    """Every picture the testers took, in order: (tester, path, note)."""
    out = []
    for log in sorted((run_dir / "shots").glob("*/shots.jsonl")):
        for note in read_lines(log):
            out.append((log.parent.name.capitalize(), log.parent / note["file"], note))
    return out


def glitch_post(tester, run, what, shot, note):
    """A visual glitch somebody saw in a picture, as a bug on the board."""
    where = shot.relative_to(ROOT).as_posix() if shot.is_relative_to(ROOT) else shot.name
    sig = "v-" + hashlib.md5(re.sub(r"\W+", " ", what.lower()).strip().encode()).hexdigest()[:8]
    return {"type": "bug", "bot": tester, "run": run, "t": int(time.time()), "at": note.get("at", ""), "goal": note.get("goal", ""),
            "text": "I can see a glitch: " + what,
            "data": {"sig": sig, "severity": "low", "title": what, "goal": note.get("goal", ""),
                     "detail": f"picture {where}, near {note.get('area', '?')}"}}


def describe(run_dir, run, board, team):
    """Have Claude look through the pictures and put what it sees on the board."""
    import playtest_vision
    by_name = {b.name: b for b in team}
    try:
        for tester, shot, note, what in playtest_vision.look(shots_of(run_dir)):
            msg = glitch_post(tester, run, what, shot, note)
            board.post(msg)
            if tester in by_name:
                by_name[tester].messages.append(msg)
            print(f"  [{tester} | {msg['at']}] {msg['text'][:200]}")
    except playtest_vision.Unavailable as e:
        print(f"The pictures were not described: {e}")


def file_bug(registry, msg, run):
    """Add one glitch to bugs.json (or reopen it)."""
    d = msg["data"]
    r = registry.setdefault(d["sig"], {"title": d["title"], "severity": d["severity"], "detail": d["detail"], "goal": d["goal"],
                                       "pos": [], "first_run": run, "bots": [], "runs": [], "times": 0})
    if r.get("verdict") != "false alarm":
        r["status"] = "open"
        r.pop("verdict", None)
    if msg["bot"] not in r["bots"]:
        r["bots"].append(msg["bot"])
    if run not in r["runs"]:
        r["runs"].append(run)
    r["times"] += 1
    r["last_run"] = run
    r.setdefault("seen_at", msg.get("at", ""))


def listing(counts, top=40):
    items = sorted(counts.items(), key=lambda kv: -kv[1])
    return ", ".join(f"{k} x{v}" for k, v in items[:top]) + (" ..." if len(items) > top else "") or "none"


def write_report(rnd, registry):
    out = [f"# Shardbound playtest: round {rnd['round']}", "",
           f"{len(rnd['testers'])} testers, {rnd['days']} in-game day(s) each, {rnd['minutes']} real minutes. "
           f"Clean rounds in a row: **{rnd['streak']} of {CLEAN_NEEDED}**.", "",
           *([f"**STOPPED EARLY: {rnd['halted']}'s game crashed {CRASH_LIMIT} times.**", ""] if rnd.get("halted") else []),
           f"## Bugs found this round ({len(rnd['bugs'])})", ""]
    for sig in rnd["bugs"]:
        r = registry[sig]
        out += [f"### [{r['severity']}] {r['title']}", "",
                f"id `{sig}`. {r.get('verdict', 'not checked yet').upper()}, {r.get('status')}. "
                f"Seen by {', '.join(r['bots'])} during `{r['goal']}` ({r.get('seen_at') or '-'} in game).", ""]
        if r.get("note"):
            out += [r["note"], ""]
        if r.get("detail"):
            out += ["```", r["detail"][:1200], "```", ""]
    if not rnd["bugs"]:
        out += ["None.", ""]
    for t in rnd["testers"]:
        out += [f"## {t['name']}", "",
                f"{t['hours']} in-game hours, {t['crashes']} crash(es){' - **FLAGGED**' if t['flagged'] else ''}, "
                f"{'finished' if t['finished'] else '**did not finish**'}. Looked at the screen {t.get('looks', 0)} time(s).",
                *([f"Memory held by the game: {t['memory_mb'][0]} MB early on, {t['memory_mb'][-1]} MB at the last count, {max(t['memory_mb'])} MB at most."] if t.get("memory_mb") else []), ""]
        s = t["summary"]
        if s:
            if s.get("goal"):
                out += [f"**Goal:** {s['goal']}", ""] + [f"- {line}" for line in s.get("progress", [])] + [""]
            out += [f"- Level {s['level']}, {s['deaths']} death(s), stopped at {s['time']}",
                    f"- **NPCs interacted with: {s['npcs']}** ({s['npc_conversations']} conversations): {', '.join(s['npc_names']) or 'none'}",
                    f"- Quests done: {', '.join(s['quests_done']) or 'none'} ({s['quests_active']} still active)",
                    f"- Favours done: {', '.join(s['side_quests_done']) or 'none'}; under way: {', '.join(s['side_quests_active']) or 'none'}",
                    f"- Creatures tamed: {listing(s['tamed_total'])}; in the party now: {', '.join(s['tames']) or 'none'}; born: {s['born']}",
                    f"- Creatures killed: {listing(s['killed'])}; guardians beaten: {', '.join(s['guardians']) or 'none'}",
                    f"- Built: {listing(s['built'])}",
                    f"- Engrams learned: {', '.join(s['engrams']) or 'none'}",
                    f"- Gear owned: {', '.join(s['gear']) or 'none'}",
                    f"- Gathered and acquired: {listing(s['gained'])}",
                    f"- Carried at the end: {listing(s['inventory'])}",
                    f"- Places: {', '.join(s['districts']) or 'none'}; waystones attuned {s['waystones']}; explorer notes read {s['notes_read']}",
                    f"- Walking shortcuts (stuck nudges): {t['nudges']}", ""]
        if t["harness"]:
            out += ["Test-harness problems (not game bugs): " + "; ".join(t["harness"][:6]), ""]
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
    return {"board": board, "bugs": bugs, "rounds": load_json(ROUNDS, [])}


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
    r = sub.add_parser("run", help="play one round")
    r.add_argument("--godot", help="path to the Godot 4.7.2 executable")
    r.add_argument("--testers", default="", help="names, e.g. Chad,Beth (default: everyone who is not on call)")
    r.add_argument("--days", type=float, default=5.0, help="in-game days each tester plays (less than 2 is a trial)")
    r.add_argument("--timeout", type=int, default=28800, help="real seconds before a tester counts as hung")
    r.add_argument("--stall", type=int, default=300, help="real seconds of silence before a tester counts as hung")
    r.add_argument("--blind", action="store_true", help="play without a screen: faster to start, but no pictures")
    r.add_argument("--describe", action="store_true", help="after the round, have Claude describe glitches in the pictures (needs `pip install anthropic` and API credentials; billed)")
    r.add_argument("--no-gate", action="store_true", help="start even with open bugs or unpushed changes (debugging)")
    f = sub.add_parser("resolve", help="mark a bug fixed or a false alarm")
    f.add_argument("id")
    f.add_argument("outcome", choices=["fixed", "false-alarm"])
    f.add_argument("--note", default="")
    g = sub.add_parser("glitch", help="report a visual glitch you can see in a tester's picture")
    g.add_argument("picture", type=Path)
    g.add_argument("what")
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
    if args.cmd == "glitch":
        shot = args.picture.resolve()
        notes = {n["file"]: n for n in read_lines(shot.parent / "shots.jsonl")}
        if shot.name not in notes:
            sys.exit("That is not a tester's picture (see playtest/runs/*/shots/*/).")
        run = int(shot.parents[2].name.split("_")[1])
        msg = glitch_post(shot.parent.name.capitalize(), run, args.what, shot, notes[shot.name])
        Board().post(msg)
        registry = load_json(BUGS, {})
        file_bug(registry, msg, run)
        BUGS.write_text(json.dumps(registry, indent=1, ensure_ascii=False), encoding="utf-8")
        write_page(DATA / "board.html")
        print(msg["data"]["sig"])
        return
    if args.cmd == "resolve":
        registry = load_json(BUGS, {})
        if args.id not in registry:
            sys.exit(f"No bug with id {args.id}")
        r = registry[args.id]
        r["status"] = "fixed" if args.outcome == "fixed" else "false alarm"
        r["verdict"] = "confirmed" if args.outcome == "fixed" else "false alarm"
        if args.note:
            r["note"] = args.note
        BUGS.write_text(json.dumps(registry, indent=1, ensure_ascii=False), encoding="utf-8")
        write_page(DATA / "board.html")
        return
    if not args.no_gate:
        gate()
    godot = find_godot(args.godot)
    print("Importing the project...")
    subprocess.run([godot, "--headless", "--path", str(ROOT), "--import"], stdin=subprocess.DEVNULL,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False, timeout=900)
    run_round(args, godot)


if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    main()
