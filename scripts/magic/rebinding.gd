extends RefCounted
## The Rebinding - the long goal of the game (last page of the lore): claim
## the ten guardian relics, attune to every element, defend the citizens and
## remember the whole story; then channel the shard above the Plaza fountain
## to make the Accord whole again. Rewards a permanent mana boon.

const ATTUNE_NEED := 0.3
const INCURSIONS_NEED := 3


static func progress(tree: SceneTree) -> Dictionary:
	var els: Array = GameData.mana_cfg.get("elements", {}).keys()
	var attuned := 0
	for e in els:
		if float(GameState.attunement.get(e, 0.0)) >= ATTUNE_NEED:
			attuned += 1
	var cit: Node = tree.current_scene.get("citizens") if tree.current_scene else null
	var cleared: int = GameState.incursions_cleared if GameState.get("incursions_cleared") != null else 0
	return {
		"relics": [GameState.artifacts.size(), GameState.artifact_defs().size()],
		"elements": [attuned, els.size()],
		"defended": [mini(cleared, INCURSIONS_NEED), INCURSIONS_NEED],
		"memories": [GameState.lore_read.size(), (GameData.lore_cfg.get("shards", []) as Array).size()],
	}


static func ready(tree: SceneTree) -> bool:
	var p := progress(tree)
	for k in p:
		if int(p[k][0]) < int(p[k][1]):
			return false
	return true


static func lines(tree: SceneTree) -> Array:
	var p := progress(tree)
	var names := {"relics": "Guardian relics claimed", "elements": "Elements attuned (30 %+)", "defended": "City incursions repelled", "memories": "Memories of the Accord"}
	var out: Array = []
	for k in ["relics", "elements", "defended", "memories"]:
		out.append("%s  %d / %d%s" % [names[k], int(p[k][0]), int(p[k][1]), "  ✓" if int(p[k][0]) >= int(p[k][1]) else ""])
	return out


## Channel the fountain shard. Returns true if the Accord was rebound now.
static func attempt(tree: SceneTree, at: Vector3) -> bool:
	if GameState.accord_rebound:
		Events.say("The Accord holds. The city remembers it was whole.")
		return false
	if not ready(tree):
		Events.say("The shard is silent. The Rebinding needs: " + ", ".join(lines(tree)))
		return false
	GameState.accord_rebound = true
	GameState.mana = GameState.max_mana()
	FX.play("light_nova", at + Vector3.UP * 5.0, 6.0)
	FX.add_shake(0.6)
	Sound.play("sting_boss", null, 1.0, 0.0)
	var hud := tree.get_first_node_in_group("hud")
	if hud and hud.has_method("boss_title"):
		hud.boss_title("The Accord Rebound", "Ten guilds, one city - the tenth seat is yours")
		tree.create_timer(6.0).timeout.connect(func(): hud.boss_title_hide())
	Events.say("The ten relics sing together. The Accord is whole - your mana is bound to the city itself.")
	return true


static var _done: Dictionary = {}


## Called periodically: announce each requirement the moment it is met.
static func announce(tree: SceneTree) -> Array:
	var newly: Array = []
	var p := progress(tree)
	var names := {"relics": "All ten relics claimed", "elements": "Attuned to every element", "defended": "The cities are defended", "memories": "The whole story remembered"}
	for k in p:
		var met: bool = int(p[k][0]) >= int(p[k][1])
		if met and not _done.get(k, false):
			newly.append(k)
			Events.say("The Rebinding: %s." % names[k])
		_done[k] = met
	if not newly.is_empty() and ready(tree) and not GameState.accord_rebound:
		Events.say("Everything is ready. Go to the Tenth Shard above the Plaza fountain.")
	return newly
