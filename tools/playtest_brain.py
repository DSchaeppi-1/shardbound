"""Optional: give each playtest bot a Claude-written voice and plan.

    pip install anthropic
    ant auth login            # or set ANTHROPIC_API_KEY
    python tools/playtest.py run --brain

After a run, each bot gets one request: its own results plus what the others
posted. It answers with a board post and one extra goal for its next run.
The in-game play itself stays scripted. PLAYTEST_MODEL picks another model.
"""
import json
import os

MODEL = os.environ.get("PLAYTEST_MODEL", "claude-opus-5-6")


def _goals():
    """Goals a bot can be asked to add: the goal_* functions in bot.gd."""
    from playtest import ROOT
    src = (ROOT / "tests" / "playtest" / "bot.gd").read_text(encoding="utf-8")
    skip = {"start_game", "meet_envoy", "questline", "guardian", "help_others", "save_and_continue"}
    return sorted({line.split("goal_", 1)[1].split("(")[0] for line in src.splitlines()
                   if line.startswith("func goal_")} - skip)


def discuss(run, team, registry, post):
    try:
        import anthropic
    except ImportError:
        print("--brain skipped: pip install anthropic")
        return
    client = anthropic.Anthropic()
    goals = _goals()
    schema = {"type": "object", "additionalProperties": False, "required": ["post", "extra_goal"],
              "properties": {"post": {"type": "string"}, "extra_goal": {"type": "string", "enum": goals + ["none"]}}}
    open_bugs = [{"title": r["title"], "goal": r["goal"], "seen_by": r["bots"]}
                 for r in registry.values() if r.get("status") == "open"][:40]
    talk = []
    for bot in team:
        mine = [m for m in bot.messages if m.get("type") in ("result", "bug", "tip", "warn")]
        prompt = (
            f"You are {bot.name}, one of several automated playtesters of the game Shardbound. Run {run} just ended.\n\n"
            f"What you observed (JSON):\n{json.dumps([m.get('text') for m in mine])[:6000]}\n\n"
            f"Open bugs on the team board:\n{json.dumps(open_bugs)[:6000]}\n\n"
            f"What teammates just posted:\n{json.dumps(talk[-8:])[:3000]}\n\n"
            "Write `post`: two to four sentences to your teammates about what you learned, what looks related, "
            "or what someone should check. Use only facts from the data above. "
            "Choose `extra_goal`: the one goal you should also run next time to learn the most, or none."
        )
        try:
            response = client.beta.messages.create(
                model=MODEL, max_tokens=4000,
                betas=["server-side-fallback-2026-07-01"], fallbacks="default",
                output_config={"effort": "low", "format": {"type": "json_schema", "schema": schema}},
                messages=[{"role": "user", "content": prompt}])
            if response.stop_reason != "end_turn":
                print(f"  [{bot.name}] brain gave no answer ({response.stop_reason})")
                continue
            answer = json.loads(next(b.text for b in response.content if b.type == "text"))
        except (anthropic.AuthenticationError, anthropic.PermissionDeniedError, TypeError) as err:
            print(f"--brain stopped: no working credentials ({err})")
            return
        except (anthropic.APIError, json.JSONDecodeError, StopIteration) as err:
            print(f"  [{bot.name}] brain failed: {err}")
            continue
        talk.append({"bot": bot.name, "post": answer["post"]})
        post({"type": "chat", "bot": bot.name, "run": run, "text": answer["post"], "data": {}})
        print(f"  [{bot.name}] {answer['post'][:200]}")
        if answer["extra_goal"] != "none":
            post({"type": "plan", "bot": bot.name, "run": run, "data": {"goal": answer["extra_goal"]},
                  "text": f"Next run I will also do '{answer['extra_goal']}'."})
