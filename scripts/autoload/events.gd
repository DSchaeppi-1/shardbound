extends Node
## Global signal bus. Systems emit here instead of holding references to each other.

signal message(text: String)
signal gear_changed
signal inventory_changed
signal stats_changed
signal level_up(level: int)
signal xp_gained(amount: int)
signal creature_tamed(creature: Node)
signal creature_killed(species_id: String, by_player: bool)
signal creature_born(creature: Node)
signal structure_built(piece_id: String, tier: String)
signal quest_updated
signal boss_spawned(boss: Node)
signal boss_defeated(boss_id: String)
signal district_entered(guild: Dictionary)


func say(text: String) -> void:
	message.emit(text)
