"""The testers' opinion of what they see: Claude looks through their pictures.

Only used by `python tools/playtest.py run --describe`. Needs the official SDK
(`pip install anthropic`) and credentials (`ant auth login` or ANTHROPIC_API_KEY);
the calls are billed to that account."""
import base64
import json

MODEL = "claude-opus-5-6"
BATCH = 4
ASK = """These are screenshots taken by a tester of Shardbound, a third-person open-world creature-taming game, numbered from 0.
List the visual glitches a player would notice: the character or an object hidden or cut through by something, things floating or sunk into the ground, \
missing or broken textures, models in a T-pose, text or panels overlapping or cut off, flickering-looking surfaces, holes in the world.
Do not report the art style, simple shapes that are clearly intended, darkness at night, rain or fog, or a menu or book covering the world.
Describe each glitch in one plain sentence that names the thing and where it is on screen. If a screenshot looks fine, report nothing for it."""
SCHEMA = {"type": "object", "additionalProperties": False, "required": ["glitches"], "properties": {"glitches": {"type": "array", "items": {
    "type": "object", "additionalProperties": False, "required": ["picture", "what"],
    "properties": {"picture": {"type": "integer"}, "what": {"type": "string"}}}}}}


class Unavailable(Exception):
    pass


def look(shots):
    """shots: [(tester, path, note)]. Yields (tester, path, note, what)."""
    try:
        import anthropic
    except ImportError as e:
        raise Unavailable("the anthropic package is not installed (pip install anthropic)") from e
    try:
        client = anthropic.Anthropic()
        for start in range(0, len(shots), BATCH):
            batch = shots[start:start + BATCH]
            content = []
            for i, (_, path, note) in enumerate(batch):
                hour = note.get("hour", 12)
                content.append({"type": "text", "text": f"Picture {i}: near {note.get('area', '?')}, game clock {hour:.0f}:00, taken at a '{note.get('reason')}' moment."})
                content.append({"type": "image", "source": {"type": "base64", "media_type": "image/png",
                                "data": base64.standard_b64encode(path.read_bytes()).decode()}})
            content.append({"type": "text", "text": ASK})
            reply = client.beta.messages.create(
                model=MODEL, max_tokens=16000, betas=["server-side-fallback-2026-07-01"], fallbacks="default",
                output_config={"effort": "medium", "format": {"type": "json_schema", "schema": SCHEMA}},
                messages=[{"role": "user", "content": content}])
            if reply.stop_reason != "end_turn":
                print(f"  pictures {start}-{start + len(batch) - 1} skipped: {reply.stop_reason}")
                continue
            found = json.loads(next(b.text for b in reply.content if b.type == "text"))["glitches"]
            for g in found:
                if 0 <= g["picture"] < len(batch):
                    tester, path, note = batch[g["picture"]]
                    yield tester, path, note, g["what"].strip()
    except anthropic.AnthropicError as e:
        raise Unavailable(f"{type(e).__name__}: {str(e)[:300]}") from e
    except TypeError as e:          # no credentials, or an SDK too old for these arguments
        raise Unavailable(str(e)[:300]) from e
