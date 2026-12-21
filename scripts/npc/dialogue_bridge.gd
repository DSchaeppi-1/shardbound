extends RefCounted
## Optional Dialogue Manager (nathanhoad/godot_dialogue_manager, MIT) bridge.
## When addons/dialogue_manager is installed, NPC greetings come from
## data/dialogue/*.dialogue (conditions, variables). Without it, a built-in
## fallback produces the same lines. No addon types are referenced statically.

const DM_SCRIPT := "res://addons/dialogue_manager/dialogue_manager.gd"
const GREETINGS := "res://data/dialogue/greetings.dialogue"


static func available() -> bool:
	return ResourceLoader.exists(DM_SCRIPT)


## The DialogueManager autoload if the plugin is enabled, else a manually added instance.
static func manager(tree: SceneTree) -> Node:
	if tree.root.has_node("DialogueManager"):
		return tree.root.get_node("DialogueManager")
	if not available():
		return null
	var dm: Node = load(DM_SCRIPT).new()
	dm.name = "DialogueManager"
	tree.root.add_child(dm)
	return dm


static func greeting_state(npc_name: String, guild: Dictionary) -> Dictionary:
	return {"npc": npc_name, "guild": guild.get("name", "guild"), "player": GameState.walker().get("name", "Riftwalker"),
		"rep": int(GameState.reputation.get(guild.get("id", ""), 0))}


static func fallback_greeting(st: Dictionary) -> String:
	var rep: int = st["rep"]
	var line := "A new face. The %s judges by deeds, not words." % st["guild"]
	if rep >= 600:
		line = "%s! The %s owes you more than it can repay. What do you need?" % [st["player"], st["guild"]]
	elif rep >= 250:
		line = "Good to see you again, Riftwalker. The %s remembers its friends." % st["guild"]
	elif rep > 0:
		line = "You are starting to make a name here. Keep at it."
	return "%s: %s" % [st["npc"], line]


## Resolves the greeting (async when Dialogue Manager runs it). Always returns text.
static func greeting(tree: SceneTree, npc_name: String, guild: Dictionary) -> String:
	var st := greeting_state(npc_name, guild)
	var dm := manager(tree)
	if dm == null or not FileAccess.file_exists(GREETINGS):
		return fallback_greeting(st)
	var res = dm.create_resource_from_text(FileAccess.get_file_as_string(GREETINGS))
	if res == null:
		return fallback_greeting(st)
	var out: Array = []
	var line = await dm.get_next_dialogue_line(res, "greet", [st])
	while line != null and out.size() < 8:
		out.append("%s: %s" % [line.character, line.text] if line.character != "" else line.text)
		line = await dm.get_next_dialogue_line(res, line.next_id, [st])
	return "\n".join(out) if not out.is_empty() else fallback_greeting(st)
